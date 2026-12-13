#!/usr/bin/env python3
"""Score frozen E2/E3 prompt screen and replay reference-free guards on Dev24."""

import argparse
from collections import Counter
from hashlib import sha256
import json
from math import ceil
from pathlib import Path
from runpy import run_path
import statistics


def read(path):
    return json.loads(path.read_text())


def timing(values):
    values = sorted(values)
    return {"p50": round(statistics.median(values), 1),
            "p95": round(values[ceil(len(values) * .95) - 1], 1),
            "max": round(values[-1], 1)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("e2_config", "e2_responses", "e3_config", "e3_responses", "v2_run",
                 "old_paired100", "old_scored", "public_output", "private_output"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    c2, c3 = read(args.e2_config), read(args.e3_config)
    ids = c2["sampleIds"]
    if len(ids) != 24 or ids != c3["sampleGroups"]["dev24"]:
        raise ValueError("Dev24 selection differs between arms")
    h2, h3 = sha256(args.e2_config.read_bytes()).hexdigest(), sha256(args.e3_config.read_bytes()).hexdigest()
    manifest = {r["id"]: r for r in read(args.v2_run / "case-manifest.json")}
    old = {r["id"]: r for r in read(args.old_paired100)["rows"]}
    full = {r["id"]: r for r in read(args.old_scored)["rows"]}
    helpers = run_path(str(Path(__file__).with_name("asr-correction-score.py")))
    tokens, edits, simplify = helpers["tokens"], helpers["edits"], helpers["simplify"]
    guard1 = run_path(str(Path(__file__).with_name("asr-correction-output-guard.py")))["select_final"]
    guard2 = run_path(str(Path(__file__).with_name("asr-correction-output-guard-v2.py")))["select_final"]
    raw2 = [read(args.e2_responses / "E2" / f"{case}.json") for case in ids]
    raw3 = [read(args.e3_responses / "claude-sonnet-5-5" / f"{case}.json") for case in ids]
    for case, r2, r3 in zip(ids, raw2, raw3):
        if (r2.get("id") != case or r2.get("configSHA256") != h2 or
                r3.get("id") != case or r3.get("configSHA256") != h3 or
                r2.get("audioSHA256") != manifest[case]["audioSHA256"] or
                r3.get("audioSHA256") != manifest[case]["audioSHA256"]):
            raise ValueError(f"Response/config/audio mismatch: {case}")
    norm = simplify([r.get("text") or "" for r in raw2 + raw3])
    original_text = {}
    root = args.old_scored.parents[1]
    for directory in ("2026-12-10-e2-gemini31pro-audio-screen20",
                      "2026-12-10-e2-gemini31pro-audio-heldout30",
                      "2026-12-10-e2-gemini31pro-audio-original50"):
        original_text.update({r["id"]: r for r in read(root / directory / "comparison-private.json")})
    rows, private = [], []
    for j, (case, r2, r3) in enumerate(zip(ids, raw2, raw3)):
        base = full[case]
        reference = tokens(base["reference"], base["language"])
        qwen, alternative = base["arms"]["E0"]["text"], base["alternativeTranscript"]
        new2, new3 = norm[j], norm[j + len(ids)]
        valid2 = r2.get("finishReason") == "STOP" and (bool(new2.strip()) or base["language"] == "silence")
        valid3 = r3.get("finishReason") == "end_turn" and (bool(new3.strip()) or base["language"] == "silence")
        score2 = edits(reference, tokens(new2 if valid2 else qwen, base["language"]))
        score3 = edits(reference, tokens(new3 if valid3 else qwen, base["language"]))
        _, reason2v1 = guard1(qwen, alternative, r2.get("text"), r2.get("finishReason"))
        _, reason3v1 = guard1(qwen, alternative, r3.get("text"), r3.get("finishReason"))
        _, reason2v2 = guard2(qwen, alternative, r2.get("text"), r2.get("finishReason"))
        _, reason3v2 = guard2(qwen, alternative, r3.get("text"), r3.get("finishReason"))
        usage2, usage3 = r2.get("usage", {}), r3.get("usage", {})
        price2, price3 = c2["pricePerMillionUSD"], c3["models"][0]
        cost2 = (usage2.get("promptTokenCount", 0) * price2["input"] +
                 (usage2.get("candidatesTokenCount", 0) + usage2.get("thoughtsTokenCount", 0)) *
                 price2["outputIncludingThinking"]) / 1_000_000
        cost3 = (usage3.get("input_tokens", 0) * price3["inputUSDPerMillion"] +
                 usage3.get("output_tokens", 0) * price3["outputUSDPerMillion"]) / 1_000_000
        row = {"id": case, "language": base["language"], "referenceTokens": base["referenceTokens"],
               "E0Edits": old[case]["E0Edits"], "oldE2Edits": old[case]["E2ProEdits"],
               "oldE3Edits": old[case]["E3SonnetEdits"], "newE2Edits": score2, "newE3Edits": score3,
               "newE2Valid": valid2, "newE3Valid": valid3,
               "guardV1": {"E2": reason2v1, "E3": reason3v1},
               "guardV2": {"E2": reason2v2, "E3": reason3v2},
               "correctionMS": {"E2": r2["correctionMS"], "E3": r3["correctionMS"]},
               "correctionUSD": {"E2": round(cost2, 9), "E3": round(cost3, 9)}}
        rows.append(row)
        private.append({"id": case, "reference": base["reference"], "qwen": qwen,
                        "elevenlabs": alternative,
                        "oldE2": original_text[case]["E2Pro"],
                        "newE2": r2.get("text"),
                        "oldE3": original_text[case]["E3Sonnet"],
                        "newE3": r3.get("text")})
    summary = {}
    for arm in ("E0", "oldE2", "newE2", "oldE3", "newE3"):
        key = arm + "Edits"
        subset_all = [r for r in rows if r["language"] != "silence"]
        summary[arm] = {"totalEdits": sum(r[key] for r in rows),
                        "versusE0": dict(Counter("win" if r[key] < r["E0Edits"] else
                                                 "loss" if r[key] > r["E0Edits"] else "tie"
                                                 for r in subset_all)),
                        "byLanguage": {}}
        for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
            subset = [r for r in rows if r["language"] == language]
            denominator = sum(r["referenceTokens"] for r in subset)
            summary[arm]["byLanguage"][metric] = round(100 * sum(r[key] for r in subset) / denominator, 3)
    result = {"id": "2026-12-11-correction-prompt-guard-dev24",
              "methodNote": "Intentionally error-enriched development set selected after seeing old outputs. New E2/E3 prompts append targeted safety constraints to the same base prompt. Guard v1 and v2 only inspect transcripts and API finish reasons; they do not read references. Neither prompt nor guard result is independent validation.",
              "configSHA256": {"E2": h2, "E3": h3}, "sampleCount": len(rows),
              "summary": summary,
              "guardReasons": {version: {arm: dict(Counter(r["guard" + version][arm] for r in rows))
                                         for arm in ("E2", "E3")}
                               for version in ("V1", "V2")},
              "correctionMS": {arm: timing([r["correctionMS"][arm] for r in rows]) for arm in ("E2", "E3")},
              "correctionUSD": {arm: round(sum(r["correctionUSD"][arm] for r in rows), 8)
                                for arm in ("E2", "E3")},
              "rows": rows}
    args.public_output.parent.mkdir(parents=True, exist_ok=True)
    args.private_output.parent.mkdir(parents=True, exist_ok=True)
    args.public_output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    args.private_output.write_text(json.dumps(private, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({k: result[k] for k in ("summary", "guardReasons", "correctionMS", "correctionUSD")},
                     ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
