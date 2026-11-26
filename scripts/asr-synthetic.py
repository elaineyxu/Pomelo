#!/usr/bin/env python3
"""Create the local macOS TTS calibration pack consumed by asr-eval.py."""

import argparse
import json
from math import pi, sin
from pathlib import Path
import random
import re
import struct
import subprocess
import wave


VOICES = {"zh": "Tingting", "en": "Samantha", "mixed": "Tingting"}
LANGUAGES = {"ZH": "zh", "EN": "en", "MIX": "mixed"}
PERSONAL_WORDS = ["Maya", "林月宁", "橘子巷", "PatchPilot", "WebSocket"]
RATE = 16000


def speech(text, voice, target):
    source = target.with_suffix(".aiff")
    converted = target.with_suffix(".wav")
    subprocess.run(["say", "-v", voice, "-o", str(source), text], check=True)
    subprocess.run([
        "afconvert", "-f", "WAVE", "-d", f"LEI16@{RATE}", "-c", "1",
        str(source), str(converted),
    ], check=True)
    with wave.open(str(converted), "rb") as audio:
        if (audio.getframerate(), audio.getnchannels(), audio.getsampwidth()) != (RATE, 1, 2):
            raise ValueError(f"Unexpected PCM format in {converted.name}")
        frames = audio.readframes(audio.getnframes())
        if not frames or not any(frames):
            raise ValueError(f"TTS produced no usable audio for {target.name}")
        target.write_bytes(frames)


def no_speech(fan):
    if not fan:
        return bytes(2 * RATE * 10)
    rng = random.Random(271)
    low = 0.0
    samples = []
    for frame in range(RATE * 10):
        low = 0.97 * low + 0.03 * rng.uniform(-1, 1)
        samples.append(round(2300 * low + 400 * sin(2 * pi * 60 * frame / RATE)))
    return struct.pack(f"<{len(samples)}h", *samples)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("recording_script", type=Path)
    parser.add_argument("output_directory", type=Path, help="New directory for audio and manifest")
    args = parser.parse_args()
    source = args.recording_script.read_text(encoding="utf-8")
    prompts = re.findall(r"^\| (C-(ZH|EN|MIX)-\d{2}) \| ([^|]+?) \| ([^|]+?) \|$", source, re.M)
    if not prompts or len({item[0] for item in prompts}) != len(prompts):
        parser.error("The recording script must contain uniquely numbered C-ZH, C-EN or C-MIX rows.")
    output = args.output_directory.resolve()
    output.mkdir(parents=True, exist_ok=False)
    records = []
    for sample_id, lang, scenario, text in prompts:
        language = LANGUAGES[lang]
        voice = VOICES[language]
        pcm = f"{sample_id}.pcm"
        speech(text, voice, output / pcm)
        records.append({
            "id": sample_id, "language": language, "scenario": scenario, "pcm": pcm,
            "reference": text, "source": "macOS say", "voice": voice,
            "hotwords": PERSONAL_WORDS,
            "keySpans": [[word] for word in PERSONAL_WORDS if word.casefold() in text.casefold()],
        })
    for case, fan in [("C-NS-01", False), ("C-NS-02", True)]:
        pcm = f"{case}.pcm"
        (output / pcm).write_bytes(no_speech(fan))
        records.append({
            "id": case, "language": "silence", "pcm": pcm, "reference": "",
            "source": "synthetic noise" if fan else "digital silence", "hotwords": PERSONAL_WORDS,
        })
    (output / "manifest.json").write_text(
        json.dumps(records, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
