#!/usr/bin/env python3
"""Replay a fixed E2 Pro correction deadline with Qwen fallback, without API calls."""

from collections import Counter
import json
from math import ceil
from pathlib import Path
import statistics


ROOT = Path(__file__).resolve().parent.parent
SOURCE = ROOT / "eval/asr/runs/2026-12-10-e2pro-e3sonnet-paired100-results.json"
OUTPUT = ROOT / "eval/asr/runs/2026-12-11-e2pro-deadline-replay.json"
DEADLINES_MS = (8000, 10000, 12000, 15000)


def percentile(values, fraction):
    values = sorted(values)
    return round(values[ceil(len(values) * fraction) - 1], 1)


def replay(rows, deadline_ms):
    selected = []
    for row in rows:
        completed = row["correctionMS"] <= deadline_ms
        qwen_ready = row["simulatedStopToFinalMS"]["E0"]
        selected.append({"id": row["id"], "language": row["language"],
                         "referenceTokens": row["referenceTokens"],
                         "chosen": "E2Pro" if completed else "E0",
                         "edits": row["E2ProEdits"] if completed else row["E0Edits"],
                         "baselineEdits": row["E0Edits"],
                         "contentRepair": row["content"]["E2Pro"]["repair"] if completed else False,
                         "contentIntroduction": row["content"]["E2Pro"]["introduction"] if completed else False,
                         "simulatedStopToFinalMS": round(qwen_ready + min(row["correctionMS"], deadline_ms), 1),
                         "observedCorrectionUSD": row["correctionUSD"]})
    by_language = {}
    for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
        subset = [row for row in selected if row["language"] == language]
        by_language[metric] = round(100 * sum(row["edits"] for row in subset) /
                                    sum(row["referenceTokens"] for row in subset), 3)
    speech = [r for r in selected if r["language"] != "silence"]
    wins = sum(r["edits"] < r["baselineEdits"] for r in speech)
    losses = sum(r["edits"] > r["baselineEdits"] for r in speech)
    times = [r["simulatedStopToFinalMS"] for r in selected]
    return {"deadlineMS": deadline_ms,
            "fallbackIds": [r["id"] for r in selected if r["chosen"] == "E0"],
            "summary": {"totalEdits": sum(r["edits"] for r in selected),
                        "byLanguage": by_language,
                        "versusE0": {"win": wins, "tie": len(speech) - wins - losses, "loss": losses},
                        "contentRepairCases": sum(r["contentRepair"] for r in selected),
                        "contentIntroductionCases": sum(r["contentIntroduction"] for r in selected)},
            "simulatedStopToFinalMS": {"p50": round(statistics.median(times), 1),
                                       "p95": percentile(times, .95), "max": round(max(times), 1)},
            "costNote": "Observed actual-run correction cost is an upper bound only if cancellation stops billing; refund behavior was not measured.",
            "observedRunCorrectionUSD": round(sum(r["observedCorrectionUSD"] for r in selected), 6),
            "rows": selected}


def main():
    source = json.loads(SOURCE.read_text())
    rows = source["rows"]
    if source["sampleCount"] != 100 or len(rows) != 100:
        raise ValueError("Expected full paired100 source")
    result = {"id": "2026-12-11-e2pro-deadline-replay",
              "methodNote": "Post-hoc offline sensitivity using observed E2 Pro durations. Deadline begins when Qwen final is ready; cases not complete by the deadline use E0, and cancelled call billing is unknown. These times are simulated, not a measured implementation or an independently validated routing policy.",
              "source": str(SOURCE.relative_to(ROOT)),
              "replays": [replay(rows, deadline) for deadline in DEADLINES_MS]}
    OUTPUT.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps([{k: item[k] for k in ("deadlineMS", "fallbackIds", "summary", "simulatedStopToFinalMS")}
                      for item in result["replays"]], ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
