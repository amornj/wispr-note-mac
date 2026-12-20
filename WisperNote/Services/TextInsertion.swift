import AppKit
import ApplicationServices
import Carbon

@MainActor
enum TextInsertion {
    struct Target {
        let pid: pid_t
        let element: AXUIElement
        let selection: CFTypeRef?
        let value: String?
    }
    static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }
    static func capture() -> Target? {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let focused = attribute(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedUIElementAttribute),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let element = focused as! AXUIElement
        let role = attribute(element, kAXRoleAttribute) as? String
        guard role != "AXSecureTextField",
              attribute(element, kAXSubroleAttribute) as? String != "AXSecureTextField" else { return nil }
        return Target(pid: app.processIdentifier, element: element,
                      selection: attribute(element, kAXSelectedTextRangeAttribute),
                      value: attribute(element, kAXValueAttribute) as? String)
    }
    static func isCurrent(_ target: Target) -> Bool {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              NSWorkspace.shared.frontmostApplication?.processIdentifier == target.pid,
              let focused = attribute(AXUIElementCreateApplication(target.pid), kAXFocusedUIElementAttribute),
              CFEqual(focused, target.element) else { return false }
        if let previous = target.selection {
            guard let current = attribute(target.element, kAXSelectedTextRangeAttribute), CFEqual(previous, current) else { return false }
        }
        if let previous = target.value,
           attribute(target.element, kAXValueAttribute) as? String != previous { return false }
        return true
    }
    static func paste(_ text: String, into target: Target?) -> Bool {
        guard let target, target.pid != ProcessInfo.processInfo.processIdentifier,
              isCurrent(target) else { return false }
        let source = CGEventSource(stateID: .privateState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 9, keyDown: false) else { return false }
        copy(text)
        // Explicit flags prevent a held modifier from leaking into Command-V.
        down.flags = .maskCommand; up.flags = .maskCommand
        down.postToPid(target.pid); up.postToPid(target.pid)
        return true
    }
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
