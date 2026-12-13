#!/usr/bin/env python3
"""Replay the second-ASR-assisted edit gate on the saved E2 100 outputs."""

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
scorer.gate = load("edit_gate_v2", "asr-correction-edit-gate-v2.py")
scorer.PUBLIC = scorer.RUNS / "2026-12-11-e2pro-edit-gate-v2-dev-replay-results.json"
scorer.PRIVATE = scorer.RUN / "comparison-v2-private.json"

if __name__ == "__main__":
    scorer.main()
    report = json.loads(scorer.PUBLIC.read_text())
    report["id"] = "2026-12-11-e2pro-edit-gate-v2-dev-replay"
    report["methodNote"] = (
        "Retrospective development replay on the same 100 E2 outputs. This v2 rule was designed "
        "after inspecting four remaining v1 content introductions and additionally reads the "
        "saved ElevenLabs ASR transcript. E2 model calls were not repeated for v2. Its apparent "
        "improvement is training-set fit, not independent validation; content labels remain unblinded."
    )
    scorer.PUBLIC.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
