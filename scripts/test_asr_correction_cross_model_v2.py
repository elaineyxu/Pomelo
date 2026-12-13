#!/usr/bin/env python3
"""Regression checks for bounded output-budget retries."""

import importlib.util
from pathlib import Path
import unittest


SCRIPT = Path(__file__).with_name("asr-correction-cross-model-v2.py")
SPEC = importlib.util.spec_from_file_location("cross_model", SCRIPT)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class DynamicLimitTests(unittest.TestCase):
    def test_frozen_prompt_override_and_historical_default(self):
        source = {"prompt": "historical"}
        self.assertEqual(MODULE.correction_prompt({}, source), "historical")
        self.assertEqual(MODULE.correction_prompt({"prompt": "screening"}, source), "screening")

    def test_validates_frozen_sample_count_and_unique_ids(self):
        manifest = [{"id": "a"}, {"id": "b"}, {"id": "c"}]
        MODULE.validate_ids(["a", "b", "c"], manifest, 3)
        for ids, expected in ((["a", "b"], 3), (["a", "a", "c"], 3),
                              (["a", "b", "missing"], 3), (["a"], 0)):
            with self.subTest(ids=ids, expected=expected):
                with self.assertRaises(ValueError):
                    MODULE.validate_ids(ids, manifest, expected)

    def test_retries_only_length_and_accumulates_cost(self):
        called = []

        def invoke(limit):
            called.append(limit)
            if limit == 4096:
                return {"text": "", "finishReason": "length", "usage": {"cost": 0.002}}
            return {"text": "full transcript", "finishReason": "stop", "usage": {"cost": 0.001}}

        result = MODULE.generate_with_limits([4096, 8192, 16384], invoke)
        self.assertEqual(called, [4096, 8192])
        self.assertEqual(result["text"], "full transcript")
        self.assertEqual(result["totalUsageCostUSD"], 0.003)
        self.assertEqual([a["maxOutputTokens"] for a in result["attempts"]], called)

    def test_stops_at_cap_and_does_not_retry_other_failures(self):
        capped = MODULE.generate_with_limits([4096, 8192],
                                             lambda _: {"text": "", "finishReason": "length"})
        self.assertEqual(len(capped["attempts"]), 2)
        called = []

        def failure(limit):
            called.append(limit)
            return {"error": {"code": 400}}

        MODULE.generate_with_limits([4096, 8192], failure)
        self.assertEqual(called, [4096])


if __name__ == "__main__":
    unittest.main()
