import importlib.util
from pathlib import Path
import unittest


path = Path(__file__).with_name("asr-correction-risk-gate-v4.py")
spec = importlib.util.spec_from_file_location("risk_gate_v4", path)
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)


class RiskGateTest(unittest.TestCase):
    def test_rejects_distant_chinese_replacement(self):
        final, _, rejected = gate.select_final("把普格关掉", "把苹果关掉", "STOP",
                                                {"普格": "puge", "苹果": "pingguo"})
        self.assertEqual(final, "把普格关掉")
        self.assertEqual(rejected[0]["reason"], "distant_chinese_substitution")

    def test_protects_repeated_discourse_word(self):
        final, _, rejected = gate.select_final("like like 剑门关", "like 剑门关", "STOP", {})
        self.assertEqual(final, "like like 剑门关")
        self.assertEqual(rejected[0]["reason"], "spoken_discourse_repetition")

    def test_keeps_audio_only_technical_term_repair(self):
        final, _, rejected = gate.select_final("Book X Four", "bulk export", "STOP", {})
        self.assertEqual((final, rejected), ("bulk export", []))


if __name__ == "__main__":
    unittest.main()
