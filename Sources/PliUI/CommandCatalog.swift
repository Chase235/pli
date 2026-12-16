import AppKit

/// What a command is, apart from what it does: its name, shortcut and place in the menus. SPEC 14's table is this
/// list plus the palette's own entries, so the menu bar, the palette and the contract test read one source, and a
/// part of the app that owns an action registers a ``Command`` under the same ID to replace the disabled one.
public struct CommandSpec: Sendable {
    public let id: CommandID
    public let title: String
    public let shortcut: KeyEquivalent?
    public let aliases: [KeyEquivalent]
    public let group: MenuGroup

    init(_ id: CommandID, _ title: String, _ shortcut: KeyEquivalent?, _ group: MenuGroup, aliases: [KeyEquivalent] = []) {
        self.id = id
        self.title = title
        self.shortcut = shortcut
        self.aliases = aliases
        self.group = group
    }
}

public enum CommandCatalog {
    private static let shifted: NSEvent.ModifierFlags = [.command, .shift]

    /// Every action in SPEC 14, in menu order, with the palette's own entries, and a key for each room the build offers.
    @MainActor public static var all: [CommandSpec] { shared + rooms }

    /// Cmd-Option-1 and on, one per room in the switch's order, titled with the room's own name.
    @MainActor public static var rooms: [CommandSpec] {
        RoomCatalog.rooms.prefix(9).enumerated().map { index, room in
            CommandSpec(.selectRoom(index + 1), room.name, KeyEquivalent("\(index + 1)", [.command, .option]), .rooms)
        }
    }

    private static let shared: [CommandSpec] = [
        CommandSpec(.settings, "Settings…", KeyEquivalent(","), .settings),
        CommandSpec(.usage, "Show Usage", nil, .paletteOnly),
        CommandSpec(.setUp, "Set Up pli", nil, .paletteOnly),
        CommandSpec(.quit, "Quit pli", KeyEquivalent("q"), .quit),
        CommandSpec(.quitAndEndSessions, "Quit and End Every Session", nil, .paletteOnly),
        CommandSpec(.newFrame, "New Frame", KeyEquivalent("t"), .newFrames),
        CommandSpec(.newClaudeFrame, "New Claude Code Frame", KeyEquivalent("T", shifted), .newFrames),
        CommandSpec(.newWorktree, "New Worktree", KeyEquivalent("n"), .newFrames),
        CommandSpec(.closeFrame, "Close Frame", KeyEquivalent("w"), .closeFrame),
    ] + (1...9).map { CommandSpec(.selectFrame($0), "Frame \($0)", KeyEquivalent("\($0)"), .frameNumbers) } + [
        CommandSpec(.nextWaitingFrame, "Next Waiting Frame", KeyEquivalent("j"), .attention),
        CommandSpec(.previousFrame, "Back to Previous Frame", KeyEquivalent("J", shifted), .attention),
        CommandSpec(.remoteControl, "Connect Frame to Remote Control", nil, .paletteOnly),
        CommandSpec(.renameFrame, "Rename Frame", nil, .paletteOnly),
        CommandSpec(.newFolder, "New Folder", KeyEquivalent("N", shifted), .folders),
        CommandSpec(.moveToFolder, "Move to Folder", nil, .paletteOnly),
        CommandSpec(.renameFolder, "Rename Folder", nil, .paletteOnly),
        CommandSpec(.ungroupFolder, "Ungroup", nil, .paletteOnly),
        CommandSpec(.pinWorktree, "Pin Worktree", KeyEquivalent("d"), .worktrees),
        CommandSpec(.copy, "Copy", KeyEquivalent("c"), .clipboard),
        CommandSpec(.paste, "Paste", KeyEquivalent("v"), .clipboard),
        CommandSpec(.find, "Find…", KeyEquivalent("f"), .find),
        CommandSpec(.clearScrollback, "Clear Scrollback", KeyEquivalent("k"), .find),
        CommandSpec(.toggleSidebar, "Hide Sidebar", KeyEquivalent("s"), .sidebar),
        CommandSpec(.switchSidebarView, "Switch Room", KeyEquivalent("L", shifted), .sidebar),
        CommandSpec(.focusSidebar, "Focus Sidebar", KeyEquivalent("l"), .sidebar),
        CommandSpec(.commandPalette, "Command Palette", KeyEquivalent("P", shifted), .sidebar),
        CommandSpec(.biggerFont, "Bigger Text", KeyEquivalent("+"), .fontSize, aliases: [KeyEquivalent("=")]),
        CommandSpec(.smallerFont, "Smaller Text", KeyEquivalent("-"), .fontSize),
        CommandSpec(.actualFontSize, "Actual Text Size", KeyEquivalent("0"), .fontSize),
    ]

    @MainActor public static func spec(_ id: CommandID) -> CommandSpec? {
        all.first { $0.id == id }
    }
}

extension CommandID {
    public static let quitAndEndSessions: CommandID = "app.quitAndEndSessions"
    public static let remoteControl: CommandID = "frame.remoteControl"
}

extension Command {
    @MainActor
    init(_ spec: CommandSpec, isEnabled: @escaping @MainActor () -> Bool = { true }, action: @escaping @MainActor () -> Void) {
        self.init(
            spec.id, title: spec.title, shortcut: spec.shortcut, aliases: spec.aliases, group: spec.group, isEnabled: isEnabled,
            action: action)
    }

    /// The catalog's entry listed and disabled, until the part of the app that owns its action registers one.
    @MainActor
    static func waiting(_ spec: CommandSpec) -> Command {
        Command(spec, isEnabled: { false }, action: {})
    }
}
