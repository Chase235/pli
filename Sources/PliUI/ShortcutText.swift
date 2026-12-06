import AppKit

extension KeyEquivalent {
    /// The shortcut as SPEC 14 writes it: `Cmd-Shift-P`, `Cmd-Option-T`, `Cmd-1`. Words stay words, so the palette
    /// reads the same in every font.
    public var written: String {
        var parts = ["Cmd"]
        if modifiers.contains(.control) { parts.append("Control") }
        if modifiers.contains(.option) { parts.append("Option") }
        if modifiers.contains(.shift) { parts.append("Shift") }
        if !modifiers.contains(.command) { parts.removeFirst() }
        return (parts + [key.uppercased()]).joined(separator: "-")
    }
}
