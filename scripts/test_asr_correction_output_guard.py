#!/usr/bin/env python3
"""Regression checks for ASR correction completeness guard."""

import importlib.util
from pathlib import Path
import unittest


SCRIPT = Path(__file__).with_name("asr-correction-output-guard.py")
SPEC = importlib.util.spec_from_file_location("output_guard", SCRIPT)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class OutputGuardTests(unittest.TestCase):
    def test_empty_speech_inputs_stay_empty(self):
        self.assertEqual(MODULE.select_final("", "", "The transcript is empty.", "end_turn"),
                         ("", "both_asr_empty"))

    def test_failed_or_truncated_generation_falls_back_to_primary(self):
        primary = "Before Friday, check page six. Wait, page seven. Keep the original PDF."
        self.assertEqual(MODULE.select_final(primary, primary, "Before Friday.", "STOP"),
                         (primary, "unexpected_truncation"))
        self.assertEqual(MODULE.select_final(primary, primary, primary, "length"),
                         (primary, "incomplete_generation"))
        self.assertEqual(MODULE.select_final(primary, primary, "", "end_turn"),
                         (primary, "empty_correction"))

    def test_evidence_supported_expansion_and_normal_correction_are_retained(self):
        primary = "Check page."
        alternative = "Check page seven, then save the original PDF."
        self.assertEqual(MODULE.select_final(primary, alternative, alternative, "end_turn"),
                         (alternative, "accepted"))
        self.assertEqual(MODULE.select_final("billing", "billing", "billing page", "completed"),
                         ("billing page", "accepted"))


if __name__ == "__main__":
    unittest.main()
