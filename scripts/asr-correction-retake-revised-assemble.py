#!/usr/bin/env python3
"""Build a labeled 46-original + 4-retake comparison without altering original results."""

from hashlib import sha256
import json
from pathlib import Path
import shutil


ROOT = Path(__file__).resolve().parent.parent
LOCAL = ROOT / "eval/asr/local/runs"
ORIGINAL = LOCAL / "2026-12-12-correction-acceptance50"
RETAKE = LOCAL / "2026-12-12-correction-retakes4"
REVISED = LOCAL / "2026-12-12-correction-acceptance50-revised"
REPLACED = {"A-ZH-03", "A-ZH-14", "A-MIX-04", "A-MIX-15"}


def read(path):
    return json.loads(path.read_text())


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def main():
    original_manifest = ORIGINAL / "case-manifest.json"
    original_reference = ORIGINAL / "references.json"
    retake_manifest = RETAKE / "case-manifest.json"
    retake_reference = RETAKE / "references.json"
    for root, manifest, reference in ((ORIGINAL, original_manifest, original_reference),
                                      (RETAKE, retake_manifest, retake_reference)):
        freeze = read(root / "freeze.json")
        if digest(manifest) != freeze["manifestSHA256"] or digest(reference) != freeze["referencesSHA256"]:
            raise ValueError(f"Source freeze changed: {root}")
    original_cases = read(original_manifest)
    retake_cases = read(retake_manifest)
    if len(original_cases) != 50 or len(retake_cases) != 4:
        raise ValueError("Expected original 50 and retake 4")
    if {row["replacesInRevised50"] for row in retake_cases} != REPLACED:
        raise ValueError("Retake replacement map changed")
    cases = [row for row in original_cases if row["id"] not in REPLACED] + retake_cases
    references = [row for row in read(original_reference) if row["id"] not in REPLACED] + read(retake_reference)
    if len(cases) != 50 or {row["id"] for row in cases} != {row["id"] for row in references}:
        raise ValueError("Revised 50 is not paired")
    REVISED.mkdir(parents=True, exist_ok=True)
    for name, value in (("case-manifest.json", cases), ("references.json", references)):
        target = REVISED / name
        content = json.dumps(value, ensure_ascii=False, indent=2) + "\n"
        if target.exists() and target.read_text() != content:
            raise ValueError(f"Existing revised input changed: {target}")
        target.write_text(content)
    for row in cases:
        ident = row["id"]
        source_root = RETAKE if ident.startswith("R-") else ORIGINAL
        for arm in ("qwen", "elevenlabs", "e2", "e3"):
            source = source_root / arm / f"{ident}.json"
            result = read(source)
            if result.get("audioSHA256") != row["audioSHA256"] or not isinstance(result.get("text"), str):
                raise ValueError(f"Bad {arm} output: {ident}")
            destination = REVISED / arm / source.name
            destination.parent.mkdir(exist_ok=True)
            if destination.exists() and digest(destination) != digest(source):
                raise ValueError(f"Existing revised output changed: {destination}")
            shutil.copy2(source, destination)
    freeze = {"count": 50, "role": "post-output selected revised 50; not independent held-out",
              "manifestSHA256": digest(REVISED / "case-manifest.json"),
              "referencesSHA256": digest(REVISED / "references.json"),
              "originalManifestSHA256": digest(original_manifest),
              "originalReferencesSHA256": digest(original_reference),
              "retakeManifestSHA256": digest(retake_manifest),
              "retakeReferencesSHA256": digest(retake_reference),
              "replacedOriginalIDs": sorted(REPLACED)}
    target = REVISED / "freeze.json"
    content = json.dumps(freeze, ensure_ascii=False, indent=2) + "\n"
    if target.exists() and target.read_text() != content:
        raise ValueError("Existing revised freeze changed")
    target.write_text(content)
    print("Assembled revised 50: 46 original + 4 supplemental retakes")
    print("Manifest SHA256", freeze["manifestSHA256"])


if __name__ == "__main__":
    main()
