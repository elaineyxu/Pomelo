#!/usr/bin/env python3
"""Check both Release slices and use Debug as a positive experiment control."""
import argparse
import json
import plistlib
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("debug_app", type=Path)
parser.add_argument("release_app", type=Path)
parser.add_argument("--release-settings", type=Path)
args = parser.parse_args()
markers = ["CaptureLayoutLab", "CaptureLayoutModel", "CapturePreviewController", "CaptureMarkdownCodec", "CaptureExperimentCommands"]
debug_binary = args.debug_app / "Contents/MacOS/Pomelo"
release_binary = args.release_app / "Contents/MacOS/Pomelo"
def code_files(app):
    magic = {b"\xcf\xfa\xed\xfe", b"\xce\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xca\xfe\xba\xbf"}
    result = []
    for path in app.rglob("*"):
        if path.is_file():
            with path.open("rb") as stream:
                if stream.read(4) in magic:
                    result.append(path)
    return result

# Xcode's Debug launcher is a stub; user code can live in Pomelo.debug.dylib.
debug = b"".join(path.read_bytes() for path in code_files(args.debug_app))
for marker in markers:
    assert marker.encode() in debug, f"Debug positive control missing: {marker}"
architectures = subprocess.check_output(["xcrun", "lipo", "-archs", str(release_binary)], text=True).split()
assert {"arm64", "x86_64"}.issubset(architectures), f"Missing Release architecture: {architectures}"
release_cli = args.release_app / "Contents/Helpers/pomelo"
cli_architectures = subprocess.check_output(["xcrun", "lipo", "-archs", str(release_cli)], text=True).split()
assert {"arm64", "x86_64"}.issubset(cli_architectures), f"Missing CLI architecture: {cli_architectures}"
subprocess.run(["codesign", "--verify", "--strict", str(release_cli)], check=True)
for arch in ["arm64", "x86_64"]:
    symbols = subprocess.check_output(["xcrun", "nm", "-arch", arch, str(release_binary)], stderr=subprocess.DEVNULL)
    symbols = subprocess.check_output(["xcrun", "swift-demangle", "--compact"], input=symbols)
    for marker in markers:
        assert marker.encode() not in symbols, f"{arch} leaked experimental type: {marker}"
release = b"".join(path.read_bytes() for path in code_files(args.release_app))
for marker in markers + ["POMELO_TESTING", "Pomelo Test Host", "SmokeShortcutService", "POMELO_SMOKE_ROOT",
                         "POMELO_F4_TEST_ROOT", "POMELO_CLI_TEST_SOCKET", "Todoist test API token",
                         "Smoke requires an existing", "气泡尺寸实验", "Markdown 原文（仅实验用）"]:
    assert marker.encode() not in release, f"Release leaked experiment/test marker: {marker}"
for path in args.release_app.rglob("*"):
    assert path.suffix not in [".swift", ".xctest"], f"Release leaked test/source resource: {path}"
    assert "Experiments" not in path.parts, f"Release leaked experiment resource: {path}"
with (args.release_app / "Contents/Info.plist").open("rb") as file:
    info = plistlib.load(file)
assert info["LSMinimumSystemVersion"] == "15.0"
assert info["CFBundleIdentifier"] == "com.elaineyxu.Pomelo"
assert (args.release_app / "Contents/Resources/ThirdPartyNotices.txt").is_file()
language_keys = None
for language in ["en", "zh-Hans", "zh-Hant"]:
    path = args.release_app / "Contents/Resources" / f"{language}.lproj/Localizable.strings"
    # Compiled .strings may use encodings/OpenStep forms that plistlib cannot read.
    translations = json.loads(subprocess.check_output(
        ["plutil", "-convert", "json", "-o", "-", str(path)], text=True))
    assert len(translations) >= 70, f"Incomplete language bundle: {language}"
    if language_keys is None:
        language_keys = set(translations)
    assert set(translations) == language_keys, f"Missing translations: {language}"
    assert all(value and key != value for key, value in translations.items())
if args.release_settings:
    settings = json.loads(args.release_settings.read_text())
    main = next(item["buildSettings"] for item in settings if item["target"] == "Pomelo")
    assert "DEBUG" not in main.get("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "").split()
print(json.dumps({"releaseArchitectures": sorted(architectures), "cliArchitectures": sorted(cli_architectures),
                  "debugPositiveControls": markers,
                  "experimentAndTestMarkersAbsent": True, "bundledLicenses": True,
                  "bundledLanguages": ["en", "zh-Hans", "zh-Hant"]}, ensure_ascii=False, indent=2))
