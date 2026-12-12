#!/usr/bin/env python3
"""Offline v5 probe: v4 plus cross-script named-entity novelty veto."""

from difflib import SequenceMatcher
import importlib.util
from pathlib import Path
import re


path = Path(__file__).with_name("asr-correction-risk-gate-v4.py")
spec = importlib.util.spec_from_file_location("risk_gate_v4", path)
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)

HAN = re.compile(r"^[\u3400-\u9fff]+$")
NEW_CAPITALIZED_WORD = re.compile(r"^\s+[A-Z][A-Za-z0-9-]+$")


def pinyin_for_pairs(pairs):
    return base.pinyin_for_pairs(pairs)


def select_final(primary, correction, finish_reason, pinyin):
    selected, status, rejected = base.select_final(primary, correction, finish_reason, pinyin)
    if status not in ("accepted", "edited_with_rejections"):
        return selected, status, rejected
    result = []
    for op, i, j, k, l in SequenceMatcher(None, primary, selected, autojunk=False).get_opcodes():
        old, new = primary[i:j], selected[k:l]
        if (op == "replace" and HAN.fullmatch(old) and NEW_CAPITALIZED_WORD.fullmatch(new) and
                new.strip().casefold() not in primary.casefold()):
            result.append(old)
            rejected.append({"reason": "novel_cross_script_entity", "old": old, "proposed": new})
        else:
            result.append(new)
    return "".join(result), "edited_with_rejections" if rejected else "accepted", rejected
