#!/usr/bin/env python3
"""Replay frozen acceptance PCM through the two existing streaming ASR models."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
from pathlib import Path
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model", choices=["qwen", "elevenlabs"])
    parser.add_argument("manifest", type=Path)
    parser.add_argument("pcm_root", type=Path)
    parser.add_argument("binary", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--key-file", type=Path)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--expected-count", type=int, default=50)
    args = parser.parse_args()
    cases = json.loads(args.manifest.read_text())
    if len(cases) != args.expected_count or len({row["id"] for row in cases}) != args.expected_count:
        raise ValueError(f"Expected {args.expected_count} unique cases")
    if sha256(args.binary.read_bytes()).hexdigest() != "bc21c5d45123dcfde89f3681f669f8640eef237b8cbfd204a5a17e81eddcc895":
        raise ValueError("ASR binary changed")
    for row in cases:
        if sha256((args.pcm_root / row["pcm"]).read_bytes()).hexdigest() != row["audioSHA256"]:
            raise ValueError(f"PCM changed: {row['id']}")
    print(f"validated {len(cases)} {args.model} inputs; no reference sent", flush=True)
    if args.dry_run:
        return
    if args.model == "qwen":
        if not args.key_file:
            raise ValueError("Qwen key file required")
        key = args.key_file.read_bytes().strip()
    else:
        result = subprocess.run(["security", "find-generic-password", "-s",
                                 "com.elaineyxu.Pomelo.ElevenLabs", "-a", "api-key", "-w"],
                                capture_output=True)
        key = result.stdout.strip() if result.returncode == 0 else b""
    if not key:
        raise ValueError("ASR credential unavailable")
    args.output.mkdir(parents=True, exist_ok=True)

    def run(row):
        target = args.output / f"{row['id']}.json"
        if target.exists():
            saved = json.loads(target.read_text())
            if saved.get("audioSHA256") != row["audioSHA256"]:
                raise ValueError(f"Stale ASR output: {row['id']}")
            if isinstance(saved.get("text"), str) and "error" not in saved:
                return
            raise ValueError(f"Failed ASR output requires explicit retry: {row['id']}")
        try:
            mode = "qwenSingapore" if args.model == "qwen" else "elevenlabs"
            result = subprocess.run([str(args.binary), mode, str(args.pcm_root / row["pcm"])],
                                    input=key, capture_output=True, timeout=row["durationSeconds"] + 45)
            raw = json.loads(result.stdout)
            if result.returncode or not isinstance(raw.get("text"), str):
                raw = {"error": "invalid ASR replay output"}
        except (subprocess.TimeoutExpired, json.JSONDecodeError) as error:
            raw = {"error": type(error).__name__}
        raw.update(id=row["id"], model=args.model, audioSHA256=row["audioSHA256"])
        target.write_text(json.dumps(raw, ensure_ascii=False, indent=2) + "\n")
        print(row["id"], "ok" if "error" not in raw else raw["error"], flush=True)

    with ThreadPoolExecutor(max_workers=2) as pool:
        list(pool.map(run, cases))


if __name__ == "__main__":
    main()
