#!/usr/bin/env python3
"""Score frozen E3 cross-model responses against the existing v2 references offline."""

from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
from runpy import run_path
import sys


config_path, full_config_path, full_scored_path, v2_run, response_dir, output_path = map(Path, sys.argv[1:])
config = json.loads(config_path.read_text())
full = json.loads(full_scored_path.read_text())
if sha256(full_config_path.read_bytes()).hexdigest() != config["sourceCorrectionConfigSHA256"]:
    raise ValueError("Full correction source changed")
config_hash = sha256(config_path.read_bytes()).hexdigest()
for file, field in (("case-manifest.json", "v2ManifestSHA256"),
                    ("scored-transcripts.json", "v2TranscriptsSHA256")):
    if sha256((v2_run / file).read_bytes()).hexdigest() != config[field]:
        raise ValueError(f"v2 source changed: {file}")
audio_hash = {row["id"]: row["audioSHA256"] for row in json.loads((v2_run / "case-manifest.json").read_text())}
helper = run_path(str(Path(__file__).with_name("asr-correction-score.py")))
tokens, edits, simplify = helper["tokens"], helper["edits"], helper["simplify"]
ids = [case for cases in config["sampleGroups"].values() for case in cases]
group = {case: name for name, cases in config["sampleGroups"].items() for case in cases}
baseline = {row["id"]: row for row in full["rows"]}
raw = {}
for case in ids:
    for model in config["models"]:
        key = (case, model["model"])
        record = json.loads((response_dir / model["model"] / f"{case}.json").read_text())
        if (record.get("configSHA256") != config_hash or record.get("id") != case or
                record.get("model") != model["model"] or
                record.get("audioSHA256") != audio_hash[case] or
                record.get("finishReason") not in ("completed", "end_turn", "stop", "length") or
                not isinstance(record.get("text"), str)):
            raise ValueError(f"Invalid or incomplete response: {key}")
        raw[key] = record
normalized = iter(simplify([raw[(case, model["model"])]["text"] for case in ids for model in config["models"]]))
rows = []
for case in ids:
    original = baseline[case]
    lang = original["language"]
    ref = tokens(original["reference"], lang)
    result = {"id": case, "group": group[case], "language": lang,
              "reference": original["reference"], "qwen": original["arms"]["E0"]["text"],
              "elevenlabs": original["alternativeTranscript"],
              "baselineEdits": original["arms"]["E0"]["edits"],
              "gemini": {"text": original["arms"]["E3-elevenlabs"]["text"],
                         "edits": original["arms"]["E3-elevenlabs"]["edits"],
                         "correctionMS": original["arms"]["E3-elevenlabs"]["correctionMS"],
                         "correctionUSD": original["arms"]["E3-elevenlabs"]["correctionUSD"]},
              "models": {}}
    for model in config["models"]:
        item = raw[(case, model["model"])]
        provider = model["provider"]
        usage = item["usage"]
        inp = usage.get("input_tokens", usage.get("prompt_tokens", 0))
        out = usage.get("output_tokens", usage.get("completion_tokens", 0))
        normalized_text = next(normalized)
        rate_cost = round((inp * model["inputUSDPerMillion"] +
                           out * model["outputUSDPerMillion"]) / 1_000_000, 9)
        returned_cost = usage.get("cost") if provider == "openrouter" else None
        result["models"][model["model"]] = {"text": item["text"],
            "normalizedText": normalized_text, "edits": edits(ref, tokens(normalized_text, lang)),
            "correctionMS": item["correctionMS"], "finishReason": item["finishReason"],
            "inputTokens": inp, "outputTokens": out,
            "rateEstimatedCorrectionUSD": rate_cost,
            "correctionUSD": round(returned_cost, 9) if isinstance(returned_cost, (int, float)) else rate_cost}
    rows.append(result)
summary = {}
for name in ("E0", "gemini", *(m["model"] for m in config["models"])):
    def data(row):
        if name == "E0":
            return {"edits": row["baselineEdits"], "correctionMS": 0, "correctionUSD": 0,
                    "text": row["qwen"]}
        return row["gemini"] if name == "gemini" else row["models"][name]
    speech = [r for r in rows if r["language"] != "silence"]
    summary[name] = {"byLanguage": {},
        "versusE0": dict(Counter("win" if data(r)["edits"] < r["baselineEdits"] else
                                  "loss" if data(r)["edits"] > r["baselineEdits"] else "tie"
                                  for r in speech)),
        "noTargetNonempty": [r["id"] for r in rows if r["language"] == "silence" and data(r)["text"].strip()],
        "correctionUSD": round(sum(data(r)["correctionUSD"] for r in rows), 8),
        "correctionMS": helper["percentiles"]([data(r)["correctionMS"] for r in rows])}
    for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
        subset = [r for r in rows if r["language"] == language]
        denominator = sum(len(tokens(r["reference"], language)) for r in subset)
        summary[name]["byLanguage"][metric] = round(100 * sum(data(r)["edits"] for r in subset) / denominator, 3)
out = {"id": config["id"], "configSHA256": config_hash,
       "methodNote": config.get("methodNote", "24 cases deliberately enriched for Gemini failures and wins; descriptive diagnostic only. Numeric format still affects edit distance. Manual content comparison follows separately."),
       "summary": summary, "rows": rows}
output_path.write_text(json.dumps(out, ensure_ascii=False, indent=2) + "\n")
print(json.dumps(summary, ensure_ascii=False, indent=2))
