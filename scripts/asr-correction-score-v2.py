#!/usr/bin/env python3
"""Replay and score frozen full100 v2 correction responses offline."""

import argparse
from collections import Counter
from hashlib import sha256
import json
import math
from pathlib import Path
import random
from runpy import run_path
import statistics


def sign_p(wins, losses):
    n = wins + losses
    if not n:
        return 1.0
    return min(1.0, 2 * sum(math.comb(n, i) for i in range(min(wins, losses) + 1)) / 2**n)


def percentile(values, fraction):
    values = sorted(values)
    return values[max(0, math.ceil(len(values) * fraction) - 1)] if values else None


def timing(values):
    values = [v for v in values if v is not None]
    return {"n": len(values), "p50": round(statistics.median(values), 1) if values else None,
            "p95": round(percentile(values, .95), 1) if values else None}


def bootstrap_delta(rows, arm, other, language, repetitions=10000):
    paired = [r for r in rows if r["language"] == language]
    if not paired:
        return None
    rng = random.Random(f"full100-v2:{arm}:{other}:{language}")
    deltas = []
    for _ in range(repetitions):
        sample = rng.choices(paired, k=len(paired))
        denom = sum(r["referenceTokens"] for r in sample)
        deltas.append(100 * sum(r["arms"][arm]["edits"] - r["arms"][other]["edits"]
                                for r in sample) / denom)
    return [round(percentile(deltas, .025), 3), round(percentile(deltas, .975), 3)]


def summarize(rows, arm):
    speech = [r for r in rows if r["language"] != "silence"]
    samples = [r["arms"][arm] for r in rows]
    by_language = {}
    for language, name in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
        subset = [r for r in speech if r["language"] == language]
        denominator = sum(r["referenceTokens"] for r in subset)
        by_language[name] = {"samples": len(subset), "edits": sum(r["arms"][arm]["edits"] for r in subset),
                             "referenceTokens": denominator,
                             "errorPercent": round(100 * sum(r["arms"][arm]["edits"] for r in subset) / denominator, 3)
                             if denominator else None}
    return {"samples": len(rows), "speechSamples": len(speech), "byLanguage": by_language,
            "versusE0": dict(Counter("win" if r["arms"][arm]["edits"] < r["arms"]["E0"]["edits"]
                                    else "loss" if r["arms"][arm]["edits"] > r["arms"]["E0"]["edits"]
                                    else "tie" for r in speech)),
            "changedSpeech": sum(r["arms"][arm]["text"] != r["arms"]["E0"]["text"] for r in speech),
            "noTargetNonempty": [r["id"] for r in rows if r["language"] == "silence" and r["arms"][arm]["text"].strip()],
            "correctionMS": timing([s["correctionMS"] for s in samples]),
            "simulatedStopToFinalMS": timing([s["simulatedStopToFinalMS"] for s in samples]),
            "simulatedCaptureToFinalMS": timing([s["simulatedCaptureToFinalMS"] for s in samples]),
            "correctionUSD": round(sum(s["correctionUSD"] for s in samples), 8),
            "qwenBaselineCNY": round(sum(s["qwenBaselineCNY"] for s in samples), 8),
            "secondASRUSD": round(sum(s["secondASRUSD"] for s in samples), 8),
            "promptTokens": sum(s["usage"].get("promptTokenCount", 0) for s in samples),
            "outputTokensIncludingThinking": sum(s["usage"].get("candidatesTokenCount", 0) +
                                                 s["usage"].get("thoughtsTokenCount", 0) for s in samples)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("config", type=Path)
    parser.add_argument("v2_run", type=Path)
    parser.add_argument("responses", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    config = json.loads(args.config.read_text())
    config_hash = sha256(args.config.read_bytes()).hexdigest()
    for file, expected in (("case-manifest.json", config["v2ManifestSHA256"]),
                           ("scored-transcripts.json", config["v2TranscriptsSHA256"])):
        if sha256((args.v2_run / file).read_bytes()).hexdigest() != expected:
            raise ValueError(f"Source hash mismatch: {file}")
    manifest = json.loads((args.v2_run / "case-manifest.json").read_text())
    transcript = json.loads((args.v2_run / "scored-transcripts.json").read_text())
    models = {name: {r["id"]: r for r in records} for name, records in transcript.items()}
    if len(manifest) != 100 or set(config["primaryAnalysisSampleIds"]) & set(config["priorPromptDevelopmentSampleIds"]):
        raise ValueError("Invalid full100 split")
    if set(config["primaryAnalysisSampleIds"] + config["priorPromptDevelopmentSampleIds"]) != {r["id"] for r in manifest}:
        raise ValueError("Split does not cover v2")
    score = run_path(str(Path(__file__).with_name("asr-correction-score.py")))
    tokens, edits, simplify = score["tokens"], score["edits"], score["simplify"]
    raw = {}
    for sample in manifest:
        for arm in config["arms"]:
            path = args.responses / arm / f"{sample['id']}.json"
            item = json.loads(path.read_text())
            if (item.get("configSHA256") != config_hash or item.get("id") != sample["id"] or
                    item.get("arm") != arm or item.get("audioSHA256") != sample["audioSHA256"] or
                    item.get("finishReason") != "STOP" or not isinstance(item.get("text"), str)):
                raise ValueError(f"Invalid response: {path}")
            raw[(sample["id"], arm)] = item
    texts = [raw[(sample["id"], arm)]["text"] for sample in manifest for arm in config["arms"]]
    normalized = iter(simplify(texts))
    rows = []
    for sample in manifest:
        case, language = sample["id"], sample["language"]
        reference = sample["scoredReference"]
        reference_tokens = tokens(reference, language)
        primary = models["qwen"][case]
        alternative = models["elevenlabs"][case]
        if primary["audioSHA256"] != sample["audioSHA256"] or alternative["audioSHA256"] != sample["audioSHA256"]:
            raise ValueError(f"Audio hash mismatch: {case}")
        base_edits = edits(reference_tokens, tokens(primary["normalizedText"], language))
        if language != "silence" and (base_edits != primary["edits"] or
                                      len(reference_tokens) != primary["referenceTokens"]):
            raise ValueError(f"Baseline scoring mismatch: {case}")
        duration = sample["durationSeconds"]
        qwen_ms = primary.get("stopToFinalMS")
        arms = {"E0": {"text": primary["text"], "normalizedText": primary["normalizedText"],
                       "edits": base_edits, "correctionMS": 0, "correctionUSD": 0,
                       "qwenBaselineCNY": round(duration * 2.376 / 3600, 9), "secondASRUSD": 0,
                       "usage": {}, "simulatedStopToFinalMS": qwen_ms,
                       "simulatedCaptureToFinalMS": duration * 1000 + qwen_ms if qwen_ms is not None else None}}
        for arm in config["arms"]:
            item = raw[(case, arm)]
            normalized_text = next(normalized)
            count = edits(reference_tokens, tokens(normalized_text, language))
            usage = item["usage"]
            correction_cost = (usage.get("promptTokenCount", 0) * config["pricePerMillionUSD"]["input"] +
                               (usage.get("candidatesTokenCount", 0) + usage.get("thoughtsTokenCount", 0)) *
                               config["pricePerMillionUSD"]["outputIncludingThinking"]) / 1_000_000
            start_ms = qwen_ms
            second_cost = 0
            if arm == "E3-elevenlabs":
                second_cost = duration * .22 / 3600
                second_ms = alternative.get("stopToFinalMS")
                start_ms = max(qwen_ms, second_ms) if qwen_ms is not None and second_ms is not None else None
            correction_ms = item["correctionMS"]
            arms[arm] = {"text": item["text"], "normalizedText": normalized_text,
                         "edits": count, "correctionMS": correction_ms,
                         "correctionUSD": round(correction_cost, 9),
                         "qwenBaselineCNY": round(duration * 2.376 / 3600, 9),
                         "secondASRUSD": round(second_cost, 9), "usage": usage,
                         "simulatedStopToFinalMS": round(start_ms + correction_ms, 1) if start_ms is not None else None,
                         "simulatedCaptureToFinalMS": round(duration * 1000 + start_ms + correction_ms, 1)
                         if start_ms is not None else None}
        rows.append({"id": case, "cohort": sample["cohort"], "language": language,
                     "scenario": sample["scenario"], "tags": sample["tags"],
                     "priorPromptDevelopment": case in config["priorPromptDevelopmentSampleIds"],
                     "reference": reference, "referenceTokens": len(reference_tokens),
                     "alternativeTranscript": alternative["text"], "arms": arms})
    if next(normalized, None) is not None:
        raise ValueError("Normalization count mismatch")
    arms = ("E0", *config["arms"])
    primary = [r for r in rows if not r["priorPromptDevelopment"]]
    summary = {"all100": {arm: summarize(rows, arm) for arm in arms},
               "independent82": {arm: summarize(primary, arm) for arm in arms},
               "previouslySeen18": {arm: summarize([r for r in rows if r["priorPromptDevelopment"]], arm)
                                    for arm in arms}}
    pairwise = {}
    for other in ("E0", "E1", "E2"):
        name = f"E3-elevenlabs-versus-{other}"
        pairwise[name] = {}
        for group_name, group in (("independent82", primary), ("all100", rows)):
            speech = [r for r in group if r["language"] != "silence"]
            wins = sum(r["arms"]["E3-elevenlabs"]["edits"] < r["arms"][other]["edits"] for r in speech)
            losses = sum(r["arms"]["E3-elevenlabs"]["edits"] > r["arms"][other]["edits"] for r in speech)
            pairwise[name][group_name] = {"wins": wins, "ties": len(speech) - wins - losses,
                                          "losses": losses, "exactTwoSidedSignP": sign_p(wins, losses),
                                          "pairedBootstrap95DeltaPercentagePoints": {
                                              metric: bootstrap_delta(speech, "E3-elevenlabs", other, language)
                                              for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER"))}}
    ordered = sorted((pairwise[f"E3-elevenlabs-versus-{other}"]["independent82"]["exactTwoSidedSignP"], other)
                     for other in ("E0", "E1", "E2"))
    for rank, (p, other) in enumerate(ordered):
        pairwise[f"E3-elevenlabs-versus-{other}"]["independent82"]["holmAdjustedP"] = min(
            1.0, max((len(ordered) - i) * ordered[i][0] for i in range(rank + 1)))
    result = {"id": config["id"], "configSHA256": config_hash,
              "sourceSHA256": {"manifest": config["v2ManifestSHA256"],
                               "transcripts": config["v2TranscriptsSHA256"]},
              "methodNote": "Scores are edit distance proxies. Content repair and introduction require manual comparison; equivalent format changes are not content changes. Latencies are measured correction time plus simulated historical ASR finish time. Costs use returned token usage and frozen rates; ASR costs are estimates in their native currencies.",
              "summary": summary, "pairwiseEditDistance": pairwise, "rows": rows}
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({"summary": summary, "pairwiseEditDistance": pairwise}, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
