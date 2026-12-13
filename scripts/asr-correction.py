#!/usr/bin/env python3
"""Run paired correction requests and save private per-request evidence."""

import argparse
import base64
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import io
import json
from pathlib import Path
import re
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen
import wave


def wav_part(pcm):
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as audio:
        audio.setparams((1, 2, 16000, 0, "NONE", "not compressed"))
        audio.writeframes(pcm)
    return audio_part(buffer.getvalue())


def audio_part(wav):
    return {"type": "input_audio", "input_audio": {
        "data": base64.b64encode(wav).decode("ascii"), "format": "wav"}}


def request(config, key, primary, evidence=None):
    parts = [{"type": "text", "text": json.dumps({"primary_transcript": primary},
                                                 ensure_ascii=False)}]
    if evidence is not None:
        parts.append(evidence)
    payload = {
        "model": config["candidateModel"],
        "provider": {"only": [config["provider"]], "allow_fallbacks": False},
        "max_tokens": config["maxOutputTokens"],
        "messages": [{"role": "system", "content": config["prompt"]},
                     {"role": "user", "content": parts}],
    }
    if config.get("reasoning"):
        payload["reasoning"] = config["reasoning"]
    start = time.monotonic()
    call = Request("https://openrouter.ai/api/v1/chat/completions",
                   data=json.dumps(payload).encode(),
                   headers={"Authorization": f"Bearer {key}", "Content-Type": "application/json"})
    try:
        with urlopen(call, timeout=90) as response:
            result = json.load(response)
    except HTTPError as error:
        result = {"error": json.loads(error.read()).get("error", {"code": error.code})}
    except (URLError, TimeoutError) as error:
        result = {"error": {"type": type(error).__name__}}
    record = {"correctionMS": round((time.monotonic() - start) * 1000, 1),
              "response": result}
    choices = result.get("choices", [])
    if choices and choices[0].get("finish_reason") == "stop":
        content = choices[0]["message"].get("content")
        if isinstance(content, str):
            record["text"] = content.strip()
    return record


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("config", "key_file", "dataset", "baseline", "output"):
        parser.add_argument(name, type=Path)
    parser.add_argument("split", choices=("probe", "dev", "heldOut"))
    parser.add_argument("--probe-wav", type=Path)
    parser.add_argument("--authorize-dataset-upload", action="store_true")
    args = parser.parse_args()
    config = json.loads(args.config.read_text())
    key, = re.findall(r"sk-or-v1-[a-zA-Z0-9]+", args.key_file.read_text())
    target = args.output / args.split
    target.mkdir(parents=True, exist_ok=True, mode=0o700)

    def save(name, primary, evidence=None):
        path = target / f"{name}.json"
        if path.exists():
            previous = json.loads(path.read_text())
            if previous.get("configSHA256") != sha256(args.config.read_bytes()).hexdigest():
                raise ValueError(f"Different configuration for saved request: {name}")
            return previous
        row = request(config, key, primary, evidence)
        row["configSHA256"] = sha256(args.config.read_bytes()).hexdigest()
        with path.open("x") as file:
            json.dump(row, file, ensure_ascii=False, indent=2)
        response = row["response"]
        print(name, "ok" if "text" in row else response.get("error", "incomplete"),
              row["correctionMS"], response.get("provider"), response.get("usage", {}).get("cost"),
              flush=True)
        return row

    if args.split == "probe":
        save("text", "Move lunch to noon.")
        save("audio", "Move launch to noon.", audio_part(args.probe_wav.read_bytes()))
        return

    if not args.authorize_dataset_upload:
        parser.error("Confirm dataset transfer to the configured provider before running real samples.")

    probes = [json.loads((args.output / "probe" / f"{name}.json").read_text())
              for name in ("text", "audio")]
    expected_hash = sha256(args.config.read_bytes()).hexdigest()
    if any(p.get("configSHA256") != expected_hash or "text" not in p
           or p["response"].get("usage", {}).get("cost") is None for p in probes):
        raise SystemExit("Text and audio probes must succeed with this configuration and report cost.")
    index = json.loads((args.dataset / "reference-draft.json").read_text())
    samples = {row["id"]: row for row in index["samples"]}

    def run_case(case):
        primary, alternative = [
            json.loads((args.baseline / m / f"{case}.json").read_text())
            for m in ("qwen", config["alternative"])
        ]
        pcm = (args.dataset / samples[case]["pcm"]).read_bytes()
        if any(sha256(pcm).hexdigest() != row["audioSHA256"] for row in (primary, alternative)):
            raise ValueError(f"PCM mismatch for {case}")
        for arm, evidence in (("E1", None), ("E2", wav_part(pcm)), ("E3", {
            "type": "text", "text": json.dumps({"alternative_transcript": alternative["text"]},
                                               ensure_ascii=False)
        })):
            save(f"{case}-{arm}", primary["text"], evidence)

    with ThreadPoolExecutor(max_workers=3) as pool:
        list(pool.map(run_case, config[args.split]))


if __name__ == "__main__":
    main()
