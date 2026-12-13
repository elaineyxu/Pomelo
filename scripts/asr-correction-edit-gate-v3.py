#!/usr/bin/env python3
"""Offline, reference-free proposal gate for individual ASR correction edits."""

from difflib import SequenceMatcher
import importlib.util
from pathlib import Path
import re


path = Path(__file__).with_name("asr-correction-content-guard.py")
spec = importlib.util.spec_from_file_location("content_guard", path)
content_guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(content_guard)

FILLER = re.compile(r"^(?:呃|额|嗯|uh|um|erm)$", re.IGNORECASE)


def gate(primary, correction, alternative=""):
    """Apply allowed edits to primary; return (text, rejected reasons)."""
    temporal_change = (content_guard.temporal_anchors(primary) and
                       content_guard.temporal_anchors(correction) and
                       content_guard.temporal_anchors(primary) !=
                       content_guard.temporal_anchors(correction))
    result = []
    rejected = []
    for op, i, j, k, l in SequenceMatcher(None, primary, correction, autojunk=False).get_opcodes():
        old, new = primary[i:j], correction[k:l]
        if op == "equal":
            result.append(old)
            continue
        reason = None
        fallback = old
        if temporal_change and (content_guard.temporal_anchors(old) or
                                content_guard.temporal_anchors(new)):
            reason = "time_anchor"
        elif op == "replace" and "我" in old and (
                subject := re.fullmatch(r"I(?:'ll| will)\s+([A-Za-z]+)\s*", new, re.IGNORECASE)) and re.search(
                rf"我\s+{re.escape(subject.group(1))}\b", alternative, re.IGNORECASE):
            reason = "unsupported_subject_number"
            fallback = "我 " + subject.group(1) + (" " if new.endswith(" ") else "")
        elif op == "delete" and FILLER.fullmatch(old.strip()):
            reason = "spoken_filler"
        elif op == "delete" and re.fullmatch(r"[A-Za-z]+", old.strip()) and re.search(
                rf"\b{re.escape(old.strip())}\b.{{0,5}}\b{re.escape(old.strip())}\b",
                alternative, re.IGNORECASE):
            reason = "repetition_confirmed_by_second_asr"
        elif op == "replace" and re.fullmatch(r"[\u3400-\u9fff]+", old) and old in alternative and new not in alternative:
            reason = "chinese_change_disagrees_with_second_asr"
        elif op == "insert" and new == "的":
            reason = "unsupported_particle"
        elif op == "insert" and new == "r" and primary[max(0, i-3):i].lower() == "you":
            reason = "grammar_cleanup"
        elif op == "insert" and i >= len(primary.rstrip()) - 1 and re.fullmatch(r"([\u3400-\u9fff])\1", new):
            reason = "completed_fragment"
        elif op == "replace" and old.strip() in {",", "，"} and new.lower() == "s":
            reason = "grammar_cleanup"
        if reason:
            result.append(fallback)
            rejected.append({"reason": reason, "old": old, "proposed": new})
        else:
            result.append(new)
    return "".join(result), rejected


def select_final(primary, alternative, correction, finish_reason):
    selected, reason = content_guard.base.select_final(primary, alternative, correction, finish_reason)
    if reason != "accepted":
        return selected, reason, []
    final, rejected = gate(primary, correction, alternative)
    return final, "edited_with_rejections" if rejected else "accepted", rejected
