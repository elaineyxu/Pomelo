#!/usr/bin/env python3
"""Score a selected Gemini audio-aware correction screen with saved E0/E2/E3 results."""

import argparse
from collections import Counter
from hashlib import sha256
import json
import math
from pathlib import Path
from runpy import run_path
import statistics


def read(path):
    return json.loads(path.read_text())


def percentile(values, p):
    values = sorted(values)
    return values[max(0, math.ceil(len(values) * p) - 1)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("config", "responses", "full_scored", "sonnet_scored", "public_output", "private_output"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--sonnet-diagnostic-scored", type=Path, action="append", default=[])
    parser.add_argument("--old-content-review", type=Path)
    parser.add_argument("--manual-review", type=Path)
    parser.add_argument("--retry-config", type=Path)
    parser.add_argument("--retry-responses", type=Path)
    args = parser.parse_args()
    config = read(args.config)
    config_hash = sha256(args.config.read_bytes()).hexdigest()
    full = {r["id"]: r for r in read(args.full_scored)["rows"]}
    sonnet = {r["id"]: r for r in read(args.sonnet_scored)["rows"]}
    for path in args.sonnet_diagnostic_scored:
        sonnet.update({r["id"]: r for r in read(path)["rows"]})
    old_review = {r["id"]: r for r in read(args.old_content_review)["rows"]} if args.old_content_review else None
    ids = config["sampleIds"]
    raw = [read(args.responses / "E2" / f"{case}.json") for case in ids]
    if any(r.get("configSHA256") != config_hash or r.get("id") != case for r, case in zip(raw, ids)):
        raise ValueError("Response set or config mismatch")
    retries = {}
    if bool(args.retry_config) != bool(args.retry_responses):
        raise ValueError("Retry config and response directory must be supplied together")
    if args.retry_config:
        retry_config = read(args.retry_config)
        if (not set(retry_config["sampleIds"]) <= set(ids) or
                any(retry_config[field] != config[field] for field in
                    ("model", "prompt", "v2ManifestSHA256", "v2TranscriptsSHA256")) or
                any(retry_config["generationConfig"].get(field) != config["generationConfig"].get(field)
                    for field in ("temperature", "thinkingConfig")) or
                retry_config["generationConfig"]["maxOutputTokens"] <= config["generationConfig"]["maxOutputTokens"]):
            raise ValueError("Retry changed more than output-token limit or used another sample")
        retry_hash = sha256(args.retry_config.read_bytes()).hexdigest()
        for case in retry_config["sampleIds"]:
            record = read(args.retry_responses / "E2" / f"{case}.json")
            if record.get("configSHA256") != retry_hash or record.get("id") != case:
                raise ValueError(f"Retry response mismatch: {case}")
            retries[case] = record
    helper = run_path(str(Path(__file__).with_name("asr-correction-score.py")))
    tokens, edits, simplify = helper["tokens"], helper["edits"], helper["simplify"]
    effective = []
    for case, response in zip(ids, raw):
        retry = retries.get(case)
        if retry and response.get("finishReason") == "STOP":
            raise ValueError(f"Retry on already complete response: {case}")
        effective.append(retry if retry and retry.get("finishReason") == "STOP" else response)
    normalized = simplify([r.get("text") or "" for r in effective])
    rows, private = [], []
    for case, response, chosen, norm in zip(ids, raw, effective, normalized):
        base = full[case]
        reference = tokens(base["reference"], base["language"])
        valid = chosen.get("finishReason") == "STOP" and (bool(norm.strip()) or base["language"] == "silence")
        model_edits = edits(reference, tokens(norm, base["language"])) if valid else base["arms"]["E0"]["edits"]
        def cost_for(attempt):
            usage = attempt.get("usage", {})
            return (usage.get("promptTokenCount", 0) * config["pricePerMillionUSD"]["input"] +
                    (usage.get("candidatesTokenCount", 0) + usage.get("thoughtsTokenCount", 0)) *
                    config["pricePerMillionUSD"]["outputIncludingThinking"]) / 1_000_000
        cost = cost_for(response) + (cost_for(retries[case]) if case in retries else 0)
        duration = response["correctionMS"] + (retries[case]["correctionMS"] if case in retries else 0)
        rows.append({"id": case, "language": base["language"], "referenceTokens": base["referenceTokens"],
                     "E0Edits": base["arms"]["E0"]["edits"],
                     "E2FlashLiteEdits": base["arms"]["E2"]["edits"],
                     "E3SonnetEdits": sonnet[case]["models"]["claude-sonnet-5-5"]["edits"],
                     "E2ProEdits": model_edits, "valid": valid,
                     "correctionMS": round(duration, 1), "correctionUSD": round(cost, 9),
                     "retried": case in retries})
        private.append({"id": case, "reference": base["reference"], "qwen": base["arms"]["E0"]["text"],
                        "elevenlabs": base["alternativeTranscript"],
                        "E2FlashLite": base["arms"]["E2"]["text"],
                        "E3Sonnet": sonnet[case]["models"]["claude-sonnet-5-5"]["text"],
                        "E2Pro": chosen.get("text"), "finishReason": chosen.get("finishReason"),
                        "attempts": [{"finishReason": attempt.get("finishReason"),
                                      "correctionMS": attempt["correctionMS"]}
                                     for attempt in (response, retries[case]) if attempt] if case in retries else
                                    [{"finishReason": response.get("finishReason"),
                                      "correctionMS": response["correctionMS"]}]})
    summary = {}
    for arm in ("E0", "E2FlashLite", "E3Sonnet", "E2Pro"):
        by_language = {}
        for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
            subset = [r for r in rows if r["language"] == language]
            denominator = sum(r["referenceTokens"] for r in subset)
            by_language[metric] = round(100 * sum(r[arm + "Edits"] for r in subset) / denominator, 3) if denominator else None
        summary[arm] = {"byLanguage": by_language,
                        "totalEdits": sum(r[arm + "Edits"] for r in rows),
                        "versusE0": dict(Counter("win" if r[arm + "Edits"] < r["E0Edits"] else
                                                 "loss" if r[arm + "Edits"] > r["E0Edits"] else "tie"
                                                 for r in rows))}
    output = {"id": config["id"], "configSHA256": config_hash,
              "retryConfigSHA256": retry_hash if retries else None,
              "methodNote": "Sample selection and analysis plan are frozen in config. Existing E0, Flash-Lite E2, and E3 Sonnet responses reused; only Pro audio-aware correction newly requested. Automatic edit metrics are descriptive and include equivalent formats. Non-STOP or empty response falls back to E0 and is counted separately; manual content review required.",
              "sampleCount": len(rows), "validResponses": sum(r["valid"] for r in rows),
              "baselineContentErrorCases": sum(old_review[case]["baselineNonFormatError"] for case in ids)
              if old_review else None,
              "summary": summary,
              "correctionMS": {"p50": round(statistics.median(r["correctionMS"] for r in rows), 1),
                               "p95": round(percentile([r["correctionMS"] for r in rows], .95), 1)},
              "totalCorrectionUSD": round(sum(r["correctionUSD"] for r in rows), 8),
              "rows": rows}
    if args.manual_review:
        manual = read(args.manual_review)["rows"]
        if not set(manual) <= set(ids):
            raise ValueError("Manual review includes another sample")
        values = list(manual.values())
        output["contentReview"] = {
            "repairCases": sum(v.get("repair", v.get("label") == "repair") for v in values),
            "introductionCases": sum(v.get("introduction", v.get("label") == "introduction") for v in values),
            "uncertainCases": sum(v.get("uncertain", v.get("label") == "uncertain") for v in values),
            "changedCasesReviewed": len(values)}
    args.public_output.write_text(json.dumps(output, ensure_ascii=False, indent=2) + "\n")
    args.private_output.write_text(json.dumps(private, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({"validResponses": output["validResponses"], "summary": summary,
                      "correctionMS": output["correctionMS"], "totalCorrectionUSD": output["totalCorrectionUSD"]},
                     ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
