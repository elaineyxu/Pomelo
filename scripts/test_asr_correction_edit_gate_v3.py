import importlib.util
from pathlib import Path
import unittest


path = Path(__file__).with_name("asr-correction-edit-gate-v3.py")
spec = importlib.util.spec_from_file_location("gate_v3", path)
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)


class GateV3Test(unittest.TestCase):
    def test_preserves_verb_without_inventing_subject_number(self):
        final, rejected = gate.gate("我三陈佳宜", "I'll send 陈佳宜", "我 send 陈佳怡")
        self.assertEqual(final, "我 send 陈佳宜")
        self.assertEqual(rejected[0]["reason"], "unsupported_subject_number")

    def test_does_not_override_when_second_asr_lacks_verb(self):
        final, rejected = gate.gate("我三陈佳宜", "I'll send 陈佳宜", "我陈佳怡")
        self.assertEqual((final, rejected), ("I'll send 陈佳宜", []))


if __name__ == "__main__":
    unittest.main()
