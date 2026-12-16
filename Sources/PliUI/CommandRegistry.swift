import AppKit

/// A command's name, stable across launches and owners, written as dotted words such as `frame.new`.
public struct CommandID: RawRepresentable, Hashable, Sendable, ExpressibleByStringLiteral, CustomStringConvertible {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        rawValue = value
    }

    public var description: String { rawValue }
}

/// A shortcut as a menu item takes it: the key equivalent and its modifiers. Shortcuts act on key down.
public struct KeyEquivalent: Hashable, Sendable {
    public var key: String
    public var modifiers: NSEvent.ModifierFlags

    public init(_ key: String, _ modifiers: NSEvent.ModifierFlags = [.command]) {
        self.key = key
        self.modifiers = modifiers
    }

    public static func == (lhs: KeyEquivalent, rhs: KeyEquivalent) -> Bool {
        lhs.key == rhs.key && lhs.modifiers.rawValue == rhs.modifiers.rawValue
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(key)
        hasher.combine(modifiers.rawValue)
    }
}

/// Where a command sits in the menu bar. The menus keep the menu bar's order. Inside a menu, sections run in
/// ascending order with a separator between them, and a section's commands keep the order they were registered in.
/// A command with no menu is listed only in the palette.
public struct MenuGroup: Hashable, Sendable {
    public enum Menu: Int, CaseIterable, Sendable {
        case pli, frame, edit, view, window

        public var title: String {
            switch self {
            case .pli: "pli"
            case .frame: "Frame"
            case .edit: "Edit"
            case .view: "View"
            case .window: "Window"
            }
        }
    }

    public var menu: Menu?
    public var section: Int

    public init(_ menu: Menu?, section: Int) {
        self.menu = menu
        self.section = section
    }

    public static let paletteOnly = MenuGroup(nil, section: 0)
    public static let settings = MenuGroup(.pli, section: 10)
    public static let quit = MenuGroup(.pli, section: 100)
    public static let newFrames = MenuGroup(.frame, section: 10)
    public static let closeFrame = MenuGroup(.frame, section: 20)
    public static let frameNumbers = MenuGroup(.frame, section: 30)
    public static let attention = MenuGroup(.frame, section: 40)
    public static let folders = MenuGroup(.frame, section: 50)
    public static let worktrees = MenuGroup(.frame, section: 60)
    public static let clipboard = MenuGroup(.edit, section: 10)
    public static let find = MenuGroup(.edit, section: 20)
    public static let sidebar = MenuGroup(.view, section: 10)
    public static let rooms = MenuGroup(.view, section: 15)
    public static let fontSize = MenuGroup(.view, section: 20)
}

/// One thing pli can do, as the menu bar and the palette show it. Its owner registers it and decides when it runs.
@MainActor
public struct Command {
    public var id: CommandID
    public var title: String
    public var shortcut: KeyEquivalent?
    /// More keys that run it from hidden menu items, such as Cmd-= beside Cmd-+. The palette shows only `shortcut`.
    public var aliases: [KeyEquivalent]
    public var group: MenuGroup
    public var isEnabled: @MainActor () -> Bool
    /// Whether its menu item shows at all, for a command that belongs to one kind of room. Nil shows it always.
    public var isShown: (@MainActor () -> Bool)?
    public var action: @MainActor () -> Void

    public init(
        _ id: CommandID, title: String, shortcut: KeyEquivalent? = nil, aliases: [KeyEquivalent] = [], group: MenuGroup,
        isEnabled: @escaping @MainActor () -> Bool = { true }, action: @escaping @MainActor () -> Void
    ) {
        self.id = id
        self.title = title
        self.shortcut = shortcut
        self.aliases = aliases
        self.group = group
        self.isEnabled = isEnabled
        self.action = action
    }
}

/// Every command, in the order its owners registered them. Owners register their own commands, and a later
/// registration under the same ID replaces the earlier one in its place, so a command listed before its owner exists
/// keeps its spot once the owner arrives. ``MainMenu`` and the palette read it, and a menu item runs its command
/// through it.
@MainActor
public final class CommandRegistry: NSObject, NSMenuItemValidation {
    public private(set) var commands: [Command] = []
    private let observers = Observers<CommandRegistry>()
    private let performs = Observers<CommandID>()
    private struct Intercept {
        weak var token: Observation?
        let handler: @MainActor (CommandID) -> Bool
    }

    private var intercepts: [Intercept] = []
    /// Whether the key press now running a command is a held key's auto-repeat, which a command that must be
    /// deliberate can refuse.
    var keyIsRepeat = false

    public override init() {
        super.init()
    }

    public func register(_ command: Command) {
        if let index = commands.firstIndex(where: { $0.id == command.id }) {
            commands[index] = command
        } else {
            commands.append(command)
        }
        observers.notify(self)
    }

    public func unregister(_ id: CommandID) {
        let before = commands.count
        commands.removeAll { $0.id == id }
        if commands.count != before { observers.notify(self) }
    }

    public func command(_ id: CommandID) -> Command? {
        commands.first { $0.id == id }
    }

    public func isEnabled(_ id: CommandID) -> Bool {
        command(id)?.isEnabled() ?? false
    }

    /// Runs the command if it is registered and enabled.
    @discardableResult
    public func perform(_ id: CommandID) -> Bool {
        guard let command = command(id), command.isEnabled() else { return false }
        intercepts.removeAll { $0.token?.isCancelled ?? true }
        for entry in intercepts where entry.handler(id) { return false }
        performs.notify(id)
        command.action()
        return true
    }

    /// Asks `handler` before a command runs. An overlay that holds the window returns true to take the command for
    /// itself, and the command does not run. Overlays are asked in the order they joined, until one takes it, and an
    /// overlay leaves by cancelling its observation or letting go of it.
    func addIntercept(_ handler: @escaping @MainActor (CommandID) -> Bool) -> Observation {
        let token = Observation()
        intercepts.append(Intercept(token: token, handler: handler))
        return token
    }

    /// Calls `handler` with a command's ID just before the command runs, so an overlay that holds focus can step aside.
    public func observePerforms(_ handler: @escaping @MainActor (CommandID) -> Void) -> Observation {
        performs.add(handler)
    }

    /// Calls `handler` after each registration or removal, until the observation is cancelled or let go.
    public func observe(_ handler: @escaping @MainActor (CommandRegistry) -> Void) -> Observation {
        observers.add(handler)
    }

    @objc func performMenuCommand(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        perform(CommandID(rawValue: id))
    }

    public func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        guard let id = menuItem.representedObject as? String else { return false }
        if !menuItem.allowsKeyEquivalentWhenHidden, let shown = command(CommandID(rawValue: id))?.isShown {
            menuItem.isHidden = !shown()
        }
        return isEnabled(CommandID(rawValue: id))
    }
}

extension CommandID {
    public static let settings: CommandID = "app.settings"
    public static let usage: CommandID = "app.usage"
    public static let setUp: CommandID = "app.setUp"
    public static let quit: CommandID = "app.quit"
    public static let newFrame: CommandID = "frame.new"
    public static let newClaudeFrame: CommandID = "frame.newClaude"
    public static let newWorktree: CommandID = "worktree.new"
    public static let closeFrame: CommandID = "frame.close"
    public static let nextWaitingFrame: CommandID = "frame.nextWaiting"
    public static let previousFrame: CommandID = "frame.previous"
    public static let newFolder: CommandID = "folder.new"
    public static let pinWorktree: CommandID = "worktree.pin"
    public static let copy: CommandID = "edit.copy"
    public static let paste: CommandID = "edit.paste"
    public static let find: CommandID = "edit.find"
    public static let clearScrollback: CommandID = "edit.clearScrollback"
    public static let toggleSidebar: CommandID = "sidebar.toggle"
    public static let switchSidebarView: CommandID = "sidebar.switchView"
    public static let focusSidebar: CommandID = "sidebar.focus"
    public static let commandPalette: CommandID = "palette.open"
    public static let biggerFont: CommandID = "font.bigger"
    public static let smallerFont: CommandID = "font.smaller"
    public static let actualFontSize: CommandID = "font.actual"

    /// Cmd-1 to Cmd-9.
    public static func selectFrame(_ number: Int) -> CommandID {
        CommandID(rawValue: "frame.select.\(number)")
    }

    /// Room N in the switch's order, on Cmd-Option-N.
    public static func selectRoom(_ number: Int) -> CommandID {
        CommandID(rawValue: "room.select.\(number)")
    }
}
