#!/usr/bin/env python3
"""Score a private paired correction run using the established ASR tokenizer."""

import argparse
from collections import Counter
from difflib import SequenceMatcher
from hashlib import sha256
import json
import math
from pathlib import Path
import re
import statistics
import subprocess
import unicodedata

TOKEN = re.compile(r"[\u3400-\u9fff]|[a-z0-9]+(?:'[a-z0-9]+)?")


def tokens(text, language):
    words = TOKEN.findall(unicodedata.normalize("NFKC", text).casefold().replace("’", "'"))
    return list("".join(words)) if language == "zh" else words


def edits(reference, hypothesis):
    previous = list(range(len(hypothesis) + 1))
    for i, expected in enumerate(reference, 1):
        current = [i]
        for j, actual in enumerate(hypothesis, 1):
            current.append(min(current[-1] + 1, previous[j] + 1,
                               previous[j - 1] + (expected != actual)))
        previous = current
    return previous[-1]


def spans(reference, hypothesis):
    return {(i, j, tuple(hypothesis[k:l])) for op, i, j, k, l in
            SequenceMatcher(None, reference, hypothesis, autojunk=False).get_opcodes()
            if op != "equal"}


def percentiles(values):
    ranked = sorted(v for v in values if v is not None)
    if not ranked:
        return None
    return {"p50": round(statistics.median(ranked), 1),
            "p95": ranked[math.ceil(len(ranked) * .95) - 1]}


def summarize(rows):
    success = [r for r in rows if r["edits"] is not None]
    speech = [r for r in success if r["language"] != "silence"]
    errors = sum(r["baselineErrorSpans"] for r in speech)
    return {
        "successful": len(success), "attempted": len(rows),
        "errorPercent": {metric: round(100 * sum(r["edits"] for r in group)
                                       / sum(r["referenceTokens"] for r in group), 2)
                         for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER"))
                         if (group := [r for r in speech if r["language"] == language])},
        "edits": sum(r["edits"] for r in speech),
        "winTieLoss": dict(Counter(r["versusE0"] for r in speech)),
        "repairedAlignmentSpans": sum(r["repairedAlignmentSpans"] for r in speech),
        "baselineErrorSpans": errors,
        "newSpanSpeechSamples": sum(bool(r["introducedAlignmentSpans"]) for r in speech),
        "speechSamples": len(speech),
        "newSpanCleanSpeechSamples": sum(bool(r["introducedAlignmentSpans"])
                                         for r in speech if r["baselineEdits"] == 0),
        "cleanSpeechSamples": sum(r["baselineEdits"] == 0 for r in speech),
        "noTargetNonempty": [r["id"] for r in success if r["language"] == "silence" and r["rawNonempty"]],
        "noTargetSamples": sum(r["language"] == "silence" for r in success),
        "correctionMS": percentiles([r["correctionMS"] for r in rows]),
        "simulatedStopToFinalMS": percentiles([r["simulatedStopToFinalMS"] for r in success]),
        "simulatedCaptureToFinalMS": percentiles([r["simulatedCaptureToFinalMS"] for r in success]),
        "correctionUSD": round(sum(r["correctionUSD"] or 0 for r in rows), 8),
        "baselineCNY": round(sum(r["baselineCNY"] for r in rows), 8),
        "simulatedSecondASRUSD": round(sum(r["simulatedSecondASRUSD"] for r in rows), 8),
    }


def simplify(texts):
    code = """
import Foundation
let data = FileHandle.standardInput.readDataToEndOfFile()
let texts = try JSONDecoder().decode([String].self, from: data)
let output = texts.map { $0.applyingTransform(.init("Traditional-Simplified"), reverse: false) ?? $0 }
FileHandle.standardOutput.write(try JSONEncoder().encode(output))
"""
    result = subprocess.run(["swift", "-e", code], input=json.dumps(texts),
                            capture_output=True, text=True, check=True)
    return json.loads(result.stdout)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("config", "dataset", "baseline", "responses"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--split", choices=("dev", "heldOut"), action="append")
    args = parser.parse_args()

    def read(path):
        return json.loads(path.read_text())

    config = read(args.config)
    config_hash = sha256(args.config.read_bytes()).hexdigest()
    samples = {r["id"]: r for r in read(args.dataset / "reference-draft.json")["samples"]}
    historical = {r["id"]: r for r in read(args.baseline / "private-summary.json")["rows"]["qwen"]}
    output = {}
    private = []
    arms = tuple(config.get("armsToRun", ("E1", "E2", "E3")))
    for split in args.split or ("dev", "heldOut"):
        raw = {(case, arm): read(args.responses / split / f"{case}-{arm}.json")
               for case in config[split] for arm in arms}
        if any(record.get("configSHA256") != config_hash for record in raw.values()):
            raise ValueError(f"Configuration mismatch in {split}")
        normalized = dict(zip(raw, simplify([r.get("text") or "" for r in raw.values()])))
        rows = []
        for case in config[split]:
            sample = samples[case]
            primary = historical[case]
            alternate = read(args.baseline / config["alternative"] / f"{case}.json")
            language = sample["language"]
            reference = tokens(sample["reference"], language)
            initial = tokens(primary["normalizedText"], language)
            baseline_edits = edits(reference, initial)
            if baseline_edits != primary.get("edits", 0):
                raise ValueError(f"Baseline scoring mismatch for {case}")
            baseline_spans = spans(reference, initial)
            for arm in ("E0", *arms):
                record = raw.get((case, arm), {"text": primary["text"], "correctionMS": 0})
                text = record.get("text")
                corrected = tokens(normalized.get((case, arm), primary["normalizedText"]), language)
                current = spans(reference, corrected) if text is not None else baseline_spans
                count = edits(reference, corrected) if text is not None else None
                usage = record.get("response", {}).get("usage", {})
                if "usage" in record:
                    google_usage = record["usage"]
                    usage = {"cost": round((google_usage.get("promptTokenCount", 0) * .30 +
                                            (google_usage.get("candidatesTokenCount", 0) +
                                             google_usage.get("thoughtsTokenCount", 0)) * 2.50) / 1_000_000, 9),
                             "google": google_usage}
                correction_ms = record["correctionMS"]
                stop_ms = primary.get("stopToFinalMS")
                if arm == "E3" and stop_ms is not None and alternate.get("stopToFinalMS") is not None:
                    stop_ms = max(stop_ms, alternate["stopToFinalMS"])
                rows.append({
                    "id": case, "arm": arm, "language": language, "edits": count,
                    "versusE0": None if count is None else (
                        "win" if count < baseline_edits else "loss" if count > baseline_edits else "tie"),
                    "baselineEdits": baseline_edits, "referenceTokens": len(reference),
                    "baselineErrorSpans": len(baseline_spans),
                    "repairedAlignmentSpans": sum(not any(
                        a <= j and i <= b for a, b, _ in current) for i, j, _ in baseline_spans),
                    "introducedAlignmentSpans": len(current - baseline_spans),
                    "rawNonempty": bool(text), "correctionMS": correction_ms,
                    "simulatedStopToFinalMS": round(stop_ms + correction_ms, 1) if stop_ms is not None else None,
                    "simulatedCaptureToFinalMS": round(sample["durationSeconds"] * 1000 + stop_ms + correction_ms, 1)
                    if stop_ms is not None else None,
                    "finishReason": record.get("finishReason") or next((c.get("finish_reason") for c in
                                          record.get("response", {}).get("choices", [])), None),
                    "correctionUSD": usage.get("cost", 0 if arm == "E0" else None),
                    "baselineCNY": round(sample["durationSeconds"] * 2.376 / 3600, 8),
                    "simulatedSecondASRUSD": round(sample["durationSeconds"] * config.get("alternativeHourlyUSD", .22) / 3600, 8)
                    if arm == "E3" else 0,
                })
                private.append({"split": split, "id": case, "arm": arm,
                                "reference": sample["reference"], "primary": primary["text"],
                                "alternative": alternate["text"] if arm == "E3" else None,
                                "text": text, "usage": usage})
        output[split] = {"rows": rows, "summary": {
            arm: summarize([r for r in rows if r["arm"] == arm]) for arm in ("E0", *arms)}}

    (args.responses / "bad-case-comparison.json").write_text(json.dumps(private, ensure_ascii=False, indent=2))
    print(json.dumps(output, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
