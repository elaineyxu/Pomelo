import importlib.util
from pathlib import Path
import unittest


path = Path(__file__).with_name("asr-correction-edit-gate.py")
spec = importlib.util.spec_from_file_location("edit_gate", path)
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)


class EditGateTest(unittest.TestCase):
    def test_keeps_supported_change_while_rejecting_grammar_cleanup(self):
        primary = "you feeling, because. 我觉得"
        proposed = "your feeling, 因为我觉得"
        final, rejected = gate.gate(primary, proposed)
        self.assertEqual(final, "you feeling, 因为我觉得")
        self.assertEqual([r["reason"] for r in rejected], ["grammar_cleanup"])

    def test_rejects_time_change_without_losing_other_edit(self):
        final, rejected = gate.gate("现在音量键, bulk x", "今天的音量键, bulk export")
        self.assertEqual(final, "现在音量键, bulk export")
        self.assertEqual([r["reason"] for r in rejected], ["time_anchor"])

    def test_does_not_claim_to_verify_audio(self):
        final, rejected = gate.gate("搜一下", "修一下")
        self.assertEqual((final, rejected), ("修一下", []))


if __name__ == "__main__":
    unittest.main()
