import Foundation

enum DictationDestination: Equatable {
    case editor, externalApplication

    init(global: Bool, frontmostProcessID: Int32?, appProcessID: Int32) {
        self = !global || frontmostProcessID == appProcessID ? .editor : .externalApplication
    }
}

enum DictationDelivery {
    enum Outcome: Equatable { case editor, pasted, copied }

    /// The editor is updated directly. Only another app can receive a synthetic paste.
    /// Accessibility may still expose the old editor value until SwiftUI's next render.
    static func deliver(_ text: String, to destination: DictationDestination,
                        updateEditor: (String) -> Void,
                        pasteExternally: (String) -> Bool,
                        copy: (String) -> Void) -> Outcome {
        updateEditor(text)
        switch destination {
        case .editor:
            copy(text)
            return .editor
        case .externalApplication:
            if pasteExternally(text) { return .pasted }
            copy(text)
            return .copied
        }
    }
}
