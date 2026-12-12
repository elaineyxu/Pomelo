"""Regression for guarded correction scoring after transcript normalization."""

from pathlib import Path
from runpy import run_path
import unittest


guarded_edits = run_path(str(Path(__file__).with_name("asr-correction-public50-score.py")))["guarded_edits"]


class GuardedScoreTests(unittest.TestCase):
    def test_accepted_output_keeps_normalized_score(self):
        self.assertEqual(guarded_edits("accepted", baseline_edits=7, scored_edits=2), 2)

    def test_rejected_output_falls_back_to_baseline_score(self):
        self.assertEqual(guarded_edits("unexpected_expansion", baseline_edits=7, scored_edits=55), 7)


if __name__ == "__main__":
    unittest.main()
