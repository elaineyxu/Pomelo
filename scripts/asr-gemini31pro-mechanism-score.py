#!/usr/bin/env python3
"""Score frozen Gemini Pro E1/E2/E3/E5 on the same 20-case development set."""

import argparse
from collections import Counter
from hashlib import sha256
import json
import math
from pathlib import Path
from runpy import run_path
import statistics


ARMS = ("E1", "E2", "E3-elevenlabs", "E5-audio-elevenlabs")


def read(path):
    return json.loads(path.read_text())


def percentile(values, p):
    values = sorted(values)
    return values[max(0, math.ceil(len(values) * p) - 1)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("audio_config", "audio_responses", "text_config", "text_responses",
                 "combined_config", "combined_responses", "full_scored", "sonnet_scored",
                 "public_output", "private_output"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    configs = {"E2": (read(args.audio_config), args.audio_config, args.audio_responses),
               "E1": (read(args.text_config), args.text_config, args.text_responses),
               "E3-elevenlabs": (read(args.text_config), args.text_config, args.text_responses),
               "E5-audio-elevenlabs": (read(args.combined_config), args.combined_config, args.combined_responses)}
    ids = configs["E2"][0]["sampleIds"]
    if any(config["sampleIds"] != ids for config, _, _ in configs.values()):
        raise ValueError("Mechanism sample sets differ")
    fixed = configs["E2"][0]
    if any((config["model"], config["prompt"], config["generationConfig"],
            config["v2ManifestSHA256"], config["v2TranscriptsSHA256"]) !=
           (fixed["model"], fixed["prompt"], fixed["generationConfig"],
            fixed["v2ManifestSHA256"], fixed["v2TranscriptsSHA256"])
           for config, _, _ in configs.values()):
        raise ValueError("Mechanism control variables differ")
    full = {r["id"]: r for r in read(args.full_scored)["rows"]}
    sonnet = {r["id"]: r for r in read(args.sonnet_scored)["rows"]}
    raw = {}
    for case in ids:
        for arm in ARMS:
            config, path, directory = configs[arm]
            record = read(directory / arm / f"{case}.json")
            if (record.get("id") != case or record.get("arm") != arm or
                    record.get("configSHA256") != sha256(path.read_bytes()).hexdigest()):
                raise ValueError(f"Response mismatch: {case}/{arm}")
            raw[case, arm] = record
    helper = run_path(str(Path(__file__).with_name("asr-correction-score.py")))
    tokens, edits, simplify = helper["tokens"], helper["edits"], helper["simplify"]
    normalized = iter(simplify([raw[case, arm].get("text") or "" for case in ids for arm in ARMS]))
    rows, private = [], []
    for case in ids:
        old = full[case]
        reference = tokens(old["reference"], old["language"])
        arms = {"E0": {"edits": old["arms"]["E0"]["edits"], "correctionMS": 0, "costUSD": 0},
                "E3-Sonnet": {"edits": sonnet[case]["models"]["claude-sonnet-5-5"]["edits"],
                              "correctionMS": sonnet[case]["models"]["claude-sonnet-5-5"]["correctionMS"],
                              "costUSD": sonnet[case]["models"]["claude-sonnet-5-5"]["correctionUSD"]}}
        texts = {"reference": old["reference"], "E0": old["arms"]["E0"]["text"],
                 "elevenlabs": old["alternativeTranscript"]}
        for arm in ARMS:
            record = raw[case, arm]
            norm = next(normalized)
            valid = record.get("finishReason") == "STOP" and bool(norm.strip())
            usage = record.get("usage", {})
            prices = configs[arm][0]["pricePerMillionUSD"]
            cost = (usage.get("promptTokenCount", 0) * prices["input"] +
                    (usage.get("candidatesTokenCount", 0) + usage.get("thoughtsTokenCount", 0)) *
                    prices["outputIncludingThinking"]) / 1_000_000
            arms[arm] = {"edits": edits(reference, tokens(norm, old["language"])) if valid else arms["E0"]["edits"],
                         "correctionMS": record["correctionMS"], "costUSD": round(cost, 9), "valid": valid}
            texts[arm] = record.get("text")
        rows.append({"id": case, "language": old["language"], "referenceTokens": old["referenceTokens"],
                     "arms": arms})
        private.append({"id": case, **texts})
    summary = {}
    for arm in ("E0", *ARMS, "E3-Sonnet"):
        by_language = {}
        for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
            subset = [r for r in rows if r["language"] == language]
            denominator = sum(r["referenceTokens"] for r in subset)
            by_language[metric] = round(100 * sum(r["arms"][arm]["edits"] for r in subset) / denominator, 3) if denominator else None
        times = [r["arms"][arm]["correctionMS"] for r in rows]
        summary[arm] = {"byLanguage": by_language,
                        "totalEdits": sum(r["arms"][arm]["edits"] for r in rows),
                        "versusE0": dict(Counter("win" if r["arms"][arm]["edits"] < r["arms"]["E0"]["edits"] else
                                                 "loss" if r["arms"][arm]["edits"] > r["arms"]["E0"]["edits"] else "tie"
                                                 for r in rows)),
                        "correctionMS": {"p50": round(statistics.median(times), 1),
                                         "p95": round(percentile(times, .95), 1)},
                        "correctionUSD": round(sum(r["arms"][arm]["costUSD"] for r in rows), 8),
                        "validResponses": sum(r["arms"][arm].get("valid", True) for r in rows)}
    result = {"id": "2026-12-10-gemini31pro-mechanism-dev20",
              "configSHA256": {arm: sha256(configs[arm][1].read_bytes()).hexdigest() for arm in ARMS},
              "methodNote": "Selected 20-case development set. All Gemini Pro arms share the same model, prompt and generation settings; inputs vary as E1 Qwen text, E2 Qwen+audio, E3 Qwen+ElevenLabs, E5 all three. E3 Sonnet is a different-model comparison. Automatic edits include format differences; manual content review follows. Costs exclude ASR.",
              "summary": summary,
              "rows": [{"id": r["id"], "language": r["language"],
                        "edits": {a: v["edits"] for a, v in r["arms"].items()},
                        "correctionMS": {a: v["correctionMS"] for a, v in r["arms"].items()},
                        "correctionUSD": {a: v["costUSD"] for a, v in r["arms"].items()}} for r in rows]}
    args.public_output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    args.private_output.write_text(json.dumps(private, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps(summary, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
