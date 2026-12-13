# /// script
# requires-python = ">=3.11"
# dependencies = ["deepeval==4.3.5", "jiwer==4.0.0"]
# ///
"""Run the selected ASR provider on the shared local JSON audio manifest."""

import argparse
from importlib.metadata import version
import json
import os
from pathlib import Path
import re
import statistics
import subprocess
import unicodedata

os.environ["DEEPEVAL_TELEMETRY_OPT_OUT"] = "YES"
os.environ["CONFIDENT_API_KEY"] = ""

from deepeval import evaluate
from deepeval.evaluate import AsyncConfig, DisplayConfig
from deepeval.metrics import BaseMetric
from deepeval.test_case import LLMTestCase
import jiwer


def tokens(text, language):
    text = unicodedata.normalize("NFKC", text).casefold()
    if language == "en":
        return re.findall(r"[a-z0-9]+(?:'[a-z0-9]+)?", text)
    found = re.findall(r"[\u3400-\u9fff]|[a-z0-9]+(?:'[a-z0-9]+)?", text)
    if language == "zh":
        return [char for word in found for char in word]
    return found


def contains_span(text, spelling, language):
    transcript = tokens(text, language)
    span = tokens(spelling, language)
    return bool(span) and any(
        transcript[start:start + len(span)] == span for start in range(len(transcript) - len(span) + 1)
    )


class TranscriptScore(BaseMetric):
    """Use deterministic token alignment and keep the raw error counts."""

    def __init__(self, language):
        self.language = language
        self.threshold = 0.0
        self.async_mode = False

    def measure(self, test_case, *args, **kwargs):
        ref = tokens(test_case.expected_output, self.language)
        hyp = tokens(test_case.actual_output, self.language)
        alignment = jiwer.process_words(" ".join(ref), " ".join(hyp))
        edits = alignment.substitutions + alignment.deletions + alignment.insertions
        self.score = max(0.0, 1 - edits / max(1, len(ref)))
        self.reason = json.dumps({"edits": edits, "referenceTokens": len(ref)})
        self.success = self.is_successful()
        return self.score

    async def a_measure(self, test_case, *args, **kwargs):
        return self.measure(test_case)

    def is_successful(self):
        return getattr(self, "error", None) is None and self.score >= self.threshold

    @property
    def __name__(self):
        return "ASR token agreement"


def score(records, language):
    cases = [
        LLMTestCase(input=record["id"], actual_output=record["text"], expected_output=record["reference"])
        for record in records
    ]
    outputs = evaluate(
        test_cases=cases, metrics=[TranscriptScore(language)],
        async_config=AsyncConfig(run_async=False),
        display_config=DisplayConfig(print_results=False, show_indicator=False),
    )
    for record, result in zip(records, outputs.test_results, strict=True):
        record.update(json.loads(result.metrics_data[0].reason))


def latency(records, key):
    values = sorted(record[key] for record in records if record.get(key) is not None)
    if not values:
        return None
    return {"count": len(values), "p50": statistics.median(values),
            "p95": values[(len(values) * 95 + 99) // 100 - 1]}


def paired_deltas(records):
    enabled = {record["id"]: record for record in records if record["dictionary"] == "on"}
    changes = {"improved": 0, "unchanged": 0, "regressed": 0, "unscored": 0}
    cases = []
    for off in (record for record in records if record["dictionary"] == "off"):
        on = enabled[off["id"]]
        if off["language"] == "silence":
            continue
        if "edits" not in off or "edits" not in on:
            changes["unscored"] += 1
            continue
        delta = on["edits"] - off["edits"]
        result = "regressed" if delta > 0 else "improved" if delta < 0 else "unchanged"
        changes[result] += 1
        case = {"id": off["id"], "editsOff": off["edits"], "editsOn": on["edits"],
                "keyMatchesOff": off["keyMatches"], "keyMatchesOn": on["keyMatches"]}
        if target := off.get("absentTerm"):
            case["falseTriggerOff"] = contains_span(off["text"], target, off["language"])
            case["falseTriggerOn"] = contains_span(on["text"], target, on["language"])
        cases.append(case)
    return {"counts": changes, "cases": cases}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("--replay", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--base-hotword", action="append", default=[],
                        help="Preset hotword shared by both conditions; repeat for each word")
    args = parser.parse_args()
    os.umask(0o077)
    args.manifest = args.manifest.resolve()
    args.replay = args.replay.resolve()
    args.output = args.output.resolve()
    args.output.parent.mkdir(parents=True, exist_ok=True)
    os.chdir(args.output.parent)  # Keep DeepEval's local run artifacts with the report.
    manifest = json.loads(args.manifest.read_text())
    results = []
    for mode in ("off", "on"):
        for case in manifest:
            audio = args.manifest.parent / case["pcm"]
            command = [str(args.replay), str(audio), *args.base_hotword]
            if mode == "on":
                command.extend(case.get("hotwords", []))
            try:
                replay = subprocess.run(command, check=True, capture_output=True, text=True, timeout=60)
                result = json.loads(replay.stdout)
            except subprocess.TimeoutExpired:
                result = {"error": "replay timeout"}
            except subprocess.CalledProcessError as error:
                result = {"error": f"replay exit {error.returncode}"}
            record = {**case, **result, "dictionary": mode}
            if "error" not in record and "text" in record:
                record["keyMatches"] = sum(
                    any(contains_span(record["text"], spelling, case["language"]) for spelling in alternatives)
                    for alternatives in case.get("keySpans", [])
                )
            results.append(record)

    groups = {}
    for mode in ("off", "on"):
        for language in ("zh", "en", "mixed", "silence"):
            group = [r for r in results if r["dictionary"] == mode and r["language"] == language]
            if not group:
                continue
            completed = [r for r in group if not r.get("error") and "text" in r]
            summary = {
                "samples": len(group), "failed": len(group) - len(completed),
                "firstPartialMS": latency(group, "firstPartialMS"),
                "stopToFinalMS": latency(group, "stopToFinalMS"),
            }
            if language == "silence":
                summary["falseSpeech"] = sum(bool(r["text"].strip()) for r in completed)
            elif completed:
                score(completed, language)
                edits = sum(r["edits"] for r in completed)
                ref = sum(r["referenceTokens"] for r in completed)
                summary["tokenErrorRate"] = edits / ref if ref else None
                summary["keyMatches"] = sum(r["keyMatches"] for r in completed)
                summary["keyTotal"] = sum(len(r.get("keySpans", [])) for r in group)
            groups[f"{mode}/{language}"] = summary

    metadata = {"provider": os.environ.get("POMELO_ASR_PROVIDER", "volcengine"), "deepeval": version("deepeval"), "jiwer": version("jiwer")}
    metadata["baseHotwords"] = args.base_hotword
    args.output.write_text(json.dumps(
        {"run": metadata, "groups": groups, "paired": paired_deltas(results), "cases": results},
        indent=2, ensure_ascii=False
    ) + "\n")


if __name__ == "__main__":
    main()
