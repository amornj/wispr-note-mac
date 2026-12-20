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

enum DictationKey: String, CaseIterable, Identifiable, Hashable {
    case rightControl, leftControl, rightOption, leftOption, rightCommand, leftCommand
    var id: String { rawValue }
    var name: String {
        switch self {
        case .rightControl: return "Right Control"
        case .leftControl: return "Left Control"
        case .rightOption: return "Right Option"
        case .leftOption: return "Left Option"
        case .rightCommand: return "Right Command"
        case .leftCommand: return "Left Command"
        }
    }
    var symbol: String {
        switch self {
        case .rightControl, .leftControl: return "⌃"
        case .rightOption, .leftOption: return "⌥"
        case .rightCommand, .leftCommand: return "⌘"
        }
    }
    var label: String { "\(name) \(symbol)" }
    var keyCode: Int64 {
        switch self {
        case .rightControl: return 62
        case .leftControl: return 59
        case .rightOption: return 61
        case .leftOption: return 58
        case .rightCommand: return 54
        case .leftCommand: return 55
        }
    }
    /// Device flags distinguish the two sides even when the aggregate flag remains set.
    var deviceMask: UInt64 {
        switch self {
        case .rightControl: return 0x2000
        case .leftControl: return 0x1
        case .rightOption: return 0x40
        case .leftOption: return 0x20
        case .rightCommand: return 0x10
        case .leftCommand: return 0x8
        }
    }
    static func restored(from value: String?) -> DictationKey {
        value.flatMap(Self.init(rawValue:)) ?? .rightCommand
    }
}

struct HoldShortcut {
    enum Action: Equatable { case begin, end, cancel }
    private(set) var key: DictationKey = .rightCommand
    private(set) var isHeld = false

    init(key: DictationKey = .rightCommand) { self.key = key }

    mutating func flagsChanged(keyCode: Int64, flags: UInt64) -> Action? {
        guard keyCode == key.keyCode else { return nil }
        let down = flags & key.deviceMask != 0
        guard down != isHeld else { return nil }
        isHeld = down
        return down ? .begin : .end
    }
    mutating func select(_ newKey: DictationKey) -> Action? {
        guard key != newKey else { return nil }
        let action = reset()
        key = newKey
        return action
    }
    mutating func keyDown() -> Action? { reset() }
    mutating func reset() -> Action? {
        guard isHeld else { return nil }
        isHeld = false
        return .cancel
    }
}
