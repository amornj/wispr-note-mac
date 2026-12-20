import AppKit
import ApplicationServices

@MainActor
final class HoldKeyMonitor {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var shortcut = HoldShortcut()
    var onAction: ((HoldShortcut.Action) -> Void)?
    var onUnavailable: (() -> Void)?
    var isInstalled: Bool { tap != nil }

    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            return MainActor.assumeIsolated {
                let monitor = Unmanaged<HoldKeyMonitor>.fromOpaque(context).takeUnretainedValue()
                return monitor.receive(type: type, event: event)
            }
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                         options: .defaultTap, eventsOfInterest: CGEventMask(mask),
                                         callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func receive(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            reset()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            onUnavailable?()
            return Unmanaged.passUnretained(event)
        }
        let key = event.getIntegerValueField(.keyboardEventKeycode)
        if type == .flagsChanged, key == shortcut.key.keyCode {
            if let action = shortcut.flagsChanged(keyCode: key, flags: event.flags.rawValue) {
                // Audio device startup can block briefly; keep the event tap callback fast.
                DispatchQueue.main.async { [weak self] in self?.onAction?(action) }
            }
            return nil // Reserve the chosen modifier's transitions for hold-to-talk.
        }
        if type == .keyDown, let action = shortcut.keyDown() {
            // Keep Command-C, Option-arrow, and other normal keyboard shortcuts usable.
            DispatchQueue.main.async { [weak self] in self?.onAction?(action) }
            if key == 53 { return nil } // Escape cancels without reaching the editor.
        }
        return Unmanaged.passUnretained(event)
    }
    func select(_ key: DictationKey) {
        if let action = shortcut.select(key) { onAction?(action) }
    }
    func reset() {
        if let action = shortcut.reset() { onAction?(action) }
    }
    func stop() {
        reset()
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap { CFMachPortInvalidate(tap) }
        source = nil; tap = nil
    }
}
