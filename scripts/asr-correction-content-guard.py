#!/usr/bin/env python3
"""Reference-free, conservative temporal-anchor guard for offline E2 evaluation."""

import importlib.util
from pathlib import Path
import re


path = Path(__file__).with_name("asr-correction-output-guard.py")
spec = importlib.util.spec_from_file_location("output_guard", path)
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)


# The same class means equivalent wording, not permission to change the date.
ANCHORS = (
    ("this_week", r"这周|本周|this\s+(?:week|monday|tuesday|wednesday|thursday|friday|saturday|sunday)"),
    ("next_week", r"下周|next\s+(?:week|monday|tuesday|wednesday|thursday|friday|saturday|sunday)"),
    ("last_week", r"上周|last\s+(?:week|monday|tuesday|wednesday|thursday|friday|saturday|sunday)"),
    ("today", r"今天|今日|today"),
    ("tomorrow", r"明天|tomorrow"),
    ("yesterday", r"昨天|yesterday"),
    ("now", r"现在|此刻|right\s+now"),
)


def temporal_anchors(text):
    return {name for name, pattern in ANCHORS if re.search(pattern, text, re.IGNORECASE)}


def select_final(primary, alternative, correction, finish_reason):
    """Fallback when a stated time anchor is replaced by a different one."""
    selected, reason = base.select_final(primary, alternative, correction, finish_reason)
    if reason != "accepted":
        return selected, reason
    before = temporal_anchors(primary)
    after = temporal_anchors(correction)
    if before and after and before != after:
        return primary, "temporal_anchor_changed"
    return selected, reason
