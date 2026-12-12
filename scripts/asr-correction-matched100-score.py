#!/usr/bin/env python3
"""Score fresh matched-v2 Qwen→E2/v4 and Qwen+ElevenLabs→E3/guard runs."""

from collections import Counter
from hashlib import sha256
import importlib.util
import json
from math import ceil, comb
from pathlib import Path
import statistics
import time


ROOT = Path(__file__).resolve().parent.parent
E2 = ROOT / "eval/asr/local/runs/2026-12-11-qwen-e2-end-to-end"
E3 = ROOT / "eval/asr/local/runs/2026-12-11-e3-end-to-end"
RUNS = ROOT / "eval/asr/runs"


def load(filename):
    path = Path(__file__).with_name(filename)
    spec = importlib.util.spec_from_file_location(path.stem.replace("-", "_"), path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


score = load("asr-correction-score.py")
e2_guard = load("asr-correction-risk-gate-v4.py")
e3_guard = load("asr-correction-output-guard.py")


def read(path):
    return json.loads(path.read_text())


def percentile(values, fraction):
    ranked = sorted(values)
    return round(ranked[ceil(len(ranked) * fraction) - 1], 1)


def duration(values):
    return {"p50": round(statistics.median(values), 1), "p95": percentile(values, .95),
            "max": round(max(values), 1)}


def pair(rows, arm):
    speech = [r for r in rows if r["language"] != "silence"]
    wins = sum(r[arm + "Edits"] < r["E0Edits"] for r in speech)
    losses = sum(r[arm + "Edits"] > r["E0Edits"] for r in speech)
    n = wins + losses
    p = min(1.0, 2 * sum(comb(n, k) for k in range(min(wins, losses) + 1)) / 2**n) if n else 1.0
    return {"win": wins, "tie": len(speech) - n, "loss": losses,
            "exploratoryTwoSidedSignP": round(p, 9)}


def direct_pair(rows, left, right):
    speech = [r for r in rows if r["language"] != "silence"]
    wins = sum(r[left + "Edits"] < r[right + "Edits"] for r in speech)
    losses = sum(r[left + "Edits"] > r[right + "Edits"] for r in speech)
    n = wins + losses
    p = min(1.0, 2 * sum(comb(n, k) for k in range(min(wins, losses) + 1)) / 2**n) if n else 1.0
    return {"left": left, "right": right, "leftWin": wins,
            "tie": len(speech) - n, "leftLoss": losses,
            "exploratoryTwoSidedSignP": round(p, 9)}


def main():
    manifest = read(E2 / "input/case-manifest.json")
    if len(manifest) != 100 or len({r["id"] for r in manifest}) != 100:
        raise ValueError("Expected frozen 100 unique cases")
    e2_config = RUNS / "2026-12-11-qwen-e2-end-to-end-config.json"
    e2_retry_config = RUNS / "2026-12-11-qwen-e2-end-to-end-hmix15-cap-retry-config.json"
    e3_config = RUNS / "2026-12-11-e3-end-to-end-config.json"
    e2_hash = sha256(e2_config.read_bytes()).hexdigest()
    retry_hash = sha256(e2_retry_config.read_bytes()).hexdigest()
    e3_hash = sha256(e3_config.read_bytes()).hexdigest()
    e2_parameters = read(e2_config)
    if (sha256((E2 / "input/case-manifest.json").read_bytes()).hexdigest() !=
            e2_parameters["v2ManifestSHA256"] or
            sha256((E2 / "input/scored-transcripts.json").read_bytes()).hexdigest() !=
            e2_parameters["v2TranscriptsSHA256"]):
        raise ValueError("E2 assembled input mismatch")
    assembled_qwen = {r["id"]: r["text"] for r in
                      read(E2 / "input/scored-transcripts.json")["qwen"]}
    if sha256((E2 / "input/case-manifest.json").read_bytes()).hexdigest() != read(e3_config)["manifestSHA256"]:
        raise ValueError("E3 manifest mismatch")
    rows, private = [], []
    for case in manifest:
        ident = case["id"]
        qwen = read(E2 / "qwen" / f"{ident}.json")
        raw_e2 = read(E2 / "E2" / f"{ident}.json")
        eleven = read(E3 / "elevenlabs" / f"{ident}.json")
        sonnet = read(E3 / "sonnet" / f"{ident}.json")
        if any(x.get("audioSHA256") != case["audioSHA256"] for x in
               (qwen, raw_e2, eleven, sonnet)):
            raise ValueError(f"Audio hash mismatch: {ident}")
        if assembled_qwen[ident] != qwen["text"]:
            raise ValueError(f"E2 correction used a different Qwen transcript: {ident}")
        if (raw_e2.get("configSHA256") != e2_hash or sonnet.get("configSHA256") != e3_hash or
                sonnet.get("primarySHA256") != sha256(qwen["text"].encode()).hexdigest() or
                sonnet.get("alternativeSHA256") != sha256(eleven["text"].encode()).hexdigest()):
            raise ValueError(f"Correction input/config mismatch: {ident}")
        attempts = [raw_e2]
        chosen = raw_e2
        if ident == "H-MIX-15" and raw_e2.get("finishReason") == "MAX_TOKENS":
            chosen = read(E2 / "retry/E2" / f"{ident}.json")
            if chosen.get("configSHA256") != retry_hash or chosen.get("audioSHA256") != case["audioSHA256"]:
                raise ValueError("Invalid E2 retry")
            attempts.append(chosen)
        if chosen.get("finishReason") != "STOP" or sonnet.get("finishReason") != "end_turn":
            raise ValueError(f"Incomplete correction: {ident}")
        if not all(isinstance(x.get("text"), str) for x in (qwen, eleven, chosen, sonnet)):
            raise ValueError(f"Missing transcript: {ident}")
        started = time.perf_counter()
        pinyin = e2_guard.pinyin_for_pairs([(qwen["text"], chosen["text"])])
        e2_final, e2_reason, e2_rejected = e2_guard.select_final(
            qwen["text"], chosen["text"], chosen["finishReason"], pinyin)
        e2_guard_ms = (time.perf_counter() - started) * 1000
        started = time.perf_counter()
        e3_final, e3_reason = e3_guard.select_final(
            qwen["text"], eleven["text"], sonnet["text"], sonnet["finishReason"])
        e3_guard_ms = (time.perf_counter() - started) * 1000
        language = case["language"]
        reference = score.tokens(case["reference"], language)
        texts = {"E0": qwen["text"], "E2Raw": chosen["text"], "E2V4": e2_final,
                 "E3Raw": sonnet["text"], "E3Guard": e3_final}
        counts = {name + "Edits": score.edits(reference, score.tokens(text, language))
                  for name, text in texts.items()}
        e2_ms = sum(a["correctionMS"] for a in attempts)
        e2_usd = sum((2 * a.get("usage", {}).get("promptTokenCount", 0) +
                      12 * (a.get("usage", {}).get("candidatesTokenCount", 0) +
                            a.get("usage", {}).get("thoughtsTokenCount", 0))) / 1_000_000
                     for a in attempts)
        usage = sonnet.get("usage", {})
        e3_usd = (2 * usage.get("input_tokens", 0) +
                  10 * usage.get("output_tokens", 0)) / 1_000_000
        qwen_ready = qwen["stopToFinalMS"]
        eleven_ready = eleven["stopToFinalMS"]
        row = {"id": ident, "language": language, "referenceTokens": len(reference), **counts,
               "e2GuardReason": e2_reason, "e2RejectedEdits": e2_rejected,
               "e3GuardReason": e3_reason,
               "qwenStopToFinalMS": qwen_ready, "elevenLabsStopToFinalMS": eleven_ready,
               "e2CorrectionMS": e2_ms, "e3CorrectionMS": sonnet["correctionMS"],
               "e2GuardMS": round(e2_guard_ms, 3), "e3GuardMS": round(e3_guard_ms, 3),
               "e2RawSimulatedStopToFinalMS": qwen_ready + e2_ms,
               "e2SimulatedStopToFinalMS": qwen_ready + e2_ms + e2_guard_ms,
               "e3SimulatedStopToFinalMS": max(qwen_ready, eleven_ready) + sonnet["correctionMS"] + e3_guard_ms,
               "qwenCNY": case["durationSeconds"] * 2.376 / 3600,
               "elevenLabsUSD": case["durationSeconds"] * .22 / 3600,
               "e2CorrectionUSD": e2_usd, "e3CorrectionUSD": e3_usd}
        rows.append(row)
        private.append({"id": ident, "reference": case["reference"], "qwen": qwen["text"],
                        "elevenlabs": eleven["text"], "E2Raw": chosen["text"],
                        "E2V4": e2_final, "E3Raw": sonnet["text"], "E3Guard": e3_final,
                        "E2RejectedEdits": e2_rejected})
    summary = {}
    for arm in ("E0", "E2Raw", "E2V4", "E3Raw", "E3Guard"):
        summary[arm] = {"totalEdits": sum(r[arm + "Edits"] for r in rows),
                        "byLanguage": {}}
        for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
            subset = [r for r in rows if r["language"] == language]
            summary[arm]["byLanguage"][metric] = round(
                100 * sum(r[arm + "Edits"] for r in subset) /
                sum(r["referenceTokens"] for r in subset), 3)
    report = {"id": "2026-12-11-e2-e3-matched100",
              "methodNote": "All model stages were called on the same original audio hashes: fresh Qwen streaming then E2 Gemini audio; fresh ElevenLabs streaming then E3 Sonnet using the fresh Qwen+ElevenLabs text. Guards were executed on all final outputs without reference input. References entered only scoring. ASR stages were run in separate replay sessions, so stop-to-final time is a parallel-ASR simulation, not an integrated App measurement. E2 v4 was tuned on these clips; accuracy significance is exploratory. Guard processing times are Python/Swift offline measurements, not production timing.",
              "sampleCount": len(rows), "speechCount": sum(r["language"] != "silence" for r in rows),
              "summary": summary,
              "pairwiseSpeechVersusE0": {arm: pair(rows, arm) for arm in
                                         ("E2Raw", "E2V4", "E3Raw", "E3Guard")},
              "pairedE2V4VersusE3Guard": direct_pair(rows, "E2V4", "E3Guard"),
              "latencyMS": {"E0StopToFinal": duration([r["qwenStopToFinalMS"] for r in rows]),
                            "E2Correction": duration([r["e2CorrectionMS"] for r in rows]),
                            "E3Correction": duration([r["e3CorrectionMS"] for r in rows]),
                            "E2V4Guard": duration([r["e2GuardMS"] for r in rows]),
                            "E3OutputGuard": duration([r["e3GuardMS"] for r in rows]),
                            "E2RawSimulatedStopToFinal": duration([r["e2RawSimulatedStopToFinalMS"] for r in rows]),
                            "E2SimulatedStopToFinal": duration([r["e2SimulatedStopToFinalMS"] for r in rows]),
                            "E3SimulatedStopToFinal": duration([r["e3SimulatedStopToFinalMS"] for r in rows])},
              "costEstimate": {"qwenCNY": round(sum(r["qwenCNY"] for r in rows), 6),
                               "e2GeminiUSD": round(sum(r["e2CorrectionUSD"] for r in rows), 6),
                               "e3ElevenLabsUSD": round(sum(r["elevenLabsUSD"] for r in rows), 6),
                               "e3SonnetUSD": round(sum(r["e3CorrectionUSD"] for r in rows), 6)},
              "guardReasons": {"E2V4": dict(Counter(r["e2GuardReason"] for r in rows)),
                               "E3": dict(Counter(r["e3GuardReason"] for r in rows))},
              "rows": rows}
    (RUNS / "2026-12-11-e2-e3-matched100-results.json").write_text(
        json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    private_path = E3 / "comparison-private.json"
    private_path.write_text(json.dumps(private, ensure_ascii=False, indent=2) + "\n")
    by_id = {row["id"]: row for row in rows}
    comparison = [
        "# Matched v2 100 · E2/E3 text disagreements",
        "",
        "Only cases where the final E2 v4 and E3 guarded transcripts differ are listed. "
        "Full reference text is private and was used only after model calls. "
        "An edit-count win is not a content-safety label; ambiguous words require audio review.",
        "",
    ]
    for item in private:
        if item["E2V4"] == item["E3Guard"]:
            continue
        row = by_id[item["id"]]
        comparison.extend([
            f"## {item['id']} · {row['language']}", "",
            f"Automatic edits: E0 {row['E0Edits']} · E2 v4 {row['E2V4Edits']} "
            f"· E3 guard {row['E3GuardEdits']}", "",
        ])
        for label, key in (("Reference", "reference"), ("Qwen", "qwen"),
                           ("ElevenLabs", "elevenlabs"), ("Gemini raw", "E2Raw"),
                           ("E2 v4", "E2V4"), ("Sonnet raw", "E3Raw"),
                           ("E3 guard", "E3Guard")):
            comparison.extend([f"**{label}**", "", "~~~text", item[key], "~~~", ""])
    (E3 / "bad-case-comparison-private.md").write_text("\n".join(comparison) + "\n")
    print(json.dumps({k: report[k] for k in ("summary", "pairwiseSpeechVersusE0",
                                            "pairedE2V4VersusE3Guard",
                                            "latencyMS", "costEstimate", "guardReasons")},
                     ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
