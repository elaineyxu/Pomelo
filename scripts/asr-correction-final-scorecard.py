#!/usr/bin/env python3
"""Build a safety-first cross-run correction scorecard without mixing datasets."""

import json
from math import comb
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
RUNS = ROOT / "eval/asr/runs"
SOURCES = {
    "known100": "2026-12-11-e2-e3-matched100-results.json",
    "independent50": "2026-12-12-correction-acceptance50-results.json",
    "revised50": "2026-12-12-correction-acceptance50-revised-results.json",
}
ARMS = ("E0", "E2Raw", "E2V4", "E3Raw", "E3Guard")


def read(path):
    return json.loads(path.read_text())


def sign_p(wins, losses):
    n = wins + losses
    return round(min(1, 2 * sum(comb(n, k) for k in range(min(wins, losses) + 1)) / 2**n), 9) if n else 1.0


def current_run(path):
    report = read(RUNS / path)
    speech = [row for row in report["rows"] if row["language"] != "silence"]
    clean = [row for row in speech if row["E0Edits"] == 0]
    erroneous = [row for row in speech if row["E0Edits"] > 0]
    baseline = report["summary"]["E0"]["byLanguage"]
    arms = {}
    for arm in ARMS:
        rates = report["summary"][arm]["byLanguage"]
        row = {"CERPercent": rates["CER"], "WERPercent": rates["WER"],
               "MERPercent": rates["MER"], "editCount": report["summary"][arm]["totalEdits"],
               "relativeErrorReductionPercent": {
                   metric: round(100 * (baseline[metric] - rates[metric]) / baseline[metric], 1)
                   for metric in ("CER", "WER", "MER")}}
        if arm != "E0":
            wins = sum(r[arm + "Edits"] < r["E0Edits"] for r in speech)
            losses = sum(r[arm + "Edits"] > r["E0Edits"] for r in speech)
            clean_to_error = sum(r[arm + "Edits"] > 0 for r in clean)
            row.update({"wins": wins, "ties": len(speech) - wins - losses, "losses": losses,
                        "repairCases": wins, "baselineErrorCases": len(erroneous),
                        "repairRatePercent": round(100 * wins / len(erroneous), 1),
                        "cleanToErrorCases": clean_to_error, "baselineCleanCases": len(clean),
                        "cleanToErrorRatePercent": round(100 * clean_to_error / len(clean), 1),
                        "anyRegressionRatePercent": round(100 * losses / len(speech), 1),
                        "exactTwoSidedSignPVsE0": sign_p(wins, losses)})
        arms[arm] = row
    latency = report["latencyMS"]
    costs = report["costEstimate"]
    e2_only_clean_error = sum(r["E2V4Edits"] > 0 and r["E3GuardEdits"] == 0 for r in clean)
    e3_only_clean_error = sum(r["E3GuardEdits"] > 0 and r["E2V4Edits"] == 0 for r in clean)
    return {"source": path, "sampleCount": report["sampleCount"],
            "speechCount": len(speech), "silenceCount": report["sampleCount"] - len(speech),
            "baselineCleanCases": len(clean), "baselineErrorCases": len(erroneous),
            "arms": arms,
            "latencyMS": {"E0StopToFinal": latency["E0StopToFinal"],
                          "E2Correction": latency["E2Correction"],
                          "E3Correction": latency["E3Correction"],
                          "E2SimulatedStopToFinal": latency["E2SimulatedStopToFinal"],
                          "E3SimulatedStopToFinal": latency["E3SimulatedStopToFinal"]},
            "costEstimate": {"qwenCNY": costs["qwenCNY"],
                             "E2AdditionalUSD": costs["e2GeminiUSD"],
                             "E3AdditionalUSD": round(costs["e3ElevenLabsUSD"] + costs["e3SonnetUSD"], 6)},
            "cleanToErrorE2V4VersusE3Guard": {
                "E2Only": e2_only_clean_error, "E3Only": e3_only_clean_error,
                "exactTwoSidedMcNemarP": sign_p(e2_only_clean_error, e3_only_clean_error)},
            "E2V4VersusE3Guard": {
                "wins": sum(r["E2V4Edits"] < r["E3GuardEdits"] for r in speech),
                "ties": sum(r["E2V4Edits"] == r["E3GuardEdits"] for r in speech),
                "losses": sum(r["E2V4Edits"] > r["E3GuardEdits"] for r in speech)}}


def pooled_original150():
    """Pool the disjoint original recordings, never the four replacement retakes."""
    rows = [row for path in (SOURCES["known100"], SOURCES["independent50"])
            for row in read(RUNS / path)["rows"]]
    speech = [row for row in rows if row["language"] != "silence"]
    clean = [row for row in speech if row["E0Edits"] == 0]
    erroneous = [row for row in speech if row["E0Edits"] > 0]
    metrics = {"CER": "zh", "WER": "en", "MER": "mixed"}
    arms = {}
    for arm in ARMS:
        by_language = {}
        for metric, language in metrics.items():
            subset = [row for row in speech if row["language"] == language]
            edits = sum(row[arm + "Edits"] for row in subset)
            tokens = sum(row["referenceTokens"] for row in subset)
            by_language[metric] = {"edits": edits, "referenceTokens": tokens,
                                   "errorPercent": round(100 * edits / tokens, 3)}
        result = {"byLanguage": by_language,
                  "totalEdits": sum(row[arm + "Edits"] for row in speech)}
        if arm != "E0":
            wins = sum(row[arm + "Edits"] < row["E0Edits"] for row in speech)
            losses = sum(row[arm + "Edits"] > row["E0Edits"] for row in speech)
            clean_to_error = sum(row[arm + "Edits"] > 0 for row in clean)
            result.update({"wins": wins, "ties": len(speech) - wins - losses,
                           "losses": losses, "repairCases": wins,
                           "repairRatePercent": round(100 * wins / len(erroneous), 1),
                           "cleanToErrorCases": clean_to_error,
                           "cleanToErrorRatePercent": round(100 * clean_to_error / len(clean), 1),
                           "exactTwoSidedSignPVsE0": sign_p(wins, losses),
                           "relativeErrorReductionPercent": {
                               metric: round(100 * (arms["E0"]["byLanguage"][metric]["edits"]
                                                    - by_language[metric]["edits"])
                                             / arms["E0"]["byLanguage"][metric]["edits"], 1)
                               for metric in metrics}})
        arms[arm] = result
    e2 = sum(row["E2V4Edits"] > 0 and row["E3GuardEdits"] == 0 for row in clean)
    e3 = sum(row["E3GuardEdits"] > 0 and row["E2V4Edits"] == 0 for row in clean)
    e2_wins = sum(row["E2V4Edits"] < row["E3GuardEdits"] for row in speech)
    e3_wins = sum(row["E2V4Edits"] > row["E3GuardEdits"] for row in speech)
    return {"sampleCount": len(rows), "speechCount": len(speech),
            "silenceCount": len(rows) - len(speech),
            "baselineCleanCases": len(clean), "baselineErrorCases": len(erroneous),
            "arms": arms,
            "cleanToErrorE2V4VersusE3Guard": {"E2Only": e2, "E3Only": e3,
                                                "exactTwoSidedMcNemarP": sign_p(e2, e3)},
            "E2V4VersusE3Guard": {"wins": e2_wins,
                                    "ties": len(speech) - e2_wins - e3_wins,
                                    "losses": e3_wins,
                                    "exactTwoSidedSignP": sign_p(e2_wins, e3_wins)}}


def main():
    datasets = {name: current_run(path) for name, path in SOURCES.items()}
    for dataset in datasets.values():
        pair = dataset["E2V4VersusE3Guard"]
        pair["exactTwoSidedSignP"] = sign_p(pair["wins"], pair["losses"])
    old = read(RUNS / "2026-12-09-correction-full100-v2-results.json")
    dev = read(RUNS / "2026-12-10-gemini31pro-mechanism-dev20-results.json")
    batch = read(RUNS / "2026-12-10-e4-soniox-batch-sonnet-fusion-three-results.json")
    extra = {
        "E1FlashLiteOld100": {"source": "2026-12-09-correction-full100-v2-results.json",
                              "sameFreshASRAsCurrent100": False,
                              "model": "gemini-3.5-flash-lite",
                              "accuracy": old["accuracy"]["all100"]["E1"],
                              "manualContentReview": old["contentReview"]["all100"]["arms"]["E1"],
                              "latencyCost": old["latencyAndCost"]["all100"]["E1"]},
        "ProDev20": {"source": "2026-12-10-gemini31pro-mechanism-dev20-results.json",
                     "selectedDevelopmentSet": True,
                     "summary": {name: dev["summary"][name] for name in
                                 ("E0", "E1", "E2", "E3-elevenlabs", "E5-audio-elevenlabs", "E3-Sonnet")}},
        "E4Batch3": {"source": "2026-12-10-e4-soniox-batch-sonnet-fusion-three-results.json",
                     "selectedCases": 3, "aggregateEdits": batch["aggregateEdits"],
                     "rows": batch["rows"], "newCorrectionUSD": batch["totalNewCorrectionUSD"]},
    }
    output = {"id": "2026-12-12-correction-final-scorecard",
              "method": "All percentages are rates on a 0–100% scale, not an invented composite score. Repair rate = cases with fewer automatic edits among E0-error speech cases. Miscorrection rate = E0-exact-correct speech cases made erroneous. A changed already-wrong case can introduce a content error without counting as a clean-to-error event. Exact two-sided sign p tests compare per-case edit counts, not content safety. The original 50 reference was user-confirmed from script but not independently audio-audited; one later plural is disputed. Revised 50 replaces four post-output selected cases and is not an independent holdout. Old E1 Flash-Lite 100 and Pro Dev 20 are different models/inputs and cannot be ranked as fully matched against the latest Pro/Sonnet 100+50.",
              "datasets": datasets, "pooledOriginal150": pooled_original150(),
              "otherCandidates": extra}
    target = RUNS / "2026-12-12-correction-final-scorecard.json"
    target.write_text(json.dumps(output, ensure_ascii=False, indent=2) + "\n")
    for name, run in datasets.items():
        print(name, "clean", run["baselineCleanCases"], "bad", run["baselineErrorCases"])
        for arm in ("E2Raw", "E2V4", "E3Guard"):
            row = run["arms"][arm]
            print(" ", arm, "repair", row["repairRatePercent"], "miscorrection",
                  row["cleanToErrorRatePercent"], "p", row["exactTwoSidedSignPVsE0"])


if __name__ == "__main__":
    main()
