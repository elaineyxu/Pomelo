#!/usr/bin/env python3
"""Freeze the historical public v1 clips for an independent correction comparison."""

import argparse
from hashlib import sha256
import json
from pathlib import Path


def write(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("public_root", "old_private_summary", "correction_config", "output_dir", "e2_config", "e3_config"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    source_manifest = args.public_root / "manifest.json"
    samples = json.loads(source_manifest.read_text())["samples"]
    summary = json.loads(args.old_private_summary.read_text())["rows"]
    rows = {model: {r["id"]: r for r in summary[model]} for model in ("qwen", "elevenlabs")}
    if len(samples) != 50 or len({s["id"] for s in samples}) != 50:
        raise ValueError("Expected 50 unique public clips")
    manifest, transcripts = [], {"qwen": [], "elevenlabs": []}
    for sample in samples:
        case = sample["id"]
        audio_hash = sha256((args.public_root / sample["pcm"]).read_bytes()).hexdigest()
        if any(rows[model][case]["audioSHA256"] != audio_hash for model in rows):
            raise ValueError(f"Source ASR/audio mismatch: {case}")
        manifest.append({**sample, "cohort": "public_independent", "audioSHA256": audio_hash})
        for model in transcripts:
            transcripts[model].append(rows[model][case])
    args.output_dir.mkdir(parents=True, exist_ok=True)
    manifest_path = args.output_dir / "case-manifest.json"
    transcripts_path = args.output_dir / "scored-transcripts.json"
    write(manifest_path, manifest)
    write(transcripts_path, transcripts)
    frozen = json.loads(args.correction_config.read_text())
    provenance = {"publicManifestSHA256": sha256(source_manifest.read_bytes()).hexdigest(),
                  "oldPrivateSummarySHA256": sha256(args.old_private_summary.read_bytes()).hexdigest(),
                  "v2CorrectionConfigSHA256": sha256(args.correction_config.read_bytes()).hexdigest()}
    shared = {"v2ManifestSHA256": sha256(manifest_path.read_bytes()).hexdigest(),
              "v2TranscriptsSHA256": sha256(transcripts_path.read_bytes()).hexdigest()}
    ids = [s["id"] for s in samples]
    e2 = {"id": "2026-12-11-e2-gemini31pro-public50", "purpose": "Independent public v1 robustness validation, 33 FLEURS and 17 ASCEND; no correction-model or prompt tuning on these clips.",
          "dataset": "asr-public-v1-50", "sourceCorrectionConfig": args.correction_config.name,
          "sourceCorrectionConfigSHA256": provenance["v2CorrectionConfigSHA256"],
          "sourceProvenance": provenance, "model": "gemini-3.1-pro-preview", "provider": "google-direct",
          "primary": "qwen", "arms": ["E2"], "sampleIds": ids, "prompt": frozen["prompt"],
          "generationConfig": {"temperature": 0, "maxOutputTokens": 4096,
                               "thinkingConfig": {"thinkingLevel": "LOW"}},
          "concurrentRequests": 2, **shared,
          "pricePerMillionUSD": {"input": 2.0, "outputIncludingThinking": 12.0},
          "noGroundTruthSent": True,
          "estimatedCostUSD": "Approximately US$0.25–0.50 for 50 clips based on prior E2 Pro observations; 4096-token hard output cap per call.",
          "analysisPlan": "Score saved E0 Qwen, E2 Pro audio, E3 Sonnet dual-ASR with the same v1 references, by source and language. Review every changed transcript for content repair/introduction; report latency, cost, and incomplete outputs. No prompt or model choice after reading these responses."}
    e3 = {"id": "2026-12-11-e3-sonnet-public50", "purpose": "Same independent public v1 clips as E2; reuse existing Qwen and ElevenLabs ASR finals.",
          "sourceCorrectionConfig": args.correction_config.name,
          "sourceCorrectionConfigSHA256": provenance["v2CorrectionConfigSHA256"],
          "sourceProvenance": provenance, **shared,
          "expectedSampleCount": 50, "sampleGroups": {"public50": ids},
          "models": [{"provider": "anthropic-direct", "model": "claude-sonnet-5-5",
                      "inputUSDPerMillion": 2.0, "outputUSDPerMillion": 10.0}],
          "maxOutputTokens": 2048, "temperature": 0, "concurrentRequests": 2,
          "noAudio": True, "noGroundTruthSent": True, "noNewASR": True,
          "estimatedTotalCostUSD": "Approximately US$0.15–0.30 for 50 calls based on prior Sonnet observations.",
          "analysisPlan": e2["analysisPlan"]}
    write(args.e2_config, e2)
    write(args.e3_config, e3)
    print(f"frozen {len(ids)} public clips; hashes and correction configs written")


if __name__ == "__main__":
    main()
