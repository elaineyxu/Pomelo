#!/usr/bin/env python3
"""Run paired correction arms through the Google Gemini generateContent API."""

import argparse
import base64
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import io
import json
from pathlib import Path
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen
import wave


def read(path):
    return json.loads(path.read_text())


def pcm_as_wav(pcm):
    output = io.BytesIO()
    with wave.open(output, "wb") as audio:
        audio.setnchannels(1)
        audio.setsampwidth(2)
        audio.setframerate(16000)
        audio.writeframes(pcm)
    return output.getvalue()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("config", "key_file", "dataset", "baseline", "output"):
        parser.add_argument(name, type=Path)
    parser.add_argument("split", choices=("dev", "heldOut"))
    args = parser.parse_args()
    config = read(args.config)
    key = args.key_file.read_text().strip()
    output = args.output / args.split
    output.mkdir(parents=True, exist_ok=True, mode=0o700)
    samples = {row["id"]: row for row in read(args.dataset / "reference-draft.json")["samples"]}
    config_hash = sha256(args.config.read_bytes()).hexdigest()
    url = f'https://generativelanguage.googleapis.com/v1beta/models/{config["candidateModel"]}:generateContent'

    def run(case, arm):
        target = output / f"{case}-{arm}.json"
        if target.exists():
            if read(target)["configSHA256"] != config_hash:
                raise ValueError(f"Configuration mismatch for {target.name}")
            return
        sample = samples[case]
        primary = read(args.baseline / "qwen" / f"{case}.json")
        parts = [{"text": json.dumps({"primary_transcript": primary["text"]}, ensure_ascii=False)}]
        if arm == "E2":
            pcm = (args.dataset / sample["pcm"]).read_bytes()
            if sha256(pcm).hexdigest() != primary["audioSHA256"]:
                raise ValueError(f"Audio mismatch for {case}")
            parts.append({"inlineData": {"mimeType": "audio/wav",
                                         "data": base64.b64encode(pcm_as_wav(pcm)).decode("ascii")}})
        if arm == "E3":
            alternative = read(args.baseline / config["alternative"] / f"{case}.json")
            if alternative["audioSHA256"] != primary["audioSHA256"]:
                raise ValueError(f"ASR input mismatch for {case}")
            parts.append({"text": json.dumps({"alternative_transcript": alternative["text"]},
                                             ensure_ascii=False)})
        payload = {
            "systemInstruction": {"parts": [{"text": config["prompt"]}]},
            "contents": [{"role": "user", "parts": parts}],
            "generationConfig": {"temperature": 0, "maxOutputTokens": 1024,
                                 "thinkingConfig": {"thinkingLevel": "MINIMAL"}},
        }
        started = time.monotonic()
        request = Request(url, data=json.dumps(payload).encode(),
                          headers={"x-goog-api-key": key, "Content-Type": "application/json"})
        try:
            with urlopen(request, timeout=90) as response:
                raw = json.load(response)
            candidate = raw.get("candidates", [{}])[0]
            finish = candidate.get("finishReason", "UNKNOWN")
            content = "".join(part.get("text", "") for part in
                              candidate.get("content", {}).get("parts", [])).strip()
            result = {"text": content if finish == "STOP" else None,
                      "finishReason": finish, "usage": raw.get("usageMetadata", {}),
                      "modelVersion": raw.get("modelVersion")}
        except HTTPError as error:
            detail = json.load(error).get("error", {})
            result = {"error": {"code": error.code, "status": detail.get("status"),
                                "message": detail.get("message", "")[:250]}}
        except (URLError, TimeoutError) as error:
            result = {"error": {"type": type(error).__name__}}
        result.update(id=case, arm=arm, correctionMS=round((time.monotonic() - started) * 1000, 1),
                      configSHA256=config_hash, audioSHA256=primary["audioSHA256"])
        target.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
        print(case, arm, result.get("finishReason", result.get("error")),
              result["correctionMS"], flush=True)

    with ThreadPoolExecutor(max_workers=3) as pool:
        list(pool.map(lambda item: run(*item),
                      ((case, arm) for case in config[args.split]
                       for arm in config.get("armsToRun", ("E1", "E2", "E3")))))


if __name__ == "__main__":
    main()
