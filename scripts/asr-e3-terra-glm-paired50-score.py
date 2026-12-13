#!/usr/bin/env python3
"""Score Terra and GLM against saved E0/Sonnet on the same revised human 50."""

import argparse
from hashlib import sha256
import importlib.util
import json
from math import ceil, comb
from pathlib import Path
import statistics


def read(path):
    return json.loads(path.read_text())


def percentile(values, fraction):
    ordered = sorted(values)
    return round(ordered[ceil(len(ordered) * fraction) - 1], 1)


def paired(rows, left, right):
    speech = [row for row in rows if row["language"] != "silence"]
    wins = sum(row[left] < row[right] for row in speech)
    losses = sum(row[left] > row[right] for row in speech)
    n = wins + losses
    p = min(1.0, 2 * sum(comb(n, k) for k in range(min(wins, losses) + 1)) / 2**n) if n else 1.0
    return {"win": wins, "tie": len(speech) - n, "loss": losses,
            "exploratoryTwoSidedSignP": round(p, 9)}


def guard(primary, alternative, response, finish):
    if not primary.strip() and not alternative.strip():
        return "", "dual_empty_skip"
    if finish not in ("completed", "stop") or not response.strip():
        return primary, "incomplete_or_empty"
    proposed = response.strip()
    evidence = max(len(primary.strip()), len(alternative.strip()))
    if evidence and len(proposed) > 2.5 * evidence:
        return primary, "expansion"
    if primary and len(proposed) < 0.5 * len(primary):
        return primary, "truncation"
    return proposed, "accepted"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dataset", type=Path)
    parser.add_argument("responses", type=Path)
    parser.add_argument("baseline_results", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    score_file = Path(__file__).with_name("asr-correction-score.py")
    spec = importlib.util.spec_from_file_location("asr_score", score_file)
    score = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(score)
    manifest = read(args.dataset / "case-manifest.json")
    freeze = read(args.dataset / "freeze.json")
    manifest_hash = sha256((args.dataset / "case-manifest.json").read_bytes()).hexdigest()
    references_hash = sha256((args.dataset / "references.json").read_bytes()).hexdigest()
    assert manifest_hash == freeze["manifestSHA256"]
    assert references_hash == freeze["referencesSHA256"]
    baseline = {r["id"]: r for r in read(args.baseline_results)["rows"]}
    comparisons = {r["id"]: r for r in read(args.dataset / "comparison-private.json")}
    assert len(manifest) == 50 and set(baseline) == set(comparisons) == {r["id"] for r in manifest}
    rows = []
    for case in manifest:
        ident = case["id"]
        old = baseline[ident]
        source = comparisons[ident]
        primary = read(args.dataset / "qwen" / f"{ident}.json")
        alternative = read(args.dataset / "elevenlabs" / f"{ident}.json")
        sonnet = read(args.dataset / "e3" / f"{ident}.json")
        assert len({case["audioSHA256"], primary["audioSHA256"],
                    alternative["audioSHA256"], sonnet["audioSHA256"]}) == 1
        outputs = {}
        meta = {}
        for label, folder in (("Terra", "gpt-6.1-terra"), ("GLM", "z-ai_glm-5.3-flashx")):
            response = read(args.responses / folder / f"{ident}.json")
            assert response["audioSHA256"] == case["audioSHA256"]
            assert response["primarySHA256"] == sha256(primary["text"].encode()).hexdigest()
            assert response["alternativeSHA256"] == sha256(alternative["text"].encode()).hexdigest()
            raw = response.get("text", "")
            outputs[label], reason = guard(primary["text"], alternative["text"], raw,
                                           response.get("finishReason"))
            usage = response.get("usage", {})
            cost = (usage.get("input_tokens", 0) / 1e6 + 5 * usage.get("output_tokens", 0) / 1e6)
            if label == "GLM":
                cost = usage.get("cost", 0)
            meta[label] = {"finishReason": response.get("finishReason"), "guardReason": reason,
                           "correctionMS": response["correctionMS"], "correctionUSD": round(cost, 9)}
        language = old["language"]
        reference, e0, e3, terra, glm = score.simplify([
            source["reference"], source["qwen"], source["E3Guard"], outputs["Terra"], outputs["GLM"]])
        tokenized = [score.tokens(text, language) for text in (reference, e0, e3, terra, glm)]
        edits = [score.edits(tokenized[0], candidate) for candidate in tokenized[1:]]
        assert edits[:2] == [old["E0Edits"], old["E3GuardEdits"]]
        rows.append({"id": ident, "language": language, "referenceTokens": len(tokenized[0]),
                     "E0": edits[0], "Sonnet": edits[1], "Terra": edits[2], "GLM": edits[3],
                     "TerraMeta": meta["Terra"], "GLMMeta": meta["GLM"],
                     "qwenStopToFinalMS": old["qwenStopToFinalMS"],
                     "elevenLabsStopToFinalMS": old["elevenLabsStopToFinalMS"],
                     "sonnetCorrectionMS": old["e3CorrectionMS"],
                     "sonnetSimulatedStopToFinalMS": old["e3SimulatedStopToFinalMS"],
                     "sonnetCorrectionUSD": old["e3CorrectionUSD"],
                     "elevenLabsUSD": old["elevenLabsUSD"]})
    summary = {}
    for label in ("E0", "Sonnet", "Terra", "GLM"):
        speech = [row for row in rows if row["language"] != "silence"]
        rates = {}
        for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
            group = [row for row in rows if row["language"] == language]
            rates[metric] = round(100 * sum(row[label] for row in group) /
                                  sum(row["referenceTokens"] for row in group), 3)
        summary[label] = {"rates": rates, "speechEdits": sum(row[label] for row in speech),
                          "versusE0": paired(rows, label, "E0") if label != "E0" else None,
                          "versusSonnet": paired(rows, label, "Sonnet") if label not in ("E0", "Sonnet") else None,
                          "cleanSpeechRegressions": sum(row["E0"] == 0 and row[label] > 0 for row in speech),
                          "cleanSpeechCount": sum(row["E0"] == 0 for row in speech)}
        if label in ("Terra", "GLM"):
            times = [row[label + "Meta"]["correctionMS"] for row in rows]
            summary[label]["correctionMS"] = {"p50": round(statistics.median(times), 1),
                                               "p95": percentile(times, .95), "max": round(max(times), 1)}
            simulated = [max(row["qwenStopToFinalMS"], row["elevenLabsStopToFinalMS"]) +
                         (0 if row["language"] == "silence" else row[label + "Meta"]["correctionMS"])
                         for row in rows]
            summary[label]["simulatedStopToFinalMS"] = {
                "p50": round(statistics.median(simulated), 1),
                "p95": percentile(simulated, .95)}
            summary[label]["correctionUSD"] = round(sum(row[label + "Meta"]["correctionUSD"] for row in rows), 8)
            summary[label]["guardReasons"] = {reason: sum(row[label + "Meta"]["guardReason"] == reason for row in rows)
                                               for reason in sorted({row[label + "Meta"]["guardReason"] for row in rows})}
        if label == "Sonnet":
            times = [row["sonnetCorrectionMS"] for row in rows]
            summary[label]["correctionMS"] = {"p50": round(statistics.median(times), 1),
                                               "p95": percentile(times, .95), "max": round(max(times), 1)}
            simulated = [row["sonnetSimulatedStopToFinalMS"] for row in rows]
            summary[label]["simulatedStopToFinalMS"] = {
                "p50": round(statistics.median(simulated), 1),
                "p95": percentile(simulated, .95)}
            summary[label]["correctionUSD"] = round(sum(row["sonnetCorrectionUSD"] for row in rows), 8)
    result = {"id": "2026-12-12-e3-terra-glm-revised50", "sampleCount": 50,
              "speechCount": 46, "manifestSHA256": manifest_hash, "referencesSHA256": references_hash,
              "secondASRUSD": round(sum(row["elevenLabsUSD"] for row in rows), 8),
              "method": "Same saved Qwen and ElevenLabs transcripts; no ASR calls. Frozen E3 prompt, structural output guard. References read only by this scoring script, never sent to models. Selected models were chosen after earlier diagnostics; p values are exploratory.",
              "summary": summary, "rows": rows}
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
