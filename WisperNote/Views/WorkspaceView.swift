import SwiftUI

struct WorkspaceView: View {
    @ObservedObject var model: AppModel
    @State private var page = "dictate"
    @State private var search = ""
    @State private var selectedIDs: Set<UUID> = []
    private var filtered: [Note] {
        model.notes.filter { search.isEmpty || $0.text.localizedCaseInsensitiveContains(search) || $0.transcript.localizedCaseInsensitiveContains(search) }
    }
    private var selectedNotes: [Note] { filtered.filter { selectedIDs.contains($0.id) } }
    private var allVisibleSelected: Bool { !filtered.isEmpty && selectedNotes.count == filtered.count }
    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 10) {
                    Image(systemName: "waveform").font(.title2).foregroundStyle(.purple)
                    Text("wisper-note").font(.system(size: 19, weight: .semibold, design: .rounded))
                }.padding(.top, 16)
                VStack(spacing: 6) {
                    nav("Dictate", symbol: "mic", value: "dictate")
                    nav("History", symbol: "clock.arrow.circlepath", value: "history")
                    nav("Settings", symbol: "slider.horizontal.3", value: "settings")
                }
                Spacer()
                VStack(alignment: .leading, spacing: 8) {
                    Label("On your Mac", systemImage: "lock.shield").font(.system(size: 12, weight: .medium))
                    Text("Your voice stays here.").font(.caption).foregroundStyle(.secondary)
                    Text("APPLE SILICON · OFFLINE").font(.system(size: 9, weight: .semibold, design: .monospaced)).foregroundStyle(.tertiary)
                }.padding(.bottom, 18)
            }.padding(.horizontal, 18)
            .frame(minWidth: 180)
            .navigationSplitViewColumnWidth(210)
        } detail: {
            Group {
                switch page {
                case "history": history
                case "settings": ScrollView { SettingsView(model: model).padding(36) }
                default: dictate
                }
            }.background(Color(nsColor: .textBackgroundColor))
        }
        .tint(.purple)
        .toolbar { ToolbarItem { Label(model.modelsAvailable ? "Offline models ready" : "Models missing", systemImage: model.modelsAvailable ? "checkmark.shield" : "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary) } }
        .onChange(of: search) { _, _ in selectedIDs.removeAll() }
        .onChange(of: model.notes.map(\.id)) { _, ids in selectedIDs.formIntersection(ids) }
    }
    private func nav(_ title: String, symbol: String, value: String) -> some View {
        Button { page = value } label: {
            HStack { Label(title, systemImage: symbol); Spacer(); if value == "history" { Text("\(model.notes.count)").font(.caption).foregroundStyle(.secondary) } }
                .font(.system(size: 13, weight: .medium)).padding(11)
                .background(page == value ? Color.purple.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    private var dictate: some View {
        ScrollView {
        VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 7) {
                Text("A thought. A voice. A note.").font(.system(size: 29, weight: .semibold, design: .rounded))
                Text("Speak naturally in Thai, English, or both.").foregroundStyle(.secondary)
            }
            HStack(spacing: 18) {
                Text(model.dictationKey.symbol).font(.system(size: 33, weight: .medium, design: .rounded))
                    .frame(width: 66, height: 62).background(.purple.opacity(0.12), in: RoundedRectangle(cornerRadius: 13))
                VStack(alignment: .leading, spacing: 5) {
                    Text("Hold \(model.dictationKey.name) to talk").font(.headline)
                    Text("Release to insert into your focused text box.").font(.callout).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }.padding(18).background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 17))
            HStack {
                Text("OUTPUT").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                Picker("Output language", selection: $model.mode) {
                    ForEach(OutputMode.allCases) { Text($0.shortLabel).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 300).disabled(model.busy)
                Spacer()
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Your words").font(.system(size: 13, weight: .medium))
                    Spacer()
                    Button { TextInsertion.copy(model.text) } label: { Image(systemName: "doc.on.doc") }.help("Copy text").disabled(model.text.isEmpty)
                    Button(action: model.saveDraft) { Label("Save", systemImage: "tray.and.arrow.down") }.help("Save to History").disabled(model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || model.busy)
                }.buttonStyle(.borderless).padding(14)
                Divider()
                ZStack(alignment: .topLeading) {
                    if model.text.isEmpty { Text("Your next idea starts with your voice…").foregroundStyle(.tertiary).padding(.horizontal, 10).padding(.top, 11).allowsHitTesting(false) }
                    TextEditor(text: $model.text).font(.system(size: 16)).scrollContentBackground(.hidden).padding(5).disabled(model.busy)
                }.frame(height: 180)
            }.background(.background, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary))
            HStack(spacing: 12) {
                Button {
                    if model.phase == .recording { model.finish() }
                    else { model.begin(global: false) }
                } label: {
                    Label(model.phase == .recording ? "Stop recording" : "Record a note", systemImage: model.phase == .recording ? "stop.fill" : "mic.fill")
                }.buttonStyle(.borderedProminent).controlSize(.large).disabled(model.busy && model.phase != .recording)
                if model.busy { Button("Cancel", action: model.cancel).buttonStyle(.borderless) }
                Spacer()
                if model.busy { ProgressView().controlSize(.small) }
                Text(model.status).font(.caption).foregroundStyle(.secondary)
            }
            Text(model.message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Text("Click Save to keep this text in History.").font(.caption).foregroundStyle(.secondary)
            if !model.microphoneAllowed || !model.shortcutReady {
                Button("Finish microphone & shortcut setup") { page = "settings" }.buttonStyle(.link)
            }
        }.padding(32)
        }
    }
    private var history: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("History").font(.system(size: 29, weight: .semibold, design: .rounded))
            Text("Only notes you save appear here. Audio is never saved.").foregroundStyle(.secondary)
            TextField("Search your words", text: $search).textFieldStyle(.roundedBorder)
            HStack(spacing: 12) {
                Button(allVisibleSelected ? "Deselect all" : "Select all") {
                    selectedIDs = allVisibleSelected ? [] : Set(filtered.map(\.id))
                }.disabled(filtered.isEmpty)
                Button {
                    TextInsertion.copy(Note.textForCopy(selectedNotes))
                    model.message = selectedNotes.count == 1 ? "Copied 1 note." : "Copied \(selectedNotes.count) notes."
                } label: { Label("Copy", systemImage: "doc.on.doc") }
                    .disabled(selectedNotes.isEmpty)
                Button(role: .destructive) {
                    model.delete(Set(selectedNotes.map(\.id)))
                } label: { Label("Delete", systemImage: "trash") }
                    .disabled(selectedNotes.isEmpty)
                Spacer()
                Text("\(selectedNotes.count) selected").font(.caption).foregroundStyle(.secondary)
            }
            if filtered.isEmpty {
                ContentUnavailableView(search.isEmpty ? "A quiet page, for now" : "No matching notes", systemImage: "text.bubble", description: Text(search.isEmpty ? "Click Save on the Dictate page to keep a note here." : "Try a different search."))
            } else {
                List {
                    ForEach(filtered) { note in
                        HStack(alignment: .top, spacing: 12) {
                            Toggle("Select note", isOn: Binding(
                                get: { selectedIDs.contains(note.id) },
                                set: { if $0 { selectedIDs.insert(note.id) } else { selectedIDs.remove(note.id) } }
                            ))
                            .toggleStyle(.checkbox).labelsHidden()
                            .accessibilityLabel("Select note from \(note.createdAt.formatted(date: .abbreviated, time: .shortened))")
                            .padding(.top, 13)
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(note.createdAt, format: .dateTime.month().day().hour().minute()).font(.caption).foregroundStyle(.secondary)
                                    Text(note.mode.shortLabel).font(.caption2).padding(.horizontal, 7).padding(.vertical, 3).background(.purple.opacity(0.1), in: Capsule())
                                    Spacer()
                                    Button { TextInsertion.copy(note.text); model.message = "Copied from History." } label: { Image(systemName: "doc.on.doc") }.help("Copy note")
                                    Button { model.text = note.text; page = "dictate" } label: { Image(systemName: "square.and.pencil") }.help("Open a copy in the editor")
                                    Button(role: .destructive) { model.delete(note.id) } label: { Image(systemName: "trash") }.help("Delete note")
                                }.buttonStyle(.borderless)
                                Text(note.text).textSelection(.enabled).font(.system(size: 15))
                                if note.translation != nil {
                                    DisclosureGroup("Original transcript") { Text(note.transcript).foregroundStyle(.secondary).textSelection(.enabled) }.font(.caption)
                                }
                            }.padding(.vertical, 10)
                        }
                    }
                }.listStyle(.plain)
            }
            Text(model.message).font(.caption).foregroundStyle(.secondary)
        }.padding(32)
    }
}
