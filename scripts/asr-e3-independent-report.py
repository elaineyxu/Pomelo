#!/usr/bin/env python3
"""Summarize a frozen E3 model validation without publishing private transcripts."""

import argparse
from collections import Counter
from hashlib import sha256
import json
import math
from pathlib import Path
import random
import statistics


LANGUAGES = (("zh", "CER"), ("en", "WER"), ("mixed", "MER"))
ARMS = ("E0", "E1", "E2", "E3-elevenlabs", "gpt-6.1-terra", "claude-sonnet-5-5")


def read(path):
    return json.loads(path.read_text())


def percentile(values, p):
    values = sorted(values)
    return values[max(0, math.ceil(len(values) * p) - 1)]


def sign_p(wins, losses):
    n = wins + losses
    if not n:
        return 1.0
    return min(1.0, 2 * sum(math.comb(n, i) for i in range(min(wins, losses) + 1)) / 2**n)


def bootstrap_delta(rows, arm, baseline="E0", iterations=10000):
    result = {}
    for language, metric in LANGUAGES:
        subset = [r for r in rows if r["language"] == language]
        rng = random.Random(f"independent63:{arm}:{baseline}:{language}")
        draws = []
        for _ in range(iterations):
            picked = rng.choices(subset, k=len(subset))
            numerator = sum(r["arms"][arm]["edits"] - r["arms"][baseline]["edits"] for r in picked)
            denominator = sum(r["referenceTokens"] for r in picked)
            draws.append(100 * numerator / denominator)
        result[metric] = [round(percentile(draws, .025), 3), round(percentile(draws, .975), 3)]
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("config", "scored", "full_scored", "old_content_review", "new_content_review", "output"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--challenger-config", type=Path)
    parser.add_argument("--challenger-scored", type=Path)
    parser.add_argument("--challenger-review", type=Path)
    args = parser.parse_args()
    config = read(args.config)
    scored = read(args.scored)
    full = {r["id"]: r for r in read(args.full_scored)["rows"]}
    old_review = {r["id"]: r for r in read(args.old_content_review)["rows"]}
    new_review = read(args.new_content_review)["models"]
    ids = [case for group in config["sampleGroups"].values() for case in group]
    if (len(ids) != 63 or [r["id"] for r in scored["rows"]] != ids or
            scored["configSHA256"] != sha256(args.config.read_bytes()).hexdigest()):
        raise ValueError("Frozen sample or score mismatch")
    challenger = None
    arms_to_score = ARMS
    if any((args.challenger_config, args.challenger_scored, args.challenger_review)):
        if not all((args.challenger_config, args.challenger_scored, args.challenger_review)):
            raise ValueError("Challenger config, score and review must be provided together")
        challenger_config = read(args.challenger_config)
        challenger_scored = read(args.challenger_scored)
        challenger_name = challenger_config["models"][0]["model"]
        if (challenger_scored["configSHA256"] != sha256(args.challenger_config.read_bytes()).hexdigest() or
                [r["id"] for r in challenger_scored["rows"]] != ids or
                challenger_config["sampleGroups"] != config["sampleGroups"]):
            raise ValueError("Challenger sample or score mismatch")
        challenger = {r["id"]: r["models"][challenger_name] for r in challenger_scored["rows"]}
        new_review[challenger_name] = read(args.challenger_review)["rows"]
        arms_to_score = (*ARMS, challenger_name)
    rows = []
    for row in scored["rows"]:
        case = row["id"]
        old = full[case]
        if row["baselineEdits"] != old["arms"]["E0"]["edits"]:
            raise ValueError(f"Baseline mismatch: {case}")
        asr_ready = old["arms"]["E3-elevenlabs"]["simulatedStopToFinalMS"] - old["arms"]["E3-elevenlabs"]["correctionMS"]
        arms = {}
        for name in arms_to_score:
            if name in old["arms"]:
                item = old["arms"][name]
                arms[name] = {"edits": item["edits"], "correctionMS": item["correctionMS"],
                              "correctionUSD": item["correctionUSD"],
                              "simulatedStopToFinalMS": item["simulatedStopToFinalMS"]}
            else:
                item = row["models"][name] if name in row["models"] else challenger[case]
                arms[name] = {"edits": item["edits"], "correctionMS": item["correctionMS"],
                              "correctionUSD": item["correctionUSD"],
                              "simulatedStopToFinalMS": round(asr_ready + item["correctionMS"], 1)}
        rows.append({"id": case, "language": row["language"],
                     "referenceTokens": old["referenceTokens"], "arms": arms})
    baseline_content_errors = sum(old_review[r["id"]]["baselineNonFormatError"] for r in rows)
    summary = {}
    for name in arms_to_score:
        changes = [r for r in rows if r["arms"][name]["edits"] != r["arms"]["E0"]["edits"]]
        wins = sum(r["arms"][name]["edits"] < r["arms"]["E0"]["edits"] for r in changes)
        losses = len(changes) - wins
        if name in new_review:
            labels = Counter(x["label"] for x in new_review[name].values())
            content = {"repairCases": labels["repair"], "confirmedIntroductions": labels["introduction"],
                       "uncertainCases": labels["uncertain"], "unresolvedChanges": labels["partial_unresolved"]}
        elif name == "E0":
            content = None
        else:
            old_name = name
            content = {"repairCases": sum(bool(old_review[r["id"]]["arms"][old_name]["repair"]) for r in rows),
                       "confirmedIntroductions": sum(bool(old_review[r["id"]]["arms"][old_name]["introduction"]) for r in rows),
                       "uncertainCases": None, "unresolvedChanges": None}
        values = [r["arms"][name] for r in rows]
        summary[name] = {"byLanguage": {
            metric: {"samples": sum(r["language"] == language for r in rows),
                     "edits": sum(r["arms"][name]["edits"] for r in rows if r["language"] == language),
                     "referenceTokens": sum(r["referenceTokens"] for r in rows if r["language"] == language)}
            for language, metric in LANGUAGES},
            "versusE0": {"wins": wins, "ties": len(rows) - wins - losses, "losses": losses,
                          "exactTwoSidedSignP": round(sign_p(wins, losses), 6),
                          "pairedBootstrap95DeltaPercentagePoints": None if name == "E0" else bootstrap_delta(rows, name)},
            "content": content,
            "correctionMS": {"p50": round(statistics.median(v["correctionMS"] for v in values), 1),
                             "p95": round(percentile([v["correctionMS"] for v in values], .95), 1)},
            "simulatedStopToFinalMS": {"p50": round(statistics.median(v["simulatedStopToFinalMS"] for v in values), 1),
                                       "p95": round(percentile([v["simulatedStopToFinalMS"] for v in values], .95), 1)},
            "correctionUSD": round(sum(v["correctionUSD"] for v in values), 8)}
        for metric in summary[name]["byLanguage"].values():
            metric["errorPercent"] = round(100 * metric["edits"] / metric["referenceTokens"], 3)
    result = {"id": config["id"], "configSHA256": scored["configSHA256"],
              "challengerConfigSHA256": sha256(args.challenger_config.read_bytes()).hexdigest()
              if challenger else None,
              "methodNote": "63 speech cases from the prior 82-case primary analysis, excluding 19 used in the earlier model diagnostic. Model outputs were scored with existing language-specific edit metrics. Sign tests and bootstrap are exploratory; manual content labels are reference-based and QP-19 requires audio review. Costs derive from returned token usage and frozen standard rates. End-to-end finish times add separately measured ASR and LLM timings, not measured pipeline latency.",
              "sampleCount": len(rows), "baselineContentErrorCases": baseline_content_errors,
              "secondASRUSD": round(sum(full[r["id"]]["arms"]["E3-elevenlabs"]["secondASRUSD"] for r in rows), 8),
              "qwenBaselineCNY": round(sum(full[r["id"]]["arms"]["E0"]["qwenBaselineCNY"] for r in rows), 8),
              "summary": summary,
              "perCase": [{"id": r["id"], "language": r["language"],
                           "edits": {name: r["arms"][name]["edits"] for name in arms_to_score},
                           "correctionMS": {name: r["arms"][name]["correctionMS"] for name in arms_to_score},
                           "simulatedStopToFinalMS": {
                               name: r["arms"][name]["simulatedStopToFinalMS"] for name in arms_to_score},
                           "correctionUSD": {name: r["arms"][name]["correctionUSD"] for name in arms_to_score}}
                          for r in rows]}
    args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({"samples": len(rows), "baselineContentErrors": baseline_content_errors,
                      "summary": summary}, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
