#!/usr/bin/env python3
"""Prepare unused screening-v3 audio and saved Qwen finals for E2 correction."""

from hashlib import sha256
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
DATASET = Path("/Users/elainexu/Desktop/Pomelo-asr-selection/eval/asr/local/datasets/asr-screening-v3")
QWEN = Path("/Users/elainexu/Desktop/Pomelo-asr-selection/eval/asr/local/runs/2026-12-06-screening-v3-qwen-singapore/qwen")
OUTPUT = ROOT / "eval/asr/local/runs/2026-12-11-e2-screening20/input"
CONFIG = ROOT / "eval/asr/runs/2026-12-11-e2-screening20-config.json"
BASE = ROOT / "eval/asr/runs/2026-12-11-qwen-e2-end-to-end-config.json"


def main():
    samples = json.loads((DATASET / "reference-draft.json").read_text())["samples"]
    if len(samples) != 20 or any(s["status"] != "needs_review" for s in samples):
        raise ValueError("Expected 20 unreviewed samples")
    manifest, qwen = [], []
    for item in samples:
        audio_sha = sha256((DATASET / item["pcm"]).read_bytes()).hexdigest()
        transcript = json.loads((QWEN / f"{item['id']}.json").read_text())
        if transcript["audioSHA256"] != audio_sha or not isinstance(transcript.get("text"), str):
            raise ValueError(f"Qwen/audio mismatch: {item['id']}")
        manifest.append({"id": item["id"], "cohort": "human_original", "pcm": item["pcm"],
                         "audioSHA256": audio_sha, "durationSeconds": item["durationSeconds"],
                         "language": item["language"]})
        qwen.append({"id": item["id"], "text": transcript["text"],
                     "audioSHA256": audio_sha, "stopToFinalMS": transcript.get("stopToFinalMS")})
    OUTPUT.mkdir(parents=True, exist_ok=True)
    manifest_path = OUTPUT / "case-manifest.json"
    transcripts_path = OUTPUT / "scored-transcripts.json"
    manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
    transcripts_path.write_text(json.dumps({"qwen": qwen}, ensure_ascii=False, indent=2) + "\n")
    config = json.loads(BASE.read_text())
    config["id"] = "2026-12-11-e2-screening20"
    config["purpose"] = "Apply frozen original E2 correction prompt and pure v4 risk gate to 20 previously unused human screening recordings. Qwen finals are saved historical outputs; reference drafts remain unreviewed and are never sent to correction."
    config["v2ManifestSHA256"] = sha256(manifest_path.read_bytes()).hexdigest()
    config["v2TranscriptsSHA256"] = sha256(transcripts_path.read_bytes()).hexdigest()
    config["postprocessing"] = "scripts/asr-correction-risk-gate-v4.py frozen before this run"
    CONFIG.write_text(json.dumps(config, ensure_ascii=False, indent=2) + "\n")
    print(f"prepared {len(samples)} cases; all reference fields excluded from correction input")


if __name__ == "__main__":
    main()
