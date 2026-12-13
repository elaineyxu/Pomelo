#!/usr/bin/env python3
"""Run frozen v2 correction arms against existing ASR finals, without reference text."""
import base64
import argparse
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import io
import json
from pathlib import Path
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen
import wave

parser = argparse.ArgumentParser(description=__doc__)
for name in ("config", "key_file", "v2_run", "original_audio", "supplemental_audio", "output_dir"):
    parser.add_argument(name, type=Path)
parser.add_argument("--dry-run", action="store_true")
parser.add_argument("--limit", type=int)
args = parser.parse_args()
config_path, key_file, v2_run = args.config, args.key_file, args.v2_run
original_audio, supplemental_audio, output_dir = args.original_audio, args.supplemental_audio, args.output_dir
config = json.loads(config_path.read_text())
config_hash = sha256(config_path.read_bytes()).hexdigest()
for file, field in (("case-manifest.json", "v2ManifestSHA256"),
                    ("scored-transcripts.json", "v2TranscriptsSHA256")):
    if sha256((v2_run / file).read_bytes()).hexdigest() != config[field]:
        raise ValueError(f"Source changed: {file}")
case_manifest = json.loads((v2_run / "case-manifest.json").read_text())
transcripts = json.loads((v2_run / "scored-transcripts.json").read_text())
if "sampleIds" in config:
    chosen = set(config["sampleIds"])
    case_manifest = [case for case in case_manifest if case["id"] in chosen]
    if len(chosen) != len(config["sampleIds"]) or len(case_manifest) != len(chosen):
        raise ValueError("Invalid sample selection")
by_model = {model: {row["id"]: row for row in rows} for model, rows in transcripts.items()}
url = f'https://generativelanguage.googleapis.com/v1beta/models/{config["model"]}:generateContent'
print(f"validated {len(case_manifest)} cases, {len(config['arms'])} arms; no reference in payload", flush=True)
if args.dry_run:
    raise SystemExit(0)
key = key_file.read_text().strip()
output_dir.mkdir(parents=True, exist_ok=True, mode=0o700)


def wav_from_pcm(pcm):
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as audio:
        audio.setnchannels(1)
        audio.setsampwidth(2)
        audio.setframerate(16000)
        audio.writeframes(pcm)
    return buffer.getvalue()


def run(case, arm):
    case_id = case["id"]
    target = output_dir / arm / f"{case_id}.json"
    target.parent.mkdir(exist_ok=True)
    if target.exists():
        result = json.loads(target.read_text())
        if result.get("configSHA256") != config_hash:
            raise ValueError(f"Different config: {target}")
        return
    primary = by_model["qwen"][case_id]
    parts = [{"text": json.dumps({"primary_transcript": primary["text"]}, ensure_ascii=False)}]
    if arm in ("E2", "E5-audio-elevenlabs"):
        audio_root = original_audio if case["cohort"] == "human_original" else supplemental_audio
        pcm = (audio_root / case["pcm"]).read_bytes()
        if sha256(pcm).hexdigest() != case["audioSHA256"]:
            raise ValueError(f"Audio mismatch: {case_id}")
        parts.append({"inlineData": {"mimeType": "audio/wav",
                                     "data": base64.b64encode(wav_from_pcm(pcm)).decode("ascii")}})
    if arm in ("E3-elevenlabs", "E3-soniox", "E5-audio-elevenlabs"):
        alternative_name = "elevenlabs" if arm == "E5-audio-elevenlabs" else arm[3:]
        alternative = by_model[alternative_name][case_id]
        if alternative["audioSHA256"] != primary["audioSHA256"]:
            raise ValueError(f"ASR input mismatch: {case_id}")
        parts.append({"text": json.dumps({"alternative_transcript": alternative["text"]},
                                         ensure_ascii=False)})
    payload = {
        "systemInstruction": {"parts": [{"text": config["prompt"]}]},
        "contents": [{"role": "user", "parts": parts}],
        "generationConfig": config["generationConfig"],
    }
    request = Request(url, data=json.dumps(payload).encode(),
                      headers={"x-goog-api-key": key, "Content-Type": "application/json"})
    started = time.monotonic()
    for attempt in range(4):
        try:
            with urlopen(request, timeout=90) as response:
                raw = json.load(response)
            candidate = raw.get("candidates", [{}])[0]
            finish = candidate.get("finishReason", "UNKNOWN")
            content = "".join(part.get("text", "") for part in
                              candidate.get("content", {}).get("parts", [])).strip()
            result = {"text": content if finish == "STOP" else None,
                      "finishReason": finish,
                      "usage": raw.get("usageMetadata", {}),
                      "modelVersion": raw.get("modelVersion")}
            break
        except HTTPError as error:
            detail = json.load(error).get("error", {})
            if error.code in (429, 503) and attempt < 3:
                time.sleep(3 * (attempt + 1))
                continue
            result = {"error": {"code": error.code, "status": detail.get("status"),
                                "message": detail.get("message", "")[:250]}}
            break
        except (URLError, TimeoutError) as error:
            result = {"error": {"type": type(error).__name__,
                                "message": str(error)[:150]}}
            break
    result.update(id=case_id, arm=arm, audioSHA256=case["audioSHA256"],
                  correctionMS=round((time.monotonic() - started) * 1000, 1),
                  configSHA256=config_hash)
    target.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(case_id, arm, result.get("finishReason", result.get("error")),
          result["correctionMS"], flush=True)


with ThreadPoolExecutor(max_workers=config["concurrentRequests"]) as pool:
    list(pool.map(lambda item: run(*item),
                  ((case, arm) for case in (case_manifest[:args.limit] if args.limit else case_manifest)
                   for arm in config["arms"])))
