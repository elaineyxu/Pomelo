import importlib.util
from pathlib import Path
import unittest


path = Path(__file__).with_name("asr-correction-content-guard.py")
spec = importlib.util.spec_from_file_location("content_guard", path)
guard = importlib.util.module_from_spec(spec)
spec.loader.exec_module(guard)


class ContentGuardTest(unittest.TestCase):
    def test_rejects_unsupported_now_to_today_change(self):
        self.assertEqual(guard.select_final("现在音量键已修好", "", "今天音量键已修好", "STOP"),
                         ("现在音量键已修好", "temporal_anchor_changed"))

    def test_allows_equivalent_time_wording(self):
        self.assertEqual(guard.select_final("next week review", "", "下周 review", "STOP"),
                         ("下周 review", "accepted"))

    def test_ambiguous_time_change_falls_back_even_if_it_would_be_a_repair(self):
        self.assertEqual(guard.select_final("现在处理", "", "明天处理", "STOP"),
                         ("现在处理", "temporal_anchor_changed"))


if __name__ == "__main__":
    unittest.main()
