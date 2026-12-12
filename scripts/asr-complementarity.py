#!/usr/bin/env python3
"""Compare existing dictionary-off ASR finals entirely offline."""

import argparse
from collections import Counter
from hashlib import sha256
from itertools import combinations
import json
from pathlib import Path
import re

MODELS = ("qwen", "elevenlabs", "soniox")
LANGUAGES = {"zh": "CER", "en": "WER", "mixed": "MER"}


def read_json(path):
    return json.loads(path.read_text())


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def analyze(dataset, run):
    reference = dataset / "reference-draft.json"
    checksum_file = dataset / "pcm.sha256"
    samples = read_json(reference)["samples"]
    checksums = dict(line.split(maxsplit=1)[::-1]
                     for line in checksum_file.read_text().splitlines())
    scored = {model: {row["id"]: row for row in rows}
              for model, rows in read_json(run / "private-summary.json")["rows"].items()}
    labels = {}
    for line in (run / "bad-cases-dictionary-off.md").read_text().splitlines():
        fields = line.split(" | ")
        if re.match(r"^\| [HP]-", line) and len(fields) >= 6:
            case = fields[0][2:]
            labels[case] = dict(zip(MODELS, [[] for _ in MODELS]))
            for model, tags in re.findall(r"\*\*(千问|ElevenLabs|Soniox)\*\* ([^<|]+)", fields[-1]):
                key = dict(zip(("千问", "ElevenLabs", "Soniox"), MODELS))[model]
                labels[case][key] = tags.strip().split("、")

    ids = {sample["id"] for sample in samples}
    if len(samples) != 100 or len(ids) != 100:
        raise ValueError("Expected 100 distinct samples")
    for model in MODELS:
        if set(scored[model]) != ids or {p.stem for p in (run / model).glob("*.json")} != ids:
            raise ValueError(f"Incomplete finals for {model}")

    output = []
    for sample in samples:
        case = sample["id"]
        pcm = sample["pcm"]
        pcm_hash = digest(dataset / pcm)
        if pcm_hash != checksums[pcm]:
            raise ValueError(f"Audio checksum mismatch: {case}")
        results = {}
        denominators = set()
        for model in MODELS:
            row = scored[model][case]
            raw = read_json(run / model / f"{case}.json")
            if (raw["id"] != case or raw["audioSHA256"] != pcm_hash or raw.get("error")
                    or any(raw[k] != row[k] for k in ("text", "normalizedText", "audioSHA256"))):
                raise ValueError(f"Result mismatch: {model}/{case}")
            tags = labels.get(case, {}).get(model, [])
            edits = row.get("edits", int(bool(raw["text"].strip())))
            denominators.add(row.get("referenceTokens", 0))
            results[model] = {"edits": edits, "tags": tags,
                              "formatOnly": set(tags) == {"等义格式"},
                              "stopToFinalMS": raw.get("stopToFinalMS")}
        if len(denominators) != 1:
            raise ValueError(f"Unequal denominators: {case}")
        pairs = {}
        for first, second in combinations(MODELS, 2):
            a, b = results[first]["edits"], results[second]["edits"]
            pairs[f"{first}+{second}"] = "win" if a < b else "loss" if a > b else "tie"
        output.append({"id": case, "source": sample["source"], "language": sample["language"],
                       "durationSeconds": sample["durationSeconds"],
                       "referenceTokens": denominators.pop(), "models": results, "pairs": pairs})
    return {"referenceSHA256": digest(reference), "pcmManifestSHA256": digest(checksum_file),
            "scoresSHA256": digest(run / "private-summary.json"),
            "badCasesSHA256": digest(run / "bad-cases-dictionary-off.md"),
            "all": aggregate(output),
            "bySource": {source: aggregate([r for r in output if r["source"] == source])
                         for source in sorted({r["source"] for r in output})},
            "rows": output}


def aggregate(rows):
    speech = [r for r in rows if r["language"] in LANGUAGES]
    overlap = Counter()
    content_overlap = Counter()
    for row in speech:
        for counts, ignore_format in ((overlap, False), (content_overlap, True)):
            failed = [m for m in MODELS if row["models"][m]["edits"]
                      and not (ignore_format and row["models"][m]["formatOnly"])]
            counts["+".join(failed) or "none"] += 1
    groups = [(m,) for m in MODELS] + [(MODELS[0], m) for m in MODELS[1:]]
    metrics = {}
    for lang, metric in LANGUAGES.items():
        subset = [r for r in speech if r["language"] == lang]
        denominator = sum(r["referenceTokens"] for r in subset)
        if denominator:
            metrics[metric] = {"+".join(group): round(100 * sum(
                min(r["models"][m]["edits"] for m in group) for r in subset
            ) / denominator, 4) for group in groups}
    return {
        "speech": len(speech), "scoredErrorOverlap": overlap,
        "overlapExcludingFormatOnly": content_overlap, "microErrorPercent": metrics,
        "speechWinTieLoss": {pair: Counter(r["pairs"][pair] for r in speech)
                             for pair in rows[0]["pairs"]},
        "noTargetSpeechNonempty": {m: sum(bool(r["models"][m]["edits"])
                                         for r in rows if r["language"] == "silence")
                                   for m in MODELS},
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dataset", type=Path)
    parser.add_argument("run", type=Path)
    args = parser.parse_args()
    print(json.dumps(analyze(args.dataset, args.run), ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
