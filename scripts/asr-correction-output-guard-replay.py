#!/usr/bin/env python3
"""Replay the reference-free output guard on saved Gemini and E3 model responses."""

import argparse
from collections import Counter
import importlib.util
import json
from pathlib import Path


def load_guard():
    path = Path(__file__).with_name("asr-correction-output-guard.py")
    spec = importlib.util.spec_from_file_location("output_guard", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.select_final


def metrics(rows, arm, guard):
    reasons = Counter()
    fallback_ids = []
    by_language = {}
    for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
        subset = [r for r in rows if r["language"] == language]
        denominator = sum(r["referenceTokens"] for r in subset)
        raw_edits = final_edits = 0
        for row in subset:
            base, candidate = row["arms"]["E0"], row["arms"][arm]
            selected, reason = guard(base["text"], row["alternativeTranscript"],
                                     candidate["text"], candidate["finishReason"])
            reasons[reason] += 1
            raw_edits += candidate["edits"]
            final_edits += base["edits"] if selected == base["text"] and reason != "accepted" else candidate["edits"]
            if reason != "accepted":
                fallback_ids.append(row["id"])
        by_language[metric] = {"beforePercent": round(100 * raw_edits / denominator, 3),
                               "guardedPercent": round(100 * final_edits / denominator, 3)}
    skipped_no_target = []
    for row in rows:
        if row["language"] == "silence":
            _, reason = guard(row["arms"]["E0"]["text"], row["alternativeTranscript"],
                              row["arms"][arm]["text"], row["arms"][arm]["finishReason"])
            reasons[reason] += 1
            if reason == "both_asr_empty":
                skipped_no_target.append(row["id"])
    return {"samples": len(rows), "fallbackIds": fallback_ids,
            "skippedNoTargetIds": skipped_no_target, "reasons": dict(reasons),
            "byLanguage": by_language}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("full_scored", "independent_scored", "output"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    select = load_guard()
    full = json.loads(args.full_scored.read_text())["rows"]
    independent = json.loads(args.independent_scored.read_text())["rows"]
    converted = []
    for row in full:
        converted.append({"id": row["id"], "language": row["language"],
                          "referenceTokens": row["referenceTokens"],
                          "alternativeTranscript": row["alternativeTranscript"],
                          "arms": {"E0": row["arms"]["E0"],
                                   "gemini": {**row["arms"]["E3-elevenlabs"], "finishReason": "STOP"}}})
    result = {"id": "2026-12-10-correction-output-guard-replay",
              "methodNote": "Reference-free deterministic guard checks completion, empty output and relative length. Gemini replay assumes saved full100 responses had STOP, verified in source scorer. Thresholds were chosen after seeing H-EN-11, so this is retrospective, not independent validation.",
              "geminiAll100": metrics(converted, "gemini", select),
              "geminiPrimary82": metrics([r for r, old in zip(converted, full)
                                          if not old["priorPromptDevelopment"]], "gemini", select)}
    expanded = []
    for row in independent:
        expanded.append({"id": row["id"], "language": row["language"],
                         "alternativeTranscript": row["elevenlabs"],
                         "arms": {"E0": {"text": row["qwen"], "edits": row["baselineEdits"]},
                                  **row["models"]}})
    # The main validation report already contains exact per-language denominators.
    for name in ("claude-sonnet-5-5", "gpt-6.1-terra"):
        reasons = Counter()
        for row in expanded:
            candidate = row["arms"][name]
            _, reason = select(row["arms"]["E0"]["text"], row["alternativeTranscript"],
                               candidate["text"], candidate["finishReason"])
            reasons[reason] += 1
        result[name + "Independent63"] = {"samples": len(expanded), "reasons": dict(reasons)}
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({"geminiPrimary82": result["geminiPrimary82"],
                      "sonnet": result["claude-sonnet-5-5Independent63"],
                      "terra": result["gpt-6.1-terraIndependent63"]}, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
