import importlib.util
from pathlib import Path
import unittest


path = Path(__file__).with_name("asr-correction-edit-gate-v2.py")
spec = importlib.util.spec_from_file_location("gate_v2", path)
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)


class GateV2Test(unittest.TestCase):
    def test_blocks_chinese_substitution_when_second_asr_supports_original(self):
        final, rejected = gate.gate("供应商对照", "供应商对账", "供应商对照")
        self.assertEqual(final, "供应商对照")
        self.assertEqual(rejected[0]["reason"], "chinese_change_disagrees_with_second_asr")

    def test_keeps_repetition_confirmed_by_second_asr(self):
        final, rejected = gate.gate("like like Jianmen Guan", "like Jianmen Guan", "like, like 建门关")
        self.assertEqual(final, "like like Jianmen Guan")
        self.assertEqual(rejected[0]["reason"], "repetition_confirmed_by_second_asr")

    def test_allows_repair_when_second_asr_disagrees_with_primary(self):
        final, rejected = gate.gate("找行政搜一下", "找行政修一下", "找行政修一下")
        self.assertEqual((final, rejected), ("找行政修一下", []))


if __name__ == "__main__":
    unittest.main()
