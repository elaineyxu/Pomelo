#!/usr/bin/env python3
"""Offline correction-output safety guard; returns the primary ASR text on invalid output."""


SUCCESS_FINISH_REASONS = frozenset(("STOP", "stop", "end_turn", "completed"))


def select_final(primary, alternative, correction, finish_reason):
    """Return (text, reason); this uses no reference or error label."""
    if not primary.strip() and not alternative.strip():
        return "", "both_asr_empty"
    if finish_reason not in SUCCESS_FINISH_REASONS:
        return primary, "incomplete_generation"
    if not isinstance(correction, str) or not correction.strip():
        return primary, "empty_correction"
    evidence_length = max(len(primary.strip()), len(alternative.strip()))
    if evidence_length and len(correction.strip()) > 2.5 * evidence_length:
        return primary, "unexpected_expansion"
    if primary.strip() and len(correction.strip()) < 0.5 * len(primary.strip()):
        return primary, "unexpected_truncation"
    return correction, "accepted"
