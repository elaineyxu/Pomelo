#!/usr/bin/env python3
"""Score newly replayed Qwen → Gemini E2 → pure edit gate against frozen v2 references."""

from collections import Counter
from hashlib import sha256
import importlib.util
import json
from math import comb
from pathlib import Path
import statistics


ROOT = Path(__file__).resolve().parent.parent


def load(name, filename):
    spec = importlib.util.spec_from_file_location(name, Path(__file__).with_name(filename))
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


score = load("asr_score", "asr-correction-score.py")
gate = load("pure_e2_gate", "asr-correction-edit-gate.py")


def pair(rows, arm):
    speech = [r for r in rows if r["language"] != "silence"]
    wins = sum(r[arm + "Edits"] < r["E0Edits"] for r in speech)
    losses = sum(r[arm + "Edits"] > r["E0Edits"] for r in speech)
    n = wins + losses
    p = min(1, 2 * sum(comb(n, k) for k in range(min(wins, losses) + 1)) / 2**n)
    return {"win": wins, "tie": len(speech) - n, "loss": losses,
            "exactTwoSidedSignP": round(p, 9)}


def main():
    run = ROOT / "eval/asr/local/runs/2026-12-11-qwen-e2-end-to-end"
    source = run / "input"
    config_path = ROOT / "eval/asr/runs/2026-12-11-qwen-e2-end-to-end-config.json"
    config = json.loads(config_path.read_text())
    config_hash = sha256(config_path.read_bytes()).hexdigest()
    retry_config_hash = sha256((ROOT / "eval/asr/runs/2026-12-11-qwen-e2-end-to-end-hmix15-cap-retry-config.json").read_bytes()).hexdigest()
    cases = json.loads((source / "case-manifest.json").read_text())
    rows, private, latencies = [], [], []
    cost_usd = 0
    for case in cases:
        ident = case["id"]
        qwen = json.loads((run / "qwen" / f"{ident}.json").read_text())
        response = json.loads((run / "E2" / f"{ident}.json").read_text())
        if (qwen["audioSHA256"] != case["audioSHA256"] or
                response["audioSHA256"] != case["audioSHA256"] or
                response["configSHA256"] != config_hash):
            raise ValueError(f"Source or config mismatch: {ident}")
        attempts = [response]
        chosen = response
        if ident == "H-MIX-15" and response.get("finishReason") == "MAX_TOKENS":
            retry = run / "retry" / "E2" / f"{ident}.json"
            chosen = json.loads(retry.read_text())
            if (chosen.get("configSHA256") != retry_config_hash or
                    chosen.get("audioSHA256") != case["audioSHA256"]):
                raise ValueError("H-MIX-15 retry source mismatch")
            attempts.append(chosen)
        primary = qwen["text"]
        proposed = chosen.get("text") or ""
        final, reason, rejected = gate.select_final(primary, "", proposed,
                                                    chosen.get("finishReason"))
        reference = score.tokens(case["reference"], case["language"])
        raw_text = proposed if chosen.get("finishReason") == "STOP" else primary
        counts = {"E0": score.edits(reference, score.tokens(primary, case["language"])),
                  "rawE2": score.edits(reference, score.tokens(raw_text, case["language"])),
                  "pureGateE2": score.edits(reference, score.tokens(final, case["language"]))}
        for attempt in attempts:
            usage = attempt.get("usage", {})
            cost_usd += (2 * usage.get("promptTokenCount", 0) +
                         12 * (usage.get("candidatesTokenCount", 0) +
                               usage.get("thoughtsTokenCount", 0))) / 1_000_000
        duration = sum(a["correctionMS"] for a in attempts)
        latencies.append(duration)
        rows.append({"id": ident, "language": case["language"],
                     "referenceTokens": len(reference),
                     **{name + "Edits": value for name, value in counts.items()},
                     "gateReason": reason, "rejectedEdits": rejected,
                     "finishReason": chosen.get("finishReason"),
                     "correctionMS": round(duration, 1),
                     "qwenStopToFinalMS": qwen.get("stopToFinalMS")})
        private.append({"id": ident, "reference": case["reference"], "qwen": primary,
                        "rawE2": raw_text, "pureGateE2": final,
                        "rejectedEdits": rejected})
    summary = {}
    for arm in ("E0", "rawE2", "pureGateE2"):
        summary[arm] = {"totalEdits": sum(r[arm + "Edits"] for r in rows),
                        "byLanguage": {}}
        for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
            subset = [r for r in rows if r["language"] == language]
            summary[arm]["byLanguage"][metric] = round(
                100 * sum(r[arm + "Edits"] for r in subset) /
                sum(r["referenceTokens"] for r in subset), 3)
    result = {"id": "2026-12-11-qwen-e2-end-to-end",
              "methodNote": "All 100 audio clips replayed through Qwen streaming, then Gemini E2 correction with the frozen original prompt, then pure Qwen-versus-E2 edit gate. No second ASR or reference entered correction or gate. Same v2 clips were used to develop the gate, so this is an end-to-end reproducibility and diagnostic run, not an independent generalization test.",
              "sampleCount": len(rows), "summary": summary,
              "pairwiseSpeechVersusE0": {arm: pair(rows, arm) for arm in ("rawE2", "pureGateE2")},
              "gateReasons": dict(Counter(r["gateReason"] for r in rows)),
              "finishReasons": dict(Counter(r["finishReason"] for r in rows)),
              "correctionUSD": round(cost_usd, 6),
              "correctionMS": {"p50": round(statistics.median(latencies), 1),
                               "p95": round(sorted(latencies)[94], 1)},
              "rows": rows}
    public = ROOT / "eval/asr/runs/2026-12-11-qwen-e2-end-to-end-results.json"
    public.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    (run / "comparison-private.json").write_text(json.dumps(private, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({k: result[k] for k in ("summary", "pairwiseSpeechVersusE0",
                                            "gateReasons", "finishReasons", "correctionUSD")}, ensure_ascii=False))


if __name__ == "__main__":
    main()
