#!/usr/bin/env python3
"""Freeze four supplemental retakes without touching the original acceptance 50."""

import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
import subprocess
import wave


EXPECTED = {"R-ZH-03", "R-ZH-14", "R-MIX-04", "R-MIX-15"}


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("script", type=Path)
    parser.add_argument("audio", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--confirmation", required=True,
                        help="Exact user confirmation of actual spoken text before model outputs")
    args = parser.parse_args()
    rows = []
    for line in args.script.read_text().splitlines():
        match = re.match(r"\| (R-(?:ZH|MIX)-\d{2}) \| ([^|]+) \| [^|]+ \| ([^|]+) \|", line)
        if match:
            ident, scenario, reference = match.groups()
            rows.append((ident, scenario.strip(), reference.strip().replace("<br>", " ")))
    if {r[0] for r in rows} != EXPECTED or len(rows) != 4:
        raise ValueError("Expected exactly four fixed retake prompts")
    actual = {p.name for p in args.audio.glob("*.wav")}
    expected_files = {ident + ".wav" for ident in EXPECTED}
    if actual != expected_files:
        raise ValueError(f"Retake files differ: missing={expected_files-actual}, extra={actual-expected_files}")
    args.output.mkdir(parents=True, exist_ok=True)
    pcm_dir = args.output / "pcm"
    pcm_dir.mkdir(exist_ok=True)
    manifest, references = [], []
    for ident, scenario, reference in rows:
        source = args.audio / f"{ident}.wav"
        with wave.open(str(source)) as wav:
            if (wav.getnchannels(), wav.getsampwidth(), wav.getframerate()) != (1, 2, 48000):
                raise ValueError(f"Unexpected WAV format: {ident}")
            seconds = wav.getnframes() / wav.getframerate()
        converted = args.output / f"{ident}-16k.wav"
        subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16@16000", str(source), str(converted)],
                       check=True, capture_output=True)
        with wave.open(str(converted)) as wav:
            if (wav.getnchannels(), wav.getsampwidth(), wav.getframerate()) != (1, 2, 16000):
                raise ValueError(f"Conversion failed: {ident}")
            pcm = wav.readframes(wav.getnframes())
        converted.unlink()
        target = pcm_dir / f"{ident}.pcm"
        target.write_bytes(pcm)
        manifest.append({"id": ident, "cohort": "posthoc-retake", "pcm": target.name,
                         "audioSHA256": digest(target), "originalWAVSHA256": digest(source),
                         "durationSeconds": round(seconds, 3), "scenario": scenario,
                         "replacesInRevised50": ident.replace("R-", "A-", 1)})
        references.append({"id": ident, "reference": reference,
                           "source": "user-confirmed retake script before retake model calls"})
    (args.output / "case-manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
    (args.output / "references.json").write_text(json.dumps(references, ensure_ascii=False, indent=2) + "\n")
    (args.output / "freeze.json").write_text(json.dumps({
        "count": 4, "role": "post-output selected supplemental retakes; not original held-out 50",
        "recordingScriptSHA256": digest(args.script),
        "manifestSHA256": digest(args.output / "case-manifest.json"),
        "referencesSHA256": digest(args.output / "references.json"),
        "referenceConfirmation": args.confirmation,
    }, ensure_ascii=False, indent=2) + "\n")
    print("Frozen 4 retakes; manifest SHA256", digest(args.output / "case-manifest.json"))


if __name__ == "__main__":
    main()
