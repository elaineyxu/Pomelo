#!/usr/bin/env python3
"""Audit published v2 paired finals and calculate sample-level oracles offline."""

import argparse
from hashlib import sha256
from itertools import combinations
import json
from pathlib import Path
from runpy import run_path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("run", "original_dataset", "supplemental_input"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    helpers = run_path(str(Path(__file__).with_name("asr-complementarity.py")))
    models = helpers["MODELS"]
    files = [args.run / name for name in (
        "case-manifest.json", "scored-transcripts.json", "bad-case-tags.json")]
    samples, transcripts, bad_cases = [json.loads(path.read_text()) for path in files]
    labels = bad_cases["perSample"]
    indexes = {m: {r["id"]: r for r in transcripts[m]} for m in models}
    ids = {r["id"] for r in samples}
    if len(samples) != 100 or len(ids) != 100 or any(
        set(indexes[m]) != ids or len(transcripts[m]) != 100 for m in models
    ):
        raise ValueError("Expected 100 cases and one final per model and case")
    rows = []
    for sample in samples:
        case = sample["id"]
        cohort = sample["cohort"]
        root = args.original_dataset if cohort == "human_original" else args.supplemental_input
        audio_hash = sha256((root / sample["pcm"]).read_bytes()).hexdigest()
        results = {}
        counts = set()
        for model in models:
            source = indexes[model][case]
            if (source["audioSHA256"] != audio_hash or sample["audioSHA256"] != audio_hash
                    or source.get("error") or not isinstance(source.get("text"), str)):
                raise ValueError(f"Audio or final mismatch: {model}/{case}")
            tags = labels.get(case, {}).get(model, [])
            results[model] = {"edits": source.get("edits", int(bool(source["text"].strip()))),
                              "tags": tags, "formatOnly": set(tags) == {"等义格式"},
                              "stopToFinalMS": source.get("stopToFinalMS")}
            counts.add(source.get("referenceTokens", 0))
        if len(counts) != 1:
            raise ValueError(f"Unequal denominators: {case}")
        pairs = {}
        for first, second in combinations(models, 2):
            a, b = results[first]["edits"], results[second]["edits"]
            pairs[f"{first}+{second}"] = "win" if a < b else "loss" if a > b else "tie"
        rows.append({"id": case, "source": cohort, "language": sample["language"],
                     "referenceTokens": counts.pop(), "models": results, "pairs": pairs})
    aggregate = helpers["aggregate"]
    print(json.dumps({"inputsSHA256": {p.name: sha256(p.read_bytes()).hexdigest() for p in files},
                      "all": aggregate(rows),
                      "bySource": {source: aggregate([r for r in rows if r["source"] == source])
                                   for source in sorted({r["source"] for r in rows})},
                      "rows": rows}, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
