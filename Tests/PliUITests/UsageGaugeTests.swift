import AppKit
import Foundation
import PliDesign
import PliGit
@testable import PliUI
import Testing

/// The usage gauges (SPEC 11.12): reading Claude Code's answer, when the monitor asks, what each dial draws, and the
/// room the band takes from the list.
@MainActor @Suite struct UsageGaugeTests {
    nonisolated static let answer = #"""
    {"type":"control_response","response":{"subtype":"success","request_id":"pli-usage","response":{"subscription_type":"max","rate_limits_available":true,"rate_limits":{"five_hour":null,"seven_day":{"utilization":79,"resets_at":"2026-12-06T21:59:59.554133+00:00"},"model_scoped":[{"display_name":"Fable","utilization":21,"resets_at":"2026-12-06T22:00:00.229844+00:00"}]}}}}
    """#

    // MARK: The answer

    @Test func readsTheWeekAndFableFromTheAnswer() throws {
        let answer = try #require(UsageProtocol.answer(line: Data(Self.answer.utf8)))
        guard case .reading(let reading) = answer else { Issue.record("no reading"); return }
        #expect(reading.week?.used == 0.79)
        #expect(reading.fable?.used == 0.21)
        #expect(reading.week?.resetsAt == Date(timeIntervalSince1970: 1_796_594_399))
        #expect(reading.reset == reading.week?.resetsAt)
    }

    @Test func anAccountWithoutPlanLimitsIsUnavailable() {
        let line = #"{"type":"control_response","response":{"subtype":"success","request_id":"pli-usage","response":{"rate_limits_available":false}}}"#
        #expect(UsageProtocol.answer(line: Data(line.utf8)) == .unavailable)
    }

    @Test func anAccountWithLimitsThatSendsNoneWasRefusedAndFails() {
        // Claude Code sends this while Anthropic's usage endpoint answers 429 for the login.
        let line = #"{"type":"control_response","response":{"subtype":"success","request_id":"pli-usage","response":{"subscription_type":"max","rate_limits_available":true,"rate_limits":null}}}"#
        #expect(UsageProtocol.answer(line: Data(line.utf8)) == .failed)
    }

    @Test func anErrorAnswerFails() {
        let line = #"{"type":"control_response","response":{"subtype":"error","request_id":"pli-usage","error":"not logged in"}}"#
        #expect(UsageProtocol.answer(line: Data(line.utf8)) == .failed)
    }

    @Test func linesThatAnswerSomethingElseAreSkipped() {
        let other = #"{"type":"control_response","response":{"subtype":"success","request_id":"other","response":{}}}"#
        #expect(UsageProtocol.answer(line: Data(other.utf8)) == nil)
        #expect(UsageProtocol.answer(line: Data(#"{"type":"system","subtype":"init"}"#.utf8)) == nil)
        let output = Array((#"{"type":"system"}"# + "\n" + Self.answer + "\n").utf8)
        guard case .reading = ClaudeUsage.answer(in: output) else { Issue.record("the answer on the second line was missed"); return }
        #expect(ClaudeUsage.answer(in: Array("not json\n".utf8)) == .failed)
    }

    @Test func aMissingFableLeavesThatDialWithoutAReading() {
        let line = #"{"type":"control_response","response":{"subtype":"success","request_id":"pli-usage","response":{"rate_limits":{"seven_day":{"utilization":4,"resets_at":1796594399}}}}}"#
        guard case .reading(let reading) = UsageProtocol.answer(line: Data(line.utf8)) else { Issue.record("no reading"); return }
        #expect(reading.week?.used == 0.04)
        #expect(reading.fable == nil)
        let faces = UsageGauges.faces(.reading(reading), now: SidebarCapture.usageNow)
        #expect(faces.fable == .noReading)
    }

    // MARK: The command

    @Test func theCommandRunsClaudeForTheRoomsLoginOnly() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pli-usage-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let claude = folder.appending(path: "claude").path
        FileManager.default.createFile(atPath: claude, contents: Data("#!/bin/sh\n".utf8), attributes: [.posixPermissions: 0o755])
        let tools = ResolvedTools(
            git: nil, wt: nil, searchPath: [folder.path],
            environment: ["HOME": folder.path, "PATH": folder.path, "CLAUDECODE": "1", "ANTHROPIC_API_KEY": "x", "CLAUDE_CONFIG_DIR": "/elsewhere"],
            source: .fallback(reason: "test"))
        let command = try #require(ClaudeUsage.command(tools: tools, configDirectory: "/Users/owner/.claude-work"))
        #expect(command.executable == "/bin/sh")
        #expect(command.arguments.contains(claude))
        #expect(command.arguments.contains(UsageProtocol.request))
        #expect(command.environment["CLAUDECODE"] == nil && command.environment["ANTHROPIC_API_KEY"] == nil)
        #expect(command.environment["CLAUDE_CONFIG_DIR"] == "/Users/owner/.claude-work")
        let fallback = try #require(ClaudeUsage.command(tools: tools, configDirectory: nil))
        #expect(fallback.environment["CLAUDE_CONFIG_DIR"] == nil, "the default login is the one with no folder named")
    }

    // MARK: The monitor

    final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var count: Int { lock.withLock { value } }
        func bump() { lock.withLock { value += 1 } }
    }

    @Test func asksOnceAndKeepsTheLastReadingThroughAFailure() async {
        let counter = Counter()
        let monitor = UsageMonitor(fetch: {
            counter.bump()
            return counter.count == 1 ? UsageProtocol.answer(line: Data(Self.answer.utf8)) ?? .failed : .failed
        }, spacing: .zero)
        monitor.refresh()
        monitor.refresh()
        await waitFor { counter.count == 1 && monitor.state != .waiting }
        guard case .reading = monitor.state else { Issue.record("no reading"); return }
        monitor.refresh()
        await waitFor { counter.count == 2 }
        await Task.yield()
        guard case .reading = monitor.state else { Issue.record("a failed request emptied the dials"); return }
    }

    @Test func aReplyInsideTheSpacingWaitsForItsEnd() async {
        let counter = Counter()
        let monitor = UsageMonitor(fetch: { counter.bump(); return .unavailable }, spacing: .milliseconds(150))
        monitor.refresh()
        await waitFor { monitor.state == .none }
        monitor.refresh()
        monitor.refresh()
        #expect(counter.count == 1)
        await waitFor { counter.count == 2 }
        #expect(counter.count == 2, "the replies inside the spacing ask once, after it")
    }

    /// When each ask began, so a test can tell an ask inside a hold from one after it.
    final class Asks: @unchecked Sendable {
        private let lock = NSLock()
        private var times: [ContinuousClock.Instant] = []
        var count: Int { lock.withLock { times.count } }
        var all: [ContinuousClock.Instant] { lock.withLock { times } }
        func ask() { lock.withLock { times.append(.now) } }
    }

    /// The replies come from the refusal's own notice, in the main actor turn that set the hold, so they land inside
    /// the backoff however long the capture tests hold the main actor. A reply made after the test's own sleep could
    /// land after the backoff had already passed, and then asking at once was right. The time of each ask shows the
    /// held one ran only once the backoff was over.
    @Test func aRefusalHoldsTheNextAskForTheBackoff() async {
        let asks = Asks()
        let backoff = Duration.milliseconds(800)
        let monitor = UsageMonitor(fetch: { asks.ask(); return .failed }, spacing: .zero, backoff: backoff, longestBackoff: .seconds(2))
        var refused: ContinuousClock.Instant?
        let observation = monitor.observe { [weak monitor] _ in
            guard refused == nil else { return }
            refused = .now
            monitor?.refresh()
            monitor?.refresh()
        }
        defer { observation.cancel() }
        monitor.refresh()
        await waitFor { asks.count == 2 }
        let times = asks.all
        #expect(times.count == 2, "the replies held by the backoff ask once, after it")
        guard let refused, times.count == 2 else { return }
        // The hold is set a few instructions before the notice, in the same turn, hence the small allowance.
        #expect(times[1] - refused >= backoff - .milliseconds(20), "a reply inside the backoff does not ask")
    }

    @Test func theBackoffDoublesToItsCeilingAndAReadingClearsIt() {
        let monitor = UsageMonitor(fetch: { .failed }, backoff: .seconds(900), longestBackoff: .seconds(3600))
        #expect(monitor.backoff == .seconds(900))
        monitor.receive(.failed)
        #expect(monitor.backoff == .seconds(1800))
        monitor.receive(.failed)
        monitor.receive(.failed)
        #expect(monitor.backoff == .seconds(3600))
        monitor.receive(.unavailable)
        #expect(monitor.backoff == .seconds(900))
    }

    private func waitFor(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    // MARK: Drawing

    @Test func theResetLineKeepsTheOwnersClock() throws {
        let date = Date(timeIntervalSince1970: 1_796_594_399)
        let york = try #require(TimeZone(identifier: "America/New_York"))
        let twelve = UsageCardText.resetText(date, locale: Locale(identifier: "en_US"), timeZone: york)
        #expect(twelve.hasPrefix("resets Sun 4:59") && twelve.hasSuffix("PM"))
        #expect(UsageCardText.resetText(date, locale: Locale(identifier: "en_GB"), timeZone: york) == "resets Sun 16:59")
    }

    @Test func eachStateDrawsItsFace() {
        #expect(UsageGauges.faces(.waiting, now: .now) == (.blank, .blank))
        #expect(UsageGauges.faces(.none, now: .now) == (.noReading, .noReading))
        let rest = UsageGauges.faces(SidebarCapture.usageState(.rest), now: SidebarCapture.usageNow)
        guard case .value(let week) = rest.week else { Issue.record("no week"); return }
        #expect(week.used == 0.79)
        #expect(abs(week.elapsed - (1 - 122_399 / UsageReading.window)) < 1e-9)
        #expect(GaugeDial.percent(0.79) == "79%" && GaugeDial.percent(1.04) == "104%")
    }

    @Test func aWarningDialTakesTheLimitColorForItsReadingAndKeepsItsNeedle() {
        let gauges = UsageGauges()
        let tokens = Appearance.day.tokens
        gauges.draw(SidebarCapture.usageState(.ahead), now: SidebarCapture.usageNow, width: 260, tokens: tokens, type: .standard, scale: 2)
        #expect(gauges.week.numeral.foregroundColor == tokens[.limit])
        #expect(gauges.fable.numeral.foregroundColor == tokens[.text])
        #expect(gauges.week.needle.fillColor == tokens[.text], "the needle keeps the plate's ink")
        #expect(!gauges.week.pace.isHidden && !gauges.week.needle.isHidden)
        gauges.draw(.none, now: SidebarCapture.usageNow, width: 260, tokens: tokens, type: .standard, scale: 2)
        #expect(gauges.week.needle.isHidden && gauges.week.pace.isHidden && gauges.week.pin.isHidden)
        #expect(gauges.week.numeral.string as? String == "No reading" && gauges.week.hub.fillColor == tokens[.textFaint])
    }

    @Test func theScaleInksItsTicksAndPrintsTheLastFifthInTheLimitInk() {
        let dial = GaugeDial(title: "Week")
        let tokens = Appearance.day.tokens
        dial.draw(.value(.init(used: 0.3, elapsed: 0.2)), diameter: 84, tokens: tokens, type: .standard, scale: 2)
        #expect(dial.major.strokeColor == tokens[.text] && dial.minor.strokeColor == tokens[.textDim])
        #expect(dial.limitMajor.strokeColor == tokens[.limit] && dial.limitMinor.strokeColor == tokens[.limit])
        #expect(dial.band.strokeColor == tokens[.limit])
        #expect(dial.face.fillColor == tokens[.surface] && dial.face.strokeColor == tokens[.hairlineActive])
        #expect(dial.label.string is NSAttributedString, "the label is tracked")
        #expect((dial.label.string as? NSAttributedString)?.string == "WEEK")
    }

    @Test func theNeedlePointsAtTheShareUsed() throws {
        let dial = GaugeDial(title: "Week")
        let tokens = Appearance.graphite.tokens
        dial.draw(.value(.init(used: 0.5, elapsed: 0.2)), diameter: 84, tokens: tokens, type: .standard, scale: 2)
        let up = try #require(dial.needle.path?.boundingBox)
        #expect(abs(up.midX - 42) < 0.01, "at half the needle stands straight up")
        #expect(abs(up.minY - (42 - Metrics.Gauge.needleTip)) < 0.01 && abs(up.maxY - (42 + Metrics.Gauge.needleTail)) < 0.01)
        dial.draw(.value(.init(used: 1.3, elapsed: 0.2)), diameter: 84, tokens: tokens, type: .standard, scale: 2)
        let full = try #require(dial.needle.path?.boundingBox)
        let stop = Metrics.Gauge.point(1, radius: Metrics.Gauge.needleTip, center: CGPoint(x: 42, y: 42))
        #expect(abs(full.maxX - stop.x) < 0.5 && full.maxY > stop.y - 0.5, "past the limit it rests on the stop at 4")
    }

    @Test func theGaugesCarryNoResetOrUpdatedLine() {
        let gauges = UsageGauges()
        let now = SidebarCapture.usageNow
        gauges.draw(SidebarCapture.usageState(.rest), now: now, width: 260, tokens: Appearance.day.tokens, type: .standard, scale: 2)
        #expect(gauges.sublayers?.contains { $0 is TextLayer } == false, "the usage card shows both times")
    }

    @Test func theUpdatedTimeNamesItsDayOnlyOnAnEarlierDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let locale = Locale(identifier: "en_US")
        let read = Date(timeIntervalSince1970: 1_796_503_193)
        #expect(UsageCardText.updatedText(read, now: read.addingTimeInterval(60), locale: locale, calendar: calendar) == "updated 3:39\u{202F}PM")
        let tomorrow = read.addingTimeInterval(86_400)
        #expect(UsageCardText.updatedText(read, now: tomorrow, locale: locale, calendar: calendar) == "updated Dec 5 3:39\u{202F}PM")
    }

    @Test func aNarrowCardDropsTheMinorTicks() {
        let gauges = UsageGauges()
        gauges.draw(.waiting, now: .now, width: 260, tokens: Appearance.day.tokens, type: .standard, scale: 2)
        #expect(!gauges.week.minor.isHidden && !gauges.week.limitMinor.isHidden)
        gauges.draw(.waiting, now: .now, width: 200, tokens: Appearance.day.tokens, type: .standard, scale: 2)
        #expect(gauges.week.minor.isHidden && gauges.week.limitMinor.isHidden)
    }

    @Test func theDialsSitCenteredTwentyTwoPointsApart() {
        let gauges = UsageGauges()
        gauges.draw(.waiting, now: .now, width: 260, tokens: Appearance.day.tokens, type: .standard, scale: 2)
        let pair = Metrics.Gauge.pairWidth(gauges.week.frame.width)
        #expect(gauges.week.frame.minX == (260 - pair) / 2)
        let gap = gauges.fable.frame.minX - gauges.week.frame.maxX
        #expect(abs(gap - Metrics.Gauge.gap * Metrics.Gauge.growth(gauges.week.frame.width)) < 0.001, "the gap grows with a grown dial")
        gauges.draw(.waiting, now: .now, width: 240, tokens: Appearance.day.tokens, type: .standard, scale: 2)
        #expect(gauges.fable.frame.minX - gauges.week.frame.maxX == Metrics.Gauge.gap)
        #expect(gauges.week.frame.minY == 0 && gauges.backgroundColor == nil, "no container behind them")
    }

    @Test func eachFaceSitsBehindItsRing() throws {
        let dial = GaugeDial(title: "Week")
        let face = GaugeDial.Face.value(.init(used: 0.5, elapsed: 0.5))
        dial.draw(face, diameter: 84, tokens: Appearance.day.tokens, type: .standard, scale: 2)
        #expect(dial.shade.shadowOpacity == 0.26 && dial.shade.shadowOffset.height == 2.5 && dial.shade.shadowRadius == 3.5)
        #expect(dial.lift.shadowOpacity == 0.5 && dial.lift.shadowOffset.height == -1)
        #expect(dial.depth.mask != nil, "the shade stays inside the face")
        dial.draw(face, diameter: 84, tokens: Appearance.graphite.tokens, dark: true, type: .standard, scale: 2)
        #expect(dial.shade.shadowOpacity == 0.6 && dial.lift.shadowOpacity == 0.06)
    }

    // MARK: The sidebar

    @Test func theDialsSitAboveThePlateAndTheListStopsAboveThem() throws {
        let view = PliUI.SidebarView(frame: NSRect(x: 0, y: 0, width: 260, height: 900))
        view.layoutSubtreeIfNeeded()
        let before = view.listArea
        #expect(view.gaugesRect == nil, "no gauges until the app hands in a state")
        view.showUsage(.waiting)
        view.layoutSubtreeIfNeeded()
        let band = try #require(view.gaugesRect)
        #expect(band.maxY == view.plateRect.minY - Metrics.Wordmark.clearance)
        #expect(band.height == Metrics.Gauge.diameter(cardWidth: 260))
        #expect(view.listArea.maxY == band.minY - Metrics.Wordmark.clearance)
        #expect(before.height - view.listArea.height == band.height + Metrics.Wordmark.clearance)
        #expect(!view.gauges.isHidden && view.gauges.frame == band && view.usageButton.frame == band)
    }

    @Test func theDialsTakeThePlatesPalette() throws {
        let view = PliUI.SidebarView(frame: NSRect(x: 0, y: 0, width: 260, height: 900))
        view.palette = .day
        view.showUsage(.waiting)
        view.layoutSubtreeIfNeeded()
        let plate = Appearance.day.opposite
        let ink = { (layer: TextLayer) in
            (layer.string as? NSAttributedString)?.attribute(NSAttributedString.Key(kCTForegroundColorAttributeName as String), at: 0, effectiveRange: nil)
                .map { $0 as! CGColor }
        }
        #expect(view.gauges.week.face.fillColor == plate.tokens[.surface] && view.gauges.week.major.strokeColor == plate.tokens[.text])
        #expect(view.gauges.week.shade.shadowOpacity == Float(Metrics.Gauge.faceDepth(dark: plate.isDark).shade.alpha))
        #expect(ink(view.gauges.week.label) == plate.tokens[.textFaint])
        view.usageButton.setHovered(true)
        #expect(view.gauges.week.face.fillColor == plate.tokens[.rowHover], "under the pointer the faces step as a row does")
        #expect(ink(view.gauges.week.label) == plate.tokens[.textDim], "faint text never sits on rowHover (15.1)")
        view.usageButton.setHovered(false)
        #expect(view.gauges.week.face.fillColor == plate.tokens[.surface] && ink(view.gauges.week.label) == plate.tokens[.textFaint])
    }

    @Test func aCardTooNarrowForTwoDialsLeavesThemOut() {
        let view = PliUI.SidebarView(frame: NSRect(x: 0, y: 0, width: 160, height: 900))
        view.showUsage(.waiting)
        view.layoutSubtreeIfNeeded()
        #expect(view.gaugesRect == nil && view.gauges.isHidden)
    }
}

/// Grown dials (SPEC 11.12): at double size every stroke, numeral and label doubles, so the dial is the same object.
@MainActor @Suite struct GaugeGrowthTests {
    @Test func aDoubledDialDoublesItsStrokesAndType() {
        let dial = GaugeDial(title: "Week")
        let face = GaugeDial.Face.value(.init(used: 0.5, elapsed: 0.5))
        dial.draw(face, diameter: 168, tokens: Appearance.graphite.tokens, type: .standard, scale: 2)
        #expect(dial.major.lineWidth == Metrics.Gauge.majorWeight * 2 && dial.band.lineWidth == Metrics.Gauge.bandWeight * 2)
        #expect(dial.numeral.face?.pointSize == Fonts.gaugeNumeral.pointSize * 2)
        #expect(dial.label.face?.pointSize == Fonts.gaugeLabel.pointSize * 2)
        dial.draw(face, diameter: 84, tokens: Appearance.graphite.tokens, type: .standard, scale: 2)
        #expect(dial.major.lineWidth == Metrics.Gauge.majorWeight && dial.numeral.face?.pointSize == Fonts.gaugeNumeral.pointSize)
    }
}

/// Dials a room defines (SPEC 11.12): their titles, a numeral in place of the percentage, and whether they ask again on
/// a slow period.
@MainActor @Suite struct RoomDialsTests {
    @Test func theClaudeRoomsReadWeekAndFable() {
        #expect(RoomSpec.work.dials.titles == ("Week", "Fable") as (String, String))
        #expect(RoomSpec.personal.dials.period == .seconds(900))
    }

    @Test func aDialDrawsItsRoomsTitles() {
        let gauges = UsageGauges()
        gauges.titles = ("Month", "Today")
        #expect(gauges.week.title == "Month" && gauges.fable.title == "Today")
    }

    @Test func aWindowsNumeralReplacesThePercentage() {
        let dial = GaugeDial(title: "Month")
        let type = GaugeType.standard
        dial.draw(.value(.init(used: 0.25, elapsed: 0.5, numeral: "$12.40")), diameter: 84, tokens: Appearance.graphite.tokens, type: type, scale: 2)
        #expect(dial.numeral.string as? String == "$12.40")
        dial.draw(.value(.init(used: 0.25, elapsed: 0.5)), diameter: 84, tokens: Appearance.graphite.tokens, type: type, scale: 2)
        #expect(dial.numeral.string as? String == "25%")
    }

    @Test func aNumeralWiderThanTheDialShrinksToFit() {
        let type = GaugeType.standard
        let dial = GaugeDial(title: "Month")
        dial.draw(.value(.init(used: 0.25, elapsed: 0.5, numeral: "$12.40")), diameter: 84, tokens: Appearance.graphite.tokens, type: type, scale: 2)
        #expect(dial.numeral.fontSize < Fonts.gaugeNumeral.pointSize, "six characters would run into the arc")
        #expect(dial.numeral.frame.width >= 0)
        dial.draw(.value(.init(used: 1, elapsed: 0.5)), diameter: 84, tokens: Appearance.graphite.tokens, type: type, scale: 2)
        #expect(dial.numeral.fontSize == Fonts.gaugeNumeral.pointSize, "a percentage keeps its size")
    }

    @Test func aRoomWithNoPeriodNeverTicks() async {
        let monitor = UsageMonitor(fetch: { .unavailable }, period: nil)
        monitor.start()
        #expect(!monitor.isTicking)
        let ticking = UsageMonitor(fetch: { .unavailable }, period: .seconds(900))
        ticking.start()
        #expect(ticking.isTicking)
        ticking.stop()
    }

    private func settle(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func aRoomWithNoPeriodAsksOnlyWhenShown() async {
        let counter = UsageGaugeTests.Counter()
        let monitor = UsageMonitor(fetch: { counter.bump(); return .unavailable }, spacing: .zero, period: nil)
        monitor.start()
        try? await Task.sleep(for: .milliseconds(60))
        #expect(counter.count == 0, "a room with no period never asks while it is out of sight")
        monitor.shown()
        await settle { counter.count == 1 }
        #expect(counter.count == 1)
    }

    @Test func aRoomWithAPeriodLeavesShowingToItsPeriod() async {
        let counter = UsageGaugeTests.Counter()
        let monitor = UsageMonitor(fetch: { counter.bump(); return .unavailable }, spacing: .zero, period: .seconds(900))
        monitor.start()
        await settle { counter.count == 1 && monitor.state == .none }
        monitor.shown()
        try? await Task.sleep(for: .milliseconds(60))
        #expect(counter.count == 1, "showing a room with a period asks nothing new")
        monitor.stop()
    }
}

@MainActor @Suite struct ClaudeModelsTests {
    @Test func theModelsTabListsOnlyClaudeModels() throws {
        let file = UsageCardTests.statsFile.replacingOccurrences(
            of: #""claude-opus-5-5":300"#, with: #""claude-opus-5-5":300,"vendor/model-2":900"#)
        #expect(file != UsageCardTests.statsFile)
        let stats = try #require(UsageStats.parse(Data(file.utf8), calendar: UsageCardTests.calendar))
        #expect(stats.models.allSatisfy { $0.id.hasPrefix("claude-") } && stats.models.count == 3)
    }

    @Test func aClaudeModelNamedThroughAnotherProviderStillCounts() throws {
        let file = UsageCardTests.statsFile.replacingOccurrences(
            of: #""claude-opus-5-5":300"#, with: #""claude-opus-5-5":300,"us.anthropic.claude-sonnet-5-5":900"#)
        let stats = try #require(UsageStats.parse(Data(file.utf8), calendar: UsageCardTests.calendar))
        #expect(stats.models.map(\.id).contains("us.anthropic.claude-sonnet-5-5"))
    }
}
