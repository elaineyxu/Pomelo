#!/usr/bin/env python3
"""Score the bounded E4 file-ASR benchmark using the existing ASR edit metric."""

from hashlib import sha256
import json
from pathlib import Path
from runpy import run_path
import sys


fixed_config_path, fixed_dir, pause_config_path, pause_dir, v2_transcripts_path, usage_path, public_path, private_path = map(Path, sys.argv[1:])
fixed_config = json.loads(fixed_config_path.read_text())
pause_config = json.loads(pause_config_path.read_text())
source = json.loads(v2_transcripts_path.read_text())
usage = json.loads(usage_path.read_text())
helper = run_path(str(Path(__file__).with_name("asr-correction-score.py")))
tokens, edits, simplify = helper["tokens"], helper["edits"], helper["simplify"]
index = {model: {row["id"]: row for row in rows} for model, rows in source.items()}


def load_run(case, config_path, folder):
    raw = json.loads((folder / f"{case}.json").read_text())
    if raw["id"] != case or raw["configSHA256"] != sha256(config_path.read_bytes()).hexdigest():
        raise ValueError(f"Run/config mismatch: {case}")
    if raw["stitchedText"] is None or any("error" in chunk for chunk in raw["chunks"]):
        raise ValueError(f"Incomplete chunk run: {case}")
    return raw


private = []
public = []
for case in fixed_config["cases"]:
    case_id = case["id"]
    qwen = index["qwen"][case_id]
    streaming = index["soniox"][case_id]
    fixed = load_run(case_id, fixed_config_path, fixed_dir)
    pause = load_run(case_id, pause_config_path, pause_dir) if case_id in {x["id"] for x in pause_config["cases"]} else None
    texts = [fixed["whole"]["text"], fixed["stitchedText"]] + ([pause["stitchedText"]] if pause else [])
    normalized = simplify(texts)
    reference = qwen["scoredReference"]
    language = qwen["language"]
    reference_tokens = tokens(reference, language)
    scores = [edits(reference_tokens, tokens(text, language)) for text in normalized]
    logs = [row for row in usage if case_id in str(row.get("client_reference_id", ""))]
    fixed_logs = [row for row in logs if row["end_time"] < "2026-12-10T06:00:00Z"]
    pause_logs = [row for row in logs if row["end_time"] >= "2026-12-10T12:00:00Z"]
    if len(fixed_logs) != len(fixed["chunks"]) + 1 or (pause and len(pause_logs) != len(pause["chunks"])):
        raise ValueError(f"Usage log mismatch: {case_id}")
    row = {"id": case_id, "language": language, "audioSeconds": fixed["durationSeconds"],
           "referenceUnits": len(reference_tokens), "qwenE0Edits": qwen["edits"],
           "sonioxStreamingEdits": streaming["edits"], "sonioxAsyncWholeEdits": scores[0],
           "sonioxAsyncFixedChunkEdits": scores[1],
           "fixedChunkStopToReadyMS": fixed["lastChunkFinishAfterStopMS"],
           "wholeStopToReadyMS": fixed["wholeFinishAfterStopMS"],
           "fixedRunActualUSD": round(sum(float(r["cost_usd"]) for r in fixed_logs), 8),
           "fixedChunkRequestMS": [part["requestMS"] for part in fixed["chunks"]],
           "fixedChunkBoundariesSeconds": [round(part["coreEnd"], 2) for part in fixed["chunks"]]}
    if pause:
        row.update(pauseChunkEdits=scores[2], pauseChunkStopToReadyMS=pause["lastChunkFinishAfterStopMS"],
                   pauseRunActualUSD=round(sum(float(r["cost_usd"]) for r in pause_logs), 8),
                   pauseChunkBoundariesSeconds=[round(part["coreEnd"], 2) for part in pause["chunks"]])
    public.append(row)
    private.append({**row, "reference": reference, "qwenE0": qwen["text"],
                    "sonioxStreaming": streaming["text"], "sonioxAsyncWhole": texts[0],
                    "sonioxAsyncFixedChunks": texts[1],
                    "sonioxAsyncPauseChunks": texts[2] if pause else None})

out = {"id": fixed_config["id"], "sourceDataset": fixed_config["sourceDataset"],
       "method": "Three selected clips, all mixed Chinese-English; fixed 12-second chunks versus full file, plus one pause-aware chunk follow-up. Existing Qwen and Soniox streaming outputs reused. Audio sent to Soniox; no reference or transcripts sent. No fusion LLM.",
       "rows": public,
       "aggregateEditCounts": {name: sum(row[name] for row in public) for name in
           ("qwenE0Edits", "sonioxStreamingEdits", "sonioxAsyncWholeEdits", "sonioxAsyncFixedChunkEdits")},
       "referenceUnits": sum(row["referenceUnits"] for row in public),
       "fixedRunActualUSD": round(sum(row["fixedRunActualUSD"] for row in public), 8),
       "pauseRunActualUSD": round(sum(row.get("pauseRunActualUSD", 0) for row in public), 8),
       "limitations": ["Selected samples are not an independent model ranking", "No clip exceeds 60 seconds",
                       "Fixed chunks can bisect speech; pause-aware follow-up uses simple energy minima",
                       "Small sample and network load vary; timing is observed replay, not App end-to-end"]}
public_path.write_text(json.dumps(out, ensure_ascii=False, indent=2) + "\n")
private_path.write_text(json.dumps(private, ensure_ascii=False, indent=2) + "\n")
print(json.dumps({"aggregateEditCounts": out["aggregateEditCounts"], "fixedUSD": out["fixedRunActualUSD"],
                  "pauseUSD": out["pauseRunActualUSD"]}, ensure_ascii=False))
