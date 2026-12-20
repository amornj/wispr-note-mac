import Foundation

actor OfflinePipeline {
    static let shared = OfflinePipeline()
    nonisolated static func cancel() { wn_speech_cancel(); wn_translation_cancel() }
    nonisolated static var modelsAvailable: Bool {
        ["openthai-2.1-offline-q8_0.bin", "ChindaMT-0.8B.Q4_K_M.gguf", "manifest.json"].allSatisfy {
            guard let folder = Bundle.main.url(forResource: "Models", withExtension: nil) else { return false }
            return FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
        }
    }
    private func model(_ name: String) throws -> String {
        guard let folder = Bundle.main.url(forResource: "Models", withExtension: nil),
              FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) else {
            throw WisperError.message("Offline models are missing. Run scripts/bootstrap.sh, then rebuild the app.")
        }
        return folder.appendingPathComponent(name).path
    }
    func transcribe(_ samples: [Float]) throws -> String {
        try Task.checkCancellation()
        guard let handle = wn_speech_open(try model("openthai-2.1-offline-q8_0.bin")) else {
            throw WisperError.message(String(cString: wn_speech_error()))
        }
        defer { wn_speech_close(handle) }
        var parts: [String] = []
        for range in AudioChunker.ranges(samples: samples) {
            try Task.checkCancellation()
            guard AudioChunker.hasSpeechEnergy(samples[range]) else { continue }
            var chunk = Array(samples[range])
            if chunk.count < 16_000 { chunk += Array(repeating: 0, count: 16_000 - chunk.count) }
            let value: String = try chunk.withUnsafeBufferPointer {
                guard let result = wn_speech_decode(handle, $0.baseAddress, Int32($0.count)) else {
                    throw WisperError.message(String(cString: wn_speech_error()))
                }
                return String(cString: result).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if !value.isEmpty { parts.append(value) }
        }
        try Task.checkCancellation()
        let result = parts.joined(separator: " ")
        guard !result.isEmpty else { throw WisperError.message("No clear speech detected. Move closer to the microphone and try again.") }
        return result
    }
    func translate(_ text: String, mode: OutputMode) throws -> String {
        try Task.checkCancellation()
        guard let handle = wn_translation_open(try model("ChindaMT-0.8B.Q4_K_M.gguf")) else {
            throw WisperError.message(String(cString: wn_translation_error()))
        }
        defer { wn_translation_close(handle) }
        var remaining = text[...]
        var parts: [String] = []
        while !remaining.isEmpty {
            try Task.checkCancellation()
            var end = remaining.index(remaining.startIndex, offsetBy: 800, limitedBy: remaining.endIndex) ?? remaining.endIndex
            if end < remaining.endIndex {
                let tail = remaining[remaining.index(remaining.startIndex, offsetBy: 400)..<end]
                if let boundary = tail.lastIndex(where: { $0.isWhitespace || ".!?。".contains($0) }) { end = remaining.index(after: boundary) }
            }
            guard let result = wn_translation_run(handle, String(remaining[..<end]), mode == .english ? 1 : 0) else {
                throw WisperError.message(String(cString: wn_translation_error()))
            }
            let part = String(cString: result).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !part.isEmpty else { throw WisperError.message("The translation was empty. Your transcript is kept in the editor.") }
            parts.append(part)
            remaining = remaining[end...]
        }
        try Task.checkCancellation()
        return parts.joined(separator: "\n")
    }
}
