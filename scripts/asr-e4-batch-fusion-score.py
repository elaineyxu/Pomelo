#!/usr/bin/env python3
"""Score the saved three-case Batch fusion probe against matched streaming E3."""

import argparse
from hashlib import sha256
import json
from pathlib import Path
from runpy import run_path


def read(path):
    return json.loads(path.read_text())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("config", "comparison", "responses", "streaming_scored", "public_output", "private_output"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    config = read(args.config)
    if sha256(args.comparison.read_bytes()).hexdigest() != config["comparisonSHA256"]:
        raise ValueError("Batch comparison changed")
    rows = read(args.comparison)
    if [r["id"] for r in rows] != config["sampleIds"]:
        raise ValueError("Sample set changed")
    streaming = {r["id"]: r for r in read(args.streaming_scored)["rows"]}
    helper = run_path(str(Path(__file__).with_name("asr-correction-score.py")))
    tokens, edits, simplify = helper["tokens"], helper["edits"], helper["simplify"]
    config_hash = sha256(args.config.read_bytes()).hexdigest()
    raw = [read(args.responses / f"{r['id']}.json") for r in rows]
    normalized = simplify([r["text"] for r in raw])
    public, private = [], []
    for row, response, norm in zip(rows, raw, normalized):
        case = row["id"]
        if (response.get("configSHA256") != config_hash or response.get("id") != case or
                response.get("finishReason") != "end_turn"):
            raise ValueError(f"Invalid response: {case}")
        reference = tokens(row["reference"], row["language"])
        batch_fusion_edits = edits(reference, tokens(norm, row["language"]))
        stream = streaming[case]["models"][config["model"]["model"]]
        usage = response["usage"]
        correction_cost = (usage["input_tokens"] * config["model"]["inputUSDPerMillion"] +
                           usage["output_tokens"] * config["model"]["outputUSDPerMillion"]) / 1_000_000
        public.append({"id": case, "referenceUnits": len(reference), "qwenEdits": row["qwenE0Edits"],
                       "sonioxBatchEdits": row["sonioxAsyncWholeEdits"],
                       "qwenElevenlabsSonnetEdits": stream["edits"],
                       "qwenBatchSonnetEdits": batch_fusion_edits,
                       "batchReadyAfterStopMS": row["wholeStopToReadyMS"],
                       "batchFusionCorrectionMS": response["correctionMS"],
                       "batchPlusFusionSimulatedAfterStopMS": round(row["wholeStopToReadyMS"] + response["correctionMS"], 1),
                       "batchFusionCorrectionUSD": round(correction_cost, 9)})
        private.append({"id": case, "reference": row["reference"], "qwen": row["qwenE0"],
                        "elevenlabs": streaming[case]["elevenlabs"], "sonioxBatch": row["sonioxAsyncWhole"],
                        "streamingFusion": stream["text"], "batchFusion": response["text"]})
    result = {"id": config["id"], "configSHA256": config_hash,
              "methodNote": "Three selected mixed-language clips only. Batch ASR was already run; only Sonnet fusion was newly requested. Batch plus fusion delay is the sum of separately measured Batch and LLM times, not a measured end-to-end pipeline. Exact content and formatting review remains in ignored private comparison.",
              "rows": public, "aggregateEdits": {
                  name: sum(r[name] for r in public) for name in
                  ("qwenEdits", "sonioxBatchEdits", "qwenElevenlabsSonnetEdits", "qwenBatchSonnetEdits")},
              "totalNewCorrectionUSD": round(sum(r["batchFusionCorrectionUSD"] for r in public), 8)}
    args.public_output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    args.private_output.write_text(json.dumps(private, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({"rows": public, "totalNewCorrectionUSD": result["totalNewCorrectionUSD"]}, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
