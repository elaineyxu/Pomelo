#!/usr/bin/env python3
"""Quantify post-output reference ambiguities without changing the frozen score."""

from hashlib import sha256
import importlib.util
import itertools
import json
from math import comb
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
RUNS = ROOT / "eval/asr/runs"
LOCAL = ROOT / "eval/asr/local/runs/2026-12-12-correction-acceptance50"


def load(name):
    path = Path(__file__).with_name(name)
    spec = importlib.util.spec_from_file_location(path.stem.replace("-", "_"), path)
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


score = load("asr-correction-score.py")


def read(path):
    return json.loads(path.read_text())


def paired(rows, left, right):
    speech = [r for r in rows if r["language"] != "silence"]
    win = sum(r[left+"Edits"] < r[right+"Edits"] for r in speech)
    loss = sum(r[left+"Edits"] > r[right+"Edits"] for r in speech)
    n = win + loss
    p = min(1, 2 * sum(comb(n, k) for k in range(min(win, loss)+1)) / 2**n) if n else 1
    return {"win": win, "tie": len(speech)-n, "loss": loss, "signP": round(p, 9)}


def main():
    original = read(RUNS / "2026-12-12-correction-acceptance50-results.json")
    review = read(RUNS / "2026-12-12-correction-acceptance50-reference-review.json")
    frozen = LOCAL / "references.json"
    if sha256(frozen.read_bytes()).hexdigest() != review["preserveOriginalReferenceSHA256"]:
        raise ValueError("Original reference freeze changed")
    references = {r["id"]: r["reference"] for r in read(frozen)}
    transcripts = {r["id"]: r for r in read(LOCAL / "comparison-private.json")}
    alternatives = {r["id"]: r for r in review["items"]}
    if set(alternatives) != {"A-ZH-03", "A-ZH-14", "A-MIX-04", "A-MIX-15"}:
        raise ValueError("Review scope changed")
    scenarios = []
    for zh03_alt, zh14_alt, mix04_alt in itertools.product((False, True), repeat=3):
        flags = {"A-ZH-03": zh03_alt, "A-ZH-14": zh14_alt,
                 "A-MIX-04": mix04_alt, "A-MIX-15": True}
        rows = [dict(r) for r in original["rows"]]
        for row in rows:
            ident = row["id"]
            if ident not in flags or not flags[ident]:
                continue
            item = alternatives[ident]
            old = item["script"]
            new = item["alternative"]
            if references[ident].count(old) != 1:
                raise ValueError(f"Reference substitution not unique: {ident}")
            changed_reference = references[ident].replace(old, new)
            variants = [changed_reference, transcripts[ident]["qwen"],
                        transcripts[ident]["E2V4"], transcripts[ident]["E3Guard"]]
            normalized = score.simplify(variants)
            reference_tokens = score.tokens(normalized[0], row["language"])
            row["referenceTokens"] = len(reference_tokens)
            for name, hypothesis in zip(("E0", "E2V4", "E3Guard"), normalized[1:]):
                row[name+"Edits"] = score.edits(reference_tokens,
                                                score.tokens(hypothesis, row["language"]))
        rates = {}
        for name in ("E0", "E2V4", "E3Guard"):
            rates[name] = {language: round(100*sum(r[name+"Edits"] for r in rows if r["language"] == language) /
                                          sum(r["referenceTokens"] for r in rows if r["language"] == language), 3)
                           for language in ("zh", "en", "mixed")}
        scenarios.append({"referenceAlternatives": flags, "ratesPercent": rates,
                          "totalEdits": {name: sum(r[name+"Edits"] for r in rows)
                                         for name in ("E0", "E2V4", "E3Guard")},
                          "paired": {"E2vsE0": paired(rows, "E2V4", "E0"),
                                     "E3vsE0": paired(rows, "E3Guard", "E0"),
                                     "E2vsE3": paired(rows, "E2V4", "E3Guard")}})
    output = {"id": "2026-12-12-correction-acceptance50-reference-sensitivity",
              "method": "Post-output sensitivity, not a revised blinded benchmark. A-MIX-15 but is user-confirmed; A-MIX-04 reports is tentative; A-ZH-03 and A-ZH-14 remain unresolved. Original frozen report remains intact.",
              "scenarios": scenarios}
    target = RUNS / "2026-12-12-correction-acceptance50-reference-sensitivity.json"
    target.write_text(json.dumps(output, ensure_ascii=False, indent=2)+"\n")
    for scenario in scenarios:
        f = scenario["referenceAlternatives"]
        print("03",int(f["A-ZH-03"]),"14",int(f["A-ZH-14"]),"04",int(f["A-MIX-04"]),
              "edits",scenario["totalEdits"],"E2/E3",scenario["paired"]["E2vsE3"])


if __name__ == "__main__":
    main()
