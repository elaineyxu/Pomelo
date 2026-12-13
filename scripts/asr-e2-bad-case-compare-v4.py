#!/usr/bin/env python3
"""Render private, reviewable v2 bad-case texts for fresh E2 and both pure gates."""

import importlib.util
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
LOCAL = ROOT / "eval/asr/local/runs/2026-12-11-qwen-e2-end-to-end"


def load(name, filename):
    spec = importlib.util.spec_from_file_location(name, Path(__file__).with_name(filename))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


gate = load("risk_gate_v4", "asr-correction-risk-gate-v4.py")


def main():
    items = json.loads((LOCAL / "comparison-private.json").read_text())
    old = json.loads((ROOT / "eval/asr/runs/2026-12-10-e2pro-e3sonnet-paired100-results.json").read_text())
    introduction_ids = set(old["contentReview"]["E2Pro"]["introductionIds"])
    pinyin = gate.pinyin_for_pairs([(r["qwen"], r["pureGateE2"]) for r in items])
    rendered = ["# Fresh Qwen → E2 bad case comparison", "",
                "Private transcript review. Reference is read only after correction; this file is not model input.", ""]
    for row in items:
        final, _, rejected = gate.select_final(row["qwen"], row["rawE2"], "STOP", pinyin)
        if row["id"] not in introduction_ids and not any(r["reason"] in
                ("distant_chinese_substitution", "spoken_discourse_repetition",
                 "unsupported_explicit_subject") for r in rejected):
            continue
        rendered.extend([f"## {row['id']}", "",
                         f"Prior E2 introduction: {'yes' if row['id'] in introduction_ids else 'no'}  ",
                         "V4 rejected: " + ", ".join(r["reason"] for r in rejected) + "", "",
                         "**Ground Truth**", "", row["reference"], "",
                         "**Fresh Qwen**", "", row["qwen"], "",
                         "**Fresh raw E2**", "", row["rawE2"], "",
                         "**Pure E2 gate v1**", "", row["pureGateE2"], "",
                         "**Risk-first pure E2 gate v4**", "", final, ""])
    output = LOCAL / "bad-case-comparison-v4.md"
    output.write_text("\n".join(rendered) + "\n")
    print(f"wrote {output} with {sum(line.startswith('## ') for line in rendered)} cases")


if __name__ == "__main__":
    main()
