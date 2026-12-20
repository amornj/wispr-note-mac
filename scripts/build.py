#!/usr/bin/env python3
"""Build using a persistent signing identity so privacy grants can survive updates."""
import argparse
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
from signing import ROOT, select_identity, requirement, check_update, pin, output

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--identity", default=os.environ.get("WN_SIGNING_IDENTITY"), help="Full certificate name or SHA-1; choosing a different identity is an explicit migration.")
    parser.add_argument("--distribution", action="store_true", help="Require Developer ID Application signing.")
    parser.add_argument("--adhoc", action="store_true", help="Temporary UI tests only; privacy grants will not persist across code changes.")
    parser.add_argument("--derived-data", type=Path, default=ROOT / "build")
    args = parser.parse_args()
    if args.adhoc and (args.identity or args.distribution):
        parser.error("--adhoc cannot be combined with --identity or --distribution")
    subprocess.run([sys.executable, str(ROOT / "scripts/models.py"), "verify"], check=True)
    identity, previous = (None, None) if args.adhoc else select_identity(args.identity, args.distribution)
    if identity:
        print("Signing with:", identity["name"], "· Team", identity["team"], flush=True)
    else:
        print("Temporary ad hoc build: macOS privacy grants may need reapproval after changes.", flush=True)
    derived = args.derived_data.resolve()
    command = ["xcodebuild", "-project", "WisperNote.xcodeproj", "-scheme", "WisperNote", "-configuration", "Release",
               "-destination", "platform=macOS,arch=arm64", "-derivedDataPath", str(derived),
               "CODE_SIGN_IDENTITY=" + (identity["sha1"] if identity else "-"),
               "DEVELOPMENT_TEAM=" + (identity["team"] if identity else ""),
               "CODE_SIGN_STYLE=Manual", "CODE_SIGNING_ALLOWED=YES", "CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO",
               "ENABLE_HARDENED_RUNTIME=" + ("YES" if identity else "NO"), "build"]
    subprocess.run(command, cwd=ROOT, check=True)
    app = derived / "Build/Products/Release/wisper-note.app"
    subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
    designated = requirement(app)
    if identity:
        if "cdhash " in designated or "anchor apple" not in designated:
            raise RuntimeError("The app does not have a stable Apple certificate-based designated requirement.")
        signature = output("codesign", "--display", "--verbose=4", app)
        if "TeamIdentifier=" + identity["team"] not in signature:
            raise RuntimeError("App signing team does not match the selected identity.")
        for name in ("WNSpeech", "WNTranslation"):
            signature = output("codesign", "--display", "--verbose=4", app / f"Contents/Frameworks/{name}.framework")
            if "TeamIdentifier=" + identity["team"] not in signature:
                raise RuntimeError("The embedded runtime was not signed by the app's team: " + name)
        if previous and previous["sha1"] == identity["sha1"]:
            check_update(previous["requirement"], app)
            print("Update satisfies the previous build's designated requirement.", flush=True)
        pin(identity, designated)
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    report = ROOT / ".build/release/build-info.json"
    report.parent.mkdir(parents=True, exist_ok=True)
    report.write_text(json.dumps({"app": str(app), "version": info["CFBundleShortVersionString"],
                                  "bundle_id": info["CFBundleIdentifier"], "signing": identity,
                                  "requirement": designated, "notarized": False}, indent=2) + "\n")
    print("Built:", app)

if __name__ == "__main__":
    try: main()
    except (RuntimeError, subprocess.CalledProcessError) as error:
        print("wisper-note:", error, file=sys.stderr)
        sys.exit(1)
