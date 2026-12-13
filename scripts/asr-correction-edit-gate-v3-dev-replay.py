#!/usr/bin/env python3
"""Replay the subject-safe edit gate on the saved E2 100 outputs."""

import importlib.util
import json
from pathlib import Path


HERE = Path(__file__).resolve().parent


def load(name, filename):
    spec = importlib.util.spec_from_file_location(name, HERE / filename)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


scorer = load("e2_rerun_scorer", "asr-correction-edit-gate-rerun-score.py")
scorer.gate = load("edit_gate_v3", "asr-correction-edit-gate-v3.py")
scorer.PUBLIC = scorer.RUNS / "2026-12-11-e2pro-edit-gate-v3-dev-replay-results.json"
scorer.PRIVATE = scorer.RUN / "comparison-v3-private.json"

if __name__ == "__main__":
    scorer.main()
    report = json.loads(scorer.PUBLIC.read_text())
    report["id"] = "2026-12-11-e2pro-edit-gate-v3-dev-replay"
    report["methodNote"] = (
        "Retrospective development replay on the same 100 E2 outputs. This v3 rule was added "
        "after inspecting H-MIX-08. It rejects unsupported explicit English singular subject "
        "while retaining an ambiguous Chinese subject and English verb from the second ASR. "
        "It does not recover the reference wording or provide independent validation."
    )
    scorer.PUBLIC.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
