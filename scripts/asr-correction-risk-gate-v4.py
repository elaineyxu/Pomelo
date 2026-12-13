#!/usr/bin/env python3
"""Risk-first pure-E2 edit gate. Offline prototype; no reference or second ASR."""

from difflib import SequenceMatcher
import importlib.util
from pathlib import Path
import re


def load(name):
    path = Path(__file__).with_name(name)
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), path)
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


base = load("asr-correction-edit-gate.py")
phonetic = load("asr-correction-phonetic-gate.py")
HAN = re.compile(r"^[\u3400-\u9fff]+$")
DISCOURSE = frozenset(("like", "um", "uh", "erm"))


def pinyin_for_pairs(pairs):
    """Batch transliterate changed Chinese spans once for a full offline run."""
    return phonetic.transliterate(sorted(phonetic.changed_han_spans(pairs)))


def select_final(primary, correction, finish_reason, pinyin):
    """Run v1 structural/edit checks, then reject risky remaining local edits."""
    initial, status, rejected = base.select_final(primary, "", correction, finish_reason)
    if status not in ("accepted", "edited_with_rejections"):
        return initial, status, rejected
    result = []
    for op, i, j, k, l in SequenceMatcher(None, primary, initial, autojunk=False).get_opcodes():
        old, new = primary[i:j], initial[k:l]
        reason = None
        if op == "replace" and HAN.fullmatch(old) and HAN.fullmatch(new):
            distance = phonetic.distance(pinyin[old], pinyin[new])
            if ((len(old) >= 2 and len(new) >= 2 and distance > .65) or
                    (len(old) == len(new) == 1 and distance > .35)):
                reason = "distant_chinese_substitution"
        if (op == "delete" and old.strip().lower() in DISCOURSE and
                re.search(r"\b" + re.escape(old.strip()) + r"\b",
                          primary[max(0, i - 8):i] + primary[j:j + 8], re.IGNORECASE)):
            reason = "spoken_discourse_repetition"
        if op == "replace" and "我" in old and re.match(r"I(?:'ll| will)\b", new, re.IGNORECASE):
            reason = "unsupported_explicit_subject"
        if reason:
            result.append(old)
            rejected.append({"reason": reason, "old": old, "proposed": new})
        else:
            result.append(new)
    return "".join(result), "edited_with_rejections" if rejected else "accepted", rejected
