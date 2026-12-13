#!/usr/bin/env python3
"""Replay risk-first pure-E2 gate over fresh end-to-end outputs and saved public50."""

import importlib.util
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent


def load(name, filename):
    spec = importlib.util.spec_from_file_location(name, Path(__file__).with_name(filename))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


gate = load("risk_gate_v4", "asr-correction-risk-gate-v4.py")
score = load("asr_score", "asr-correction-score.py")


def apply(rows, indexes, old_field):
    pinyin = gate.pinyin_for_pairs([(r["qwen"], r[old_field]) for r in rows])
    result = []
    for item in rows:
        ident = item["id"]
        final, reason, rejected = gate.select_final(item["qwen"], item["rawE2"], "STOP", pinyin)
        language = indexes[ident]["language"]
        ref = score.tokens(item["reference"], language)
        edits = score.edits(ref, score.tokens(final, language))
        result.append({"id": ident, "language": language,
                       "oldEdits": indexes[ident]["pureGateE2Edits"] if "pureGateE2Edits" in indexes[ident] else
                       score.edits(ref, score.tokens(item[old_field], language)),
                       "riskGateEdits": edits, "reason": reason,
                       "newRejectedEdits": [r for r in rejected if r["reason"] in
                                            ("distant_chinese_substitution", "spoken_discourse_repetition",
                                             "unsupported_explicit_subject")]})
    return result


def main():
    local = ROOT / "eval/asr/local/runs"
    runs = ROOT / "eval/asr/runs"
    fresh = json.loads((local / "2026-12-11-qwen-e2-end-to-end/comparison-private.json").read_text())
    fresh_base = {r["id"]: r for r in json.loads((runs / "2026-12-11-qwen-e2-end-to-end-results.json").read_text())["rows"]}
    latest = apply(fresh, fresh_base, "pureGateE2")
    public = json.loads((local / "2026-12-11-e2pro-e3sonnet-public50/comparison-private.json").read_text())
    public_base = {r["id"]: r for r in json.loads((runs / "2026-12-11-e2pro-e3sonnet-public50-results.json").read_text())["rows"]}
    public_rows = [{"id": r["id"], "qwen": r["qwen"], "rawE2": r["E2Pro"],
                    "reference": r["reference"], "pureGateE2": gate.base.gate(r["qwen"], r["E2Pro"])[0]}
                   for r in public]
    external = apply(public_rows, public_base, "pureGateE2")
    summary = {}
    for rows, name in ((latest, "v2Fresh100"), (external, "public50")):
        summary[name] = {"oldTotalEdits": sum(r["oldEdits"] for r in rows),
                         "riskGateTotalEdits": sum(r["riskGateEdits"] for r in rows),
                         "changedCases": [r["id"] for r in rows if r["newRejectedEdits"]]}
        if name == "v2Fresh100":
            summary[name]["byLanguage"] = {}
            for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
                subset = [r for r in rows if r["language"] == language]
                denom = sum(fresh_base[r["id"]]["referenceTokens"] for r in subset)
                summary[name]["byLanguage"][metric] = round(100 * sum(r["riskGateEdits"] for r in subset) / denom, 3)
    result = {"id": "2026-12-11-e2-risk-gate-v4",
              "methodNote": "Risk-first pure-E2 guard developed after inspecting the same v2 mistakes. No second ASR/model/reference entered the guard. Zero observed introductions on v2 would be training-set fit, not production evidence. Public50 caused no changed output and cannot validate sensitivity. The Mac Swift transliteration subprocess is an offline prototype, not an App integration.",
              "summary": summary, "rows": latest, "publicRowsChanged": [r for r in external if r["newRejectedEdits"]]}
    path = runs / "2026-12-11-e2-risk-gate-v4-results.json"
    path.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(summary, ensure_ascii=False))


if __name__ == "__main__":
    main()
