#!/usr/bin/env python3
"""Conservative structural guard for correction outputs, without references."""

import importlib.util
from pathlib import Path
import re


path = Path(__file__).with_name("asr-correction-output-guard.py")
spec = importlib.util.spec_from_file_location("output_guard_v1", path)
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


META_PARAGRAPH = re.compile(
    r"^(?:Wait\s*[—–:-]\s*I\s+(?:must|should|need to)\b|"
    r"I\s+(?:must|should|need to)\b.{0,80}\b(?:transcript|evidence)\b|"
    r"(?:The|This)\s+supplied\s+evidence\b|"
    r"Here\s+is\s+(?:the\s+)?(?:corrected|final)\s+transcript\b|"
    r"(?:下面是|以下是)(?:纠正后|最终)?(?:的)?转录)", re.IGNORECASE)


def select_final(primary, alternative, correction, finish_reason):
    """Return primary when generation is invalid, malformed, or adds model commentary."""
    selected, reason = module.select_final(primary, alternative, correction, finish_reason)
    if reason != "accepted":
        return selected, reason
    paragraphs = re.split(r"\n\s*\n", correction.strip())
    if len(paragraphs) > 1 and len(paragraphs[0]) >= max(30, .5 * len(primary.strip())):
        if any(META_PARAGRAPH.match(p.strip()) for p in paragraphs[1:]):
            return primary, "model_commentary"
    return selected, "accepted"
