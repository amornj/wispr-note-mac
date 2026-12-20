#!/usr/bin/env python3
"""Create a drag-to-Applications DMG with bundled models, licenses, and SHA-256 checksum."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import shutil
import subprocess
import sys
import tempfile
from signing import ROOT, output

def run(*args):
    print("+", " ".join(map(str, args)), flush=True)
    subprocess.run(list(map(str, args)), check=True)

def notarize(path, profile):
    data = output("xcrun", "notarytool", "submit", path, "--keychain-profile", profile, "--wait", "--output-format", "json")
    status = json.loads(data)
    if status.get("status") != "Accepted":
        raise RuntimeError("Apple notarization was not accepted. Request ID: " + status.get("id", "unknown"))

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", type=Path)
    parser.add_argument("--preview", action="store_true", help="Explicitly permit a development-signed or unnotarized preview.")
    parser.add_argument("--notary-profile", help="Existing notarytool Keychain profile; never pass a password here.")
    parser.add_argument("--output-dir", type=Path, default=ROOT / "dist")
    args = parser.parse_args()
    report = json.loads((ROOT / ".build/release/build-info.json").read_text())
    app = (args.app or Path(report["app"])).resolve()
    if str(app) != report["app"]:
        raise RuntimeError("Package the app from the verified build report.")
    identity = report["signing"]
    if not identity:
        raise RuntimeError("DMGs require certificate signing. Run scripts/build.sh without --adhoc.")
    developer_id = identity["kind"] == "developer-id"
    if args.notary_profile and not developer_id:
        raise RuntimeError("Notarization requires Developer ID Application signing.")
    if not args.preview and not (developer_id and args.notary_profile):
        raise RuntimeError("Use Developer ID and --notary-profile for distribution, or explicitly pass --preview for an unnotarized test build.")
    run("codesign", "--verify", "--deep", "--strict", app)
    run(sys.executable, ROOT / "scripts/models.py", "verify")
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    version = info["CFBundleShortVersionString"]
    destination = args.output_dir.resolve(); destination.mkdir(parents=True, exist_ok=True)
    label = "-preview" if args.preview else ""
    dmg = destination / f"wisper-note-{version}{label}-arm64.dmg"
    if dmg.exists():
        raise RuntimeError("Refusing to replace an existing release asset. Choose a fresh --output-dir or increment the version.")
    with tempfile.TemporaryDirectory(prefix="wisper-package-", dir=ROOT / ".build") as temporary:
        root = Path(temporary)
        if args.notary_profile:
            archive = root / "wisper-note.zip"
            run("ditto", "-c", "-k", "--keepParent", app, archive)
            notarize(archive, args.notary_profile)
            run("xcrun", "stapler", "staple", app)
            run("xcrun", "stapler", "validate", app)
        staging = root / "image"; staging.mkdir()
        run("ditto", app, staging / app.name)
        (staging / "Applications").symlink_to("/Applications")
        status = "Preview: signed with " + identity["name"] + "; NOT notarized. macOS Gatekeeper may block first launch." if args.preview else "Developer ID signed and notarized by Apple."
        (staging / "Read Me.txt").write_text(
            f"wisper-note {version} for Apple Silicon (M series), macOS 14 or later\n\n"
            "Quit an older copy, then drag wisper-note.app to Applications. Replace the existing app at the same location when updating. Eject this image and open the installed copy.\n\n"
            "Hold Right Control to speak; release to insert Thai or English text. All recognition and translation run offline. Click Save in the app to add a note to History.\n\n"
            "Allow Microphone and Accessibility on each Mac once. Moving from old ad hoc builds to this certificate-signed build requires one new grant; later builds with the same identity can retain it.\n\n"
            + status + "\n\n"
            "Models and original licenses are in wisper-note.app/Contents/Resources/Licenses and accessible from Settings.\n"
            "Based on OpenThai 2.1 ASR Offline made available by iApp Technology Co., Ltd. under the OpenThai Community License 1.1. Modified by Wispr Note contributors.\n\n"
            "Source and updates: https://github.com/amornj/wispr-note-mac\n", encoding="utf-8")
        run("hdiutil", "create", "-format", "UDZO", "-fs", "HFS+", "-volname", "wisper-note", "-srcfolder", staging, dmg)
    if developer_id:
        run("codesign", "--sign", identity["sha1"], "--timestamp", dmg)
    if args.notary_profile:
        notarize(dmg, args.notary_profile)
        run("xcrun", "stapler", "staple", dmg)
        run("xcrun", "stapler", "validate", dmg)
    run("hdiutil", "verify", dmg)
    digest = hashlib.sha256()
    with dmg.open("rb") as stream:
        for chunk in iter(lambda: stream.read(8 * 1024 * 1024), b""): digest.update(chunk)
    checksum = dmg.with_suffix(".dmg.sha256")
    checksum.write_text(digest.hexdigest() + "  " + dmg.name + "\n")
    report.update({"dmg": dmg.name, "dmg_bytes": dmg.stat().st_size, "sha256": digest.hexdigest(),
                   "preview": args.preview, "notarized": bool(args.notary_profile)})
    (destination / "build-info.json").write_text(json.dumps(report, indent=2) + "\n")
    print("DMG:", dmg, "\nSHA-256:", checksum)

if __name__ == "__main__":
    try: main()
    except (RuntimeError, subprocess.CalledProcessError) as error:
        print("wisper-note:", error, file=sys.stderr)
        sys.exit(1)
