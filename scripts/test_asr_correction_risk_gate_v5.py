import importlib.util
from pathlib import Path
import unittest


path = Path(__file__).with_name("asr-correction-risk-gate-v5.py")
spec = importlib.util.spec_from_file_location("risk_gate_v5", path)
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)


class RiskGateV5Test(unittest.TestCase):
    def test_flags_new_english_named_entity_from_chinese_fragment(self):
        final, _, rejected = gate.select_final("Apache开了的 timeout", "Apache Kafka的 timeout", "STOP", {})
        self.assertEqual(final, "Apache开了的 timeout")
        self.assertEqual(rejected[0]["reason"], "novel_cross_script_entity")

    def test_keeps_lowercase_audio_only_term(self):
        final, _, rejected = gate.select_final("Book X Four", "bulk export", "STOP", {})
        self.assertEqual((final, rejected), ("bulk export", []))


if __name__ == "__main__":
    unittest.main()
