#!/usr/bin/env python3
"""Focused audio verification of saved E2 edits; no reference in API payload."""

import argparse
import base64
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import io
import json
from pathlib import Path
import time
from urllib.request import Request, urlopen
import wave


def wav(pcm):
    out = io.BytesIO()
    with wave.open(out, "wb") as audio:
        audio.setnchannels(1)
        audio.setsampwidth(2)
        audio.setframerate(16000)
        audio.writeframes(pcm)
    return out.getvalue()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("config", "manifest", "qwen_dir", "original_audio", "supplemental_audio", "key_file", "output"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    config = json.loads(args.config.read_text())
    manifest = {r["id"]: r for r in json.loads(args.manifest.read_text())}
    if len(config["samples"]) != 18 or len({r["id"] for r in config["samples"]}) != 18:
        raise ValueError("Expected 18 unique development samples")
    items = []
    for item in config["samples"]:
        row = manifest[item["id"]]
        root = args.original_audio if row["cohort"] == "human_original" else args.supplemental_audio
        pcm = (root / row["pcm"]).read_bytes()
        if sha256(pcm).hexdigest() != row["audioSHA256"]:
            raise ValueError(f"Audio mismatch: {item['id']}")
        primary = json.loads((args.qwen_dir / f"{item['id']}.json").read_text())["text"]
        if item["primary"].casefold() not in primary.casefold():
            raise ValueError(f"Primary span missing: {item['id']}")
        items.append((item, row, pcm, primary))
    print(f"validated {len(items)} span checks; no reference in payload", flush=True)
    if args.dry_run:
        return
    key = args.key_file.read_text().strip()
    args.output.mkdir(parents=True, exist_ok=True)
    config_hash = sha256(args.config.read_bytes()).hexdigest()

    def run(entry):
        item, row, pcm, primary = entry
        target = args.output / f"{item['id']}.json"
        if target.exists():
            if json.loads(target.read_text()).get("configSHA256") != config_hash:
                raise ValueError(f"Config mismatch: {item['id']}")
            return
        question = {"primary_transcript": primary, "disputed_primary_span": item["primary"],
                    "proposed_replacement": item["proposed"]}
        payload = {"systemInstruction": {"parts": [{"text": config["prompt"]}]},
                   "contents": [{"role": "user", "parts": [
                       {"text": json.dumps(question, ensure_ascii=False)},
                       {"inlineData": {"mimeType": "audio/wav", "data": base64.b64encode(wav(pcm)).decode("ascii")}}]}],
                   "generationConfig": config["generationConfig"]}
        request = Request(f'https://generativelanguage.googleapis.com/v1beta/models/{config["model"]}:generateContent',
                          data=json.dumps(payload).encode(),
                          headers={"x-goog-api-key": key, "Content-Type": "application/json"})
        started = time.monotonic()
        try:
            with urlopen(request, timeout=90) as response:
                raw = json.load(response)
            candidate = raw.get("candidates", [{}])[0]
            result = {"text": "".join(p.get("text", "") for p in candidate.get("content", {}).get("parts", [])),
                      "finishReason": candidate.get("finishReason"), "usage": raw.get("usageMetadata", {})}
        except Exception as error:
            result = {"error": type(error).__name__}
        result.update(id=item["id"], audioSHA256=row["audioSHA256"], configSHA256=config_hash,
                      elapsedMS=round((time.monotonic() - started) * 1000, 1))
        target.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
        print(item["id"], result.get("finishReason", result.get("error")), flush=True)

    with ThreadPoolExecutor(max_workers=2) as pool:
        list(pool.map(run, items))


if __name__ == "__main__":
    main()
