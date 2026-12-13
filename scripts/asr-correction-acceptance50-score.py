#!/usr/bin/env python3
"""Score the frozen independent 50 against all three complete correction paths."""

import argparse
from collections import Counter
from hashlib import sha256
import importlib.util
import json
from math import ceil, comb
from pathlib import Path
import random
import statistics
import time


ROOT = Path(__file__).resolve().parent.parent
RUN = ROOT / "eval/asr/local/runs/2026-12-12-correction-acceptance50"
PUBLIC = ROOT / "eval/asr/runs/2026-12-12-correction-acceptance50-results.json"


def load(name):
    path = Path(__file__).with_name(name)
    spec = importlib.util.spec_from_file_location(path.stem.replace("-", "_"), path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


score = load("asr-correction-score.py")
e2_guard = load("asr-correction-risk-gate-v4.py")
e3_guard = load("asr-correction-output-guard.py")


def read(path):
    return json.loads(path.read_text())


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def percentile(values, fraction):
    ranked = sorted(values)
    return round(ranked[ceil(len(ranked) * fraction) - 1], 1)


def latency(values):
    return {"p50": round(statistics.median(values), 1), "p95": percentile(values, .95),
            "max": round(max(values), 1)}


def paired(rows, left, right):
    speech = [row for row in rows if row["language"] != "silence"]
    wins = sum(row[left + "Edits"] < row[right + "Edits"] for row in speech)
    losses = sum(row[left + "Edits"] > row[right + "Edits"] for row in speech)
    n = wins + losses
    p = min(1.0, 2 * sum(comb(n, k) for k in range(min(wins, losses) + 1)) / 2**n) if n else 1.0
    return {"leftWin": wins, "tie": len(speech) - n, "leftLoss": losses,
            "exploratoryTwoSidedSignP": round(p, 9)}


def paired_rate_difference(rows, language, left, right, seed=20261212):
    """Case-paired bootstrap of left minus right error percentage points."""
    subset = [row for row in rows if row["language"] == language]
    rng = random.Random(seed)
    observed = 100 * sum(row[left+"Edits"]-row[right+"Edits"] for row in subset) / sum(
        row["referenceTokens"] for row in subset)
    estimates = []
    for _ in range(10000):
        selected = rng.choices(subset, k=len(subset))
        estimates.append(100 * sum(row[left+"Edits"]-row[right+"Edits"] for row in selected) /
                         sum(row["referenceTokens"] for row in selected))
    estimates.sort()
    return {"differencePercentagePoints": round(observed, 3),
            "pairedBootstrap95": [round(estimates[249], 3), round(estimates[9749], 3)]}


def main():
    global RUN, PUBLIC
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--run", type=Path, default=RUN)
    parser.add_argument("--public", type=Path, default=PUBLIC)
    parser.add_argument("--report-id", default="2026-12-12-correction-acceptance50")
    parser.add_argument("--method-note")
    args = parser.parse_args()
    RUN, PUBLIC = args.run, args.public
    manifest_path, reference_path, freeze_path = (RUN / name for name in
                                                  ("case-manifest.json", "references.json", "freeze.json"))
    freeze = read(freeze_path)
    if digest(manifest_path) != freeze["manifestSHA256"] or digest(reference_path) != freeze["referencesSHA256"]:
        raise ValueError("Frozen audio manifest or reference changed")
    config = read(ROOT / "eval/asr/runs/2026-12-12-correction-acceptance50-config.json")
    for source in config["frozenSources"].values():
        if digest(ROOT / source["path"]) != source["sha256"]:
            raise ValueError(f"Frozen source changed: {source['path']}")
    e2_hash = config["frozenSources"]["E2Config"]["sha256"]
    e3_hash = config["frozenSources"]["E3Config"]["sha256"]
    references = {row["id"]: row["reference"] for row in read(reference_path)}
    manifest = read(manifest_path)
    if len(manifest) != 50 or set(references) != {row["id"] for row in manifest}:
        raise ValueError("Expected 50 matched cases")
    all_rows = []
    for case in manifest:
        ident = case["id"]
        qwen = read(RUN / "qwen" / f"{ident}.json")
        eleven = read(RUN / "elevenlabs" / f"{ident}.json")
        gemini = read(RUN / "e2" / f"{ident}.json")
        sonnet = read(RUN / "e3" / f"{ident}.json")
        if any(item.get("audioSHA256") != case["audioSHA256"] for item in (qwen, eleven, gemini, sonnet)):
            raise ValueError(f"Different audio: {ident}")
        if gemini.get("configSHA256") != e2_hash or sonnet.get("configSHA256") != e3_hash:
            raise ValueError(f"Different model config: {ident}")
        if any(item.get("primarySHA256") != sha256(qwen["text"].encode()).hexdigest()
               for item in (gemini, sonnet)):
            raise ValueError(f"Different Qwen text: {ident}")
        if sonnet.get("alternativeSHA256") != sha256(eleven["text"].encode()).hexdigest():
            raise ValueError(f"Different ElevenLabs text: {ident}")
        language = "silence" if "-NS-" in ident else ("zh" if "-ZH-" in ident
                   else "en" if "-EN-" in ident else "mixed")
        e2_candidate = gemini.get("text")
        e3_candidate = sonnet.get("text")
        start = time.perf_counter()
        pinyin = e2_guard.pinyin_for_pairs([(qwen["text"], e2_candidate or "")])
        e2_final, e2_reason, rejected = e2_guard.select_final(
            qwen["text"], e2_candidate, gemini.get("finishReason"), pinyin)
        e2_guard_ms = (time.perf_counter()-start)*1000
        start = time.perf_counter()
        e3_final, e3_reason = e3_guard.select_final(
            qwen["text"], eleven["text"], e3_candidate, sonnet.get("finishReason"))
        e3_guard_ms = (time.perf_counter()-start)*1000
        texts = {"E0": qwen["text"], "E2Raw": e2_candidate or qwen["text"],
                 "E2V4": e2_final, "E3Raw": e3_candidate or qwen["text"], "E3Guard": e3_final}
        all_rows.append((case, language, references[ident], qwen, eleven, gemini, sonnet,
                         texts, e2_reason, rejected, e3_reason, e2_guard_ms, e3_guard_ms))
    # Apply the existing Traditional-to-Simplified normalization to every hypothesis.
    flat = [text for item in all_rows for text in (item[2], *item[7].values())]
    normalized = iter(score.simplify(flat))
    rows, private = [], []
    for case, language, reference, qwen, eleven, gemini, sonnet, texts, e2_reason, rejected, e3_reason, e2_guard_ms, e3_guard_ms in all_rows:
        ident = case["id"]
        reference_tokens = score.tokens(next(normalized), language)
        counts = {arm + "Edits": score.edits(reference_tokens, score.tokens(next(normalized), language))
                  for arm in texts}
        e2_usd = sum((2*a.get("usage", {}).get("promptTokenCount", 0) +
                      12*(a.get("usage", {}).get("candidatesTokenCount", 0) +
                          a.get("usage", {}).get("thoughtsTokenCount", 0)))/1_000_000
                     for a in gemini["attempts"])
        e3_usd = sum((2*a.get("usage", {}).get("input_tokens", 0) +
                      10*a.get("usage", {}).get("output_tokens", 0))/1_000_000
                     for a in sonnet["attempts"])
        qwen_ready = qwen.get("stopToFinalMS")
        eleven_ready = eleven.get("stopToFinalMS")
        row = {"id": ident, "cohort": case.get("cohort"), "language": language,
               "durationSeconds": case["durationSeconds"],
               "referenceTokens": len(reference_tokens), **counts,
               "e2GuardReason": e2_reason, "e2RejectedEdits": rejected,
               "e3GuardReason": e3_reason, "e2Valid": gemini.get("text") is not None,
               "e3Valid": sonnet.get("text") is not None,
               "qwenStopToFinalMS": qwen_ready, "elevenLabsStopToFinalMS": eleven_ready,
               "e2CorrectionMS": gemini["correctionMS"], "e3CorrectionMS": sonnet["correctionMS"],
               "e2GuardMS": round(e2_guard_ms, 3), "e3GuardMS": round(e3_guard_ms, 3),
               "e2SimulatedStopToFinalMS": qwen_ready+gemini["correctionMS"]+e2_guard_ms,
               "e3SimulatedStopToFinalMS": max(qwen_ready, eleven_ready)+sonnet["correctionMS"]+e3_guard_ms,
               "qwenCNY": case["durationSeconds"]*2.376/3600,
               "elevenLabsUSD": case["durationSeconds"]*.22/3600,
               "e2CorrectionUSD": e2_usd, "e3CorrectionUSD": e3_usd}
        rows.append(row)
        private.append({"id": ident, "reference": reference, "qwen": qwen["text"],
                        "elevenlabs": eleven["text"], "E2Raw": gemini.get("text"),
                        "E2V4": texts["E2V4"], "E3Raw": sonnet.get("text"),
                        "E3Guard": texts["E3Guard"], "E2RejectedEdits": rejected})
    summary = {}
    for arm in ("E0", "E2Raw", "E2V4", "E3Raw", "E3Guard"):
        summary[arm] = {"totalEdits": sum(row[arm+"Edits"] for row in rows),
                        "byLanguage": {}}
        for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
            subset = [row for row in rows if row["language"] == language]
            summary[arm]["byLanguage"][metric] = round(
                100*sum(row[arm+"Edits"] for row in subset)/sum(row["referenceTokens"] for row in subset), 3)
    report = {"id": args.report_id,
              "methodNote": args.method_note or "Independent newly recorded 50. User confirmed no departure from read-aloud script; references were not independently audio-audited. Same audio hashes for fresh Qwen, ElevenLabs, Gemini E2 and Sonnet E3. Reference read only by scorer after all model calls. No prompt/guard changes. ASR replay phases separate; stop-to-final is a parallel-ASR simulation, not App-measured. Invalid corrections fall back to Qwen and remain in denominator.",
              "sampleCount": len(rows), "speechCount": sum(row["language"] != "silence" for row in rows),
              "audioManifestSHA256": digest(manifest_path), "referenceSHA256": digest(reference_path),
              "summary": summary,
              "pairwiseSpeech": {"E2V4vsE0": paired(rows, "E2V4", "E0"),
                                 "E3GuardvsE0": paired(rows, "E3Guard", "E0"),
                                 "E2V4vsE3Guard": paired(rows, "E2V4", "E3Guard")},
              "pairedRateDifference": {
                  comparison: {language: paired_rate_difference(rows, language, left, right)
                               for language in ("zh", "en", "mixed")}
                  for comparison, left, right in (("E2V4vsE0", "E2V4", "E0"),
                                                  ("E3GuardvsE0", "E3Guard", "E0"),
                                                  ("E2V4vsE3Guard", "E2V4", "E3Guard"))},
              "validFinal": {"E2": sum(row["e2Valid"] for row in rows),
                             "E3": sum(row["e3Valid"] for row in rows)},
              "latencyMS": {"E0StopToFinal": latency([row["qwenStopToFinalMS"] for row in rows]),
                            "E2Correction": latency([row["e2CorrectionMS"] for row in rows]),
                            "E3Correction": latency([row["e3CorrectionMS"] for row in rows]),
                            "E2SimulatedStopToFinal": latency([row["e2SimulatedStopToFinalMS"] for row in rows]),
                            "E3SimulatedStopToFinal": latency([row["e3SimulatedStopToFinalMS"] for row in rows])},
              "costEstimate": {"qwenCNY": round(sum(row["qwenCNY"] for row in rows), 6),
                               "e2GeminiUSD": round(sum(row["e2CorrectionUSD"] for row in rows), 6),
                               "e3ElevenLabsUSD": round(sum(row["elevenLabsUSD"] for row in rows), 6),
                               "e3SonnetUSD": round(sum(row["e3CorrectionUSD"] for row in rows), 6)},
              "guardReasons": {"E2V4": dict(Counter(row["e2GuardReason"] for row in rows)),
                               "E3": dict(Counter(row["e3GuardReason"] for row in rows))},
              "rows": rows}
    PUBLIC.write_text(json.dumps(report, ensure_ascii=False, indent=2)+"\n")
    (RUN/"comparison-private.json").write_text(json.dumps(private, ensure_ascii=False, indent=2)+"\n")
    by_id = {row["id"]: row for row in rows}
    comparison = ["# Independent acceptance 50 · changed-case comparison", "",
                  "References were user-confirmed from the read-aloud script, not independently audio-audited. "
                  "No reference was sent to ASR or correction. Automatic edit counts are not content-safety labels.", ""]
    for item in private:
        row = by_id[item["id"]]
        if item["E2V4"] == item["qwen"] and item["E3Guard"] == item["qwen"]:
            continue
        comparison += [f"## {item['id']} · {row['language']}", "",
                       f"Edits E0 {row['E0Edits']} · E2 v4 {row['E2V4Edits']} "
                       f"· E3 guard {row['E3GuardEdits']}; E2 guard: {row['e2GuardReason']}; "
                       f"E3 guard: {row['e3GuardReason']}", ""]
        for label, field in (("Reference", "reference"), ("Qwen", "qwen"),
                             ("ElevenLabs", "elevenlabs"), ("Gemini raw", "E2Raw"),
                             ("E2 v4", "E2V4"), ("Sonnet raw", "E3Raw"),
                             ("E3 guard", "E3Guard")):
            comparison += [f"**{label}**", "", "~~~text", item[field] or "", "~~~", ""]
        if item["E2RejectedEdits"]:
            comparison += ["E2 rejected edits: `" + json.dumps(item["E2RejectedEdits"],
                             ensure_ascii=False) + "`", ""]
    (RUN/"bad-case-comparison-private.md").write_text("\n".join(comparison)+"\n")
    print(json.dumps({key: report[key] for key in ("summary", "pairwiseSpeech", "validFinal",
                                                  "latencyMS", "costEstimate", "guardReasons")},
                     ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
