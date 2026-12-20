#!/usr/bin/env python3
"""Build pinned arm64 macOS runtimes, prepare offline models, and generate Xcode project."""
import argparse
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
LOCK = json.loads((ROOT / "models.lock.json").read_text())

def run(*args):
    print("+", " ".join(map(str, args)), flush=True)
    subprocess.run(list(map(str, args)), cwd=ROOT, check=True)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--reuse-ios", type=Path, help="Reuse prepared iOS models and pinned source checkouts (e.g. ../wispr-note).")
    parser.add_argument("--skip-models", action="store_true", help="Use already prepared model resources; they are still verified.")
    parser.add_argument("--cmake", default="cmake")
    args = parser.parse_args()
    if platform.system() != "Darwin" or platform.machine() != "arm64":
        raise RuntimeError("Use a native Apple Silicon Mac with full Xcode.")
    reuse = args.reuse_ios.resolve() if args.reuse_ios else None
    for runtime in LOCK["runtimes"].values():
        destination = ROOT / "Vendor" / runtime["directory"]
        if not destination.exists():
            destination.parent.mkdir(exist_ok=True)
            local = reuse / "Vendor" / runtime["directory"] if reuse else None
            if local and local.exists():
                # A partial Git checkout may lack old objects needed by a local clone.
                # Copy its pinned working tree and metadata without touching the iOS checkout.
                shutil.copytree(local, destination, symlinks=True)
            else:
                run("git", "clone", "--filter=blob:none", runtime["url"], destination)
        actual = subprocess.check_output(["git", "-C", str(destination), "rev-parse", "HEAD"], text=True).strip()
        if actual != runtime["revision"]:
            dirty = subprocess.check_output(["git", "-C", str(destination), "status", "--porcelain"], text=True)
            if dirty.strip(): raise RuntimeError("Pinned runtime source is modified: " + str(destination))
            run("git", "-C", destination, "fetch", "--depth=1", "origin", runtime["revision"])
            run("git", "-C", destination, "checkout", "--detach", runtime["revision"])
        dirty = subprocess.check_output(["git", "-C", str(destination), "status", "--porcelain"], text=True)
        if dirty.strip(): raise RuntimeError("Pinned runtime source is modified: " + str(destination))
    libraries = ROOT / "Libraries"
    libraries.mkdir(exist_ok=True)
    for component, key, name in [("Speech", "speech", "WNSpeech"), ("Translation", "translation", "WNTranslation")]:
        build = ROOT / ".build/native" / name
        run(args.cmake, "-S", ROOT / "Native" / component, "-B", build,
            "-DCMAKE_BUILD_TYPE=Release", "-DCMAKE_OSX_ARCHITECTURES=arm64", "-DCMAKE_OSX_SYSROOT=macosx",
            "-DCMAKE_OSX_DEPLOYMENT_TARGET=14.0", f'-DWN_VENDOR={ROOT / "Vendor" / LOCK["runtimes"][key]["directory"]}')
        run(args.cmake, "--build", build, "--config", "Release", "--target", name, "-j", "4")
        framework = next(build.rglob(name + ".framework"))
        destination = libraries / (name + ".framework")
        if destination.exists(): shutil.rmtree(destination)
        shutil.copytree(framework, destination, symlinks=True)
        run("codesign", "--force", "--sign", "-", destination)
    if reuse:
        source = reuse / "WisprNote/Resources"
        destination = ROOT / "WisperNote/Resources"
        for folder in ("Models", "Licenses"):
            for path in (source / folder).rglob("*"):
                if path.is_file() and path.name != "README.md":
                    output = destination / folder / path.relative_to(source / folder)
                    output.parent.mkdir(parents=True, exist_ok=True)
                    if not output.exists(): shutil.copy2(path, output)
    models = ROOT / "WisperNote/Resources/Models/manifest.json"
    run(sys.executable, ROOT / "scripts/models.py", "verify" if args.skip_models or (reuse and models.exists()) else "prepare")
    run(sys.executable, ROOT / "scripts/generate_project.py")
    print("Ready. Run bash scripts/build.sh, or open WisperNote.xcodeproj.")

if __name__ == "__main__": main()
