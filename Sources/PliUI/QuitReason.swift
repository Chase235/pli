import AppKit

/// Why pli is being asked to quit, as the quit Apple event says (SPEC 11.10). The owner's own quit carries no reason,
/// and the system's carries one in `kAEQuitReason`: a log out, a restart, a shut down or any other quit it asks for.
/// The system's quits are never held up.
enum QuitReason: Equatable {
    case owner
    case logOut
    case restart
    case shutDown
    /// A reason the system gave that pli has no name for, with its four-character code.
    case system(OSType)

    var isTheSystems: Bool { self != .owner }

    /// The reason in `event`, or the owner's when there is no event or it carries none. A menu key and a command run no
    /// Apple event at all, so the app's current one is nil for them.
    static func of(_ event: NSAppleEventDescriptor?) -> QuitReason {
        guard let value = event?.paramDescriptor(forKeyword: AEKeyword(kAEQuitReason)) else { return .owner }
        switch value.enumCodeValue {
        case Self.code("rlgo"), Self.code("logo"): return .logOut
        case Self.code("rest"), Self.code("rrst"): return .restart
        case Self.code("shut"), Self.code("rsdn"): return .shutDown
        case let other: return .system(other)
        }
    }

    private static func code(_ text: StaticString) -> OSType {
        text.withUTF8Buffer { $0.reduce(0) { ($0 << 8) | OSType($1) } }
    }
}
