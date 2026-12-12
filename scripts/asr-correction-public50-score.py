#!/usr/bin/env python3
"""Score frozen independent public50 E2 audio and E3 dual-ASR responses."""

import argparse
from collections import Counter
from hashlib import sha256
import json
from math import ceil, comb
from pathlib import Path
from runpy import run_path
import statistics


def read(path):
    return json.loads(path.read_text())


def timing(values):
    values = sorted(values)
    return {"p50": round(statistics.median(values), 1),
            "p95": round(values[ceil(len(values) * .95) - 1], 1),
            "max": round(values[-1], 1)}


def guarded_edits(reason, baseline_edits, scored_edits):
    """Keep the scorer's normalized edit count unless the guard chooses Qwen."""
    return scored_edits if reason == "accepted" else baseline_edits


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("input_dir", "e2_config", "e2_responses", "e3_config", "e3_responses",
                 "public_output", "private_output"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--manual-review", type=Path)
    args = parser.parse_args()
    manifest_path = args.input_dir / "case-manifest.json"
    transcripts_path = args.input_dir / "scored-transcripts.json"
    manifest = read(manifest_path)
    transcripts = read(transcripts_path)
    config2, config3 = read(args.e2_config), read(args.e3_config)
    for config in (config2, config3):
        if (sha256(manifest_path.read_bytes()).hexdigest() != config["v2ManifestSHA256"] or
                sha256(transcripts_path.read_bytes()).hexdigest() != config["v2TranscriptsSHA256"]):
            raise ValueError("Frozen source mismatch")
    ids = [r["id"] for r in manifest]
    if len(ids) != 50 or ids != config2["sampleIds"] or ids != config3["sampleGroups"]["public50"]:
        raise ValueError("Paired sample sets differ")
    asr = {model: {r["id"]: r for r in transcripts[model]} for model in ("qwen", "elevenlabs")}
    helper = run_path(str(Path(__file__).with_name("asr-correction-score.py")))
    tokens, edits, simplify = helper["tokens"], helper["edits"], helper["simplify"]
    guard = run_path(str(Path(__file__).with_name("asr-correction-output-guard.py")))["select_final"]
    c2hash, c3hash = sha256(args.e2_config.read_bytes()).hexdigest(), sha256(args.e3_config.read_bytes()).hexdigest()
    raw2 = [read(args.e2_responses / "E2" / f"{case}.json") for case in ids]
    raw3 = [read(args.e3_responses / "claude-sonnet-5-5" / f"{case}.json") for case in ids]
    if any(r.get("id") != case or r.get("configSHA256") != c2hash for case, r in zip(ids, raw2)):
        raise ValueError("E2 response/config mismatch")
    if any(r.get("id") != case or r.get("configSHA256") != c3hash for case, r in zip(ids, raw3)):
        raise ValueError("E3 response/config mismatch")
    normalized = simplify([r.get("text") or "" for r in raw2 + raw3])
    texts2, texts3 = normalized[:50], normalized[50:]
    rows, private = [], []
    for sample, r2, r3, text2, text3 in zip(manifest, raw2, raw3, texts2, texts3):
        case, language = sample["id"], sample["language"]
        primary, second = asr["qwen"][case], asr["elevenlabs"][case]
        reference = tokens(sample["reference"], language)
        baseline_edits = edits(reference, tokens(primary["normalizedText"], language))
        if baseline_edits != primary["edits"] or len(reference) != primary["referenceTokens"]:
            raise ValueError(f"Baseline score mismatch: {case}")
        valid2 = r2.get("finishReason") == "STOP" and bool(text2.strip())
        valid3 = r3.get("finishReason") == "end_turn" and bool(text3.strip())
        used2 = text2 if valid2 else primary["text"]
        used3 = text3 if valid3 else primary["text"]
        guarded2, reason2 = guard(primary["text"], second["text"], r2.get("text"), r2.get("finishReason"))
        guarded3, reason3 = guard(primary["text"], second["text"], r3.get("text"), r3.get("finishReason"))
        usage2, usage3 = r2.get("usage", {}), r3.get("usage", {})
        cost2 = (usage2.get("promptTokenCount", 0) * config2["pricePerMillionUSD"]["input"] +
                 (usage2.get("candidatesTokenCount", 0) + usage2.get("thoughtsTokenCount", 0)) *
                 config2["pricePerMillionUSD"]["outputIncludingThinking"]) / 1_000_000
        model3 = config3["models"][0]
        cost3 = (usage3.get("input_tokens", 0) * model3["inputUSDPerMillion"] +
                 usage3.get("output_tokens", 0) * model3["outputUSDPerMillion"]) / 1_000_000
        qwen_ready, second_ready = primary["stopToFinalMS"], second["stopToFinalMS"]
        row = {"id": case, "sourceDataset": sample["dataset"], "language": language,
               "referenceTokens": len(reference), "E0Edits": baseline_edits,
               "E2ProEdits": edits(reference, tokens(used2, language)),
               "E3SonnetEdits": edits(reference, tokens(used3, language)),
               "E2ProGuardedEdits": guarded_edits(
                   reason2, baseline_edits, edits(reference, tokens(used2, language))),
               "E3SonnetGuardedEdits": guarded_edits(
                   reason3, baseline_edits, edits(reference, tokens(used3, language))),
               "E2ProGuardReason": reason2, "E3SonnetGuardReason": reason3,
               "E2ProValid": valid2, "E3SonnetValid": valid3,
               "E2ProCorrectionMS": r2["correctionMS"], "E3SonnetCorrectionMS": r3["correctionMS"],
               "E2ProCorrectionUSD": round(cost2, 9), "E3SonnetCorrectionUSD": round(cost3, 9),
               "QwenCNY": round(sample["durationSeconds"] * 2.376 / 3600, 9),
               "ElevenLabsUSD": round(sample["durationSeconds"] * .22 / 3600, 9),
               "simulatedStopToFinalMS": {"E0": qwen_ready,
                                           "E2Pro": round(qwen_ready + r2["correctionMS"], 1),
                                           "E3Sonnet": round(max(qwen_ready, second_ready) + r3["correctionMS"], 1)}}
        rows.append(row)
        private.append({"id": case, "reference": sample["reference"],
                        "qwen": primary["text"], "elevenlabs": second["text"],
                        "E2Pro": r2.get("text"), "E3Sonnet": r3.get("text"),
                        "E2FinishReason": r2.get("finishReason"), "E3FinishReason": r3.get("finishReason")})
    summary = {}
    for arm in ("E0", "E2Pro", "E3Sonnet"):
        summary[arm] = {"totalEdits": sum(r[arm + "Edits"] for r in rows), "byLanguage": {},
                        "validResponses": sum(r.get(arm + "Valid", True) for r in rows)}
        for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
            subset = [r for r in rows if r["language"] == language]
            summary[arm]["byLanguage"][metric] = round(
                100 * sum(r[arm + "Edits"] for r in subset) / sum(r["referenceTokens"] for r in subset), 3)
    guarded_summary = {}
    for arm in ("E2Pro", "E3Sonnet"):
        guarded_summary[arm] = {"totalEdits": sum(r[arm + "GuardedEdits"] for r in rows),
                                "fallbackIds": [r["id"] for r in rows if r[arm + "GuardReason"] != "accepted"],
                                "reasons": dict(Counter(r[arm + "GuardReason"] for r in rows)),
                                "byLanguage": {}}
        for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
            subset = [r for r in rows if r["language"] == language]
            guarded_summary[arm]["byLanguage"][metric] = round(
                100 * sum(r[arm + "GuardedEdits"] for r in subset) /
                sum(r["referenceTokens"] for r in subset), 3)
    pairwise = {}
    for a, b in (("E2Pro", "E0"), ("E3Sonnet", "E0"), ("E2Pro", "E3Sonnet")):
        wins = sum(r[a + "Edits"] < r[b + "Edits"] for r in rows)
        losses = sum(r[a + "Edits"] > r[b + "Edits"] for r in rows)
        n = wins + losses
        p = min(1.0, 2 * sum(comb(n, k) for k in range(min(wins, losses) + 1)) / 2**n) if n else 1.0
        pairwise[f"{a}_vs_{b}"] = {"win": wins, "tie": len(rows) - n, "loss": losses,
                                  "exactTwoSidedSignP": round(p, 8)}
    deadline_ms = 12000
    late = [r for r in rows if r["E2ProCorrectionMS"] > deadline_ms]
    deadline_summary = {"deadlineMS": deadline_ms, "fallbackIds": [r["id"] for r in late],
                        "totalEdits": sum(r["E0Edits"] if r["E2ProCorrectionMS"] > deadline_ms
                                          else r["E2ProGuardedEdits"] for r in rows),
                        "byLanguage": {},
                        "simulatedStopToFinalMS": timing([
                            r["simulatedStopToFinalMS"]["E0"] + min(r["E2ProCorrectionMS"], deadline_ms)
                            for r in rows])}
    for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
        subset = [r for r in rows if r["language"] == language]
        deadline_summary["byLanguage"][metric] = round(
            100 * sum(r["E0Edits"] if r["E2ProCorrectionMS"] > deadline_ms else r["E2ProGuardedEdits"]
                      for r in subset) / sum(r["referenceTokens"] for r in subset), 3)
    result = {"id": "2026-12-11-e2pro-e3sonnet-public50",
              "methodNote": "Historical FLEURS/ASCEND public v1, not Pomelo-style capture prompts. No correction prompt/model selection on these 50, though this corpus was used in earlier ASR model selection. Source references are original public transcripts and may differ in segmentation/format. Invalid response falls back to Qwen. The reference-free output guard and 12-second deadline were chosen before this validation but replayed offline. Separate API calls were not an App end-to-end run.",
              "sampleCount": len(rows), "sourceCounts": dict(Counter(r["sourceDataset"] for r in rows)),
              "summary": summary, "guardedSummary": guarded_summary,
              "preselectedDeadlineReplay": deadline_summary, "pairwise": pairwise,
              "correctionMS": {arm: timing([r[arm + "CorrectionMS"] for r in rows])
                               for arm in ("E2Pro", "E3Sonnet")},
              "simulatedStopToFinalMS": {arm: timing([r["simulatedStopToFinalMS"][arm] for r in rows])
                                         for arm in ("E0", "E2Pro", "E3Sonnet")},
              "pipelineCostEstimate": {
                  "E2Pro": {"qwenCNY": round(sum(r["QwenCNY"] for r in rows), 6),
                            "correctionUSD": round(sum(r["E2ProCorrectionUSD"] for r in rows), 6)},
                  "E3Sonnet": {"qwenCNY": round(sum(r["QwenCNY"] for r in rows), 6),
                               "elevenlabsUSD": round(sum(r["ElevenLabsUSD"] for r in rows), 6),
                               "correctionUSD": round(sum(r["E3SonnetCorrectionUSD"] for r in rows), 6)}},
              "rows": rows}
    if args.manual_review:
        review = read(args.manual_review)["rows"]
        for arm in ("E2Pro", "E3Sonnet"):
            changed = {r["id"] for r, item in zip(rows, private) if item[arm] != item["qwen"]}
            if changed - set(review):
                raise ValueError(f"Unreviewed changed cases: {arm}: {sorted(changed - set(review))}")
            result.setdefault("contentReview", {})[arm] = {
                "repairIds": sorted(case for case in review if review[case][arm]["repair"]),
                "introductionIds": sorted(case for case in review if review[case][arm]["introduction"]),
                "uncertainIds": sorted(case for case in review if review[case][arm].get("uncertain")),
                "guardedIntroductionIds": sorted(
                    case for case in review if review[case][arm]["introduction"] and
                    next(r for r in rows if r["id"] == case)[arm + "GuardReason"] == "accepted")}
    args.public_output.parent.mkdir(parents=True, exist_ok=True)
    args.private_output.parent.mkdir(parents=True, exist_ok=True)
    args.public_output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    args.private_output.write_text(json.dumps(private, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({k: result[k] for k in ("summary", "guardedSummary", "preselectedDeadlineReplay", "pairwise", "correctionMS", "pipelineCostEstimate")},
                     ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
