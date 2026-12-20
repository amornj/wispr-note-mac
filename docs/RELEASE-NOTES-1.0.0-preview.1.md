Native offline dictation for Apple Silicon Macs, macOS 14 or later.

- Hold **Right Control** to record; release to transcribe and paste into the focused text box.
- Bundled **OpenThai 2.1 ASR Offline** and **ChindaMT 0.8B**, with Metal acceleration. Thai, English, and mixed speech; optional Thai/English translation.
- History is saved only when you click **Save** in the app. History includes Select all, Copy, and Delete for selected notes.
- Fixed intermittent duplicate text when using Right Control inside wisper-note: results update the app's editor directly, and automatic paste is sent only to other apps. Intentional repeated words are preserved.
- Certificate-based app and framework signing replaces ad hoc signing. Future builds reuse the same identity to allow macOS privacy approvals to persist.

**Preview signing status:** Signed with Apple Development, **not notarized**. macOS Gatekeeper may block first launch on another Mac. A Developer ID Application identity and Apple notarization are still needed for normal public distribution. This release is an early test build.

Download the `arm64.dmg`, quit the previous version, and drag wisper-note.app into Applications. Replace the app at the same path when updating, then eject the image and open the installed copy. Approve Microphone and Accessibility on each Mac. Transitioning from the old ad hoc build requires one fresh approval; later versions signed with this identity can retain it.

The DMG contains both model files; no runtime model download or API key is required. Models retain their original licenses, available from app Settings. Intel Macs are not supported. Source is MIT licensed; model licenses are separate.

Based on OpenThai 2.1 ASR Offline made available by iApp Technology Co., Ltd. under the OpenThai Community License 1.1. Modified by Wispr Note contributors.
