import XCTest
@testable import WisperNoteCore

final class CoreTests: XCTestCase {
    func testRightControlDistinguishesSidesAndDeduplicates() {
        var shortcut = HoldShortcut()
        // Both Option keys remain available for normal typing.
        XCTAssertNil(shortcut.flagsChanged(keyCode: 58, flags: 0x80020))
        XCTAssertNil(shortcut.flagsChanged(keyCode: 61, flags: 0x80040))
        XCTAssertNil(shortcut.flagsChanged(keyCode: 59, flags: 0x40001))
        XCTAssertNil(shortcut.flagsChanged(keyCode: 62, flags: 0x40000))
        XCTAssertEqual(shortcut.flagsChanged(keyCode: 62, flags: 0x42001), .begin)
        XCTAssertNil(shortcut.flagsChanged(keyCode: 62, flags: 0x42001))
        // Left Control remains held, but releasing Right Control must still stop recording.
        XCTAssertEqual(shortcut.flagsChanged(keyCode: 62, flags: 0x40001), .end)
        XCTAssertNil(shortcut.flagsChanged(keyCode: 62, flags: 0x40001))
    }
    func testInterruptedShortcutCancelsAndCanRestart() {
        var shortcut = HoldShortcut()
        XCTAssertEqual(shortcut.flagsChanged(keyCode: 62, flags: 0x42000), .begin)
        XCTAssertEqual(shortcut.reset(), .cancel)
        XCTAssertNil(shortcut.reset())
        XCTAssertNil(shortcut.flagsChanged(keyCode: 62, flags: 0))
        XCTAssertEqual(shortcut.flagsChanged(keyCode: 62, flags: 0x42000), .begin)
    }
    func testQuietBoundaryChunksCoverEverySampleOnce() {
        var samples = [Float](repeating: 0.1, count: 65 * 16_000 + 379)
        samples.replaceSubrange(25 * 16_000..<26 * 16_000, with: repeatElement(0, count: 16_000))
        let ranges = AudioChunker.ranges(samples: samples)
        XCTAssertEqual(ranges.first?.lowerBound, 0)
        XCTAssertEqual(ranges.last?.upperBound, samples.count)
        XCTAssertEqual(ranges.reduce(0) { $0 + $1.count }, samples.count)
        XCTAssertTrue(ranges.allSatisfy { $0.count <= 28 * 16_000 })
        for pair in zip(ranges, ranges.dropFirst()) { XCTAssertEqual(pair.0.upperBound, pair.1.lowerBound) }
        XCTAssertTrue((25 * 16_000..<26 * 16_000).contains(ranges[0].upperBound))
    }
    func testSilenceIsNotSentToRecognizer() {
        XCTAssertFalse(AudioChunker.hasSpeechEnergy([]))
        XCTAssertFalse(AudioChunker.hasSpeechEnergy([Float](repeating: 0, count: 16_000)[...]))
        XCTAssertTrue(AudioChunker.hasSpeechEnergy([0.2, -0.2, 0.1][...]))
    }
    func testTranslationRoutingPreservesOriginalAndMixedText() {
        XCTAssertFalse(OutputMode.original.needsTranslation("สวัสดี meeting Friday"))
        XCTAssertTrue(OutputMode.english.needsTranslation("สวัสดี meeting Friday"))
        XCTAssertFalse(OutputMode.english.needsTranslation("Meeting on Friday"))
        XCTAssertTrue(OutputMode.thai.needsTranslation("Meeting on Friday"))
        XCTAssertTrue(OutputMode.thai.needsTranslation("ประชุม Friday"))
        XCTAssertFalse(OutputMode.thai.needsTranslation("ประชุมวันศุกร์ 123"))
    }
    func testHistoryRoundTripAndCorruptFileIsNotSilentlyDiscarded() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = try NoteRepository(directory: directory)
        let note = Note(transcript: "ประชุมวันศุกร์", translation: "Meeting on Friday", mode: .english, duration: 4)
        try repository.save([note])
        XCTAssertEqual(try repository.load(), [note])
        let file = directory.appendingPathComponent("notes.json")
        try Data("corrupt".utf8).write(to: file)
        XCTAssertThrowsError(try repository.load())
        XCTAssertEqual(try String(contentsOf: file), "corrupt")
    }
    func testBulkCopyUsesChronologicalOrderAndTranslatedText() {
        let first = Note(createdAt: Date(timeIntervalSince1970: 10), transcript: "First note\nSecond line", mode: .original, duration: 1)
        let second = Note(createdAt: Date(timeIntervalSince1970: 20), transcript: "ต้นฉบับ", translation: "Translated note", mode: .english, duration: 2)
        let third = Note(createdAt: Date(timeIntervalSince1970: 30), transcript: "Third note", mode: .original, duration: 3)
        XCTAssertEqual(Note.textForCopy([third, second, first]), "First note\nSecond line\n\nTranslated note\n\nThird note")
        XCTAssertEqual(Note.textForCopy([third, first]), "First note\nSecond line\n\nThird note")
        XCTAssertEqual(Note.textForCopy([]), "")
    }
}
