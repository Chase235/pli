import AppKit
import PliDesign
import PliProtocol
import PliState
@testable import PliUI
import Testing

private func layers(_ root: CALayer) -> [CALayer] {
    [root] + (root.sublayers ?? []).flatMap(layers)
}

@MainActor private func views(_ root: NSView) -> [NSView] {
    [root] + root.subviews.flatMap(views)
}

@MainActor
private final class Stage {
    let window: NSWindow
    let host: WindowHost
    let canvas = NSView(frame: .zero)
    let registry = CommandRegistry()
    let sessions = SessionsModel()
    let system = StubSystemAppearance(.graphite)
    let defaults = TestDefaults()
    var uses: [String: PaletteUse] = [:]
    let appearance: AppearanceModel
    let palette: CommandPalette
    var ran: [String] = []
    var activated: [SessionID] = []
    var restored = 0
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    init(size: CGSize = CGSize(width: 1800, height: 1131)) {
        _ = NSApplication.shared
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        host = WindowHost(canvas: canvas)
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: size)
        appearance = AppearanceModel(system: system)
        var activate: (SessionID) -> Void = { _ in }
        var restore: () -> Void = {}
        let now = self.now
        var readUses: () -> [String: PaletteUse] = { [:] }
        var writeUses: ([String: PaletteUse]) -> Void = { _ in }
        palette = CommandPalette(
            host: host, commands: registry, sessions: sessions, appearance: appearance,
            uses: { readUses() }, remember: { writeUses($0) },
            activate: { activate($0) }, restoreFocus: { restore() }, now: { now })
        readUses = { [unowned self] in uses }
        writeUses = { [unowned self] in self.uses = $0 }
        activate = { [unowned self] in activated.append($0) }
        restore = { [unowned self] in restored += 1 }
        for id in ["frame.new", "frame.close", "worktree.new"] as [CommandID] {
            let spec = CommandCatalog.spec(id)
            registry.register(Command(
                id, title: spec?.title ?? id.rawValue, shortcut: spec?.shortcut, group: spec?.group ?? .paletteOnly) { [unowned self] in
                ran.append(id.rawValue)
            })
        }
        registry.register(Command(.commandPalette, title: "Command Palette", shortcut: KeyEquivalent("P", [.command, .shift]), group: .sidebar) { [unowned self] in
            palette.toggle()
        })
        registry.register(Command(.selectFrame(1), title: "Frame 1", shortcut: KeyEquivalent("1"), group: .frameNumbers) {})
        registry.register(Command(.find, title: "Find…", shortcut: KeyEquivalent("f"), group: .find, isEnabled: { false }) {})
    }

    func publish(_ rows: [(String, String, Mark)]) -> [SessionID] {
        let ids = rows.map { _ in SessionID() }
        sessions.publish(
            rows.enumerated().map { index, row in
                SessionSummary(
                    id: ids[index], number: index + 1, repository: row.0, worktree: row.1, isOnCanvas: index < 3, isActive: index == 0,
                    mark: row.2, folder: nil)
            }, folders: Folders())
        return ids
    }

    var card: PaletteCardView { palette.card }
    var titles: [String] { card.model?.rows.map(\.entry.title) ?? [] }

    func type(_ text: String) {
        card.field.stringValue = text
        card.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: card.field))
    }

    func press(_ selector: Selector) {
        let editor = (card.field.currentEditor() as? NSTextView) ?? NSTextView()
        _ = card.control(card.field, textView: editor, doCommandBy: selector)
    }
}

@MainActor @Suite struct CommandPaletteTests {
    @Test func itListsEveryEnabledCommandThenTheFramesWithTheirKeys() {
        let stage = Stage()
        _ = stage.publish([("atlas", "main", .filledDot), ("atlas", "fix", .ring), ("pli", "ui", .smallDimDot)])
        let entries = stage.palette.entries()
        #expect(entries.map(\.title) == ["New Frame", "Close Frame", "New Worktree", "Frame 1", "Frame 2", "Frame 3"],
                "the palette and the frame numbers are not commands here, and a disabled command is not offered")
        #expect(entries.last?.detail == "pli / ui")
        #expect(entries.first?.shortcut == KeyEquivalent("t"))
        #expect(entries.filter { $0.kind == .frame }.map(\.shortcut) == [KeyEquivalent("1"), KeyEquivalent("2"), KeyEquivalent("3")])
        #expect(Set(entries.map(\.id)).count == entries.count)
    }

    @Test func hideSidebarIsListedWithItsKeyAndSaysShowSidebarOnceItIsHidden() throws {
        let stage = Stage()
        let spec = try #require(CommandCatalog.spec(.toggleSidebar))
        stage.registry.register(Command(spec) {})
        var listed = stage.palette.entries().first { $0.id == "command.sidebar.toggle" }
        #expect(listed?.title == "Hide Sidebar" && listed?.shortcut == KeyEquivalent("s"))
        stage.registry.register(Command(CommandSpec(spec.id, "Show Sidebar", spec.shortcut, spec.group)) {})
        listed = stage.palette.entries().first { $0.id == "command.sidebar.toggle" }
        #expect(listed?.title == "Show Sidebar" && listed?.shortcut == KeyEquivalent("s"))
    }

    @Test func foldersAndOtherTargetsJoinTheList() throws {
        let stage = Stage()
        let ids = stage.publish([("atlas", "main", .filledDot), ("atlas", "fix", .ring)])
        var folders = Folders()
        let folder = FolderID()
        _ = folders.apply(.create(folder, name: "Release", holding: [ids[1]]))
        stage.sessions.publish(stage.sessions.sessions, folders: folders)
        stage.palette.targetSources = [{ [PaletteEntry(id: "favorite.x", kind: .favorite, title: "atlas / main", run: {})] }]
        let entries = stage.palette.entries()
        let release = try #require(entries.first { $0.kind == .folder })
        #expect(release.title == "Release" && release.detail == "1 frame")
        #expect(entries.last?.kind == .favorite)
        release.run()
        #expect(stage.activated == [ids[1]])
    }

    @Test func openingShowsTheCardAtTheOverlayDepthWithTheFieldFocusedAndNothingAnimating() throws {
        let stage = Stage()
        _ = stage.publish([("atlas", "main", .filledDot)])
        #expect(!stage.palette.isOpen)
        stage.palette.open()
        #expect(stage.palette.isOpen)
        #expect(stage.card.cardView.card.level == .overlay)
        #expect(stage.window.firstResponder === stage.card.field.currentEditor())
        let tree = layers(try #require(stage.host.layer ?? stage.window.contentView?.layer))
        for layer in tree {
            #expect(layer.animationKeys() == nil, "no animation on opening")
            #expect(!layer.shouldRasterize)
            if layer.shadowOpacity > 0 { #expect(layer.shadowPath != nil) }
        }
        stage.palette.close()
        for layer in tree { #expect(layer.animationKeys() == nil, "none on closing") }
    }

    @Test func theCardSitsFivePercentDownCenteredAndNeverWiderThanFiveHundred() {
        let stage = Stage(size: CGSize(width: 1800, height: 1000))
        _ = stage.publish([("atlas", "main", .filledDot)])
        stage.palette.open()
        let frame = stage.card.frame
        #expect(frame.minY == 50)
        #expect(frame.width == Metrics.CommandPalette.maxWidth)
        #expect(frame.midX == 900)
        let narrow = Stage(size: CGSize(width: 400, height: 800))
        narrow.palette.open()
        #expect(narrow.card.frame.width == 400 - 2 * Metrics.inset)
    }

    @Test func theCardGrowsWithItsRowsUpToTheCapAndHoldsOneLineWhenNothingMatches() {
        let stage = Stage()
        _ = stage.publish((0..<12).map { ("repo\($0)", "tree\($0)", Mark.smallDimDot) })
        stage.palette.open()
        let full = stage.card.frame.height
        #expect(stage.card.rows.rows.count == Metrics.CommandPalette.maxRows)
        stage.type("repo3")
        #expect(stage.card.frame.height < full)
        stage.type("zzzz")
        #expect(stage.card.rows.rows.isEmpty)
        #expect(stage.card.frame.height == PaletteGeometry(width: stage.card.frame.width, matches: 0).height)
        #expect(stage.card.frame.height < full)
    }

    @Test func aKeystrokeFiltersAtOnceAndPutsTheSelectionOnTop() {
        let stage = Stage()
        _ = stage.publish([("atlas", "main", .filledDot), ("pli", "ui", .smallDimDot)])
        stage.palette.open()
        stage.press(#selector(NSResponder.moveDown(_:)))
        stage.press(#selector(NSResponder.moveDown(_:)))
        #expect(stage.card.model?.selection == 2)
        stage.type("pli")
        #expect(stage.titles == ["Frame 2"])
        #expect(stage.card.model?.selection == 0)
    }

    @Test func theArrowKeysAndControlNAndPMoveTheSelectionAndWrap() {
        let stage = Stage()
        _ = stage.publish([("atlas", "main", .filledDot)])
        stage.palette.open()
        let count = stage.card.model?.rows.count ?? 0
        stage.press(#selector(NSResponder.moveUp(_:)))
        #expect(stage.card.model?.selection == count - 1)
        stage.press(#selector(NSResponder.moveDown(_:)))
        #expect(stage.card.model?.selection == 0)
        #expect(stage.card.rows.selection == 0)
    }

    @Test func returnClosesFirstThenRunsTheSelectedRowAndRemembersIt() {
        let stage = Stage()
        _ = stage.publish([("atlas", "main", .filledDot)])
        stage.palette.open()
        stage.type("close")
        stage.press(#selector(NSResponder.insertNewline(_:)))
        #expect(!stage.palette.isOpen)
        #expect(stage.ran == ["frame.close"])
        #expect(stage.restored == 1)
        #expect(stage.uses["command.frame.close"] == PaletteUse(weight: 1, lastUse: Timestamp(stage.now)))
    }

    @Test func returnOnAFrameGoesToIt() {
        let stage = Stage()
        let ids = stage.publish([("atlas", "main", .filledDot), ("pli", "ui", .smallDimDot)])
        stage.palette.open()
        stage.type("pli")
        stage.press(#selector(NSResponder.insertNewline(_:)))
        #expect(stage.activated == [ids[1]])
    }

    @Test func returnWithNoMatchRunsNothingAndStaysOpen() {
        let stage = Stage()
        stage.palette.open()
        stage.type("zzzz")
        stage.press(#selector(NSResponder.insertNewline(_:)))
        #expect(stage.palette.isOpen)
        #expect(stage.ran.isEmpty && stage.activated.isEmpty)
    }

    @Test func escapeClosesAndHandsTheKeysBack() {
        let stage = Stage()
        stage.palette.open()
        stage.press(#selector(NSResponder.cancelOperation(_:)))
        #expect(!stage.palette.isOpen)
        #expect(stage.restored == 1)
        #expect(stage.ran.isEmpty)
    }

    @Test func theShortcutOpensAndClosesIt() {
        let stage = Stage()
        #expect(stage.registry.perform(.commandPalette))
        #expect(stage.palette.isOpen)
        #expect(stage.registry.perform(.commandPalette))
        #expect(!stage.palette.isOpen)
    }

    @Test func aCommandRunFromTheMenuWhileOpenClosesItFirst() {
        let stage = Stage()
        stage.palette.open()
        #expect(stage.registry.perform("frame.new"))
        #expect(!stage.palette.isOpen)
        #expect(stage.ran == ["frame.new"])
    }

    @Test func aClickOutsideTheCardClosesItAndAClickInsideDoesNot() throws {
        let stage = Stage()
        _ = stage.publish([("atlas", "main", .filledDot)])
        stage.palette.open()
        let overlay = try #require(stage.card.superview as? PaletteOverlay)
        func click(at point: CGPoint) -> NSEvent? {
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: overlay.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                windowNumber: stage.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
        }
        overlay.mouseDown(with: try #require(click(at: CGPoint(x: stage.card.frame.midX, y: stage.card.frame.midY))))
        #expect(stage.palette.isOpen)
        overlay.mouseDown(with: try #require(click(at: CGPoint(x: 10, y: 600))))
        #expect(!stage.palette.isOpen)
    }

    @Test func aClickOnARowRunsIt() throws {
        let stage = Stage()
        _ = stage.publish([("atlas", "main", .filledDot)])
        stage.palette.open()
        let rows = stage.card.rows
        let row = stage.card.geometry.rowRect(1)
        let event = try #require(
            NSEvent.mouseEvent(
                with: .leftMouseDown, location: rows.convert(CGPoint(x: row.midX, y: row.midY), to: nil), modifierFlags: [],
                timestamp: 0, windowNumber: stage.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        rows.mouseDown(with: event)
        #expect(stage.ran == ["frame.close"])
        #expect(!stage.palette.isOpen)
    }

    @Test func itSitsAboveEverythingTheCanvasAddsLater() {
        let stage = Stage()
        stage.palette.open()
        stage.canvas.addSubview(NSView(frame: .zero))
        #expect(stage.host.subviews.last === stage.card.superview)
    }

    @Test func aRelayoutThatTakesTheKeysAwayGivesThemBack() async {
        let stage = Stage()
        stage.palette.open()
        let leaf = NSView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        stage.canvas.addSubview(leaf)
        stage.window.makeFirstResponder(leaf)
        #expect(await eventually { stage.window.firstResponder === stage.card.field.currentEditor() })
        #expect(stage.palette.isOpen)
    }

    @Test func theCardFollowsThePaletteTheRoomSets() {
        let stage = Stage()
        stage.palette.open()
        #expect(stage.card.cardView.card.appearance == .graphite)
        stage.appearance.show(.day)
        #expect(stage.card.cardView.card.appearance == .day)
        #expect(stage.card.rows.palette == .day && stage.card.field.palette == .day)
    }

    @Test func eachRowCarriesItsShortcutWrittenAsTheSpecWritesIt() {
        #expect(KeyEquivalent("P", [.command, .shift]).written == "Cmd-Shift-P")
        #expect(KeyEquivalent("t", [.command, .option]).written == "Cmd-Option-T")
        #expect(KeyEquivalent("1").written == "Cmd-1")
        #expect(KeyEquivalent("+").written == "Cmd-+")
        #expect(KeyEquivalent(",").written == "Cmd-,")
    }

    @Test func aClosedPaletteTakesNoPartInTheWindow() {
        let stage = Stage()
        #expect(stage.card.superview?.isHidden == true)
        let overlay = stage.card.superview
        #expect(overlay?.hitTest(NSPoint(x: 100, y: 100)) == nil)
        for view in views(stage.host) where view !== stage.host && view !== overlay && !(overlay.map { view.isDescendant(of: $0) } ?? false) {
            #expect(view === stage.canvas)
        }
    }

    @Test func emptyAndClosedAndOpenAgainStartsFromAFreshQuery() {
        let stage = Stage()
        stage.palette.open()
        stage.type("new")
        stage.palette.close()
        stage.palette.open()
        #expect(stage.card.field.stringValue.isEmpty)
        #expect(stage.card.model?.query == "")
    }
}

/// The canvas sits one view down in the window host. Its safe area must reach it as it did as the content view, since
/// the layout reads it to keep clear of the titlebar and the camera housing.
@MainActor @Suite struct WindowHostTests {
    @Test func theCanvasKeepsItsSafeAreaInsideTheHost() {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled, .fullSizeContentView], backing: .buffered,
            defer: false)
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        let direct = NSView(frame: .zero)
        window.contentView = direct
        let directTop = direct.safeAreaInsets.top
        let canvas = NSView(frame: .zero)
        let host = WindowHost(canvas: canvas)
        window.contentView = host
        host.frame = window.contentLayoutRect
        host.layoutSubtreeIfNeeded()
        #expect(directTop > 0, "a titled window with full size content has a titlebar inset")
        #expect(canvas.safeAreaInsets.top == directTop)
        #expect(canvas.frame == host.bounds)
        host.setFrameSize(NSSize(width: 1000, height: 700))
        #expect(canvas.frame.size == CGSize(width: 1000, height: 700), "the canvas follows the host")
    }
}

extension CommandPaletteTests {
    @Test func clickingARowOfAScrolledListRunsThatRow() throws {
        let stage = Stage()
        let ids = stage.publish((1...30).map { ("atlas", "frame \($0)", .smallDimDot) })
        stage.palette.open()
        for _ in 0..<10 { stage.press(#selector(NSResponder.moveDown(_:))) }
        let model = try #require(stage.card.model)
        #expect(model.scrollOffset > 0, "the list has scrolled")
        let clicked = try #require(model.visible.dropFirst().first)
        let number = try #require(Int(clicked.entry.title.dropFirst("Frame ".count)))
        // A click on the list reports the row's place among the rows it shows.
        stage.card.rows.onChoose?(1)
        #expect(stage.activated == [ids[number - 1]], "the row under the pointer runs, not the one scrollOffset rows above it")
    }
}
