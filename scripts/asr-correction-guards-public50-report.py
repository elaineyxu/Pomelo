#!/usr/bin/env python3
"""Pair frozen E2 v4 and E3 output guard on the same saved public 50 cases."""

import importlib.util
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
RUNS = ROOT / "eval/asr/runs"
LOCAL = ROOT / "eval/asr/local/runs"


def load(filename):
    path = Path(__file__).with_name(filename)
    spec = importlib.util.spec_from_file_location(path.stem.replace("-", "_"), path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


e2_guard = load("asr-correction-risk-gate-v4.py")
e3_guard = load("asr-correction-output-guard.py")


def main():
    source = json.loads((LOCAL / "2026-12-11-e2pro-e3sonnet-public50/comparison-private.json").read_text())
    original = json.loads((RUNS / "2026-12-11-e2pro-e3sonnet-public50-results.json").read_text())
    prior = {r["id"]: r for r in original["rows"]}
    if len(source) != 50 or len(prior) != 50:
        raise ValueError("Expected paired public 50")
    pinyin = e2_guard.pinyin_for_pairs([(r["qwen"], r["E2Pro"]) for r in source])
    rows = []
    for item in source:
        ident = item["id"]
        language = prior[ident]["language"]
        e2, e2_reason, rejected = e2_guard.select_final(
            item["qwen"], item["E2Pro"], item["E2FinishReason"], pinyin)
        e3, e3_reason = e3_guard.select_final(
            item["qwen"], item["elevenlabs"], item["E3Sonnet"], item["E3FinishReason"])
        if e2 != item["E2Pro"]:
            raise ValueError(f"E2 v4 changed {ident}; rescore from the original dataset reference")
        if (e3 != item["E3Sonnet"]) != (e3_reason != "accepted"):
            raise ValueError(f"E3 guard decision mismatch: {ident}")
        counts = {"E0Edits": prior[ident]["E0Edits"],
                  "E2RawEdits": prior[ident]["E2ProEdits"],
                  "E2V4Edits": prior[ident]["E2ProEdits"],
                  "E3RawEdits": prior[ident]["E3SonnetEdits"],
                  "E3OutputGuardEdits": prior[ident]["E3SonnetGuardedEdits"]}
        rows.append({"id": ident, "language": language,
                     "referenceTokens": prior[ident]["referenceTokens"], **counts,
                     "E2V4Changed": e2 != item["E2Pro"],
                     "E2V4Reason": e2_reason, "E2V4RejectedEdits": rejected,
                     "E3OutputGuardChanged": e3 != item["E3Sonnet"],
                     "E3OutputGuardReason": e3_reason})
    summary = {}
    for arm in ("E0", "E2Raw", "E2V4", "E3Raw", "E3OutputGuard"):
        summary[arm] = {"totalEdits": sum(row[arm + "Edits"] for row in rows),
                        "byLanguage": {}}
        for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
            group = [row for row in rows if row["language"] == language]
            summary[arm]["byLanguage"][metric] = round(
                100 * sum(row[arm + "Edits"] for row in group) /
                sum(row["referenceTokens"] for row in group), 3)
    report = {"id": "2026-12-11-e2v4-e3guard-public50",
              "methodNote": "Both guards replayed on the same 50 saved public audio cases with the same Qwen baseline. E2 v4 was developed on v2 100 and was not tuned on these 50; E3 structural guard was already frozen. References used for scoring only, never passed to guards. This public corpus is not representative of Pomelo quick capture; format differences affect CER/WER/MER.",
              "sampleCount": len(rows), "summary": summary,
              "E2V4ChangedIds": [r["id"] for r in rows if r["E2V4Changed"]],
              "E3OutputGuardChangedIds": [r["id"] for r in rows if r["E3OutputGuardChanged"]],
              "rows": rows}
    (RUNS / "2026-12-11-e2v4-e3guard-public50-results.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({k: report[k] for k in ("summary", "E2V4ChangedIds",
                                           "E3OutputGuardChangedIds")}, ensure_ascii=False))


if __name__ == "__main__":
    main()
