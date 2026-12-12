"""Regression checks for paired correction statistics."""

from pathlib import Path
from runpy import run_path
import unittest


module = run_path(str(Path(__file__).with_name("asr-correction-paired50-report.py")))


class PairedStatisticsTests(unittest.TestCase):
    def test_exact_sign_ignores_ties_and_is_two_sided(self):
        self.assertAlmostEqual(module["exact_sign"](11, 0), 0.0009765625)
        self.assertEqual(module["exact_sign"](6, 6), 1.0)
        self.assertEqual(module["exact_sign"](0, 0), 1.0)

    def test_language_metrics_use_reference_token_denominators(self):
        rows = [
            {"language": "zh", "referenceTokens": 10, "E2ProEdits": 1},
            {"language": "zh", "referenceTokens": 90, "E2ProEdits": 0},
            {"language": "en", "referenceTokens": 20, "E2ProEdits": 2},
            {"language": "mixed", "referenceTokens": 40, "E2ProEdits": 1},
        ]
        result = module["summarize"](rows, "E2Pro")
        self.assertEqual(result["totalEdits"], 4)
        self.assertEqual(result["byLanguage"], {"CER": 1.0, "WER": 10.0, "MER": 2.5})


if __name__ == "__main__":
    unittest.main()
