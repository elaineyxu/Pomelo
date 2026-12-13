#!/usr/bin/env python3
"""Assemble fresh Qwen text with the frozen v2 audio manifest for correction."""

import argparse
from hashlib import sha256
import json
from pathlib import Path
import shutil


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("source", "fresh_qwen", "output"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    manifest = json.loads((args.source / "case-manifest.json").read_text())
    transcripts = json.loads((args.source / "scored-transcripts.json").read_text())
    old = {r["id"]: r for r in transcripts["qwen"]}
    if len(manifest) != 100 or len(old) != 100:
        raise ValueError("Expected 100 source rows")
    changed = []
    for case in manifest:
        fresh = json.loads((args.fresh_qwen / f"{case['id']}.json").read_text())
        if fresh.get("audioSHA256") != case["audioSHA256"] or not isinstance(fresh.get("text"), str):
            raise ValueError(f"Invalid fresh Qwen final: {case['id']}")
        row = old[case["id"]]
        if row["text"] != fresh["text"]:
            changed.append(case["id"])
        row["text"] = fresh["text"]
        row["stopToFinalMS"] = fresh.get("stopToFinalMS")
        row["firstPartialMS"] = fresh.get("firstPartialMS")
        row["sourceRun"] = "2026-12-11-qwen-e2-end-to-end"
        row.pop("normalizedText", None)
        row.pop("edits", None)
    args.output.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(args.source / "case-manifest.json", args.output / "case-manifest.json")
    target = args.output / "scored-transcripts.json"
    target.write_text(json.dumps(transcripts, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({"cases": len(manifest), "changedQwenText": len(changed),
                      "changedIds": changed,
                      "manifestSHA256": sha256((args.output / "case-manifest.json").read_bytes()).hexdigest(),
                      "transcriptsSHA256": sha256(target.read_bytes()).hexdigest()}, ensure_ascii=False))


if __name__ == "__main__":
    main()
