#!/usr/bin/env python3
"""Compare Qwen + saved whole-file Batch transcript with existing E3; do not send reference."""

import argparse
from hashlib import sha256
import importlib.util
import json
from pathlib import Path
import time
from urllib.request import urlopen


def load_cross_model():
    path = Path(__file__).with_name("asr-correction-cross-model-v2.py")
    spec = importlib.util.spec_from_file_location("cross_model", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("config", type=Path)
    parser.add_argument("comparison", type=Path)
    parser.add_argument("prompt_config", type=Path)
    parser.add_argument("key_dir", type=Path)
    parser.add_argument("output_dir", type=Path)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()
    config = json.loads(args.config.read_text())
    for source, expected in ((args.comparison, config["comparisonSHA256"]),
                             (args.prompt_config, config["promptConfigSHA256"])):
        if sha256(source.read_bytes()).hexdigest() != expected:
            raise ValueError(f"Source changed: {source}")
    rows = json.loads(args.comparison.read_text())
    if [row["id"] for row in rows] != config["sampleIds"]:
        raise ValueError("Sample set changed")
    if any(not row["qwenE0"] or not row["sonioxAsyncWhole"] for row in rows):
        raise ValueError("Missing ASR transcript")
    print(f"validated {len(rows)} saved Qwen + Soniox whole-file pairs; no reference in payload", flush=True)
    if args.dry_run:
        return
    prompt = json.loads(args.prompt_config.read_text())["prompt"]
    model = config["model"]
    cross = load_cross_model()
    key = (args.key_dir / ".anthropic.key").read_text().strip()
    config_hash = sha256(args.config.read_bytes()).hexdigest()
    args.output_dir.mkdir(parents=True, exist_ok=True, mode=0o700)
    for row in rows:
        target = args.output_dir / f"{row['id']}.json"
        if target.exists():
            old = json.loads(target.read_text())
            if old.get("configSHA256") != config_hash:
                raise ValueError(f"Config changed: {target}")
            continue
        request = cross.request_for(model, prompt, row["qwenE0"], row["sonioxAsyncWhole"],
                                    key, config["maxOutputTokens"], config["temperature"])
        started = time.monotonic()
        with urlopen(request, timeout=120) as response:
            raw = json.load(response)
        result = cross.unpack(model, raw)
        result.update(id=row["id"], configSHA256=config_hash,
                      correctionMS=round((time.monotonic() - started) * 1000, 1))
        target.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
        print(row["id"], result["finishReason"], result["correctionMS"], flush=True)


if __name__ == "__main__":
    main()
