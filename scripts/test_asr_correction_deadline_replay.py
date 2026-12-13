"""Regression checks for deadline fallback scoring and timing."""

from pathlib import Path
from runpy import run_path
import unittest


replay = run_path(str(Path(__file__).with_name("asr-correction-deadline-replay.py")))["replay"]


class DeadlineReplayTests(unittest.TestCase):
    def test_late_result_uses_qwen_and_caps_wait(self):
        rows = [
            {"id": "early", "language": "zh", "referenceTokens": 10,
             "E0Edits": 2, "E2ProEdits": 0, "correctionMS": 5000,
             "correctionUSD": .01, "simulatedStopToFinalMS": {"E0": 200},
             "content": {"E2Pro": {"repair": True, "introduction": False}}},
            {"id": "late", "language": "en", "referenceTokens": 10,
             "E0Edits": 0, "E2ProEdits": 1, "correctionMS": 20000,
             "correctionUSD": .02, "simulatedStopToFinalMS": {"E0": 300},
             "content": {"E2Pro": {"repair": False, "introduction": True}}},
            {"id": "mixed", "language": "mixed", "referenceTokens": 10,
             "E0Edits": 1, "E2ProEdits": 1, "correctionMS": 4000,
             "correctionUSD": .01, "simulatedStopToFinalMS": {"E0": 100},
             "content": {"E2Pro": {"repair": False, "introduction": False}}},
        ]
        result = replay(rows, 12000)
        self.assertEqual(result["fallbackIds"], ["late"])
        self.assertEqual(result["summary"]["byLanguage"],
                         {"CER": 0.0, "WER": 0.0, "MER": 10.0})
        self.assertEqual(result["summary"]["contentIntroductionCases"], 0)
        self.assertEqual(result["simulatedStopToFinalMS"]["max"], 12300)


if __name__ == "__main__":
    unittest.main()
