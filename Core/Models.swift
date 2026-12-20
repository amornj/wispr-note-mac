import Foundation

enum OutputMode: String, Codable, CaseIterable, Identifiable {
    case original, english, thai
    var id: String { rawValue }
    var label: String {
        switch self {
        case .original: return "Original · ไทย / English"
        case .english: return "English · แปลเป็นอังกฤษ"
        case .thai: return "Thai · แปลเป็นไทย"
        }
    }
    var shortLabel: String {
        switch self { case .original: return "Original"; case .english: return "English"; case .thai: return "Thai" }
    }
    func needsTranslation(_ text: String) -> Bool {
        let hasThai = text.unicodeScalars.contains { (0x0E00...0x0E7F).contains($0.value) }
        switch self {
        case .original: return false
        case .english: return hasThai
        case .thai: return text.unicodeScalars.contains { CharacterSet.letters.contains($0) && !(0x0E00...0x0E7F).contains($0.value) }
        }
    }
}

struct Note: Codable, Identifiable, Equatable {
    var id = UUID()
    var createdAt = Date()
    var transcript: String
    var translation: String?
    var mode: OutputMode
    var duration: TimeInterval
    var text: String { translation ?? transcript }

    static func textForCopy(_ notes: [Note]) -> String {
        notes.sorted { $0.createdAt < $1.createdAt }.map(\.text).joined(separator: "\n\n")
    }
}

enum WisperError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let text) = self { return text }; return nil }
}

/// Right Control has its own device flag. The aggregate Control flag also includes Left Control.
struct HoldShortcut {
    enum Action: Equatable { case begin, end, cancel }
    static let rightControlKeyCode: Int64 = 62
    static let rightControlDeviceMask: UInt64 = 0x2000
    private(set) var isHeld = false

    mutating func flagsChanged(keyCode: Int64, flags: UInt64) -> Action? {
        guard keyCode == Self.rightControlKeyCode else { return nil }
        let down = flags & Self.rightControlDeviceMask != 0
        guard down != isHeld else { return nil }
        isHeld = down
        return down ? .begin : .end
    }
    mutating func reset() -> Action? {
        guard isHeld else { return nil }
        isHeld = false
        return .cancel
    }
}
