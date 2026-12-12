#!/usr/bin/env python3
"""Aggregate saved E2 Pro audio and E3 Sonnet dual-ASR on the same v2 100 clips."""

from collections import Counter
from hashlib import sha256
import json
from math import ceil, comb
from pathlib import Path
import statistics


ROOT = Path(__file__).resolve().parent.parent
RUNS = ROOT / "eval/asr/runs"
LOCAL = ROOT / "eval/asr/local/runs"
OUTPUT = RUNS / "2026-12-10-e2pro-e3sonnet-paired100-results.json"
MODEL = "claude-sonnet-5-5"


def read(path):
    return json.loads(path.read_text())


def percentile(values, portion):
    values = sorted(values)
    return round(values[ceil(len(values) * portion) - 1], 1)


def latency(values):
    values = [v for v in values if v is not None]
    return {"count": len(values), "p50": round(statistics.median(values), 1),
            "p95": percentile(values, .95), "max": round(max(values), 1)}


def pair(rows, candidate, baseline):
    speech = [r for r in rows if r["language"] != "silence"]
    wins = sum(r[candidate + "Edits"] < r[baseline + "Edits"] for r in speech)
    losses = sum(r[candidate + "Edits"] > r[baseline + "Edits"] for r in speech)
    n = wins + losses
    p = min(1.0, 2 * sum(comb(n, k) for k in range(min(wins, losses) + 1)) / 2**n) if n else 1.0
    return {"win": wins, "tie": len(speech) - n, "loss": losses,
            "exactTwoSidedSignP": round(p, 8)}


def main():
    public_paths = [RUNS / f"2026-12-10-e2-gemini31pro-audio-{part}-results.json"
                    for part in ("screen20", "heldout30", "original50")]
    rows = [r for path in public_paths for r in read(path)["rows"]]
    ids = [r["id"] for r in rows]
    if len(ids) != 100 or len(set(ids)) != 100:
        raise ValueError("Expected all 100 unique v2 cases")
    baseline_path = LOCAL / "2026-12-09-correction-full100-v2/scored-private.json"
    baseline = {r["id"]: r for r in read(baseline_path)["rows"]}
    sonnet_paths = [LOCAL / f"{run}/scored-private.json" for run in
                    ("2026-12-10-e3-sonnet-terra-independent63",
                     "2026-12-09-e3-cross-model-diagnostic24",
                     "2026-12-10-e3-sonnet-original13-completion")]
    sonnet = {}
    for path in sonnet_paths:
        sonnet.update({r["id"]: r for r in read(path)["rows"]})
    e2_review = {}
    e2_comparison = {}
    for part in ("screen20", "heldout30", "original50"):
        directory = LOCAL / f"2026-12-10-e2-gemini31pro-audio-{part}"
        e2_review.update(read(directory / "manual-review-private.json")["rows"])
        e2_comparison.update({r["id"]: r for r in read(directory / "comparison-private.json")})
    sonnet_review63 = read(LOCAL / "2026-12-10-e3-sonnet-terra-independent63/manual-review-private.json")["models"][MODEL]
    sonnet_review24 = {r["id"]: r["models"][MODEL] for r in
                       read(LOCAL / "2026-12-09-e3-cross-model-diagnostic24/manual-review-private.json")["rows"]}
    sonnet_review13 = read(LOCAL / "2026-12-10-e3-sonnet-original13-completion/manual-review-private.json")["rows"]

    repairs = {"E2Pro": set(), "E3Sonnet": set()}
    introductions = {"E2Pro": set(), "E3Sonnet": set()}
    enriched = []
    for row in rows:
        case = row["id"]
        old = baseline[case]
        model = sonnet[case]["models"][MODEL]
        if (row["E0Edits"] != old["arms"]["E0"]["edits"] or
                row["E3SonnetEdits"] != model["edits"]):
            raise ValueError(f"Saved score mismatch: {case}")
        primary = old["arms"]["E0"]["text"]
        if e2_comparison[case]["E2Pro"] != primary and case not in e2_review:
            raise ValueError(f"Unreviewed E2 change: {case}")
        if model["text"] != primary and not any(case in review for review in
                                                  (sonnet_review63, sonnet_review24, sonnet_review13)):
            raise ValueError(f"Unreviewed E3 change: {case}")
        e2 = e2_review.get(case, {})
        if e2.get("repair", e2.get("label") == "repair"):
            repairs["E2Pro"].add(case)
        if e2.get("introduction", e2.get("label") == "introduction"):
            introductions["E2Pro"].add(case)
        if case in sonnet_review63:
            label = sonnet_review63[case]["label"]
            if label == "repair":
                repairs["E3Sonnet"].add(case)
            if label == "introduction":
                introductions["E3Sonnet"].add(case)
        if case in sonnet_review24:
            if sonnet_review24[case]["clearContentRepair"]:
                repairs["E3Sonnet"].add(case)
            if sonnet_review24[case]["clearContentIntroduction"]:
                introductions["E3Sonnet"].add(case)
        if case in sonnet_review13:
            if sonnet_review13[case]["repair"]:
                repairs["E3Sonnet"].add(case)
            if sonnet_review13[case]["introduction"]:
                introductions["E3Sonnet"].add(case)
        qwen_ready = old["arms"]["E0"]["simulatedStopToFinalMS"]
        dual_ready = old["arms"]["E3-elevenlabs"]["simulatedStopToFinalMS"] - old["arms"]["E3-elevenlabs"]["correctionMS"]
        enriched.append({**row, "E3SonnetCorrectionMS": model["correctionMS"],
                         "E3SonnetCorrectionUSD": model["correctionUSD"],
                         "simulatedStopToFinalMS": {
                             "E0": qwen_ready,
                             "E2Pro": round(qwen_ready + row["correctionMS"], 1) if qwen_ready is not None else None,
                             "E3Sonnet": round(dual_ready + model["correctionMS"], 1) if dual_ready is not None else None,
                         },
                         "content": {arm: {"repair": case in repairs[arm],
                                           "introduction": case in introductions[arm]}
                                     for arm in ("E2Pro", "E3Sonnet")}})

    summary = {}
    for arm in ("E0", "E2Pro", "E3Sonnet"):
        summary[arm] = {"totalEdits": sum(r[arm + "Edits"] for r in rows), "byLanguage": {}}
        for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
            subset = [r for r in rows if r["language"] == language]
            summary[arm]["byLanguage"][metric] = round(
                100 * sum(r[arm + "Edits"] for r in subset) /
                sum(r["referenceTokens"] for r in subset), 3)
    qwen_cny = sum(baseline[case]["arms"]["E0"]["qwenBaselineCNY"] for case in ids)
    eleven_usd = sum(baseline[case]["arms"]["E3-elevenlabs"]["secondASRUSD"] for case in ids)
    result = {
        "id": "2026-12-10-e2pro-e3sonnet-paired100",
        "sourceSHA256": {str(path.relative_to(ROOT)): sha256(path.read_bytes()).hexdigest()
                         for path in [*public_paths, baseline_path, *sonnet_paths]},
        "methodNote": "Descriptive reuse of all 100 v2 cases. E2 Pro audio and E3 Sonnet dual-ASR use the same Qwen baseline and correction prompt but were requested in separate runs; 18 original cases were used in prompt development and prior selection. H-MIX-15 E2 includes a MAX_TOKENS failure and one 8192-cap retry. Four silence clips count in costs and latency but not CER/WER/MER. Simulation adds saved ASR stop-to-final time to correction call time; it is not an end-to-end app measurement. Manual review was unblinded from saved references and transcripts, without listening to every audio.",
        "sampleCount": len(rows), "speechCount": sum(r["language"] != "silence" for r in rows),
        "languageCounts": dict(Counter(r["language"] for r in rows)),
        "summary": summary,
        "pairwiseSpeech": {"E2Pro_vs_E0": pair(rows, "E2Pro", "E0"),
                           "E3Sonnet_vs_E0": pair(rows, "E3Sonnet", "E0"),
                           "E2Pro_vs_E3Sonnet": pair(rows, "E2Pro", "E3Sonnet")},
        "contentReview": {arm: {"repairCases": len(repairs[arm]),
                                "introductionCases": len(introductions[arm]),
                                "repairIds": sorted(repairs[arm]),
                                "introductionIds": sorted(introductions[arm])}
                          for arm in ("E2Pro", "E3Sonnet")},
        "correctionMS": {"E2Pro": latency([r["correctionMS"] for r in enriched]),
                         "E3Sonnet": latency([r["E3SonnetCorrectionMS"] for r in enriched])},
        "simulatedStopToFinalMS": {arm: latency([r["simulatedStopToFinalMS"][arm] for r in enriched])
                                   for arm in ("E0", "E2Pro", "E3Sonnet")},
        "pipelineCostEstimate": {
            "E2Pro": {"qwenCNY": round(qwen_cny, 6),
                      "correctionUSD": round(sum(r["correctionUSD"] for r in enriched), 6)},
            "E3Sonnet": {"qwenCNY": round(qwen_cny, 6),
                         "elevenlabsUSD": round(eleven_usd, 6),
                         "correctionUSD": round(sum(r["E3SonnetCorrectionUSD"] for r in enriched), 6)},
        },
        "silenceOutputs": {arm: [r["id"] for r in rows if r["language"] == "silence" and
                                 e2_comparison[r["id"]]["E2Pro"].strip()] if arm == "E2Pro" else
                           [r["id"] for r in rows if r["language"] == "silence" and
                            sonnet[r["id"]]["models"][MODEL]["text"].strip()]
                           for arm in ("E2Pro", "E3Sonnet")},
        "rows": enriched,
    }
    OUTPUT.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({k: result[k] for k in ("summary", "pairwiseSpeech", "contentReview",
                                                "correctionMS", "simulatedStopToFinalMS",
                                                "pipelineCostEstimate", "silenceOutputs")},
                     ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
