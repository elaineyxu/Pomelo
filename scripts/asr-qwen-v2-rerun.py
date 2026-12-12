#!/usr/bin/env python3
"""Replay the v2 PCM audio through the existing Qwen Singapore streaming binary."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
from pathlib import Path
import subprocess


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("manifest", "original_audio", "supplemental_audio", "binary", "key_file", "output"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--limit", type=int)
    args = parser.parse_args()
    cases = json.loads(args.manifest.read_text())
    if len(cases) != 100 or len({r["id"] for r in cases}) != 100:
        raise ValueError("Expected 100 unique cases")
    selected = cases[:args.limit] if args.limit else cases
    sources = []
    for row in selected:
        root = args.original_audio if row["cohort"] == "human_original" else args.supplemental_audio
        audio = root / row["pcm"]
        if sha256(audio.read_bytes()).hexdigest() != row["audioSHA256"]:
            raise ValueError(f"Audio mismatch: {row['id']}")
        sources.append((row, audio))
    if not args.binary.is_file():
        raise ValueError("Qwen binary missing")
    print(f"validated {len(selected)} audio files; no reference is sent", flush=True)
    if args.dry_run:
        return
    key = args.key_file.read_bytes().strip()
    if not key:
        raise ValueError("Qwen key missing")
    args.output.mkdir(parents=True, exist_ok=True)

    def run(item):
        row, audio = item
        target = args.output / f"{row['id']}.json"
        if target.exists():
            saved = json.loads(target.read_text())
            if saved.get("audioSHA256") != row["audioSHA256"]:
                raise ValueError(f"Stale output: {row['id']}")
            return
        try:
            process = subprocess.run([str(args.binary), "qwen", str(audio)], input=key,
                                     capture_output=True, timeout=row["durationSeconds"] + 35)
            result = json.loads(process.stdout)
            if process.returncode or not isinstance(result.get("text"), str):
                result = {"error": "invalid Qwen replay output"}
        except (subprocess.TimeoutExpired, json.JSONDecodeError) as error:
            result = {"error": type(error).__name__}
        result.update(id=row["id"], model="qwen3-asr-flash-realtime",
                      audioSHA256=row["audioSHA256"])
        target.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
        print(row["id"], "ok" if "error" not in result else result["error"], flush=True)

    with ThreadPoolExecutor(max_workers=2) as pool:
        list(pool.map(run, sources))


if __name__ == "__main__":
    main()
