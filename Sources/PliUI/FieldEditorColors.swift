import AppKit

extension NSTextView {
    /// The caret in `text` and the selection in `hairlineActive`, so no system color shows in a field pli draws (SPEC 11.1
    /// and 13). The field editor is the window's own, so a field takes it again each time it takes focus.
    func takePliColors(_ tokens: AppearanceTokens) {
        insertionPointColor = tokens.nsColor(.text)
        selectedTextAttributes = [
            .backgroundColor: NSColor(cgColor: tokens[.hairlineActive]) ?? .selectedTextBackgroundColor,
            .foregroundColor: tokens.nsColor(.text),
        ]
    }
}
