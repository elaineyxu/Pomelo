#!/usr/bin/env python3
"""Archive 429 artifacts so the existing resumable E2 runner can retry them."""

import argparse
import json
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
OUTPUT = ROOT / "eval/asr/local/runs/2026-12-11-e2-screening20/output/E2"
ARCHIVE = ROOT / "eval/asr/local/runs/2026-12-11-e2-screening20/failed-429"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()
    failures = []
    for path in sorted(OUTPUT.glob("*.json")):
        record = json.loads(path.read_text())
        if record.get("error", {}).get("code") == 429:
            failures.append(path)
    print("archivable 429 outputs:", ", ".join(path.stem for path in failures))
    if not args.apply:
        return
    ARCHIVE.mkdir(parents=True, exist_ok=True)
    for path in failures:
        target = ARCHIVE / path.name
        if target.exists():
            raise ValueError(f"Archive collision: {target}")
        path.replace(target)
    print("archived", len(failures), "failures; rerun original config to resume")


if __name__ == "__main__":
    main()
