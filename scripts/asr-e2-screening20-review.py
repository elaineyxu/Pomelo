#!/usr/bin/env python3
"""Apply frozen pure-E2 v4 gate and prepare review of unverified screening audio."""

from collections import Counter
import importlib.util
import json
from pathlib import Path
import statistics


ROOT = Path(__file__).resolve().parent.parent
DATASET = Path("/Users/elainexu/Desktop/Pomelo-asr-selection/eval/asr/local/datasets/asr-screening-v3")
LOCAL = ROOT / "eval/asr/local/runs/2026-12-11-e2-screening20"


def load(name, filename):
    spec = importlib.util.spec_from_file_location(name, Path(__file__).with_name(filename))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


gate = load("risk_gate", "asr-correction-risk-gate-v4.py")


def main():
    samples = json.loads((DATASET / "reference-draft.json").read_text())["samples"]
    prepared = json.loads((LOCAL / "input/scored-transcripts.json").read_text())["qwen"]
    qwen = {r["id"]: r["text"] for r in prepared}
    responses = {s["id"]: json.loads(path.read_text()) for s in samples
                 if (path := LOCAL / "output/E2" / f"{s['id']}.json").exists()}
    completed = [s for s in samples if responses.get(s["id"], {}).get("finishReason") == "STOP"]
    pinyin = gate.pinyin_for_pairs([(qwen[s["id"]], responses[s["id"]].get("text") or "")
                                    for s in completed])
    rows, private, latency = [], [], []
    cost = 0
    for sample in completed:
        ident = sample["id"]
        response = responses[ident]
        original = qwen[ident]
        proposed = response.get("text") or ""
        final, reason, rejected = gate.select_final(original, proposed,
                                                    response.get("finishReason"), pinyin)
        usage = response.get("usage", {})
        cost += (2 * usage.get("promptTokenCount", 0) +
                 12 * (usage.get("candidatesTokenCount", 0) +
                       usage.get("thoughtsTokenCount", 0))) / 1_000_000
        latency.append(response["correctionMS"])
        rows.append({"id": ident, "language": sample["language"],
                     "qwenToRawChanged": original != proposed,
                     "qwenToFinalChanged": original != final,
                     "rawToFinalChanged": proposed != final,
                     "gateReason": reason,
                     "rejectedEdits": rejected,
                     "finishReason": response.get("finishReason"),
                     "correctionMS": response["correctionMS"]})
        private.append({"id": ident, "audio": str(DATASET / sample["pcm"]),
                        "scriptDraftUnverified": sample.get("scriptDraft"),
                        "qwen": original, "rawE2": proposed, "pureRiskGateV4": final,
                        "rejectedEdits": rejected})
    report = {"id": "2026-12-11-e2-screening20",
              "methodNote": "Partial application of frozen pure-E2 v4 to prior screening recordings not used in its rule development. Gemini quota exhaustion interrupted this run. Historical Qwen finals reused. Source reference is null and every status is needs_review; no CER/WER/MER or confirmed content error rate is reported. Draft scripts are private review aids, not adjudicated ground truth.",
              "plannedSampleCount": len(samples), "completedSampleCount": len(rows),
              "failedIds": [s["id"] for s in samples if s["id"] in responses and
                            responses[s["id"]].get("finishReason") != "STOP"],
              "missingIds": [s["id"] for s in samples if s["id"] not in responses],
              "finishReasons": dict(Counter(r["finishReason"] for r in rows)),
              "gateReasons": dict(Counter(r["gateReason"] for r in rows)),
              "changedCounts": {key: sum(r[key] for r in rows) for key in
                                ("qwenToRawChanged", "qwenToFinalChanged", "rawToFinalChanged")},
              "correctionUSD": round(cost, 6),
              "correctionMS": {"p50": round(statistics.median(latency), 1),
                               "p95": round(sorted(latency)[int(len(latency) * .95 + .999) - 1], 1)},
              "rows": rows}
    (ROOT / "eval/asr/runs/2026-12-11-e2-screening20-results.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    (LOCAL / "comparison-private.json").write_text(json.dumps(private, ensure_ascii=False, indent=2) + "\n")
    sections = ["# Screening 20 E2 review queue", "",
                "Every source reference is null / needs_review. Draft scripts below are not ground truth.", ""]
    for row in private:
        sections.extend([f"## {row['id']}", "", f"Audio: `{row['audio']}`", "",
                         "Draft script (unverified):", "", row["scriptDraftUnverified"] or "(none)", "",
                         "Qwen:", "", row["qwen"] or "(empty)", "", "Raw E2:", "",
                         row["rawE2"] or "(empty)", "", "Pure E2 v4:", "",
                         row["pureRiskGateV4"] or "(empty)", "",
                         f"Rejected edits: {json.dumps(row['rejectedEdits'], ensure_ascii=False)}", ""])
    (LOCAL / "review-queue-private.md").write_text("\n".join(sections) + "\n")
    print(json.dumps({k: report[k] for k in ("finishReasons", "gateReasons", "changedCounts",
                                            "correctionUSD", "correctionMS")}, ensure_ascii=False))


if __name__ == "__main__":
    main()
