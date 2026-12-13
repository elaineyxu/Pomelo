"""Structural guard catches model commentary while preserving spoken paragraphs."""

from pathlib import Path
from runpy import run_path
import unittest


select_final = run_path(str(Path(__file__).with_name("asr-correction-output-guard-v2.py")))["select_final"]


class StructuralGuardTests(unittest.TestCase):
    def test_rejects_meta_paragraph_after_a_transcript(self):
        primary = "The pilot started with two teams. We will review it next Friday."
        correction = primary + "\n\nWait — I must be careful about the supplied evidence."
        self.assertEqual(select_final(primary, "", correction, "end_turn"),
                         (primary, "model_commentary"))

    def test_preserves_spoken_paragraphs_and_self_correction(self):
        primary = "I said next Friday. Wait, this Friday is better."
        correction = "I said next Friday.\n\nWait, this Friday is better."
        self.assertEqual(select_final(primary, "", correction, "end_turn"),
                         (correction, "accepted"))

    def test_preserves_existing_incomplete_generation_fallback(self):
        self.assertEqual(select_final("Keep this.", "", None, "max_tokens"),
                         ("Keep this.", "incomplete_generation"))


if __name__ == "__main__":
    unittest.main()
