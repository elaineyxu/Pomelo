#!/usr/bin/env python3
"""Run frozen E2/E3 correction over matched acceptance ASR outputs without references."""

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


ROOT = Path(__file__).resolve().parent.parent
RUNS = ROOT / "eval/asr/runs"
FROZEN = RUNS / "2026-12-12-correction-acceptance50-config.json"


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def read(path):
    return json.loads(path.read_text())


def active_key(path):
    lines = [line.strip() for line in path.read_text().splitlines() if line.strip()]
    if not lines:
        raise ValueError("Correction API key missing")
    return lines[-1], len(lines)


def wav_from_pcm(pcm):
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(16000)
        wav.writeframes(pcm)
    return buffer.getvalue()


def request_json(request):
    try:
        with urlopen(request, timeout=120) as response:
            return json.load(response), None
    except HTTPError as error:
        try:
            detail = json.load(error).get("error", {})
        except ValueError:
            detail = {}
        return None, {"code": error.code, "status": detail.get("status"),
                      "message": str(detail.get("message", ""))[:250]}
    except (URLError, TimeoutError) as error:
        return None, {"type": type(error).__name__, "message": str(error)[:150]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("arm", choices=["e2", "e3"])
    parser.add_argument("manifest", type=Path)
    parser.add_argument("pcm_root", type=Path)
    parser.add_argument("qwen", type=Path)
    parser.add_argument("alternative", type=Path)
    parser.add_argument("key_file", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--retry-quota-failures", action="store_true")
    parser.add_argument("--expected-count", type=int, default=50)
    args = parser.parse_args()
    freeze = read(FROZEN)
    freeze_meta = read(args.manifest.parent / "freeze.json")
    if digest(args.manifest) != freeze_meta["manifestSHA256"]:
        raise ValueError("Manifest changed after freeze")
    for source in freeze["frozenSources"].values():
        if digest(ROOT / source["path"]) != source["sha256"]:
            raise ValueError(f"Frozen source changed: {source['path']}")
    config = read(ROOT / freeze["frozenSources"]["E2Config" if args.arm == "e2" else "E3Config"]["path"])
    source_prompt = RUNS / config["sourceCorrectionConfig"]
    if digest(source_prompt) != config["sourceCorrectionConfigSHA256"]:
        raise ValueError("Correction prompt source changed")
    prompt = config.get("prompt") if args.arm == "e2" else read(source_prompt)["prompt"]
    cases = read(args.manifest)
    if len(cases) != args.expected_count or len({row["id"] for row in cases}) != args.expected_count:
        raise ValueError(f"Expected {args.expected_count} unique cases")
    inputs = []
    for row in cases:
        ident = row["id"]
        primary = read(args.qwen / f"{ident}.json")
        if primary.get("audioSHA256") != row["audioSHA256"] or not isinstance(primary.get("text"), str):
            raise ValueError(f"Bad Qwen input: {ident}")
        pcm = args.pcm_root / row["pcm"]
        if digest(pcm) != row["audioSHA256"]:
            raise ValueError(f"Audio changed: {ident}")
        alternative = None
        if args.arm == "e3":
            alternative = read(args.alternative / f"{ident}.json")
            if alternative.get("audioSHA256") != row["audioSHA256"] or not isinstance(alternative.get("text"), str):
                raise ValueError(f"Bad ElevenLabs input: {ident}")
        inputs.append((row, primary, alternative, pcm))
    print(f"validated {len(inputs)} {args.arm} requests; no reference loaded or sent", flush=True)
    if args.dry_run:
        return
    # The last line is the active key. Earlier keys remain in the local file only.
    key, key_line = active_key(args.key_file)
    print(f"using nonempty credential line {key_line}; key value hidden", flush=True)
    args.output.mkdir(parents=True, exist_ok=True)
    retry_archive = args.output / "quota-retry-archive"
    config_hash = digest(ROOT / freeze["frozenSources"]["E2Config" if args.arm == "e2" else "E3Config"]["path"])

    def run(item):
        row, primary, alternative, pcm = item
        ident = row["id"]
        target = args.output / f"{ident}.json"
        if target.exists():
            saved = read(target)
            if saved.get("audioSHA256") != row["audioSHA256"] or saved.get("configSHA256") != config_hash:
                raise ValueError(f"Stale correction output: {ident}")
            if isinstance(saved.get("text"), str):
                return
            if (not args.retry_quota_failures or
                    (saved.get("error") or {}).get("code") != 429):
                return
            retry_archive.mkdir(exist_ok=True)
            archive = retry_archive / f"{ident}.json"
            if archive.exists():
                raise ValueError(f"Quota retry archive already exists: {ident}")
            target.rename(archive)
        if args.arm == "e2":
            parts = [{"text": json.dumps({"primary_transcript": primary["text"]}, ensure_ascii=False)},
                     {"inlineData": {"mimeType": "audio/wav",
                                     "data": base64.b64encode(wav_from_pcm(pcm.read_bytes())).decode()}}]
            endpoint = f"https://generativelanguage.googleapis.com/v1beta/models/{config['model']}:generateContent"
            headers = {"x-goog-api-key": key, "Content-Type": "application/json"}
        else:
            parts = [{"type": "text", "text": json.dumps({"primary_transcript": primary["text"]}, ensure_ascii=False)},
                     {"type": "text", "text": json.dumps({"alternative_transcript": alternative["text"]}, ensure_ascii=False)}]
            endpoint = "https://api.anthropic.com/v1/messages"
            headers = {"x-api-key": key, "anthropic-version": "2023-06-01", "Content-Type": "application/json"}
        started = time.monotonic()
        attempts = []
        for maximum in ([config["generationConfig"]["maxOutputTokens"], 8192] if args.arm == "e2" else [config["maxOutputTokens"]]):
            if args.arm == "e2":
                generation = dict(config["generationConfig"], maxOutputTokens=maximum)
                payload = {"systemInstruction": {"parts": [{"text": prompt}]},
                           "contents": [{"role": "user", "parts": parts}], "generationConfig": generation}
            else:
                payload = {"model": config["correctionModel"], "system": prompt,
                           "messages": [{"role": "user", "content": parts}], "max_tokens": maximum}
            for retry in range(3):
                request = Request(endpoint, data=json.dumps(payload, ensure_ascii=False).encode(), headers=headers)
                raw, error = request_json(request)
                if error and error.get("code") in (429, 503) and retry < 2:
                    attempts.append({"maxOutputTokens": maximum, "error": error, "retry": retry})
                    time.sleep(3 * (retry + 1))
                    continue
                break
            if error:
                attempts.append({"maxOutputTokens": maximum, "error": error})
                break
            if args.arm == "e2":
                candidate = raw.get("candidates", [{}])[0]
                finish = candidate.get("finishReason", "UNKNOWN")
                content = "".join(p.get("text", "") for p in candidate.get("content", {}).get("parts", [])).strip()
                usage = raw.get("usageMetadata", {})
                model_version = raw.get("modelVersion")
            else:
                finish = raw.get("stop_reason", "UNKNOWN")
                content = "".join(p.get("text", "") for p in raw.get("content", []) if p.get("type") == "text").strip()
                usage = raw.get("usage", {})
                model_version = raw.get("model")
            attempts.append({"maxOutputTokens": maximum, "finishReason": finish,
                             "text": content, "usage": usage, "modelVersion": model_version})
            if finish != "MAX_TOKENS":
                break
        final = attempts[-1]
        valid = final.get("finishReason") in ("STOP", "end_turn") and isinstance(final.get("text"), str)
        result = {"id": ident, "arm": args.arm, "text": final.get("text") if valid else None,
                  "finishReason": final.get("finishReason"), "error": final.get("error"),
                  "attempts": attempts, "correctionMS": round((time.monotonic()-started)*1000, 1),
                  "audioSHA256": row["audioSHA256"], "configSHA256": config_hash,
                  "primarySHA256": sha256(primary["text"].encode()).hexdigest()}
        if alternative:
            result["alternativeSHA256"] = sha256(alternative["text"].encode()).hexdigest()
        target.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
        print(ident, final.get("finishReason", final.get("error")), result["correctionMS"], flush=True)

    with ThreadPoolExecutor(max_workers=2) as pool:
        list(pool.map(run, inputs))


if __name__ == "__main__":
    main()
