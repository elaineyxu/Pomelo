#!/usr/bin/env python3
"""Run matched fresh Qwen+ElevenLabs transcripts through frozen Sonnet E3."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
from pathlib import Path
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen


ROOT = Path(__file__).resolve().parent.parent


def read(path):
    return json.loads(path.read_text())


def correction_payload(model, prompt, primary, alternative, maximum):
    parts = [json.dumps({"primary_transcript": primary}, ensure_ascii=False),
             json.dumps({"alternative_transcript": alternative}, ensure_ascii=False)]
    return {"model": model, "system": prompt,
            "messages": [{"role": "user", "content": [{"type": "text", "text": part}
                                                  for part in parts]}],
            "max_tokens": maximum}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("config", type=Path)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("qwen", type=Path)
    parser.add_argument("elevenlabs", type=Path)
    parser.add_argument("key_file", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--limit", type=int)
    args = parser.parse_args()
    config = read(args.config)
    source = ROOT / "eval/asr/runs" / config["sourceCorrectionConfig"]
    if (sha256(source.read_bytes()).hexdigest() != config["sourceCorrectionConfigSHA256"] or
            sha256(args.manifest.read_bytes()).hexdigest() != config["manifestSHA256"]):
        raise ValueError("Frozen prompt or manifest changed")
    prompt = read(source)["prompt"]
    manifest = read(args.manifest)
    if len(manifest) != config["sampleCount"] or len({r["id"] for r in manifest}) != len(manifest):
        raise ValueError("Expected unique frozen 100 cases")
    selected = manifest[:args.limit] if args.limit else manifest
    inputs = []
    for row in selected:
        ident = row["id"]
        qwen_path, eleven_path = args.qwen / f"{ident}.json", args.elevenlabs / f"{ident}.json"
        if not qwen_path.is_file() or not eleven_path.is_file():
            if args.dry_run:
                continue
            raise ValueError(f"ASR output missing: {ident}")
        qwen, eleven = read(qwen_path), read(eleven_path)
        if any(r.get("audioSHA256") != row["audioSHA256"] or
               not isinstance(r.get("text"), str) or r.get("error")
               for r in (qwen, eleven)):
            raise ValueError(f"ASR output invalid or audio mismatch: {ident}")
        inputs.append((row, qwen, eleven))
    print(f"validated {len(inputs)}/{len(selected)} matched ASR pairs; references excluded from payload",
          flush=True)
    if args.dry_run:
        return
    key = args.key_file.read_text().strip()
    if not key:
        raise ValueError("Anthropic credential unavailable")
    config_hash = sha256(args.config.read_bytes()).hexdigest()
    args.output.mkdir(parents=True, exist_ok=True)

    def run(item):
        row, qwen, eleven = item
        ident = row["id"]
        target = args.output / f"{ident}.json"
        if target.exists():
            saved = read(target)
            if saved.get("audioSHA256") != row["audioSHA256"] or saved.get("configSHA256") != config_hash:
                raise ValueError(f"Stale Sonnet output: {ident}")
            if saved.get("finishReason") == "end_turn" and isinstance(saved.get("text"), str):
                return
            raise ValueError(f"Failed result requires explicit archive before retry: {target}")
        payload = correction_payload(config["correctionModel"], prompt, qwen["text"],
                                     eleven["text"], config["maxOutputTokens"])
        request = Request("https://api.anthropic.com/v1/messages",
                          data=json.dumps(payload, ensure_ascii=False).encode(),
                          headers={"x-api-key": key, "anthropic-version": "2023-06-01",
                                   "Content-Type": "application/json"})
        started = time.monotonic()
        result = None
        for attempt in range(3):
            try:
                with urlopen(request, timeout=90) as response:
                    raw = json.load(response)
                result = {"text": "".join(p.get("text", "") for p in raw.get("content", [])
                                            if p.get("type") == "text").strip(),
                          "finishReason": raw.get("stop_reason"),
                          "usage": raw.get("usage", {}), "modelVersion": raw.get("model")}
                break
            except HTTPError as error:
                try:
                    detail = json.load(error).get("error", {})
                except ValueError:
                    detail = {}
                if error.code in (429, 503) and attempt < 2:
                    time.sleep(3 * (attempt + 1))
                    continue
                result = {"error": {"code": error.code, "type": detail.get("type"),
                                    "message": str(detail.get("message", ""))[:160]}}
                break
            except (URLError, TimeoutError) as error:
                result = {"error": {"type": type(error).__name__}}
                break
        result.update(id=ident, audioSHA256=row["audioSHA256"], configSHA256=config_hash,
                      correctionMS=round((time.monotonic() - started) * 1000, 1),
                      primarySHA256=sha256(qwen["text"].encode()).hexdigest(),
                      alternativeSHA256=sha256(eleven["text"].encode()).hexdigest())
        target.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
        print(ident, result.get("finishReason", result.get("error")), result["correctionMS"],
              flush=True)

    with ThreadPoolExecutor(max_workers=config["concurrentCorrectionRequests"]) as pool:
        list(pool.map(run, inputs))


if __name__ == "__main__":
    main()
