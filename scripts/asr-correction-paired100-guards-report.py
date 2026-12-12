#!/usr/bin/env python3
"""Pair saved E0/E2/E3 on the original v2 100 and replay both text guards."""

from collections import Counter
from hashlib import sha256
import importlib.util
import json
from math import comb
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
LOCAL = ROOT / "eval/asr/local/runs"
RUNS = ROOT / "eval/asr/runs"


def load(filename):
    path = Path(__file__).with_name(filename)
    spec = importlib.util.spec_from_file_location(path.stem.replace("-", "_"), path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


score = load("asr-correction-score.py")
e2_guard = load("asr-correction-risk-gate-v4.py")
e3_guard = load("asr-correction-output-guard.py")


def read(path):
    return json.loads(path.read_text())


def paired(rows, arm):
    speech = [r for r in rows if r["language"] != "silence"]
    wins = sum(r[arm + "Edits"] < r["E0Edits"] for r in speech)
    losses = sum(r[arm + "Edits"] > r["E0Edits"] for r in speech)
    n = wins + losses
    p = min(1.0, 2 * sum(comb(n, k) for k in range(min(wins, losses) + 1)) / 2**n) if n else 1.0
    return {"win": wins, "tie": len(speech) - n, "loss": losses,
            "exploratoryTwoSidedSignP": round(p, 8)}


def main():
    comparisons = [LOCAL / f"2026-12-10-e2-gemini31pro-audio-{part}/comparison-private.json"
                   for part in ("screen20", "heldout30", "original50")]
    cases = [row for path in comparisons for row in read(path)]
    if len(cases) != 100 or len({r["id"] for r in cases}) != 100:
        raise ValueError("Expected 100 unique paired cases")
    prior_path = RUNS / "2026-12-10-e2pro-e3sonnet-paired100-results.json"
    prior = read(prior_path)
    prior_rows = {r["id"]: r for r in prior["rows"]}
    model_paths = [LOCAL / f"{run}/scored-private.json" for run in
                   ("2026-12-10-e3-sonnet-terra-independent63",
                    "2026-12-09-e3-cross-model-diagnostic24",
                    "2026-12-10-e3-sonnet-original13-completion")]
    models = {}
    for path in model_paths:
        models.update({r["id"]: r["models"]["claude-sonnet-5-5"]
                       for r in read(path)["rows"]})
    pinyin = e2_guard.pinyin_for_pairs([(r["qwen"], r["E2Pro"]) for r in cases])
    public, private = [], []
    for case in cases:
        ident = case["id"]
        if ident not in prior_rows or ident not in models:
            raise ValueError(f"Missing paired data: {ident}")
        baseline = case["qwen"]
        raw_e2 = case["E2Pro"]
        raw_e3 = case["E3Sonnet"]
        model = models[ident]
        if model["text"] != raw_e3:
            raise ValueError(f"E3 output mismatch: {ident}")
        guarded_e2, e2_reason, rejected = e2_guard.select_final(
            baseline, raw_e2, "STOP", pinyin)
        guarded_e3, e3_reason = e3_guard.select_final(
            baseline, case["elevenlabs"], raw_e3, model["finishReason"])
        language = prior_rows[ident]["language"]
        reference = score.tokens(case["reference"], language)
        texts = {"E0": baseline, "E2Raw": raw_e2, "E2V4": guarded_e2,
                 "E3Raw": raw_e3, "E3OutputGuard": guarded_e3}
        counts = {name + "Edits": score.edits(reference, score.tokens(value, language))
                  for name, value in texts.items()}
        if any(counts[name + "Edits"] != prior_rows[ident][prior_name + "Edits"]
               for name, prior_name in (("E0", "E0"), ("E2Raw", "E2Pro"),
                                        ("E3Raw", "E3Sonnet"))):
            raise ValueError(f"Existing scoring mismatch: {ident}")
        public.append({"id": ident, "language": language,
                       "referenceTokens": len(reference), **counts,
                       "E2V4Reason": e2_reason, "E2V4RejectedEdits": rejected,
                       "E3OutputGuardReason": e3_reason})
        private.append({"id": ident, "reference": case["reference"],
                        "qwen": baseline, "elevenlabs": case["elevenlabs"],
                        "E2Raw": raw_e2, "E2V4": guarded_e2,
                        "E3Raw": raw_e3, "E3OutputGuard": guarded_e3})
    arms = ("E0", "E2Raw", "E2V4", "E3Raw", "E3OutputGuard")
    summary = {}
    for arm in arms:
        summary[arm] = {"totalEdits": sum(r[arm + "Edits"] for r in public),
                        "byLanguage": {}}
        for language, metric in (("zh", "CER"), ("en", "WER"), ("mixed", "MER")):
            group = [r for r in public if r["language"] == language]
            summary[arm]["byLanguage"][metric] = round(
                100 * sum(r[arm + "Edits"] for r in group) /
                sum(r["referenceTokens"] for r in group), 3)
    result = {"id": "2026-12-11-e2v4-e3guard-paired100",
              "methodNote": "Read-only replay of saved E0 Qwen, E2 Gemini Pro, and E3 Qwen+ElevenLabs+Sonnet outputs from the same original v2 100. E2 v4 uses Qwen+E2 text only; E3 output guard uses Qwen+ElevenLabs+E3 text and finish reason. References enter scoring only. E2 v4 was developed on this same corpus, so its gains are training-set fit; paired p values are exploratory. No new model calls. This is distinct from the separately reported fresh Qwen→E2 rerun.",
              "sourceSHA256": {str(p.relative_to(ROOT)): sha256(p.read_bytes()).hexdigest()
                               for p in (*comparisons, prior_path, *model_paths)},
              "sampleCount": len(public), "summary": summary,
              "pairwiseSpeechVersusE0": {arm: paired(public, arm) for arm in arms[1:]},
              "E2V4ChangedIds": [r["id"] for r in public if r["E2V4Edits"] != r["E2RawEdits"] or
                               next(p["E2V4"] != p["E2Raw"] for p in private if p["id"] == r["id"])],
              "E2V4Reasons": dict(Counter(r["E2V4Reason"] for r in public)),
              "E3OutputGuardChangedIds": [p["id"] for p in private
                                          if p["E3Raw"] != p["E3OutputGuard"]],
              "E3OutputGuardReasons": dict(Counter(r["E3OutputGuardReason"] for r in public)),
              "rows": public}
    output = RUNS / "2026-12-11-e2v4-e3guard-paired100-results.json"
    output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    private_path = LOCAL / "2026-12-11-e2v4-e3guard-paired100/comparison-private.json"
    private_path.parent.mkdir(parents=True, exist_ok=True)
    private_path.write_text(json.dumps(private, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({key: result[key] for key in ("summary", "pairwiseSpeechVersusE0",
                                            "E2V4ChangedIds", "E3OutputGuardChangedIds")},
                     ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
