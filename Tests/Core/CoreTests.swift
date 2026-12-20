import XCTest
@testable import WisperNoteCore

final class CoreTests: XCTestCase {
    func testRightControlDistinguishesSidesAndDeduplicates() {
        var shortcut = HoldShortcut(key: .rightControl)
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
        var shortcut = HoldShortcut(key: .rightControl)
        XCTAssertEqual(shortcut.flagsChanged(keyCode: 62, flags: 0x42000), .begin)
        XCTAssertEqual(shortcut.reset(), .cancel)
        XCTAssertNil(shortcut.reset())
        XCTAssertNil(shortcut.flagsChanged(keyCode: 62, flags: 0))
        XCTAssertEqual(shortcut.flagsChanged(keyCode: 62, flags: 0x42000), .begin)
    }
    func testAllSixModifierKeysTrackTheChosenSideIndependently() {
        let cases: [(DictationKey, Int64, UInt64, Int64, UInt64, UInt64)] = [
            (.rightControl, 62, 0x2000, 59, 0x1, 0x40000),
            (.leftControl, 59, 0x1, 62, 0x2000, 0x40000),
            (.rightOption, 61, 0x40, 58, 0x20, 0x80000),
            (.leftOption, 58, 0x20, 61, 0x40, 0x80000),
            (.rightCommand, 54, 0x10, 55, 0x8, 0x100000),
            (.leftCommand, 55, 0x8, 54, 0x10, 0x100000)
        ]
        for (key, code, own, otherCode, other, aggregate) in cases {
            XCTAssertEqual(key.keyCode, code)
            XCTAssertEqual(key.deviceMask, own)
            var shortcut = HoldShortcut(key: key)
            XCTAssertNil(shortcut.flagsChanged(keyCode: otherCode, flags: aggregate | other), key.name)
            XCTAssertNil(shortcut.flagsChanged(keyCode: code, flags: aggregate | other), key.name)
            XCTAssertEqual(shortcut.flagsChanged(keyCode: code, flags: aggregate | own | other), .begin, key.name)
            XCTAssertNil(shortcut.flagsChanged(keyCode: code, flags: aggregate | own | other), key.name)
            XCTAssertNil(shortcut.flagsChanged(keyCode: otherCode, flags: aggregate | own), key.name)
            XCTAssertTrue(shortcut.isHeld)
            XCTAssertEqual(shortcut.flagsChanged(keyCode: code, flags: aggregate | other), .end, key.name)
            XCTAssertFalse(shortcut.isHeld)
        }
    }
    func testNormalKeyChordCancelsEachDictationWithoutFinishingOnRelease() {
        for key in DictationKey.allCases {
            var shortcut = HoldShortcut(key: key)
            XCTAssertEqual(shortcut.flagsChanged(keyCode: key.keyCode, flags: key.deviceMask), .begin)
            XCTAssertEqual(shortcut.keyDown(), .cancel)
            XCTAssertNil(shortcut.flagsChanged(keyCode: key.keyCode, flags: 0))
            XCTAssertNil(shortcut.keyDown())
            XCTAssertEqual(shortcut.flagsChanged(keyCode: key.keyCode, flags: key.deviceMask), .begin)
        }
    }
    func testSwitchingTheChosenKeyCancelsAndIgnoresTheOldRelease() {
        var shortcut = HoldShortcut(key: .rightControl)
        XCTAssertEqual(shortcut.flagsChanged(keyCode: 62, flags: 0x2000), .begin)
        XCTAssertEqual(shortcut.select(.leftCommand), .cancel)
        XCTAssertNil(shortcut.flagsChanged(keyCode: 62, flags: 0))
        XCTAssertEqual(shortcut.flagsChanged(keyCode: 55, flags: 0x8), .begin)
        XCTAssertNil(shortcut.select(.leftCommand))
        XCTAssertTrue(shortcut.isHeld)
        XCTAssertEqual(shortcut.flagsChanged(keyCode: 55, flags: 0), .end)
    }
    func testStoredKeyRestoresAndInvalidValuesKeepTheExistingDefault() {
        for key in DictationKey.allCases {
            XCTAssertEqual(DictationKey.restored(from: key.rawValue), key)
        }
        XCTAssertEqual(DictationKey.restored(from: nil), .rightCommand)
        XCTAssertEqual(DictationKey.restored(from: "unknown"), .rightCommand)
        XCTAssertEqual(HoldShortcut().key, .rightCommand)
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
    func testOwnEditorShortcutDoesNotPasteAgainWhenAccessibilityValueIsStale() {
        let destination = DictationDestination(global: true, frontmostProcessID: 100, appProcessID: 100)
        var editor = "Old draft"
        var pasted = 0
        var clipboard = ""
        let spoken = "สวัสดี สวัสดี hello hello"
        let outcome = DictationDelivery.deliver(spoken, to: destination,
            updateEditor: { editor = $0 },
            // Reproduce an editor accepting Command-V despite exposing its old AX value.
            pasteExternally: { pasted += 1; editor += $0; return true },
            copy: { clipboard = $0 })
        XCTAssertEqual(editor, spoken)
        XCTAssertEqual(pasted, 0)
        XCTAssertEqual(clipboard, spoken)
        XCTAssertEqual(outcome, .editor)
    }
    func testOnScreenRecordingUpdatesOnlyEditorEvenIfAnotherAppWasFrontmost() {
        let destination = DictationDestination(global: false, frontmostProcessID: 200, appProcessID: 100)
        var editorWrites = 0
        var pasteCalls = 0
        let outcome = DictationDelivery.deliver("New note", to: destination,
            updateEditor: { _ in editorWrites += 1 },
            pasteExternally: { _ in pasteCalls += 1; return true },
            copy: { _ in })
        XCTAssertEqual(editorWrites, 1)
        XCTAssertEqual(pasteCalls, 0)
        XCTAssertEqual(outcome, .editor)
    }
    func testExternalTextBoxReceivesExactlyOnePaste() {
        let destination = DictationDestination(global: true, frontmostProcessID: 200, appProcessID: 100)
        var externalText = "Before: "
        var editor = ""
        var pasteCalls = 0
        let outcome = DictationDelivery.deliver("hello hello", to: destination,
            updateEditor: { editor = $0 },
            pasteExternally: { pasteCalls += 1; externalText += $0; return true },
            copy: { _ in XCTFail("A successful native paste already copies its result.") })
        XCTAssertEqual(externalText, "Before: hello hello")
        XCTAssertEqual(editor, "hello hello")
        XCTAssertEqual(pasteCalls, 1)
        XCTAssertEqual(outcome, .pasted)
    }
    func testUnavailableExternalTargetCopiesWithoutDuplicatingTheEditor() {
        let destination = DictationDestination(global: true, frontmostProcessID: nil, appProcessID: 100)
        var editor = "Old draft"
        var copyCalls = 0
        let outcome = DictationDelivery.deliver("New note", to: destination,
            updateEditor: { editor = $0 },
            pasteExternally: { _ in false },
            copy: { text in copyCalls += 1; XCTAssertEqual(text, "New note") })
        XCTAssertEqual(editor, "New note")
        XCTAssertEqual(copyCalls, 1)
        XCTAssertEqual(outcome, .copied)
    }
}
