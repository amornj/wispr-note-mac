#!/usr/bin/env python3
"""Prepare and verify the models copied into the installed Mac app. No runtime downloads."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import urllib.request

ROOT = Path(__file__).resolve().parents[1]
DESTINATION = ROOT / "WisperNote/Resources/Models"
LOCK = json.loads((ROOT / "models.lock.json").read_text(encoding="utf-8"))

def digest(path):
    value = hashlib.sha256()
    with Path(path).open("rb") as stream:
        for chunk in iter(lambda: stream.read(8 * 1024 * 1024), b""): value.update(chunk)
    return value.hexdigest()

def download(url, destination, sha256=None):
    destination = Path(destination)
    if destination.exists() and (sha256 is None or digest(destination) == sha256): return
    destination.parent.mkdir(parents=True, exist_ok=True)
    temporary = destination.with_suffix(destination.suffix + ".download")
    print("Downloading", destination.name, flush=True)
    with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "WisprNote-build/1.0"}), timeout=120) as response, temporary.open("wb") as target:
        shutil.copyfileobj(response, target, 8 * 1024 * 1024)
    if sha256 and digest(temporary) != sha256:
        raise ValueError("Download checksum mismatch: " + destination.name)
    temporary.replace(destination)

def prepare():
    speech = LOCK["speech"]
    cache = ROOT / ".build/models"; cache.mkdir(parents=True, exist_ok=True)
    DESTINATION.mkdir(parents=True, exist_ok=True)
    original = cache / "openthai-source"
    base = f'https://huggingface.co/{speech["repository"]}/resolve/{speech["revision"]}'
    for name in ("config.json", "vocab.json", "model.safetensors", "LICENSE", "NOTICE", "README.md"):
        download(base + "/" + name, original / name, speech["checkpoint_sha256"] if name == "model.safetensors" else None)
    if digest(original / "model.safetensors") != speech["checkpoint_sha256"]:
        raise ValueError("Original OpenThai identity check failed")
    filters = cache / "mel_filters.npz"
    download(LOCK["mel_filters_url"], filters)
    output = DESTINATION / speech["output"]
    if not output.exists():
        from convert_openthai import convert
        fp16 = cache / "openthai-fp16.bin"
        if not fp16.exists(): convert(original, filters, fp16)
        build = ROOT / ".build/quantizer"
        subprocess.run(["cmake", "-S", str(ROOT / "Vendor/whisper.cpp"), "-B", str(build),
            "-DCMAKE_BUILD_TYPE=Release", "-DBUILD_SHARED_LIBS=OFF", "-DWHISPER_BUILD_TESTS=OFF",
            "-DWHISPER_BUILD_EXAMPLES=ON", "-DWHISPER_BUILD_SERVER=OFF", "-DGGML_METAL=OFF", "-DGGML_OPENMP=OFF"], check=True)
        subprocess.run(["cmake", "--build", str(build), "--config", "Release", "--target", "whisper-quantize", "-j", "4"], check=True)
        executable = build / "bin/whisper-quantize"
        if os.name == "nt": executable = build / "bin/Release/whisper-quantize.exe"
        temporary = output.with_suffix(".partial")
        subprocess.run([str(executable), str(fp16), str(temporary), "q8_0"], check=True)
        temporary.replace(output)
    mt = LOCK["translation"]
    download(mt["url"], DESTINATION / mt["output"], mt["sha256"])
    licenses = ROOT / "WisperNote/Resources/Licenses"; licenses.mkdir(parents=True, exist_ok=True)
    for name in ("LICENSE", "NOTICE", "README.md"):
        shutil.copy2(original / name, licenses / ("OpenThai-" + name + (".txt" if "." not in name else "")))
    shutil.copy2(ROOT / "Vendor/whisper.cpp/LICENSE", licenses / "whisper.cpp-MIT.txt")
    shutil.copy2(ROOT / "Vendor/llama.cpp/LICENSE", licenses / "llama.cpp-MIT.txt")
    for runtime in ("whisper.cpp", "llama.cpp"):
        for upstream in (ROOT / "Vendor" / runtime / "licenses").rglob("*"):
            if upstream.is_file():
                relative = upstream.relative_to(ROOT / "Vendor" / runtime / "licenses")
                destination = licenses / runtime / relative
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(upstream, destination)
    download("https://raw.githubusercontent.com/openai/whisper/86098128c0b4f24f0e2aa2994de830614b474227/LICENSE", licenses / "OpenAI-Whisper-MIT.txt")
    # The Chinda repository declares Apache-2.0 in its model card but has no LICENSE file.
    download("https://www.apache.org/licenses/LICENSE-2.0.txt", licenses / "ChindaMT-Apache-2.0.txt")
    download(mt["url"].rsplit("/", 1)[0] + "/README.md", licenses / "ChindaMT-GGUF-model-card.md")
    (licenses / "WisprNote-modifications.txt").write_text(
        "OpenThai 2.1 ASR Offline by iApp Technology. Converted to ggml FP16 then Q8_0 for whisper.cpp. "
        "Metal-accelerated inference, Thai transcription preserving mixed English, greedy decoding, 16-token repetition guard, "
        "quiet-boundary chunks up to 28 seconds. No endorsement by iApp, OpenAI or AIEAT. "
        "Original license and notices are included. ChindaMT 0.8B is quantized by mradermacher to Q4_K_M.\n", encoding="utf-8")
    manifest = {"schema": 1, "speech": speech, "translation": mt, "runtimes": LOCK["runtimes"],
                "files": {name: {"bytes": (DESTINATION/name).stat().st_size, "sha256": digest(DESTINATION/name)}
                          for name in (speech["output"], mt["output"])}}
    (DESTINATION / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    verify()

def verify():
    manifest_path = DESTINATION / "manifest.json"
    if os.environ.get("WN_ALLOW_MISSING_MODELS") == "YES" and os.environ.get("CONFIGURATION") == "Debug" and not manifest_path.exists():
        print("CI UI-only build: models absent; recording will be disabled."); return
    if not manifest_path.exists(): raise ValueError("Run ./scripts/bootstrap.sh on your Mac before building; bundled model manifest is missing.")
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    for key in ("speech", "translation", "runtimes"):
        if manifest[key] != LOCK[key]: raise ValueError("Model provenance changed: " + key)
    for name in (LOCK["speech"]["output"], LOCK["translation"]["output"]):
        expected = manifest["files"][name]
        path = DESTINATION / name
        if path.stat().st_size != expected["bytes"] or digest(path) != expected["sha256"]:
            raise ValueError("Bundled model checksum mismatch: " + name)
    if manifest["files"][LOCK["translation"]["output"]]["sha256"] != LOCK["translation"]["sha256"]:
        raise ValueError("Translator does not match pinned ChindaMT")
    with (DESTINATION / LOCK["speech"]["output"]).open("rb") as stream: header = struct.unpack("<12i", stream.read(48))
    if header[0] != 0x67676D6C or header[3] != 1280 or header[5] != 32 or header[9] != 4 or header[10] != 128:
        raise ValueError("Bundled ASR is not the required OpenThai architecture")
    licenses = ROOT / "WisperNote/Resources/Licenses"
    for name in ("OpenThai-LICENSE.txt", "OpenThai-NOTICE.txt", "ChindaMT-Apache-2.0.txt",
                 "whisper.cpp-MIT.txt", "llama.cpp-MIT.txt", "OpenAI-Whisper-MIT.txt", "WisprNote-modifications.txt"):
        if not (licenses / name).is_file() or (licenses / name).stat().st_size < 30:
            raise ValueError("Required bundled notice missing: " + name)
    print("Verified both bundled models:", round(sum(item["bytes"] for item in manifest["files"].values())/1e9, 3), "GB")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=["prepare", "verify"])
    args = parser.parse_args()
    try: prepare() if args.command == "prepare" else verify()
    except Exception as error: print("Wispr Note:", error, file=sys.stderr); sys.exit(1)
