#!/usr/bin/env python3
"""Small E3 model swap: reuse frozen Qwen/ElevenLabs transcripts, never send references."""

import argparse
import json
import time
from hashlib import sha256
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.request import Request, urlopen

CASES = ["A-ZH-01", "A-ZH-08", "A-ZH-15", "A-ZH-16", "A-EN-02", "A-EN-04",
         "A-EN-10", "A-MIX-05", "A-MIX-09", "A-MIX-12", "A-MIX-16", "A-NS-01"]
MODELS = ("gemini-3.8-flash", "gemini-3.8-flash-low", "minimax/minimax-m3.1-flash",
          "gemini-3.6-flash-minimal", "claude-haiku-5-5-no-thinking", "gpt-6.1-terra",
          "z-ai/glm-5.3-flashx")


def read(path):
    return json.loads(path.read_text())


def request(model, prompt, primary, alternative, key):
    parts = [json.dumps({"primary_transcript": primary}, ensure_ascii=False),
             json.dumps({"alternative_transcript": alternative}, ensure_ascii=False)]
    if model.startswith("gemini-"):
        actual = "gemini-3.6-flash" if model.startswith("gemini-3.6") else "gemini-3.8-flash"
        url = f"https://generativelanguage.googleapis.com/v1beta/models/{actual}:generateContent"
        headers = {"x-goog-api-key": key, "Content-Type": "application/json"}
        body = {"systemInstruction": {"parts": [{"text": prompt}]},
                "contents": [{"role": "user", "parts": [{"text": text} for text in parts]}],
                "generationConfig": {"temperature": 0, "maxOutputTokens": 4096}}
        if model.endswith("-low"):
            body["generationConfig"]["thinkingConfig"] = {"thinkingLevel": "low"}
        if model.endswith("-minimal"):
            body["generationConfig"]["thinkingConfig"] = {"thinkingLevel": "minimal"}
    elif model.startswith("claude-"):
        url = "https://api.anthropic.com/v1/messages"
        headers = {"x-api-key": key, "anthropic-version": "2023-06-01", "Content-Type": "application/json"}
        body = {"model": "claude-haiku-5-5", "system": prompt,
                "messages": [{"role": "user", "content": [{"type": "text", "text": text} for text in parts]}],
                "max_tokens": 2048, "thinking": {"type": "disabled"}}
    elif model.startswith("gpt-"):
        url = "https://api.openai.com/v1/responses"
        headers = {"Authorization": "Bearer " + key, "Content-Type": "application/json"}
        body = {"model": model, "instructions": prompt,
                "input": [{"role": "user", "content": [{"type": "input_text", "text": text} for text in parts]}],
                "reasoning": {"effort": "none"}, "temperature": 0, "max_output_tokens": 2048}
    else:
        url = "https://openrouter.ai/api/v1/chat/completions"
        headers = {"Authorization": "Bearer " + key, "Content-Type": "application/json"}
        body = {"model": model, "messages": [{"role": "system", "content": prompt},
                {"role": "user", "content": "\n".join(parts)}],
                "temperature": 0, "max_tokens": 4096, "reasoning": {"effort": "low"},
                "provider": {"allow_fallbacks": False}}
    return Request(url, data=json.dumps(body, ensure_ascii=False).encode(), headers=headers)


def unpack(model, raw):
    if model.startswith("gemini-"):
        candidate = raw.get("candidates", [{}])[0]
        return ("".join(p.get("text", "") for p in candidate.get("content", {}).get("parts", [])).strip(),
                candidate.get("finishReason"), raw.get("usageMetadata", {}), raw.get("modelVersion"))
    if model.startswith("claude-"):
        return ("".join(p.get("text", "") for p in raw.get("content", []) if p.get("type") == "text").strip(),
                raw.get("stop_reason"), raw.get("usage", {}), raw.get("model"))
    if model.startswith("gpt-"):
        return ("".join(p.get("text", "") for item in raw.get("output", [])
                        for p in item.get("content", []) if p.get("type") == "output_text").strip(),
                raw.get("status"), raw.get("usage", {}), raw.get("model"))
    choice = raw.get("choices", [{}])[0]
    return ((choice.get("message", {}).get("content") or "").strip(), choice.get("finish_reason"),
            raw.get("usage", {}), raw.get("model"))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("dataset", type=Path)
    parser.add_argument("key_dir", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--model", choices=MODELS, action="append")
    parser.add_argument("--case", choices=CASES, action="append")
    parser.add_argument("--all", action="store_true", help="Run all cases in the frozen manifest")
    args = parser.parse_args()
    prompt_file = Path(__file__).resolve().parents[1] / "eval/asr/runs/2026-12-09-correction-full100-v2-config.json"
    prompt = read(prompt_file)["prompt"]
    manifest = read(args.dataset / "case-manifest.json")
    hashes = {row["id"]: row["audioSHA256"] for row in manifest}
    assert len(CASES) == len(set(CASES)) and set(CASES) <= set(hashes)
    selected = list(hashes) if args.all else (args.case or CASES)
    for ident in selected:
        for source in ("qwen", "elevenlabs", "e3"):
            assert read(args.dataset / source / f"{ident}.json")["audioSHA256"] == hashes[ident]
    models = args.model or MODELS
    print(f"validated {len(selected)} same-audio cases; {len(models)} models; references not loaded", flush=True)
    if args.dry_run:
        return
    google_key = (args.key_dir / ".google.key").read_text().splitlines()[-1].strip()
    openrouter_key = (args.key_dir / ".openrouter.key").read_text().splitlines()[-1].strip()
    keys = {MODELS[0]: google_key, MODELS[1]: google_key, MODELS[3]: google_key,
            MODELS[2]: openrouter_key, MODELS[6]: openrouter_key,
            MODELS[4]: (args.key_dir / ".anthropic.key").read_text().splitlines()[-1].strip(),
            MODELS[5]: (args.key_dir / ".openai.key").read_text().splitlines()[-1].strip()}
    args.output.mkdir(parents=True, exist_ok=True)
    for ident in selected:
        primary = read(args.dataset / "qwen" / f"{ident}.json")["text"]
        alternative = read(args.dataset / "elevenlabs" / f"{ident}.json")["text"]
        for model in models:
            target = args.output / model.replace("/", "_") / f"{ident}.json"
            target.parent.mkdir(parents=True, exist_ok=True)
            if target.exists():
                continue
            started = time.monotonic()
            attempts = []
            for retry in range(3):
                try:
                    with urlopen(request(model, prompt, primary, alternative, keys[model]), timeout=90) as response:
                        raw = json.load(response)
                    text, finish, usage, actual = unpack(model, raw)
                    result = {"text": text, "finishReason": finish, "usage": usage, "actualModel": actual}
                    break
                except HTTPError as error:
                    detail = {"status": error.code, "body": error.read(300).decode(errors="replace")}
                    attempts.append(detail)
                    if error.code in (429, 503) and retry < 2:
                        time.sleep(3 * (retry + 1))
                        continue
                    result = {"error": detail}
                    break
                except (URLError, TimeoutError) as error:
                    result = {"error": {"type": type(error).__name__, "detail": str(error)[:150]}}
                    break
            if attempts:
                result["transportAttempts"] = attempts
            result.update(id=ident, model=model, audioSHA256=hashes[ident],
                          promptSHA256=sha256(prompt.encode()).hexdigest(),
                          primarySHA256=sha256(primary.encode()).hexdigest(),
                          alternativeSHA256=sha256(alternative.encode()).hexdigest(),
                          correctionMS=round((time.monotonic() - started) * 1000, 1))
            target.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
            print(ident, model, result.get("finishReason", result.get("error", {}).get("status")),
                  result["correctionMS"], flush=True)


if __name__ == "__main__":
    main()
