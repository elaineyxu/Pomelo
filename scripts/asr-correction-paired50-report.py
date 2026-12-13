#!/usr/bin/env python3
"""Recompute paired E0/E2 Pro/E3 Sonnet results on all 50 available audio clips."""

from collections import Counter
from hashlib import sha256
import json
from math import ceil, comb
from pathlib import Path
import statistics


ROOT = Path(__file__).resolve().parent.parent
RUNS = ROOT / "eval/asr/runs"
LOCAL = ROOT / "eval/asr/local/runs"
OUTPUT = RUNS / "2026-12-10-e2pro-e3sonnet-paired50-results.json"
SONNET = "claude-sonnet-5-5"


def read(path):
    return json.loads(path.read_text())


def exact_sign(wins, losses):
    n = wins + losses
    if not n:
        return 1.0
    return min(1.0, 2 * sum(comb(n, k) for k in range(min(wins, losses) + 1)) / 2**n)


def summarize(rows, arm):
    key = arm + "Edits"
    by_language = {}
    for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
        subset = [r for r in rows if r["language"] == language]
        by_language[metric] = round(100 * sum(r[key] for r in subset) /
                                    sum(r["referenceTokens"] for r in subset), 3)
    return {"totalEdits": sum(r[key] for r in rows), "byLanguage": by_language}


def pair(rows, candidate, baseline):
    wins = sum(r[candidate + "Edits"] < r[baseline + "Edits"] for r in rows)
    losses = sum(r[candidate + "Edits"] > r[baseline + "Edits"] for r in rows)
    return {"win": wins, "tie": len(rows) - wins - losses, "loss": losses,
            "exactTwoSidedSignP": round(exact_sign(wins, losses), 8)}


def latency(values):
    ordered = sorted(values)
    return {"p50": round(statistics.median(ordered), 1),
            "p95": round(ordered[ceil(len(ordered) * .95) - 1], 1)}


def main():
    sources = [RUNS / f"2026-12-10-e2-gemini31pro-audio-{part}-results.json"
               for part in ("screen20", "heldout30")]
    reports = [read(path) for path in sources]
    rows = [row for report in reports for row in report["rows"]]
    ids = [row["id"] for row in rows]
    if len(ids) != 50 or len(set(ids)) != 50:
        raise ValueError("Expected exactly 50 unique paired clips")
    full = {r["id"]: r for r in read(LOCAL / "2026-12-09-correction-full100-v2/scored-private.json")["rows"]}
    sonnet_paths = [LOCAL / f"{name}/scored-private.json" for name in
                    ("2026-12-10-e3-sonnet-terra-independent63",
                     "2026-12-09-e3-cross-model-diagnostic24")]
    sonnet = {}
    for path in sonnet_paths:
        sonnet.update({r["id"]: r for r in read(path)["rows"]})
    review63 = read(LOCAL / "2026-12-10-e3-sonnet-terra-independent63/manual-review-private.json")["models"][SONNET]
    review24 = {r["id"]: r["models"][SONNET] for r in
                read(LOCAL / "2026-12-09-e3-cross-model-diagnostic24/manual-review-private.json")["rows"]}
    audio_reviews = {}
    audio_comparisons = {}
    for part in ("screen20", "heldout30"):
        directory = LOCAL / f"2026-12-10-e2-gemini31pro-audio-{part}"
        audio_reviews.update(read(directory / "manual-review-private.json")["rows"])
        audio_comparisons.update({r["id"]: r for r in read(directory / "comparison-private.json")})

    sonnet_repairs, sonnet_introductions = set(), set()
    audio_repairs, audio_introductions = set(), set()
    output_rows = []
    for row in rows:
        case = row["id"]
        if row["E0Edits"] != full[case]["arms"]["E0"]["edits"]:
            raise ValueError(f"E0 score mismatch: {case}")
        model = sonnet[case]["models"][SONNET]
        if row["E3SonnetEdits"] != model["edits"]:
            raise ValueError(f"Sonnet score mismatch: {case}")
        primary = full[case]["arms"]["E0"]["text"]
        changed_audio = audio_comparisons[case]["E2Pro"] != primary
        changed_sonnet = model["text"] != primary
        if changed_audio and case not in audio_reviews:
            raise ValueError(f"Unreviewed E2 change: {case}")
        if changed_sonnet and case not in review63 and case not in review24:
            raise ValueError(f"Unreviewed E3 change: {case}")
        if case in audio_reviews:
            item = audio_reviews[case]
            if item.get("repair", item.get("label") == "repair"):
                audio_repairs.add(case)
            if item.get("introduction", item.get("label") == "introduction"):
                audio_introductions.add(case)
        if case in review63:
            label = review63[case]["label"]
            if label == "repair":
                sonnet_repairs.add(case)
            if label == "introduction":
                sonnet_introductions.add(case)
        if case in review24:
            item = review24[case]
            if item["clearContentRepair"]:
                sonnet_repairs.add(case)
            if item["clearContentIntroduction"]:
                sonnet_introductions.add(case)
        output_rows.append({**row, "E3SonnetCorrectionMS": model["correctionMS"],
                            "E3SonnetCorrectionUSD": model["correctionUSD"],
                            "E2ProContentRepair": case in audio_repairs,
                            "E2ProContentIntroduction": case in audio_introductions,
                            "E3SonnetContentRepair": case in sonnet_repairs,
                            "E3SonnetContentIntroduction": case in sonnet_introductions})

    by_language = Counter(row["language"] for row in rows)
    baseline_cny = sum(full[case]["arms"]["E0"]["qwenBaselineCNY"] for case in ids)
    eleven_usd = sum(full[case]["arms"]["E3-elevenlabs"]["secondASRUSD"] for case in ids)
    pro_usd = sum(row["correctionUSD"] for row in rows)
    sonnet_usd = sum(row["E3SonnetCorrectionUSD"] for row in output_rows)
    result = {
        "id": "2026-12-10-e2pro-e3sonnet-paired50",
        "sourceSHA256": {str(path.relative_to(ROOT)): sha256(path.read_bytes()).hexdigest()
                         for path in [*sources, *sonnet_paths]},
        "methodNote": "Same 50 saved R/QP clips. E2 Pro audio and E3 Sonnet dual-ASR use the same frozen Qwen baseline but came from separate runs. Dev20 was selected for known errors, while Held-out30 was untouched by E2 Pro; some E3 Sonnet outputs had prior diagnostic exposure. Exact sign tests are exploratory; edit metrics include equivalent format differences. Manual labels were assigned unblinded from references and transcripts without listening to all audio.",
        "sampleCount": len(rows), "languageCounts": dict(by_language),
        "summary": {arm: summarize(rows, arm) for arm in ("E0", "E2Pro", "E3Sonnet")},
        "pairwise": {"E2Pro_vs_E0": pair(rows, "E2Pro", "E0"),
                     "E3Sonnet_vs_E0": pair(rows, "E3Sonnet", "E0"),
                     "E2Pro_vs_E3Sonnet": pair(rows, "E2Pro", "E3Sonnet")},
        "contentReview": {
            "E2Pro": {"repairCases": len(audio_repairs), "introductionCases": len(audio_introductions),
                      "repairIds": sorted(audio_repairs), "introductionIds": sorted(audio_introductions)},
            "E3Sonnet": {"repairCases": len(sonnet_repairs), "introductionCases": len(sonnet_introductions),
                         "repairIds": sorted(sonnet_repairs), "introductionIds": sorted(sonnet_introductions)},
            "E2OnlyRepairIds": sorted(audio_repairs - sonnet_repairs),
            "E3OnlyRepairIds": sorted(sonnet_repairs - audio_repairs),
        },
        "correctionMS": {"E2Pro": latency([r["correctionMS"] for r in rows]),
                         "E3Sonnet": latency([r["E3SonnetCorrectionMS"] for r in output_rows])},
        "pipelineCostEstimate": {
            "E2Pro": {"qwenCNY": round(baseline_cny, 6), "correctionUSD": round(pro_usd, 6)},
            "E3Sonnet": {"qwenCNY": round(baseline_cny, 6), "elevenlabsUSD": round(eleven_usd, 6),
                          "correctionUSD": round(sonnet_usd, 6)},
        },
        "rows": output_rows,
    }
    OUTPUT.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({k: result[k] for k in ("summary", "pairwise", "contentReview", "correctionMS", "pipelineCostEstimate")},
                     ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
