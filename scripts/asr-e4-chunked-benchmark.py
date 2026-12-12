#!/usr/bin/env python3
"""Replay a few frozen recordings into Soniox file ASR during simulated capture."""

from concurrent.futures import ThreadPoolExecutor
from array import array
from hashlib import sha256
from io import BytesIO
import json
from pathlib import Path
import sys
import time
import urllib.error
import urllib.request
import uuid
import wave


BASE = "https://api.soniox.com/v1"


def request_json(key, method, path, payload=None, filename=None, wav_bytes=None):
    headers = {"Authorization": "Bearer " + key}
    if wav_bytes is not None:
        boundary = "pomelo-" + uuid.uuid4().hex
        body = (f"--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"{filename}\"\r\n"
                "Content-Type: audio/wav\r\n\r\n").encode() + wav_bytes + f"\r\n--{boundary}--\r\n".encode()
        headers["Content-Type"] = "multipart/form-data; boundary=" + boundary
    elif payload is not None:
        body = json.dumps(payload).encode()
        headers["Content-Type"] = "application/json"
    else:
        body = None
    req = urllib.request.Request(BASE + path, data=body, headers=headers, method=method)
    with urllib.request.urlopen(req, timeout=40) as response:
        if response.status == 204:
            return {}
        return json.load(response)


def wav_slice(raw, start, end):
    with wave.open(BytesIO(raw), "rb") as src:
        rate, channels, width = src.getframerate(), src.getnchannels(), src.getsampwidth()
        src.setpos(int(start * rate))
        frames = src.readframes(int((end - start) * rate))
    out = BytesIO()
    with wave.open(out, "wb") as dst:
        dst.setnchannels(channels)
        dst.setsampwidth(width)
        dst.setframerate(rate)
        dst.writeframes(frames)
    return out.getvalue()


def low_energy_boundaries(raw, duration, size):
    with wave.open(BytesIO(raw), "rb") as src:
        if src.getnchannels() != 1 or src.getsampwidth() != 2:
            raise ValueError("Low-energy boundaries require mono 16-bit PCM WAV")
        rate = src.getframerate()
        samples = array("h", src.readframes(src.getnframes()))
    boundaries = []
    previous = 0.0
    while previous + size + 4 < duration:
        target = previous + size
        candidates = []
        for tenth in range(round((target - 3) * 10), round((target + 3) * 10) + 1):
            center = tenth / 10
            if center - previous < 8 or duration - center < 4:
                continue
            lo, hi = max(0, round((center - 0.15) * rate)), min(len(samples), round((center + 0.15) * rate))
            energy = sum(abs(value) for value in samples[lo:hi]) / max(1, hi - lo)
            candidates.append((energy, abs(center - target), center))
        if not candidates:
            break
        chosen = min(candidates)[2]
        boundaries.append(chosen)
        previous = chosen
    return boundaries


def segments(duration, size, overlap, boundaries=None):
    result = []
    cuts = [0, *(boundaries if boundaries is not None else
                 [min(index * size, duration) for index in range(1, int((duration - 1e-9) // size) + 1)]), duration]
    cuts = sorted(set(cuts))
    for index, (core_start, core_end) in enumerate(zip(cuts, cuts[1:])):
        result.append({"index": index, "coreStart": core_start, "coreEnd": core_end,
                       "audioStart": max(0, core_start - overlap),
                       "audioEnd": min(duration, core_end + overlap)})
    return result


def stitched_text(parts):
    chunks = []
    for part in sorted(parts, key=lambda p: p["index"]):
        chosen = []
        for token in part["tokens"]:
            midpoint = part["audioStart"] + (token["start_ms"] + token["end_ms"]) / 2000
            if part["coreStart"] <= midpoint < part["coreEnd"]:
                chosen.append(token["text"])
        chunks.append("".join(chosen).strip())
    return " ".join(chunk for chunk in chunks if chunk)


def transcribe(key, case, name, wav_bytes, release_at, started, max_wait):
    time.sleep(max(0, started + release_at - time.monotonic()))
    sent_at = time.monotonic()
    file_id = job_id = None
    try:
        uploaded = request_json(key, "POST", "/files", filename=f"{case}-{name}.wav", wav_bytes=wav_bytes)
        file_id = uploaded["id"]
        created = request_json(key, "POST", "/transcriptions", {"model": "stt-async-v6", "file_id": file_id,
                                "client_reference_id": f"pomelo-e4-{case}-{name}"})
        job_id = created["id"]
        deadline = time.monotonic() + max_wait
        while time.monotonic() < deadline:
            status = request_json(key, "GET", "/transcriptions/" + job_id)
            if status["status"] in ("completed", "error", "failed"):
                break
            time.sleep(0.35)
        else:
            raise TimeoutError(f"transcription {job_id} timed out")
        if status["status"] != "completed":
            raise RuntimeError(f"{status['status']}: {status.get('error_type')}")
        output = request_json(key, "GET", "/transcriptions/" + job_id + "/transcript")
        return {"name": name, "releaseAtSeconds": release_at,
                "sentAtSeconds": round(sent_at - started, 3),
                "completedAtSeconds": round(time.monotonic() - started, 3),
                "requestMS": round((time.monotonic() - sent_at) * 1000),
                "text": output["text"], "tokens": output.get("tokens", []),
                "audioDurationMS": status.get("audio_duration_ms"),
                "fileId": file_id, "transcriptionId": job_id}
    except (urllib.error.HTTPError, urllib.error.URLError, TimeoutError, RuntimeError) as error:
        detail = error.read().decode()[:350] if isinstance(error, urllib.error.HTTPError) else str(error)[:350]
        return {"name": name, "releaseAtSeconds": release_at,
                "sentAtSeconds": round(sent_at - started, 3),
                "completedAtSeconds": round(time.monotonic() - started, 3),
                "requestMS": round((time.monotonic() - sent_at) * 1000),
                "error": detail, "fileId": file_id, "transcriptionId": job_id}
    finally:
        if file_id and job_id:
            try:
                request_json(key, "DELETE", "/transcriptions/" + job_id)
            except (urllib.error.HTTPError, urllib.error.URLError):
                pass
        if file_id:
            try:
                request_json(key, "DELETE", "/files/" + file_id)
            except (urllib.error.HTTPError, urllib.error.URLError):
                pass


def main():
    config_path, audio_dir, key_path, output_dir = map(Path, sys.argv[1:5])
    dry_run = "--dry-run" in sys.argv[5:]
    config = json.loads(config_path.read_text())
    output_dir.mkdir(parents=True, exist_ok=True)
    jobs = []
    for case in config["cases"]:
        path = audio_dir / (case["id"] + ".wav")
        raw = path.read_bytes()
        if sha256(raw).hexdigest() != case["wavSHA256"]:
            raise ValueError(f"Audio changed: {case['id']}")
        with wave.open(BytesIO(raw), "rb") as wav:
            duration = wav.getnframes() / wav.getframerate()
        boundaries = (low_energy_boundaries(raw, duration, config["chunkSeconds"])
                      if config.get("boundaryStrategy") == "low_energy" else None)
        parts = segments(duration, config["chunkSeconds"], config["overlapSeconds"], boundaries)
        if len(parts) > config["maxSegmentsPerCase"]:
            raise ValueError("Segment limit exceeded")
        print(case["id"], round(duration, 2), "seconds;", len(parts), "segments", flush=True)
        jobs.append((case, raw, duration, parts))
    if dry_run:
        return
    key = key_path.read_text().strip()
    for case, raw, duration, parts in jobs:
        target = output_dir / (case["id"] + ".json")
        if target.exists():
            raise FileExistsError(target)
        started = time.monotonic()
        with ThreadPoolExecutor(max_workers=len(parts) + 1) as pool:
            futures = []
            for part in parts:
                clip = wav_slice(raw, part["audioStart"], part["audioEnd"])
                futures.append((part, pool.submit(transcribe, key, case["id"], f"chunk-{part['index']}",
                                                   clip, part["audioEnd"], started, config["maxWaitSeconds"])))
            if config.get("includeWholeFile", True):
                futures.append(({"index": -1}, pool.submit(transcribe, key, case["id"], "whole",
                                                            raw, duration, started, config["maxWaitSeconds"])))
            outputs = [{**part, **future.result()} for part, future in futures]
        chunk_results = [r for r in outputs if r["index"] >= 0]
        whole = next((r for r in outputs if r["index"] == -1), None)
        stitched = stitched_text(chunk_results) if all("tokens" in r for r in chunk_results) else None
        result = {"id": case["id"], "durationSeconds": round(duration, 3), "model": "stt-async-v6",
                  "chunks": chunk_results, "whole": whole, "stitchedText": stitched,
                  "lastChunkFinishAfterStopMS": round(1000 * (max(r["completedAtSeconds"] for r in chunk_results) - duration)),
                  "wholeFinishAfterStopMS": round(1000 * (whole["completedAtSeconds"] - duration)) if whole else None,
                  "configSHA256": sha256(config_path.read_bytes()).hexdigest()}
        target.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
        print(case["id"], "chunk tail", result["lastChunkFinishAfterStopMS"],
              "whole tail", result["wholeFinishAfterStopMS"],
              "errors", sum("error" in x for x in outputs), flush=True)


if __name__ == "__main__":
    main()
