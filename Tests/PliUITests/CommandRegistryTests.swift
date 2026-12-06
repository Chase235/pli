import AppKit
@testable import PliUI
import Testing

private func items(_ menu: NSMenu) -> [NSMenuItem] {
    menu.items.flatMap { item in [item] + (item.submenu.map(items) ?? []) }
}

@MainActor @Suite struct CommandRegistryTests {
    @MainActor final class Switch {
        var isOn = false
        var runs = 0
    }

    @Test func aCommandRunsOnlyWhileItIsEnabled() {
        let registry = CommandRegistry()
        let state = Switch()
        registry.register(Command("test.run", title: "Run", group: .paletteOnly, isEnabled: { state.isOn }) { state.runs += 1 })
        #expect(!registry.perform("test.run"))
        state.isOn = true
        #expect(registry.perform("test.run"))
        #expect(state.runs == 1)
        #expect(!registry.perform("test.missing"))
    }

    @Test func anOwnerReplacesACommandInPlaceByItsID() throws {
        let registry = CommandRegistry()
        registry.register(Command("a", title: "A", group: .paletteOnly) {})
        registry.register(Command("b", title: "B", group: .paletteOnly, isEnabled: { false }) {})
        registry.register(Command("c", title: "C", group: .paletteOnly) {})
        var ran = false
        registry.register(Command("b", title: "Better B", group: .paletteOnly) { ran = true })
        #expect(registry.commands.map(\.id) == ["a", "b", "c"])
        #expect(registry.command("b")?.title == "Better B")
        #expect(registry.perform("b") && ran)
        registry.unregister("a")
        #expect(registry.commands.map(\.id) == ["b", "c"])
    }

    @Test func observersHearEveryRegistration() {
        let registry = CommandRegistry()
        var heard = 0
        let observation = registry.observe { _ in heard += 1 }
        registry.register(Command("a", title: "A", group: .paletteOnly) {})
        registry.unregister("a")
        registry.unregister("a")
        #expect(heard == 2)
        observation.cancel()
    }

    @Test func anyOverlayCanTakeACommandForItselfAndLettingGoGivesItBack() {
        let registry = CommandRegistry()
        var ran = 0
        registry.register(Command("a", title: "A", group: .paletteOnly) { ran += 1 })
        registry.register(Command("b", title: "B", group: .paletteOnly) { ran += 1 })
        var asked: [String] = []
        var second: Observation?
        do {
            let first = registry.addIntercept { id in
                asked.append("first \(id)")
                return id == "a"
            }
            second = registry.addIntercept { id in
                asked.append("second \(id)")
                return id == "b"
            }
            #expect(!registry.perform("a"), "the first overlay takes a")
            #expect(!registry.perform("b"), "the second takes b, though the first let it go")
            #expect(ran == 0)
            #expect(asked == ["first a", "first b", "second b"], "a command is offered in turn until one takes it")
            withExtendedLifetime(first) {}
        }
        #expect(registry.perform("a"), "an overlay that is let go no longer holds commands")
        #expect(!registry.perform("b"))
        #expect(ran == 1)
        second?.cancel()
        #expect(registry.perform("b"))
    }

    @Test func theMenuTakesEachCommandInItsMenuAndSection() throws {
        let registry = CommandRegistry()
        var ran: [String] = []
        registry.register(Command("frame.b", title: "Second", shortcut: KeyEquivalent("b"), group: MenuGroup(.frame, section: 20)) { ran.append("b") })
        registry.register(Command("frame.a", title: "First", shortcut: KeyEquivalent("a", [.command, .shift]), group: MenuGroup(.frame, section: 10)) { ran.append("a") })
        registry.register(Command("frame.c", title: "Third", group: MenuGroup(.frame, section: 20), isEnabled: { false }) {})
        registry.register(Command("palette.only", title: "Hidden Away", group: .paletteOnly) {})
        registry.register(Command("view.zoom", title: "Zoom", shortcut: KeyEquivalent("+"), aliases: [KeyEquivalent("=")], group: MenuGroup(.view, section: 10)) {})
        let menu = MainMenu.make(commands: registry)
        let frame = try #require(menu.items.first { $0.title == "Frame" }?.submenu)
        #expect(frame.items.map { $0.isSeparatorItem ? "|" : $0.title } == ["First", "|", "Second", "Third"])
        let first = frame.items[0]
        #expect(first.keyEquivalent == "a" && first.keyEquivalentModifierMask == [.command, .shift])
        #expect(first.target === registry)
        #expect(registry.validateMenuItem(first))
        #expect(!registry.validateMenuItem(frame.items[3]))
        if let action = first.action { NSApp.sendAction(action, to: first.target, from: first) }
        #expect(ran == ["a"])
        #expect(!items(menu).contains { $0.title == "Hidden Away" }, "a palette command has no menu item")
        let zoom = items(menu).filter { $0.title == "Zoom" }
        #expect(zoom.count == 2)
        #expect(zoom.contains { $0.keyEquivalent == "=" && $0.isHidden && $0.allowsKeyEquivalentWhenHidden })
    }

    @Test func theSystemsOwnItemsKeepTheirPlaces() throws {
        let registry = CommandRegistry()
        registry.register(Command("app.settings", title: "Settings…", shortcut: KeyEquivalent(","), group: .settings) {})
        registry.register(Command("app.quit", title: "Quit pli", shortcut: KeyEquivalent("q"), group: .quit) {})
        let menu = MainMenu.make(commands: registry)
        let app = try #require(menu.items.first?.submenu)
        #expect(app.title == "pli")
        let titles = app.items.map { $0.isSeparatorItem ? "|" : $0.title }
        #expect(titles == ["About pli", "|", "Settings…", "|", "Hide pli", "Hide Others", "Show All", "|", "Quit pli"])
        let window = try #require(menu.items.first { $0.title == "Window" }?.submenu)
        #expect(window.items.map(\.title) == ["Minimize", "Bring All to Front"])
        #expect(items(menu).contains { $0.title == "Enter Full Screen" })
    }
}
