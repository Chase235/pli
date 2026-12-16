import AppKit
import Foundation
@testable import PliUI
import Testing

/// SPEC 14, read from the spec itself, so a row added there fails here until the registry covers it.
private enum SpecKeyboardMap {
    static func shortcuts() throws -> [KeyEquivalent] {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appending(path: "docs/SPEC.md"), encoding: .utf8)
        let section = try #require(text.components(separatedBy: "## 14. Keyboard map").last?.components(separatedBy: "\n## ").first)
        var keys: [KeyEquivalent] = []
        for line in section.split(separator: "\n") where line.hasPrefix("| `") {
            let cell = String(line.split(separator: "|", omittingEmptySubsequences: true).first ?? "")
            let tokens = cell.split(separator: "`").enumerated().filter { $0.offset % 2 == 1 }.map { String($0.element) }
            let parsed = tokens.compactMap(equivalent)
            if cell.contains(" to "), parsed.count == 2, let low = Int(parsed[0].key), let high = Int(parsed[1].key) {
                keys += (low...high).map { KeyEquivalent("\($0)") }
            } else {
                keys += parsed
            }
        }
        return keys
    }

    /// `Cmd-Shift-N` as a menu item takes it: an uppercase key under Shift, a lowercase one otherwise.
    static func equivalent(_ token: String) -> KeyEquivalent? {
        guard token.hasPrefix("Cmd-") else { return nil }
        var rest = Substring(token.dropFirst(4))
        var modifiers: NSEvent.ModifierFlags = [.command]
        while true {
            if rest.hasPrefix("Shift-") { modifiers.insert(.shift); rest = rest.dropFirst(6) }
            else if rest.hasPrefix("Option-") { modifiers.insert(.option); rest = rest.dropFirst(7) }
            else if rest.hasPrefix("Control-") { modifiers.insert(.control); rest = rest.dropFirst(8) }
            else { break }
        }
        if rest == "Return" { return KeyEquivalent("\r", modifiers) }
        guard rest.count == 1 else { return nil }
        let key = String(rest)
        return KeyEquivalent(modifiers.contains(.shift) ? key.uppercased() : key.lowercased(), modifiers)
    }
}

@MainActor @Suite struct KeyboardMapTests {
    private let defaults = TestDefaults()

    private func appCommands() throws -> CommandRegistry {
        let test = try TestRuntime()
        let environment = SessionEnvironment(
            runtime: test.runtime, stateDirectory: test.support, helpersDirectory: test.support.appendingPathComponent("helpers"),
            helperSource: nil, build: "pli test", processEnvironment: ["PATH": "/usr/bin:/bin", "HOME": "/tmp"],
            home: "/tmp", locale: "en_US")
        return AppController(
            environment: environment, defaults: defaults.defaults, capturePath: nil, system: StubSystemAppearance(.graphite)
        ).commands
    }

    @Test func theSpecTableParsesToThirtyTwoShortcuts() throws {
        let keys = try SpecKeyboardMap.shortcuts()
        #expect(keys.count == 32, "\(keys.map(\.written))")
        #expect(keys.contains(KeyEquivalent("P", [.command, .shift])))
        #expect(keys.contains(KeyEquivalent("s")))
        #expect(keys.contains(KeyEquivalent("L", [.command, .shift])), "Switch Room")
        #expect(!keys.contains(KeyEquivalent("o")) && !keys.contains(KeyEquivalent("S", [.command, .shift])), "Scraps and Add Repository are gone")
        #expect(keys.contains(KeyEquivalent("T", [.command, .shift])))
        #expect(!keys.contains(KeyEquivalent("t", [.command, .option])))
        #expect(keys.contains(KeyEquivalent("-")) && keys.contains(KeyEquivalent("+")) && keys.contains(KeyEquivalent(",")))
        #expect((1...9).allSatisfy { keys.contains(KeyEquivalent("\($0)")) })
        #expect(keys.contains(KeyEquivalent("1", [.command, .option])) && keys.contains(KeyEquivalent("2", [.command, .option])), "the rooms")
    }

    @Test func theRegistryCoversEveryRowOfTheKeyboardMap() throws {
        let commands = try appCommands()
        let held = commands.commands.flatMap { [$0.shortcut].compactMap { $0 } + $0.aliases }
        for key in try SpecKeyboardMap.shortcuts() {
            #expect(held.contains(key), "no command takes \(key.written)")
        }
    }

    @Test func everyCatalogCommandIsRegisteredOnceInTheApp() throws {
        let commands = try appCommands()
        #expect(commands.commands.map(\.id) == CommandCatalog.all.map(\.id))
        #expect(Set(commands.commands.map(\.id)).count == commands.commands.count)
    }

    @Test func theTwoCommandsOnlyThePaletteListsAreInTheRegistry() throws {
        let commands = try appCommands()
        #expect(commands.command(.quitAndEndSessions)?.title == "Quit and End Every Session")
        #expect(commands.command(.remoteControl)?.title == "Connect Frame to Remote Control")
        #expect(commands.command(.quitAndEndSessions)?.group == .paletteOnly)
    }

    private func menuItems(_ menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { [$0] + ($0.submenu.map(menuItems) ?? []) }
    }

    /// Every shortcut has a menu item whose command is its own, and a key event for each of a few reaches its
    /// command through the menu bar's own matching. A key event costs the menu about 60 ms, so a spread stands for all.
    @Test func everyShortcutHasItsOwnMenuItemAndTheKeysReachThem() throws {
        _ = NSApplication.shared
        let registry = CommandRegistry()
        var ran: [CommandID] = []
        for spec in CommandCatalog.all { registry.register(Command(spec) { ran.append(spec.id) }) }
        let menu = MainMenu.make(commands: registry)
        let items = menuItems(menu)
        let pressed: Set<String> = ["Cmd-1", "Cmd-Option-2", "Cmd-J", "Cmd-S", "Cmd-Shift-J", "Cmd-Shift-P", "Cmd-Shift-T", "Cmd-+"]
        for key in try SpecKeyboardMap.shortcuts() {
            let spec = try #require(CommandCatalog.all.first { $0.shortcut == key || $0.aliases.contains(key) }, "\(key.written)")
            let item = try #require(
                items.first { $0.keyEquivalent == key.key && $0.keyEquivalentModifierMask == key.modifiers }, "\(key.written) has no menu item")
            #expect(item.representedObject as? String == spec.id.rawValue, "\(key.written)")
            guard pressed.contains(key.written) else { continue }
            ran.removeAll()
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: key.modifiers, timestamp: 0, windowNumber: 0, context: nil,
                    characters: key.key, charactersIgnoringModifiers: key.key, isARepeat: false, keyCode: 0))
            #expect(menu.performKeyEquivalent(with: event), "\(key.written) found no menu item")
            #expect(ran == [spec.id], "\(key.written) ran \(ran.map(\.rawValue))")
        }
    }

    /// The menu validates through the registry. A key press that reaches a disabled command's item still runs nothing.
    @Test func aDisabledCommandNeverRunsFromItsShortcut() throws {
        _ = NSApplication.shared
        let registry = CommandRegistry()
        var ran = 0
        registry.register(Command(CommandCatalog.all[0], isEnabled: { false }) { ran += 1 })
        let menu = MainMenu.make(commands: registry)
        let item = try #require(menu.items.flatMap { $0.submenu?.items ?? [] }.first { $0.keyEquivalent == "," })
        #expect(!registry.validateMenuItem(item))
        if let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
        #expect(ran == 0)
    }

    /// Every action has a way in by keyboard: a shortcut, a line in the palette that Cmd-Shift-P opens, or a menu line
    /// the menu bar reaches with the keyboard.
    @Test func everyCommandIsReachableByKeyboard() throws {
        let commands = try appCommands()
        #expect(commands.command(.commandPalette)?.shortcut == KeyEquivalent("P", [.command, .shift]))
        let withoutShortcut = commands.commands.filter { $0.shortcut == nil }.map(\.id)
        let paletteOnly: [CommandID] = [
            .usage, .setUp, .quitAndEndSessions, .remoteControl, .renameFrame, .moveToFolder, .renameFolder, .ungroupFolder,
        ]
        #expect(withoutShortcut == paletteOnly, "only the eight the palette alone lists")
        for command in commands.commands where command.shortcut == nil {
            #expect(command.group == .paletteOnly || command.group.menu != nil, "\(command.id) has no key and no menu line either")
        }
    }
}
