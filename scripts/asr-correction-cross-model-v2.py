#!/usr/bin/env python3
"""Run a frozen E3 text-only cross-model diagnostic; never send reference text."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
from itertools import islice
import json
from pathlib import Path
import time
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen


def read(path):
    return json.loads(path.read_text())


def correction_prompt(config, source):
    """Allow a frozen screening prompt while retaining the historical default."""
    return config.get("prompt", source["prompt"])


def request_for(model, prompt, primary, alternative, key, maximum, temperature):
    parts = [json.dumps({"primary_transcript": primary}, ensure_ascii=False),
             json.dumps({"alternative_transcript": alternative}, ensure_ascii=False)]
    if model["provider"] == "openai-direct":
        url = "https://api.openai.com/v1/responses"
        headers = {"Authorization": "Bearer " + key, "Content-Type": "application/json"}
        payload = {"model": model["model"], "instructions": prompt,
                   "input": [{"role": "user", "content": [{"type": "input_text", "text": text} for text in parts]}],
                   "reasoning": {"effort": model["reasoningEffort"]},
                   "temperature": temperature, "max_output_tokens": maximum}
    elif model["provider"] == "anthropic-direct":
        url = "https://api.anthropic.com/v1/messages"
        headers = {"x-api-key": key, "anthropic-version": "2023-06-01", "Content-Type": "application/json"}
        payload = {"model": model["model"], "system": prompt,
                   "messages": [{"role": "user", "content": [{"type": "text", "text": text} for text in parts]}],
                   "max_tokens": maximum}
    elif model["provider"] == "openrouter":
        url = "https://openrouter.ai/api/v1/chat/completions"
        headers = {"Authorization": "Bearer " + key, "Content-Type": "application/json"}
        payload = {"model": model["model"],
                   "messages": [{"role": "system", "content": prompt},
                                {"role": "user", "content": "\n".join(parts)}],
                   "temperature": temperature, "max_tokens": maximum,
                   "provider": {"allow_fallbacks": False}}
        if model.get("reasoningEffort"):
            payload["reasoning"] = {"effort": model["reasoningEffort"]}
    else:
        raise ValueError(model["provider"])
    return Request(url, data=json.dumps(payload).encode(), headers=headers)


def unpack(model, raw):
    if model["provider"] == "openai-direct":
        content = "".join(part.get("text", "") for item in raw.get("output", [])
                          for part in item.get("content", []) if part.get("type") == "output_text")
        usage = raw.get("usage", {})
        return {"text": content.strip(), "finishReason": raw.get("status"),
                "usage": usage, "modelVersion": raw.get("model")}
    if model["provider"] == "openrouter":
        choice = raw.get("choices", [{}])[0]
        return {"text": (choice.get("message", {}).get("content") or "").strip(),
                "finishReason": choice.get("finish_reason"), "usage": raw.get("usage", {}),
                "modelVersion": raw.get("model"), "provider": raw.get("provider")}
    content = "".join(part.get("text", "") for part in raw.get("content", []) if part.get("type") == "text")
    return {"text": content.strip(), "finishReason": raw.get("stop_reason"),
            "usage": raw.get("usage", {}), "modelVersion": raw.get("model")}


def generate_with_limits(limits, invoke):
    attempts = []
    for maximum in limits:
        started = time.monotonic()
        result = invoke(maximum)
        attempts.append({"maxOutputTokens": maximum,
                         "correctionMS": round((time.monotonic() - started) * 1000, 1),
                         **result})
        if result.get("finishReason") != "length":
            break
    result["attempts"] = attempts
    result["totalUsageCostUSD"] = round(sum(a.get("usage", {}).get("cost", 0) for a in attempts), 9)
    return result


def validate_ids(ids, manifest, expected_count):
    if (not isinstance(expected_count, int) or expected_count <= 0 or
            len(ids) != expected_count or len(set(ids)) != expected_count or
            not set(ids) <= {row["id"] for row in manifest}):
        raise ValueError("Invalid diagnostic sample set")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("config", "full_config", "v2_run", "key_dir", "output_dir"):
        parser.add_argument(name, type=Path)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--limit", type=int)
    args = parser.parse_args()
    config, full = read(args.config), read(args.full_config)
    config_hash = sha256(args.config.read_bytes()).hexdigest()
    if sha256(args.full_config.read_bytes()).hexdigest() != config["sourceCorrectionConfigSHA256"]:
        raise ValueError("Correction prompt source changed")
    for file, field in (("case-manifest.json", "v2ManifestSHA256"),
                        ("scored-transcripts.json", "v2TranscriptsSHA256")):
        if sha256((args.v2_run / file).read_bytes()).hexdigest() != config[field]:
            raise ValueError(f"v2 source changed: {file}")
    manifest = read(args.v2_run / "case-manifest.json")
    transcripts = read(args.v2_run / "scored-transcripts.json")
    indexes = {model: {row["id"]: row for row in rows} for model, rows in transcripts.items()}
    ids = [case for cases in config["sampleGroups"].values() for case in cases]
    expected_count = config.get("expectedSampleCount", 24)
    validate_ids(ids, manifest, expected_count)
    cases = {row["id"]: row for row in manifest}
    for case in ids:
        for model in ("qwen", "elevenlabs"):
            if indexes[model][case]["audioSHA256"] != cases[case]["audioSHA256"]:
                raise ValueError(f"ASR final mismatch: {case}/{model}")
    selected_pairs = {tuple(pair) for pair in config.get("caseModelPairs", [])}
    if selected_pairs and (len(selected_pairs) != len(config["caseModelPairs"]) or
                           not selected_pairs <= {(case, model["model"]) for case in ids for model in config["models"]}):
        raise ValueError("Invalid case-model pair selection")
    limits = [config["maxOutputTokens"], *config.get("retryMaxOutputTokens", [])]
    if any(not isinstance(limit, int) or limit <= 0 for limit in limits) or limits != sorted(set(limits)):
        raise ValueError("Output token limits must be positive, unique and increasing")
    count = len(selected_pairs) if selected_pairs else len(ids) * len(config["models"])
    print(f"validated {len(ids)} cases, {len(config['models'])} models, {count} selected pairs; no reference in payload", flush=True)
    if args.dry_run:
        return
    keys = {"openai-direct": (args.key_dir / ".openai.key").read_text().strip(),
            "anthropic-direct": (args.key_dir / ".anthropic.key").read_text().strip(),
            "openrouter": (args.key_dir / ".openrouter.key").read_text().strip()}
    args.output_dir.mkdir(parents=True, exist_ok=True, mode=0o700)

    def run(case, model):
        provider = model["provider"]
        target = args.output_dir / model["model"] / f"{case}.json"
        target.parent.mkdir(parents=True, exist_ok=True)
        if target.exists():
            result = read(target)
            if result.get("configSHA256") != config_hash:
                raise ValueError(f"Config mismatch: {target}")
            return
        started = time.monotonic()
        def invoke(maximum):
            request = request_for(model, correction_prompt(config, full), indexes["qwen"][case]["text"],
                                  indexes["elevenlabs"][case]["text"], keys[provider],
                                  maximum, config["temperature"])
            for transport_attempt in range(4):
                try:
                    with urlopen(request, timeout=120) as response:
                        raw = json.load(response)
                    result = unpack(model, raw)
                    break
                except HTTPError as error:
                    try:
                        detail = json.load(error)
                    except ValueError:
                        detail = {}
                    if error.code in (429, 503) and transport_attempt < 3:
                        time.sleep(3 * (transport_attempt + 1))
                        continue
                    result = {"error": {"code": error.code, "detail": str(detail)[:250]}}
                    break
                except (URLError, TimeoutError) as error:
                    result = {"error": {"type": type(error).__name__, "message": str(error)[:150]}}
                    break
            return result
        result = generate_with_limits(limits, invoke)
        result.update(id=case, provider=provider, model=model["model"],
                      audioSHA256=cases[case]["audioSHA256"], configSHA256=config_hash,
                      correctionMS=round((time.monotonic() - started) * 1000, 1))
        target.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
        print(case, model["model"], result.get("finishReason", result.get("error")),
              result["correctionMS"], flush=True)

    with ThreadPoolExecutor(max_workers=config["concurrentRequests"]) as pool:
        jobs = ((case, model) for case in ids for model in config["models"]
                if not selected_pairs or (case, model["model"]) in selected_pairs)
        list(pool.map(lambda item: run(*item), islice(jobs, args.limit) if args.limit else jobs))


if __name__ == "__main__":
    main()
