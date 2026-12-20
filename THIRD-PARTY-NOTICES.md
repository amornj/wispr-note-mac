# Third-party components

This app ports code from [Wispr Note for iOS](https://github.com/amornj/wispr-note), MIT, copyright 2026 Wispr Note contributors. The MIT license is retained in `LICENSE`.

- **OpenThai 2.1 ASR Offline**, iApp Technology, model `iapp/OpenThai2.1-ASR-Offline-20261212`, is distributed under the OpenThai Community License 1.1. Original LICENSE, NOTICE, and model card are bundled by bootstrap. Review the original license for attribution and commercial use conditions.
- The OpenThai checkpoint is converted to whisper.cpp GGML FP16 and quantized to Q8_0. The macOS port enables Metal inference, quiet-boundary chunking, Thai transcription with mixed English, greedy decoding, and a 16-token repetition guard. This app is not endorsed by iApp, AIEAT, or OpenAI.
- **ChindaMT 0.8B**, iApp Technology, is licensed under Apache 2.0. This app uses mradermacher's Q4_K_M GGUF quantization. The model card and Apache license are bundled.
- **whisper.cpp** and **llama.cpp**, pinned in `models.lock.json`, are MIT licensed. Their LICENSE files and upstream dependency notices are bundled.
- The OpenAI Whisper model format, tokenizer data, and mel filters retain the upstream MIT notice, bundled as `OpenAI-Whisper-MIT.txt`.

Model identities, source revisions, and download checksums are recorded in `models.lock.json` and the generated `Models/manifest.json`. Model licenses are included inside `wisper-note.app/Contents/Resources/Licenses` and accessible from Settings. Do not redistribute the app without these resources.
