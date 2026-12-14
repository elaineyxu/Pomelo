#!/usr/bin/env python3
"""Generate Pomelo's static Todoist OAuth files and matching signing inputs."""
import argparse
import json
import plistlib
import re
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--host", required=True, help="Public HTTPS hostname controlled by Pomelo")
parser.add_argument("--app-id", required=True, help="Signed macOS application identifier, including its prefix")
parser.add_argument("--output", required=True, type=Path, help="New directory for the generated files")
args = parser.parse_args()

host = args.host.lower()
labels = host.split(".")
if (len(host) > 253 or len(labels) < 2 or labels[-1].isdigit()
        or not all(re.fullmatch(r"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?", label) for label in labels)
        or labels[-1] in {"localhost", "local", "internal"}):
    parser.error("--host must be a public DNS hostname without scheme, port, or path")
if not re.fullmatch(r"[A-Z0-9]{10}\.[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+", args.app_id):
    parser.error("--app-id must include the 10-character signing prefix and bundle identifier")
if args.output.exists():
    parser.error("--output must be a new directory")

origin = f"https://{host}"
client_id = f"{origin}/oauth/todoist-client.json"
redirect = f"{origin}/oauth/todoist/callback.html"
site = args.output / "site"
(site / ".well-known").mkdir(parents=True)
(site / "oauth" / "todoist").mkdir(parents=True)

def write_json(path, value):
    path.write_text(json.dumps(value, indent=2) + "\n", encoding="utf-8")

write_json(site / ".well-known" / "apple-app-site-association", {
    "webcredentials": {"apps": [args.app_id]},
})
write_json(site / "oauth" / "todoist-client.json", {
    "client_id": client_id,
    "client_name": "Pomelo",
    "redirect_uris": [redirect],
    "grant_types": ["authorization_code", "refresh_token"],
    "response_types": ["code"],
    "token_endpoint_auth_method": "none",
    "scope": "data:read_write",
})
(site / "oauth" / "todoist" / "callback.html").write_text(
    """<!doctype html>
<html lang="en">
<meta charset="utf-8">
<meta name="referrer" content="no-referrer">
<title>Return to Pomelo</title>
<h1>Return to Pomelo</h1>
<p>If Pomelo is still waiting, close this page and try connecting again from the app.</p>
</html>
""", encoding="utf-8")
with (args.output / "PomeloOAuth.entitlements").open("wb") as stream:
    plistlib.dump({
        "com.apple.developer.associated-domains": [f"webcredentials:{host}"],
        "com.apple.security.automation.apple-events": True,
        "com.apple.security.device.audio-input": True,
    }, stream)
write_json(args.output / "build-settings.json", {
    "POMELO_TODOIST_CLIENT_ID": client_id,
    "POMELO_TODOIST_REDIRECT_URI": redirect,
    "ENABLE_HARDENED_RUNTIME": "YES",
    "CODE_SIGN_ENTITLEMENTS": str((args.output / "PomeloOAuth.entitlements").resolve()),
})
print(f"Generated public site files in {site} and matching build settings in {args.output}")
