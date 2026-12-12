#!/usr/bin/env python3
"""Offline pure-E2 phonetic-distance gate; no reference or second ASR input."""

from difflib import SequenceMatcher
import os
import re
import subprocess


HAN = re.compile(r"^[\u3400-\u9fff]+$")
SWIFT = r'''
import Foundation
import CoreFoundation
while let line = readLine() {
    let s = NSMutableString(string: line)
    CFStringTransform(s, nil, kCFStringTransformMandarinLatin, false)
    CFStringTransform(s, nil, kCFStringTransformStripCombiningMarks, false)
    print(s)
}
'''


def transliterate(items):
    if not items:
        return {}
    env = dict(os.environ)
    env["CLANG_MODULE_CACHE_PATH"] = "/private/tmp/pomelo-swift-cache"
    env["SWIFT_MODULECACHE_PATH"] = "/private/tmp/pomelo-swift-cache"
    result = subprocess.run(["swift", "-e", SWIFT], input="\n".join(items) + "\n",
                            text=True, capture_output=True, check=True, env=env)
    return dict(zip(items, (re.sub(r"[^a-z]", "", x.lower()) for x in result.stdout.splitlines())))


def distance(a, b):
    previous = list(range(len(b) + 1))
    for i, x in enumerate(a, 1):
        current = [i]
        for j, y in enumerate(b, 1):
            current.append(min(current[-1] + 1, previous[j] + 1,
                               previous[j - 1] + (x != y)))
        previous = current
    return previous[-1] / max(len(a), len(b), 1)


def gate(primary, correction, pinyin, threshold=.35):
    result, rejected = [], []
    for op, i, j, k, l in SequenceMatcher(None, primary, correction, autojunk=False).get_opcodes():
        old, new = primary[i:j], correction[k:l]
        if op == "replace" and HAN.fullmatch(old) and HAN.fullmatch(new):
            phonetic_distance = distance(pinyin[old], pinyin[new])
            if phonetic_distance > threshold:
                result.append(old)
                rejected.append({"old": old, "proposed": new,
                                 "phoneticDistance": round(phonetic_distance, 3)})
                continue
        result.append(new)
    return "".join(result), rejected


def changed_han_spans(pairs):
    return {x for primary, correction in pairs for op, i, j, k, l in
            SequenceMatcher(None, primary, correction, autojunk=False).get_opcodes()
            if op == "replace" for x in (primary[i:j], correction[k:l]) if HAN.fullmatch(x)}
