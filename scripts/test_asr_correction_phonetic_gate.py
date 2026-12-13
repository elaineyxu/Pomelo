import importlib.util
from pathlib import Path
import unittest


path = Path(__file__).with_name("asr-correction-phonetic-gate.py")
spec = importlib.util.spec_from_file_location("phonetic_gate", path)
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)


class PhoneticGateTest(unittest.TestCase):
    def test_rejects_distant_chinese_substitution(self):
        final, rejected = gate.gate("现在处理", "今天处理", {"现在": "xianzai", "今天": "jintian"})
        self.assertEqual(final, "现在处理")
        self.assertEqual(len(rejected), 1)

    def test_same_rule_can_block_a_real_repair(self):
        final, rejected = gate.gate("搜一下", "修一下", {"搜": "sou", "修": "xiu"})
        self.assertEqual(final, "搜一下")
        self.assertEqual(len(rejected), 1)


if __name__ == "__main__":
    unittest.main()
