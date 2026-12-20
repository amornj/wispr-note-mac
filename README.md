# wisper-note for Mac

Native macOS dictation for **Apple Silicon (M series), macOS 14 or later**. A port of [Wispr Note for iOS](https://github.com/amornj/wispr-note). SwiftUI, AppKit, AVAudioEngine, and local Metal-accelerated inference.

The Dock and menu bar use matching waveform artwork. The app bundles a full macOS icon set for Dock, Finder, and Applications, plus a menu bar template image for light and dark appearances. Regenerate both from the same drawing with `swift -module-cache-path .build/icon-module-cache scripts/generate_icons.swift`.

**Hold your chosen modifier key → speak → release → text is pasted into the focused text box.** Right Command is the default; Settings offers left or right Command, Option, and Control.

OpenThai 2.1 ASR Offline recognizes Thai, English, and mixed speech. Choose **Original** to keep the spoken language, **English** for English output, or **Thai** for Thai output. ChindaMT 0.8B handles translation locally when needed. The mode is captured when recording begins. No server, account, API key, or runtime model download.

## Download and install

Download the Apple Silicon DMG from [GitHub Releases](https://github.com/amornj/wispr-note-mac/releases). Quit the previous version, drag **wisper-note.app** to **Applications**, and replace the app at the same path when updating. Eject the DMG and launch the installed copy. Models are included; the installed app works offline. Intel Macs are not supported.

A release marked **Preview** is certificate-signed but has **not been notarized**. macOS Gatekeeper may block its first launch on another Mac. A normal public distribution build requires Developer ID Application signing and Apple notarization. Each Mac requires its own initial Microphone and Accessibility approval.

## Build and run

Full Xcode 16 or newer, Python 3.10+ (3.11 or 3.12 recommended), Git, and approximately 15 GB of free working space are required for a fresh bootstrap. Internet is used only to prepare the pinned native runtimes and model resources. Intel Macs are not supported.

```bash
git clone https://github.com/amornj/wispr-note-mac.git
cd wispr-note-mac
PYTHON=python3.12 bash scripts/bootstrap.sh
bash scripts/build.sh
open build/Build/Products/Release/wisper-note.app
```

If the iOS checkout is next door with its model resources already prepared:

```bash
PYTHON=python3.12 bash scripts/bootstrap.sh --reuse-ios ../wispr-note
bash scripts/build.sh
```

Bootstrap verifies the model checksums and provenance from `models.lock.json`, builds arm64 macOS frameworks, and generates the checked-in `WisperNote.xcodeproj`. The app bundles approximately 1.55 GB of model weights and all required licenses. Dependencies and model files are excluded from Git. The iOS checkout is only read; it is not modified.

The build script chooses an available **Developer ID Application** or **Apple Development** certificate on the first build, then pins it in ignored `Local.signing.json` and `Local.signing.xcconfig`. Later builds reuse that identity and verify that the new app satisfies the previous build's designated requirement. Both embedded inference frameworks are signed by the same team, and hardened runtime is enabled. The build fails if the pinned identity is missing; it never silently falls back to ad hoc signing. If multiple certificates are available, select one explicitly with `bash scripts/build.sh --identity '<full certificate name or SHA-1>'`.

You can also open `WisperNote.xcodeproj`, select **WisperNote → My Mac**, and Run. After the first scripted build, Xcode uses the pinned identity as well. Before that, set your team in ignored `Local.xcconfig` (see `Local.xcconfig.example`). For a temporary UI test without a signing certificate, explicitly use `bash scripts/build.sh --adhoc`; privacy grants will not reliably survive changes to those builds.

Certificate-based signing fixes the identity instability that caused repeated privacy approval prompts in the old ad hoc builds. The transition from an old ad hoc build to a real certificate requires a new approval once; later updates signed with the same identity can retain it. Switching identities, changing the bundle ID, or changing installation paths may require approval again. See [Apple's explanation of designated requirements](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements/). Build and release instructions are in [docs/RELEASING.md](docs/RELEASING.md).

## First launch

1. Open wisper-note → Settings. Allow **Microphone** and **Accessibility**. Enable the app in System Settings → Privacy & Security when prompted. If macOS also requests Input Monitoring, enable it and relaunch.
2. Open a text box in Notes, Safari, Mail, or another app. Keep the cursor there.
3. Hold **Right Command**, speak, and release. A small floating indicator shows recording and processing without activating wisper-note.
4. Select the output language from the menu bar or the Dictate page. **Original** is the default. Choose any of the six **Hold-to-talk key** options in Settings; the selection is remembered across restarts.

Only the selected side and modifier triggers dictation. Other modifiers keep their usual function. Press Escape while holding the dictation key to cancel. Pressing another key also cancels dictation and lets that normal keyboard shortcut pass through. The microphone stops as soon as recording ends. Recordings are limited to five minutes and divided at quiet boundaries into chunks of at most 28 seconds.

Closing the main window keeps the app running in the menu bar. Quit from that menu to release the shortcut. Opening at login is optional in Settings. The on-screen **Record a note** button records into the app's editor; global dictation uses your selected modifier key.

## Text and history

Automatic paste sends Command-V to the original foreground application. Before sending it, the app checks that the same application, focused accessibility element, exposed selection, and exposed text value are still current. Switching applications while recording or processing disables automatic paste for that dictation. Your result is copied for manual paste and remains in the app's editor until replaced or the app quits.

When dictating directly in wisper-note, the app updates its editor directly and does not send Command-V to itself. This prevents intermittent duplication when Accessibility still exposes the editor's previous value during a SwiftUI update. Repeated words in your speech are preserved.

The result replaces the clipboard contents and stays there. macOS does not provide a universal acknowledgement that another app accepted a paste; editors that block paste or expose incomplete accessibility information may require Command-V manually. Password fields and Secure Input are excluded. Terminal shortcuts, unusual editors, remote desktop sessions, and games may need manual paste.

**History is saved only when you click Save on the Dictate page.** Dictating into another app, recording in wisper-note, translation failures, and cancelled processing never add entries automatically. The editor's Save button preserves a completed dictation's original transcript and translation together; edited text is saved as a new plain-text note. Unsaved text is held in memory and is not restored after quitting.

Saved notes live under `~/Library/Application Support/com.amornj.wisper-note/notes.json`. History supports search, individual selection, **Select all / Deselect all**, **Copy**, **Delete**, and opening a copy for editing. Select all applies to the current search results; changing the search clears the selection. Copy joins selected notes in creation order, oldest first, with a blank line between notes. Delete removes the selected notes in one atomic save. Existing notes remain until you delete them. A translation error keeps the original transcript in the editor without inserting it as if it were translated. Audio is never written to disk. Unreadable history is preserved, and persistence errors are shown in the app.

## Development and verification

```bash
swift test
python3 scripts/models.py verify
python3 scripts/native_smoke.py
python3 scripts/generate_project.py
python3 -m unittest discover -s Tests/Python -v
bash scripts/build.sh
```

Core tests cover all six modifier choices, side detection, normal shortcut cancellation, key changes, interruption recovery, complete audio chunk coverage, silence handling, translation routing, bulk copy order, and history corruption. Native smoke tests load the actual Metal-enabled frameworks, transcribe Thai and English WAV fixtures, translate in both directions, and test cancellation. See [the Mac checklist](docs/MAC-TESTING.md) for manual permission, microphone, and cross-app checks.

`Core/` contains portable logic; `WisperNote/` contains the native app; `Native/` isolates the two inference engines in separate frameworks so their GGML symbols cannot collide. OpenThai uses whisper.cpp with its own pinned checkpoint, Thai transcription preserving English words, greedy decoding, and a 16-token repetition guard. ChindaMT uses llama.cpp with greedy decoding. Both frameworks embed their Metal libraries so runtime compilation does not need the source checkout. Model contexts are released between transcription and translation to bound peak memory. Real latency depends on the chip, recording length, and available memory.

## Models and licenses

App source: MIT. [OpenThai 2.1 ASR Offline](https://huggingface.co/iapp/OpenThai2.1-ASR-Offline-20261212): OpenThai Community License 1.1. [ChindaMT 0.8B](https://huggingface.co/iapp/ChindaMT-0.8B): Apache 2.0. Quantized ChindaMT weights: mradermacher Q4_K_M. Runtime sources: MIT with their bundled third-party notices. See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) and Settings → View licenses & model notices.

Based on OpenThai 2.1 ASR Offline made available by iApp Technology Co., Ltd. under the OpenThai Community License 1.1. Modified by Wispr Note contributors.
