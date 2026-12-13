#!/usr/bin/env python3
"""Replay a cross-script novelty veto on saved E2 outputs; no model calls."""

import importlib.util
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
LOCAL = ROOT / "eval/asr/local/runs"
RUNS = ROOT / "eval/asr/runs"


def load(filename):
    path = Path(__file__).with_name(filename)
    spec = importlib.util.spec_from_file_location(path.stem.replace("-", "_"), path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


gate = load("asr-correction-risk-gate-v5.py")
score = load("asr-correction-score.py")


def replay(name, path, raw_field, scored_path=None):
    rows = json.loads(path.read_text())
    languages = ({r["id"]: r["language"] for r in json.loads(scored_path.read_text())["rows"]}
                 if scored_path else {})
    pairs = [(r["qwen"], r[raw_field]) for r in rows]
    pinyin = gate.pinyin_for_pairs(pairs)
    changed = []
    total_v4 = total_v5 = 0
    for row, (qwen, raw) in zip(rows, pairs):
        v4 = gate.base.select_final(qwen, raw, "STOP", pinyin)[0]
        v5, _, rejected = gate.select_final(qwen, raw, "STOP", pinyin)
        if "reference" in row:
            language = languages[row["id"]]
            ref = score.tokens(row["reference"], language)
            total_v4 += score.edits(ref, score.tokens(v4, language))
            total_v5 += score.edits(ref, score.tokens(v5, language))
        if v4 != v5:
            changed.append({"id": row["id"], "qwen": qwen, "rawE2": raw,
                            "v4": v4, "v5": v5,
                            "rejectedEdits": [item for item in rejected
                                              if item["reason"] == "novel_cross_script_entity"]})
    result = {"sampleCount": len(rows), "changedCount": len(changed), "changed": changed}
    if all("reference" in r for r in rows):
        result["v4TotalEdits"] = total_v4
        result["v5TotalEdits"] = total_v5
    return name, result


def main():
    cohorts = [
        ("v2Fresh100", LOCAL / "2026-12-11-qwen-e2-end-to-end/comparison-private.json", "rawE2",
         RUNS / "2026-12-11-qwen-e2-end-to-end-results.json"),
        ("public50", LOCAL / "2026-12-11-e2pro-e3sonnet-public50/comparison-private.json", "E2Pro",
         RUNS / "2026-12-11-e2pro-e3sonnet-public50-results.json"),
        ("screeningCompleted9", LOCAL / "2026-12-11-e2-screening20/comparison-private.json", "rawE2", None),
    ]
    result = {"id": "2026-12-11-e2-risk-gate-v5-replay",
              "methodNote": "Offline post-hoc v5 probe added after seeing S-MIX-02. It uses Qwen and E2 output only, not ground truth or another ASR at inference. This replay is not independent validation. S-MIX-02 PatchPilot is confirmed by the user according to the reading script, without separate audio adjudication. Veto falls back to still-incorrect Qwen wording; it does not recover PatchPilot.",
              "cohorts": dict(replay(*cohort) for cohort in cohorts)}
    output = RUNS / "2026-12-11-e2-risk-gate-v5-replay.json"
    output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({key: {k: value[k] for k in ("sampleCount", "changedCount")}
                      for key, value in result["cohorts"].items()}, ensure_ascii=False))


if __name__ == "__main__":
    main()
