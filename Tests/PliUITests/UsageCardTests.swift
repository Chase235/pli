import AppKit
import Foundation
import PliDesign
import PliState
@testable import PliUI
import Testing

/// The usage card, per SPEC 11.14: what it reads in Claude Code's answer and stats file, the words it writes, where
/// its parts sit, and how it opens and closes.
@MainActor @Suite struct UsageCardTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        calendar.firstWeekday = 1
        return calendar
    }()

    static let locale = Locale(identifier: "en_US")

    static let answer = #"""
    {"type":"control_response","response":{"subtype":"success","request_id":"pli-usage","response":{"subscription_type":"team","rate_limits_available":true,"rate_limits":{"five_hour":{"utilization":4,"utilization_precise":3.3,"resets_at":"2026-12-05T23:19:59.703100+00:00"},"seven_day":{"utilization":1,"utilization_precise":0.4,"resets_at":"2026-12-06T22:59:59.703124+00:00"},"model_scoped":[{"display_name":"Fable","utilization":0,"resets_at":"2026-12-06T23:00:00+00:00"}],"extra_usage":{"is_enabled":false,"disabled_reason":"out_of_credits"},"spend":{"used":{"amount_minor":1240,"currency":"USD","exponent":2},"limit":{"amount_minor":5000,"currency":"USD","exponent":2},"enabled":true,"disabled_reason":null}}}}}
    """#

    static let statsFile = #"""
    {"version":5,"lastComputedDate":"2026-12-04","totalSessions":120,"totalMessages":9000,
     "dailyActivity":[
       {"date":"2026-10-01","messageCount":50,"sessionCount":2,"toolCallCount":30},
       {"date":"2026-11-30","messageCount":400,"sessionCount":4,"toolCallCount":200},
       {"date":"2026-12-01","messageCount":100,"sessionCount":1,"toolCallCount":60},
       {"date":"2026-12-02","messageCount":900,"sessionCount":6,"toolCallCount":500},
       {"date":"2026-12-03","messageCount":10,"sessionCount":1,"toolCallCount":5},
       {"date":"2026-12-04","messageCount":0,"sessionCount":0,"toolCallCount":0}],
     "dailyModelTokens":[
       {"date":"2026-10-01","tokensByModel":{"claude-opus-4-8":500}},
       {"date":"2026-12-02","tokensByModel":{"claude-opus-5-5":300,"claude-haiku-4-5-20251001":100}}],
     "hourCounts":{"9":3,"14":12,"22":1},
     "modelUsage":{},"longestSession":{}}
    """#

    static func stats() throws -> UsageStats {
        try #require(UsageStats.parse(Data(statsFile.utf8), calendar: calendar))
    }

    static func date(_ text: String) -> Date {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))!
    }

    // MARK: The answer

    @Test func readsTheSessionThePlanAndExtraUsageFromTheAnswer() throws {
        guard case .reading(let reading) = UsageProtocol.answer(line: Data(Self.answer.utf8)) else {
            Issue.record("no reading")
            return
        }
        #expect(reading.session?.used == 0.033)
        #expect(reading.session?.length == UsageReading.session)
        #expect(reading.plan == "team")
        #expect(reading.extra == UsageReading.Extra(enabled: true, used: 1240, limit: 5000))
        #expect(UsageCardText.extra(.reading(reading), locale: Self.locale) == "$12.40 of $50.00 used")
        #expect(UsageCardText.plan(reading.plan) == "Team plan")
    }

    @Test func extraUsageReadsWhyItIsOff() {
        let off = UsageReading(extra: UsageReading.Extra(enabled: false, reason: "out_of_credits"))
        #expect(UsageCardText.extra(.reading(off)) == "Off, out of credits")
        #expect(UsageCardText.extra(.reading(UsageReading(extra: UsageReading.Extra(enabled: false, reason: "user")))) == "Off")
        #expect(UsageCardText.extra(.reading(UsageReading())) == nil, "an answer that says nothing about it hides the section")
        #expect(UsageCardText.extra(.none) == UsageCardText.missing)
    }

    @Test func eachLimitReadsItsShareAndItsReset() {
        let now = Date(timeIntervalSince1970: 1_796_472_000)
        let week = UsageReading.Window(used: 0.414, resetsAt: now.addingTimeInterval(3 * 86_400))
        let limits = UsageCardText.limits(.reading(UsageReading(week: week, plan: "max")), now: now, locale: Self.locale)
        #expect(limits.map(\.name) == ["Current session", "All models this week", "Fable this week"])
        #expect(limits[0].value == "No session limit" && !limits[0].hasBar, "a plan with no session limit draws no bar for it")
        #expect(limits[1].value == "41% used" && limits[1].detail.hasPrefix("Resets "))
        #expect(limits[2].value == UsageCardText.missing && limits[2].hasBar)
        #expect(UsageCardText.limits(.none, now: now).allSatisfy { $0.value == UsageCardText.missing })
        #expect(UsageCardText.limits(.waiting, now: now).allSatisfy { $0.value.isEmpty })
    }

    // MARK: The stats

    @Test func readsTheDaysTheTotalsAndTheStreaks() throws {
        let stats = try Self.stats()
        #expect(stats.through == Self.date("2026-12-04"))
        let recent = stats.totals(lastDays: 30, calendar: Self.calendar)
        #expect(recent == UsageStats.Totals(sessions: 12, messages: 1410, toolCalls: 765, activeDays: 4))
        #expect(stats.allTime.sessions == 120 && stats.allTime.messages == 9000 && stats.allTime.activeDays == 5)
        #expect(stats.currentStreak(calendar: Self.calendar) == 4, "a quiet last day counts the run that ended the day before")
        #expect(stats.longestStreak(calendar: Self.calendar) == 4)
        #expect(stats.busiestDay?.date == Self.date("2026-12-02") && stats.busiestDay?.messages == 900)
        #expect(stats.peakHour == 14)
        #expect(UsageCardText.hour(14, locale: Self.locale, calendar: Self.calendar) == "2\u{202F}PM", "the system's narrow space before PM")
    }

    @Test func modelsRankByTheLastThirtyDaysAndReadAsNames() throws {
        let stats = try Self.stats()
        #expect(stats.models.map(\.id) == ["claude-opus-5-5", "claude-haiku-4-5-20251001", "claude-opus-4-8"])
        let shares = stats.recentShares
        #expect(shares.map(\.model.id) == ["claude-opus-5-5", "claude-haiku-4-5-20251001"], "a model idle for 30 days leaves the list")
        #expect(shares.map(\.share) == [0.75, 0.25])
        #expect(UsageStats.modelName("claude-opus-5-5") == "Opus 5.5")
        #expect(UsageStats.modelName("claude-haiku-4-5-20251001") == "Haiku 4.5")
        #expect(UsageStats.modelName("claude-fable-5") == "Fable 5")
        #expect(UsageCardText.tokens(17_543_000_000) == "17.5B" && UsageCardText.tokens(120_000_000) == "120M")
        #expect(UsageCardText.tokens(2_000_000) == "2M" && UsageCardText.tokens(950) == "950")
        #expect(UsageCardText.percent(0.004) == "<1%" && UsageCardText.percent(0.75) == "75%")
    }

    @Test func aMissingOrUnreadableFileHasNoStats() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pli-stats-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(UsageStats.load(configFolder: folder.path) == nil)
        try Data("not json".utf8).write(to: folder.appending(path: UsageStats.fileName))
        #expect(UsageStats.load(configFolder: folder.path) == nil)
        try Data(Self.statsFile.utf8).write(to: folder.appending(path: UsageStats.fileName))
        #expect(UsageStats.load(configFolder: folder.path, calendar: Self.calendar) == (try Self.stats()))
    }

    @Test func theGridEndsOnTheLastComputedDayAndShadesByQuarter() throws {
        let stats = try Self.stats()
        let heat = UsageHeat(stats: stats, columns: 10, calendar: Self.calendar)
        let last = try #require(heat.cells.last)
        #expect(heat.first == Self.date("2026-09-27"), "ten columns end on the week of Dec 4, a Friday")
        #expect(last[5] == 0, "Dec 4 was quiet")
        #expect(last[6] == nil, "the day after the last computed day is not drawn")
        #expect(last[3] == 4, "Dec 2 is the busiest")
        #expect(last[4] == 1, "Dec 3 is the quietest active day")
    }

    // MARK: The card

    @Test func everyTabFitsAboveTheFootAndTheWindowHoldsTheCard() {
        let geometry = UsageCardGeometry()
        #expect(geometry.tabs.maxX == geometry.left + geometry.content)
        #expect(geometry.tabs.minX > geometry.title.maxX)
        #expect(geometry.extraValue.maxY < geometry.foot.minY)
        #expect(geometry.factRow(3).maxY < geometry.foot.minY)
        #expect(geometry.modelsNote(after: Metrics.UsageCard.models).maxY < geometry.foot.minY)
        #expect(geometry.grid.width <= geometry.content && geometry.grid.width > geometry.content - Metrics.UsageCard.cell)
        #expect(geometry.done.maxX == geometry.left + geometry.content)
        #expect(geometry.minimumHost.width == geometry.size.width + 48)
    }

    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var count: Int { lock.withLock { value } }
        func bump() { lock.withLock { value += 1 } }
    }

    @MainActor final class Rig {
        let window: NSWindow
        let host: WindowHost
        let registry = CommandRegistry()
        let appearance = AppearanceModel(system: StubSystemAppearance(.graphite))
        let asks = Counter()
        let monitor: UsageMonitor
        var restored = 0
        var ran: [CommandID] = []
        private(set) var presenter: UsagePresenter!

        init() {
            _ = NSApplication.shared
            let size = CGSize(width: 1800, height: 1131)
            window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            host = WindowHost(canvas: NSView(frame: .zero))
            window.contentView = host
            host.frame = NSRect(origin: .zero, size: size)
            let asks = asks
            monitor = UsageMonitor(fetch: { asks.bump(); return .failed }, spacing: .zero)
            let monitor = monitor
            presenter = UsagePresenter(
                host: host, commands: registry, appearance: appearance,
                source: { UsagePresenter.Source(room: .personal, roomName: RoomCatalog.name(of: .personal), monitor: monitor, configFolder: "/nonexistent") },
                restoreFocus: { [unowned self] in restored += 1 })
            registry.register(Command(.usage, title: "Show Usage", group: .paletteOnly) { [unowned self] in presenter.toggle() })
            registry.register(Command(.newFrame, title: "New Frame", group: .newFrames) { [unowned self] in ran.append(.newFrame) })
        }

        var panel: UsagePanelView { presenter.overlay!.panel }

        func key(_ code: UInt16) {
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
            panel.keyDown(with: event)
        }

        func click(_ control: UsageCardControl) {
            let rect = UsageCardGeometry().rect(of: control)
            let point = panel.convert(CGPoint(x: rect.midX, y: rect.midY), to: nil)
            for (type, pressure) in [(NSEvent.EventType.leftMouseDown, Float(1)), (.leftMouseUp, 0)] {
                let event = NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    eventNumber: 0, clickCount: 1, pressure: pressure)!
                type == .leftMouseDown ? panel.mouseDown(with: event) : panel.mouseUp(with: event)
            }
        }
    }

    @Test func opensOnUsageAsksForAFreshReadingAndClosesWithEscape() async {
        let rig = Rig()
        #expect(rig.registry.perform(.usage))
        #expect(rig.presenter.isOpen)
        #expect(rig.panel.drawing.tab == .usage && rig.panel.drawing.room == .personal)
        for _ in 0..<100 where rig.asks.count == 0 { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(rig.asks.count == 1, "opening asks the login once")
        rig.key(53)
        #expect(!rig.presenter.isOpen && rig.restored == 1)
    }

    @Test func theTabsAndDoneAnswerClicksAndKeys() {
        let rig = Rig()
        rig.presenter.open()
        rig.click(.tab(.models))
        #expect(rig.panel.drawing.tab == .models)
        rig.key(123)
        #expect(rig.panel.drawing.tab == .stats, "Left moves to the tab before and chooses it")
        rig.key(48)
        #expect(rig.panel.drawing.focused == .done)
        rig.key(124)
        #expect(rig.panel.drawing.tab == .stats, "the arrows move nothing while Done holds focus")
        rig.key(36)
        #expect(!rig.presenter.isOpen, "Return on Done closes")
        rig.presenter.open()
        #expect(rig.panel.drawing.tab == .usage, "it opens on Usage every time")
        rig.click(.done)
        #expect(!rig.presenter.isOpen)
    }

    @Test func anotherCommandClosesTheCardAndDoesNotRun() {
        let rig = Rig()
        rig.presenter.open()
        rig.registry.perform(.newFrame)
        #expect(!rig.presenter.isOpen)
        #expect(rig.ran.isEmpty)
        rig.registry.perform(.usage)
        rig.registry.perform(.usage)
        #expect(!rig.presenter.isOpen, "Show Usage again closes it")
    }

    @Test func aClickOnTheScrimCloses() {
        let rig = Rig()
        rig.presenter.open()
        let overlay = rig.presenter.overlay!
        let event = NSEvent.mouseEvent(
            with: .leftMouseDown, location: overlay.convert(CGPoint(x: 4, y: 4), to: nil), modifierFlags: [], timestamp: 0,
            windowNumber: rig.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        overlay.mouseDown(with: event)
        #expect(!rig.presenter.isOpen)
    }

    @Test func theGaugesTakeAClickOnceTheyShow() throws {
        _ = NSApplication.shared
        let sidebar = PliUI.SidebarView(frame: NSRect(x: 0, y: 0, width: 260, height: 900))
        sidebar.layoutSubtreeIfNeeded()
        #expect(sidebar.usageButton.isHidden)
        sidebar.showUsage(.none)
        sidebar.layoutSubtreeIfNeeded()
        let band = try #require(sidebar.gaugesRect)
        #expect(!sidebar.usageButton.isHidden)
        #expect(sidebar.usageButton.frame.contains(CGPoint(x: band.midX, y: band.midY)))
        var opened = 0
        sidebar.usageButton.onActivate = { opened += 1 }
        #expect(sidebar.usageButton.accessibilityPerformPress())
        #expect(opened == 1)
    }
}
