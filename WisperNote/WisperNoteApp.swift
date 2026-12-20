import SwiftUI

@main
struct WisperNoteApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    var body: some Scene {
        Window("wisper-note", id: "workspace") {
            WorkspaceView(model: model)
                .frame(minWidth: 760, minHeight: 560)
                .onAppear { delegate.attach(model) }
        }
        .defaultSize(width: 960, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
        MenuBarExtra {
            MenuContent(model: model)
        } label: {
            Group {
                if model.phase == .recording { Image(systemName: "mic.fill") }
                else { Image("MenuBarIcon").renderingMode(.template) }
            }
                .accessibilityLabel("wisper-note: \(model.status)")
        }
        Settings { SettingsView(model: model).frame(width: 520).padding(28) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel?
    private var hud: RecordingHUD?
    func attach(_ model: AppModel) {
        guard self.model == nil else { return }
        self.model = model
        hud = RecordingHUD(model: model)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationWillTerminate(_ notification: Notification) { model?.shutdown() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { sender.windows.first(where: { $0.identifier?.rawValue.contains("workspace") == true })?.makeKeyAndOrderFront(nil) }
        return true
    }
}

private struct MenuContent: View {
    @ObservedObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Text(model.status)
        Text("Hold \(model.dictationKey.label) to dictate")
        Divider()
        Picker("Output", selection: $model.mode) {
            ForEach(OutputMode.allCases) { Text($0.label).tag($0) }
        }.disabled(model.busy)
        if model.busy { Button("Cancel dictation", action: model.cancel) }
        Divider()
        Button("Open wisper-note") { openWindow(id: "workspace"); NSApp.activate(ignoringOtherApps: true) }
        SettingsLink { Text("Settings…") }
        Divider()
        Button("Quit wisper-note") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}
