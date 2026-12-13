#!/usr/bin/env python3
"""Score fresh E2 outputs before and after the frozen reference-free edit gate."""

from collections import Counter
from hashlib import sha256
import importlib.util
import json
from math import comb
from pathlib import Path
import statistics


ROOT = Path(__file__).resolve().parent.parent
RUNS = ROOT / "eval/asr/runs"
LOCAL = ROOT / "eval/asr/local/runs"
RUN = LOCAL / "2026-12-11-e2pro-edit-gate-rerun100"
RETRY = LOCAL / "2026-12-11-e2pro-edit-gate-rerun100-hmix15-cap-retry"
CONFIG = RUNS / "2026-12-11-e2pro-edit-gate-rerun100-config.json"
RETRY_CONFIG = RUNS / "2026-12-11-e2pro-edit-gate-rerun100-hmix15-cap-retry-config.json"
BASE = LOCAL / "2026-12-09-correction-full100-v2/scored-private.json"
PUBLIC = RUNS / "2026-12-11-e2pro-edit-gate-rerun100-results.json"
PRIVATE = RUN / "comparison-private.json"


def module(name, filename):
    spec = importlib.util.spec_from_file_location(name, Path(__file__).with_name(filename))
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


gate = module("edit_gate", "asr-correction-edit-gate.py")
score = module("score", "asr-correction-score.py")


def main():
    config = json.loads(CONFIG.read_text())
    config_hash = sha256(CONFIG.read_bytes()).hexdigest()
    retry_hash = sha256(RETRY_CONFIG.read_bytes()).hexdigest()
    source = json.loads(BASE.read_text())["rows"]
    if len(source) != 100:
        raise ValueError("Expected 100 cases")
    public, private, latencies = [], [], []
    cost = 0
    for row in source:
        case = row["id"]
        response = json.loads((RUN / "E2" / f"{case}.json").read_text())
        if response["configSHA256"] != config_hash:
            raise ValueError(f"Config mismatch: {case}")
        attempts = [response]
        selected = response
        if case == "H-MIX-15" and response.get("finishReason") == "MAX_TOKENS":
            selected = json.loads((RETRY / "E2" / f"{case}.json").read_text())
            if selected["configSHA256"] != retry_hash:
                raise ValueError("Retry config mismatch")
            attempts.append(selected)
        primary = row["arms"]["E0"]["text"]
        proposal = selected.get("text") or ""
        final, reason, rejected = gate.select_final(
            primary, row["alternativeTranscript"], proposal, selected.get("finishReason"))
        reference = score.tokens(row["reference"], row["language"])
        raw_text = proposal if selected.get("finishReason") == "STOP" else primary
        raw_edits = score.edits(reference, score.tokens(raw_text, row["language"]))
        gated_edits = score.edits(reference, score.tokens(final, row["language"]))
        price = config["pricePerMillionUSD"]
        for attempt in attempts:
            usage = attempt.get("usage", {})
            cost += (usage.get("promptTokenCount", 0) * price["input"] +
                     (usage.get("candidatesTokenCount", 0) + usage.get("thoughtsTokenCount", 0)) *
                     price["outputIncludingThinking"]) / 1_000_000
        duration = sum(a["correctionMS"] for a in attempts)
        latencies.append(duration)
        public.append({"id": case, "language": row["language"],
                       "referenceTokens": row["referenceTokens"],
                       "E0Edits": row["arms"]["E0"]["edits"],
                       "rawE2Edits": raw_edits, "gatedE2Edits": gated_edits,
                       "gateReason": reason,
                       "rejectedEdits": rejected,
                       "finishReason": selected.get("finishReason"),
                       "attemptFinishReasons": [a.get("finishReason") for a in attempts],
                       "correctionMS": round(duration, 1)})
        private.append({"id": case, "reference": row["reference"], "qwen": primary,
                        "rawE2": raw_text, "gatedE2": final, "rejectedEdits": rejected})
    summary = {}
    for arm in ("E0", "rawE2", "gatedE2"):
        summary[arm] = {"totalEdits": sum(r[arm + "Edits"] for r in public), "byLanguage": {}}
        for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
            subset = [r for r in public if r["language"] == language]
            summary[arm]["byLanguage"][metric] = round(
                100 * sum(r[arm + "Edits"] for r in subset) /
                sum(r["referenceTokens"] for r in subset), 3)
    result = {"id": "2026-12-11-e2pro-edit-gate-rerun100",
              "methodNote": "Fresh E2 generation on previously seen v2 audio; same model and prompt. Edit gate frozen before these calls, but its rules were designed from earlier outputs on the same clips. No reference went to the model or gate. Manual content review is separate.",
              "configSHA256": config_hash, "retryConfigSHA256": retry_hash,
              "sampleCount": len(public),
              "summary": summary,
              "pairwiseSpeechVersusE0": {},
              "gateReasons": dict(Counter(r["gateReason"] for r in public)),
              "finishReasons": dict(Counter(r["finishReason"] for r in public)),
              "correctionUSD": round(cost, 6),
              "correctionMS": {"p50": round(statistics.median(latencies), 1),
                               "p95": round(sorted(latencies)[94], 1)},
              "rows": public}
    for arm in ("rawE2", "gatedE2"):
        speech = [r for r in public if r["language"] != "silence"]
        wins = sum(r[arm + "Edits"] < r["E0Edits"] for r in speech)
        losses = sum(r[arm + "Edits"] > r["E0Edits"] for r in speech)
        n = wins + losses
        p = min(1, 2 * sum(comb(n, k) for k in range(min(wins, losses) + 1)) / 2**n)
        result["pairwiseSpeechVersusE0"][arm] = {
            "win": wins, "tie": len(speech) - n, "loss": losses,
            "exactTwoSidedSignP": round(p, 9)}
    PUBLIC.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    PRIVATE.write_text(json.dumps(private, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({k: result[k] for k in ("summary", "gateReasons", "finishReasons",
                                            "correctionUSD", "correctionMS")}, ensure_ascii=False))


if __name__ == "__main__":
    main()
