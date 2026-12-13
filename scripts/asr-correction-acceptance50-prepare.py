#!/usr/bin/env python3
"""Freeze the acceptance audio and user-confirmed read-aloud references."""

import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
import subprocess
import wave


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def parse_script(path):
    section = path.read_text().split("## Correction layer 独立验收 50 条", 1)[1]
    rows = []
    for line in section.splitlines():
        match = re.match(r"\| (A-(?:ZH|EN|MIX|NS)-\d{2}) \| ([^|]+) \| [^|]+ \| ([^|]+) \|", line)
        if match:
            ident, scenario, draft = match.groups()
            rows.append((ident, scenario.strip(), draft.strip().replace("<br>", " ")))
    if len(rows) != 50 or len({row[0] for row in rows}) != 50:
        raise ValueError("Expected 50 unique recording prompts")
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("script", type=Path)
    parser.add_argument("audio", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    pcm_dir = args.output / "pcm"
    pcm_dir.mkdir(exist_ok=True)
    rows = parse_script(args.script)
    expected = {ident + ".wav" for ident, _, _ in rows}
    actual = {path.name for path in args.audio.glob("*.wav")}
    if expected != actual:
        raise ValueError(f"WAV set differs: missing={expected-actual}, extra={actual-expected}")
    manifest, references = [], []
    for ident, scenario, draft in rows:
        source = args.audio / f"{ident}.wav"
        with wave.open(str(source)) as wav:
            if (wav.getnchannels(), wav.getsampwidth(), wav.getframerate()) != (1, 2, 48000):
                raise ValueError(f"Unexpected WAV format: {ident}")
            seconds = wav.getnframes() / wav.getframerate()
        converted = args.output / f"{ident}-16k.wav"
        subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@16000", str(source),
                        str(converted)], check=True, capture_output=True)
        with wave.open(str(converted)) as wav:
            if (wav.getnchannels(), wav.getsampwidth(), wav.getframerate()) != (1, 2, 16000):
                raise ValueError(f"Conversion failed: {ident}")
            pcm = wav.readframes(wav.getnframes())
        converted.unlink()
        target = pcm_dir / f"{ident}.pcm"
        target.write_bytes(pcm)
        cohort = "acceptance"
        manifest.append(dict(id=ident, cohort=cohort, pcm=target.name,
                             audioSHA256=digest(target), originalWAVSHA256=digest(source),
                             durationSeconds=round(seconds, 3), scenario=scenario))
        references.append(dict(id=ident, reference="" if ident.startswith("A-NS-") else draft,
                               source="user-confirmed read-aloud script; not independently audio-audited"))
    (args.output / "case-manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
    (args.output / "references.json").write_text(json.dumps(references, ensure_ascii=False, indent=2) + "\n")
    (args.output / "freeze.json").write_text(json.dumps({
        "count": len(manifest), "recordingScriptSHA256": digest(args.script),
        "manifestSHA256": digest(args.output / "case-manifest.json"),
        "referencesSHA256": digest(args.output / "references.json"),
        "referenceConfirmation": "User answered '没有' to question asking whether any of the 50 recordings departed from on-screen read-aloud script, including omissions, additions, self-corrections, names, or speech in silence cases.",
        "audioAudit": "No independent listening available in current tool interface; references must be treated as user-confirmed script, not verified verbatim audio transcription."
    }, ensure_ascii=False, indent=2) + "\n")
    print(f"Frozen {len(manifest)} files; {sum(row['durationSeconds'] for row in manifest):.1f} s total")
    print(f"Manifest SHA256 {digest(args.output / 'case-manifest.json')}")
    print(f"References SHA256 {digest(args.output / 'references.json')}")


if __name__ == "__main__":
    main()
