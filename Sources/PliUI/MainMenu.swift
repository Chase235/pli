import AppKit

/// The menu bar, built from the command registry. Each menu also keeps the items macOS gives every app, About, Hide,
/// Enter Full Screen and the Window menu's, in their usual places.
@MainActor
public enum MainMenu {
    /// Makes the pli menu's Check for Updates item, in a build that updates (SPEC 18). Set once at launch.
    public static var updatesItem: (@MainActor () -> NSMenuItem?)?

    public static func make(commands: CommandRegistry) -> NSMenu {
        let main = KeyMenu(commands: commands)
        for menu in MenuGroup.Menu.allCases {
            var sections: [Int: [NSMenuItem]] = systemItems(menu)
            for command in commands.commands where command.group.menu == menu {
                sections[command.group.section, default: []] += self.items(command, target: commands)
            }
            guard !sections.isEmpty else { continue }
            let submenu = NSMenu(title: menu.title)
            var shownBefore = false
            for section in sections.keys.sorted() {
                let items = sections[section] ?? []
                // A section whose items all hide takes no separator, so no two rules meet.
                let shows = items.contains { !$0.isHidden }
                if shows, shownBefore { submenu.addItem(.separator()) }
                shownBefore = shownBefore || shows
                for item in items { submenu.addItem(item) }
            }
            let holder = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
            holder.submenu = submenu
            main.addItem(holder)
            if menu == .window { NSApplication.shared.windowsMenu = submenu }
        }
        return main
    }

    private static func items(_ command: Command, target: CommandRegistry) -> [NSMenuItem] {
        let shown = item(command.title, #selector(CommandRegistry.performMenuCommand(_:)), command.shortcut)
        shown.target = target
        shown.representedObject = command.id.rawValue
        shown.isHidden = command.isShown.map { !$0() } ?? false
        // Cmd-+ needs Shift on most layouts, so a hidden item lets the unshifted key answer too.
        let aliases = command.aliases.map { key in
            let alias = item(command.title, #selector(CommandRegistry.performMenuCommand(_:)), key)
            alias.target = target
            alias.representedObject = command.id.rawValue
            alias.isHidden = true
            alias.allowsKeyEquivalentWhenHidden = true
            return alias
        }
        return [shown] + aliases
    }

    private static func systemItems(_ menu: MenuGroup.Menu) -> [Int: [NSMenuItem]] {
        switch menu {
        case .pli:
            [
                0: [item("About pli", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))] + [updatesItem?()].compactMap(\.self),
                90: [
                    item("Hide pli", #selector(NSApplication.hide(_:)), KeyEquivalent("h")),
                    item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), KeyEquivalent("h", [.command, .option])),
                    item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
                ],
            ]
        case .view:
            [90: [item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), KeyEquivalent("f", [.command, .control]))]]
        case .window:
            [
                0: [
                    item("Minimize", #selector(NSWindow.performMiniaturize(_:)), KeyEquivalent("m")),
                    item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))),
                ],
            ]
        case .frame, .edit:
            [:]
        }
    }

    private static func item(_ title: String, _ action: Selector, _ key: KeyEquivalent? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key?.key ?? "")
        item.keyEquivalentModifierMask = key?.modifiers ?? []
        return item
    }
}

/// The menu bar, which tells the registry whether the key it is matching is a held key's repeat. AppKit calls it on
/// the main thread, though its signature is not marked so.
private final class KeyMenu: NSMenu {
    nonisolated(unsafe) private weak var commands: CommandRegistry?

    @MainActor
    init(commands: CommandRegistry) {
        self.commands = commands
        super.init(title: "")
    }

    required init(coder: NSCoder) {
        fatalError("KeyMenu is built in code")
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let repeating = event.isARepeat
        let commands = commands
        MainActor.assumeIsolated { commands?.keyIsRepeat = repeating }
        defer { MainActor.assumeIsolated { commands?.keyIsRepeat = false } }
        return super.performKeyEquivalent(with: event)
    }
}
