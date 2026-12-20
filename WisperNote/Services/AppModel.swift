import AppKit
import AVFoundation
import ApplicationServices
import Combine
import ServiceManagement

@MainActor
final class AppModel: ObservableObject {
    enum Phase: String { case idle, recording, transcribing, translating, cancelling }
    @Published var phase: Phase = .idle
    @Published var mode: OutputMode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "outputMode") }
    }
    @Published private(set) var notes: [Note] = []
    @Published var text = ""
    @Published private(set) var dictationKey: DictationKey
    @Published var message = ""
    @Published var level: Float = 0
    @Published var duration: TimeInterval = 0
    @Published var microphoneAllowed = false
    @Published var accessibilityAllowed = false
    @Published var shortcutReady = false
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    let modelsAvailable = OfflinePipeline.modelsAvailable
    let hotkey = HoldKeyMonitor()
    private let audio = AudioCapture()
    private var repository: NoteRepository?
    private var draft: Note?
    private var target: TextInsertion.Target?
    private var destination: DictationDestination = .editor
    private var requestedMode: OutputMode = .original
    private var processing: Task<Void, Never>?
    private var permissionTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var targetWasChanged = false
    var busy: Bool { phase != .idle }
    var status: String {
        switch phase {
        case .idle: return shortcutReady ? "Ready when you are" : "Finish setup to dictate anywhere"
        case .recording: return "Listening…"
        case .transcribing: return "Transcribing on your Mac…"
        case .translating: return "Translating on your Mac…"
        case .cancelling: return "Cancelling…"
        }
    }

    init() {
        dictationKey = .restored(from: UserDefaults.standard.string(forKey: "dictationKey"))
        mode = OutputMode(rawValue: UserDefaults.standard.string(forKey: "outputMode") ?? "") ?? .original
        hotkey.select(dictationKey)
        message = "Hold \(dictationKey.name) to speak."
        do {
            let directory = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                        appropriateFor: nil, create: true).appendingPathComponent("com.amornj.wisper-note")
            let store = try NoteRepository(directory: directory)
            notes = try store.load()
            repository = store
        } catch { message = "History could not be opened: \(error.localizedDescription). Existing files are preserved." }
        hotkey.onAction = { [weak self] action in
            switch action {
            case .begin: self?.begin(global: true)
            case .end: self?.finish()
            case .cancel: self?.cancel()
            }
        }
        hotkey.onUnavailable = { [weak self] in
            guard let self else { return }
            self.message = "The shortcut was interrupted. Release \(self.dictationKey.name) and try again."
        }
        audio.onMeter = { [weak self] level, duration in
            guard self?.phase == .recording else { return }
            self?.level = level; self?.duration = duration
        }
        audio.onLimit = { [weak self] in self?.finish() }
        refreshPermissions()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshPermissions() }
        }
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification,
                           object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.hotkey.reset(); self?.cancel() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification,
                           object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.hotkey.reset(); self?.cancel() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                           object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in if self?.busy == true { self?.targetWasChanged = true } }
        })
        observers.append(NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                           object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard self?.phase == .recording else { return }
                guard let self else { return }
                self.cancel(); self.message = "The microphone changed. Hold \(self.dictationKey.name) to start again."
            }
        })
    }
    func refreshPermissions() {
        microphoneAllowed = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        accessibilityAllowed = AXIsProcessTrusted()
        if accessibilityAllowed { shortcutReady = hotkey.start() }
        else { hotkey.stop(); shortcutReady = false }
    }
    func requestMicrophone() {
        Task {
            _ = await AVCaptureDevice.requestAccess(for: .audio)
            refreshPermissions()
            if !microphoneAllowed { openPrivacy("Microphone") }
        }
    }
    func selectDictationKey(_ key: DictationKey) {
        guard !busy, key != dictationKey else { return }
        hotkey.select(key)
        dictationKey = key
        UserDefaults.standard.set(key.rawValue, forKey: "dictationKey")
        message = "Hold \(key.name) to speak."
    }
    func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openPrivacy("Accessibility")
    }
    func openPrivacy(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") { NSWorkspace.shared.open(url) }
    }
    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchAtLogin = SMAppService.mainApp.status == .enabled
            if enabled && !launchAtLogin { message = "Approve wisper-note under System Settings → General → Login Items." }
        } catch { message = error.localizedDescription; launchAtLogin = SMAppService.mainApp.status == .enabled }
    }
    func begin(global: Bool) {
        guard !busy else { return }
        guard modelsAvailable else { message = "Offline models are missing. Run scripts/bootstrap.sh and rebuild."; return }
        guard microphoneAllowed else { message = "Allow the microphone in wisper-note Settings first."; return }
        destination = DictationDestination(global: global,
                                           frontmostProcessID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                                           appProcessID: ProcessInfo.processInfo.processIdentifier)
        target = destination == .externalApplication ? TextInsertion.capture() : nil
        targetWasChanged = false
        requestedMode = mode
        duration = 0; level = 0
        do {
            try audio.begin()
            phase = .recording
            message = "Release \(dictationKey.name) to insert · Esc to cancel"
        } catch { message = error.localizedDescription; target = nil }
    }
    func finish() {
        guard phase == .recording else { return }
        let samples = audio.finish()
        duration = Double(samples.count) / 16_000
        guard samples.count >= 3200, AudioChunker.hasSpeechEnergy(samples[...]) else {
            phase = .idle; level = 0; target = nil; message = "No speech captured. Hold \(dictationKey.name) while you speak."; return
        }
        let capturedTarget = target
        let capturedDestination = destination
        let outputMode = requestedMode
        let seconds = duration
        phase = .transcribing
        processing = Task {
            var note: Note?
            do {
                let transcript = try await OfflinePipeline.shared.transcribe(samples)
                try Task.checkCancellation()
                text = transcript
                note = Note(transcript: transcript, mode: outputMode, duration: seconds)
                if outputMode.needsTranslation(transcript) {
                    phase = .translating
                    note?.translation = try await OfflinePipeline.shared.translate(transcript, mode: outputMode)
                }
                try Task.checkCancellation()
                guard let completed = note else { return }
                draft = completed
                let outcome = DictationDelivery.deliver(completed.text, to: capturedDestination,
                    updateEditor: { text = $0 },
                    pasteExternally: { !targetWasChanged && TextInsertion.paste($0, into: capturedTarget) },
                    copy: { TextInsertion.copy($0) })
                switch outcome {
                case .editor: message = "Ready in the editor. Click Save to keep it in History."
                case .pasted: message = "Sent paste to the focused app."
                case .copied: message = "Copied. Focus changed or automatic paste was unavailable; paste with ⌘V."
                }
            } catch {
                let cancelled = Task.isCancelled
                if let note {
                    text = note.transcript
                    draft = Note(transcript: note.transcript, mode: .original, duration: seconds)
                }
                message = cancelled ? "Dictation cancelled." : error.localizedDescription
                if !cancelled, note != nil { message += " Original transcript is in the editor. Click Save to keep it in History." }
            }
            phase = .idle; level = 0; target = nil; processing = nil
        }
    }
    func cancel() {
        if phase == .recording {
            _ = audio.finish(); phase = .idle; level = 0; target = nil; message = "Recording cancelled."
        } else if busy {
            phase = .cancelling
            processing?.cancel()
            OfflinePipeline.cancel()
        }
    }
    @discardableResult private func store(_ note: Note) -> Bool {
        guard let repository else { return false }
        let updated = [note] + notes
        do { try repository.save(updated); notes = updated; return true } catch { return false }
    }
    func delete(_ id: UUID) {
        delete([id])
    }
    func delete(_ ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        guard let repository else { message = "History is read-only because its file could not be opened."; return }
        let remaining = notes.filter { !ids.contains($0.id) }
        let count = notes.count - remaining.count
        guard count > 0 else { return }
        do {
            try repository.save(remaining)
            notes = remaining
            message = count == 1 ? "Deleted 1 note." : "Deleted \(count) notes."
        } catch { message = "Could not delete notes: \(error.localizedDescription)" }
    }
    func saveDraft() {
        guard !busy else { return }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let note: Note
        if let draft, draft.text == text {
            note = Note(transcript: draft.transcript, translation: draft.translation, mode: draft.mode, duration: draft.duration)
        } else { note = Note(transcript: text, mode: .original, duration: 0) }
        message = store(note) ? "Saved to History." : "History could not be saved. Your text is still in the editor."
    }
    func shutdown() {
        permissionTimer?.invalidate()
        hotkey.stop(); cancel()
    }
}
