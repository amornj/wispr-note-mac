import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 25) {
            Text("Make yourself heard.").font(.system(size: 27, weight: .semibold, design: .rounded))
            Text("Two permissions, then your voice works wherever you write.").foregroundStyle(.secondary)
            permission("Microphone", detail: "Records only during a dictation.", allowed: model.microphoneAllowed) { model.requestMicrophone() }
            permission("Accessibility", detail: "Detects your dictation key and pastes into your focused app.", allowed: model.accessibilityAllowed) { model.requestAccessibility() }
            if model.accessibilityAllowed && !model.shortcutReady {
                Text("The shortcut is unavailable. Enable wisper-note in Privacy & Security → Input Monitoring if macOS requests it, then relaunch.").font(.callout).foregroundStyle(.orange)
                Button("Open Input Monitoring") { model.openPrivacy("ListenEvent") }
            }
            Divider()
            VStack(alignment: .leading, spacing: 12) {
                Text("Dictation").font(.headline)
                Picker("Output", selection: $model.mode) {
                    ForEach(OutputMode.allCases) { Text($0.label).tag($0) }
                }.disabled(model.busy)
                Text("Original keeps Thai and English as spoken. English and Thai translate when needed using ChindaMT.").font(.caption).foregroundStyle(.secondary)
                Picker("Hold-to-talk key", selection: Binding(get: { model.dictationKey }, set: model.selectDictationKey)) {
                    ForEach(DictationKey.allCases) { Text($0.label).tag($0) }
                }.disabled(model.busy)
                Text("Hold the selected key to speak and release to insert. Esc cancels. Pressing another key cancels dictation so normal keyboard shortcuts still work. Closing the window keeps wisper-note in the menu bar.").font(.caption).foregroundStyle(.secondary)
                Toggle("Open wisper-note at login", isOn: Binding(get: { model.launchAtLogin }, set: model.setLogin))
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Label(model.modelsAvailable ? "Offline models are installed" : "Offline models are missing", systemImage: model.modelsAvailable ? "checkmark.seal.fill" : "exclamationmark.triangle")
                    .foregroundStyle(model.modelsAvailable ? Color.green : Color.orange)
                Text("OpenThai 2.1 ASR Offline · ChindaMT 0.8B\nApple Silicon · Metal acceleration · No account required")
                    .font(.caption).foregroundStyle(.secondary)
                Button("View licenses & model notices") {
                    if let folder = Bundle.main.url(forResource: "Licenses", withExtension: nil) { NSWorkspace.shared.open(folder) }
                }.buttonStyle(.link)
            }
            Text("Automatic paste uses the clipboard and leaves your result there. If the destination changes, copy from the editor or press ⌘V. Only clicking Save on the Dictate page adds a note to History. Password fields and apps that block paste may require manual entry.").font(.caption).foregroundStyle(.secondary)
        }
    }
    private func permission(_ title: String, detail: String, allowed: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: allowed ? "checkmark.circle.fill" : "circle.dashed").foregroundStyle(allowed ? Color.green : Color.secondary).font(.title2)
            VStack(alignment: .leading, spacing: 4) { Text(title).font(.headline); Text(detail).font(.caption).foregroundStyle(.secondary) }
            Spacer()
            if allowed { Text("Allowed").font(.caption).foregroundStyle(.secondary) }
            else { Button("Allow", action: action).buttonStyle(.bordered) }
        }
    }
}
