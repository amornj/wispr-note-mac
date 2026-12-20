import SwiftUI
import Combine

private final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class RecordingHUD {
    private let panel: FloatingPanel
    private var observation: AnyCancellable?
    init(model: AppModel) {
        panel = FloatingPanel(contentRect: NSRect(x: 0, y: 0, width: 310, height: 72),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false; panel.backgroundColor = .clear
        panel.hasShadow = true; panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = NSHostingView(rootView: HUDView(model: model))
        observation = model.$phase.removeDuplicates().sink { [weak self] phase in
            guard let self else { return }
            if phase == .idle { self.panel.orderOut(nil) }
            else {
                let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) ?? NSScreen.main
                if let frame = screen?.visibleFrame {
                    self.panel.setFrameOrigin(NSPoint(x: frame.midX - 155, y: frame.minY + 38))
                }
                self.panel.orderFrontRegardless()
            }
        }
    }
}

private struct HUDView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        HStack(spacing: 16) {
            if model.phase == .recording {
                HStack(spacing: 3) {
                    ForEach(0..<9) { i in
                        Capsule().fill(Color.purple.opacity(0.8))
                            .frame(width: 3, height: max(4, CGFloat(model.level) * CGFloat(14 + (i % 4) * 8)))
                    }
                }.frame(width: 52, height: 38)
            } else { ProgressView().controlSize(.small).frame(width: 52) }
            VStack(alignment: .leading, spacing: 4) {
                Text(model.phase == .recording ? "Listening · \(Int(model.duration))s" : model.status).font(.system(size: 13, weight: .semibold))
                Text(model.phase == .recording ? "Release \(model.dictationKey.symbol) to insert · Esc to cancel" : "\(model.mode.shortLabel) · Offline")
                    .font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18).frame(width: 310, height: 72)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(.primary.opacity(0.08)))
    }
}
