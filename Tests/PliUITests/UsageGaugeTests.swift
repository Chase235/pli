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

    @Test func aRefusalHoldsTheNextAskForTheBackoff() async {
        let counter = Counter()
        let monitor = UsageMonitor(
            fetch: { counter.bump(); return .failed }, spacing: .zero, backoff: .milliseconds(800), longestBackoff: .seconds(2))
        monitor.refresh()
        await waitFor { counter.count == 1 && monitor.state == .none }
        monitor.refresh()
        monitor.refresh()
        try? await Task.sleep(for: .milliseconds(60))
        #expect(counter.count == 1, "a reply inside the backoff does not ask")
        await waitFor { counter.count == 2 }
        #expect(counter.count == 2, "the asks held by the backoff run once, after it")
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
        let twelve = UsageGauges.resetText(date, locale: Locale(identifier: "en_US"), timeZone: york)
        #expect(twelve.hasPrefix("resets Sun 4:59") && twelve.hasSuffix("PM"))
        #expect(UsageGauges.resetText(date, locale: Locale(identifier: "en_GB"), timeZone: york) == "resets Sun 16:59")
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

    @Test func aWarningDialTakesTheLimitColor() {
        let gauges = UsageGauges()
        let type = GaugeType(numeral: Fonts.gaugeNumeral, label: Fonts.label, kern: Fonts.labelKern)
        let tokens = Appearance.graphite.tokens
        gauges.draw(SidebarCapture.usageState(.ahead), now: SidebarCapture.usageNow, width: 260, tokens: tokens, type: type, scale: 2)
        #expect(gauges.week.fill.strokeColor == tokens[.limit])
        #expect(gauges.fable.fill.strokeColor == tokens[.text])
        #expect(!gauges.week.pace.isHidden && !gauges.reset.isHidden)
        gauges.draw(.none, now: SidebarCapture.usageNow, width: 260, tokens: tokens, type: type, scale: 2)
        #expect(gauges.week.fill.isHidden && gauges.reset.isHidden && !gauges.week.numeral.isHidden)
    }

    @Test func theUpdatedLineSitsUnderTheResetLineWhileThereIsAReading() {
        let gauges = UsageGauges()
        let type = GaugeType(numeral: Fonts.gaugeNumeral, label: Fonts.label, kern: Fonts.labelKern)
        let tokens = Appearance.graphite.tokens
        let now = SidebarCapture.usageNow
        let rest = SidebarCapture.usageState(.rest)
        gauges.draw(rest, readAt: now.addingTimeInterval(-600), now: now, width: 260, tokens: tokens, type: type, scale: 2)
        #expect(!gauges.updated.isHidden && !gauges.reset.isHidden)
        #expect(gauges.updated.frame.minY - gauges.reset.frame.minY == Metrics.Gauge.lineGap)
        #expect(gauges.updated.text?.hasPrefix("updated ") == true)
        gauges.draw(rest, readAt: nil, now: now, width: 260, tokens: tokens, type: type, scale: 2)
        #expect(gauges.updated.isHidden, "no time, no line")
        gauges.draw(.none, readAt: now, now: now, width: 260, tokens: tokens, type: type, scale: 2)
        #expect(gauges.updated.isHidden, "a login with no reading shows no time")
    }

    @Test func theUpdatedTimeNamesItsDayOnlyOnAnEarlierDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let locale = Locale(identifier: "en_US")
        let read = Date(timeIntervalSince1970: 1_796_503_193)
        #expect(UsageGauges.updatedText(read, now: read.addingTimeInterval(60), locale: locale, calendar: calendar) == "updated 3:39\u{202F}PM")
        let tomorrow = read.addingTimeInterval(86_400)
        #expect(UsageGauges.updatedText(read, now: tomorrow, locale: locale, calendar: calendar) == "updated Dec 5 3:39\u{202F}PM")
    }

    @Test func aNarrowCardDropsTheMinorTicks() {
        let gauges = UsageGauges()
        let type = GaugeType(numeral: Fonts.gaugeNumeral, label: Fonts.label, kern: Fonts.labelKern)
        gauges.draw(.waiting, now: .now, width: 260, tokens: Appearance.day.tokens, type: type, scale: 2)
        #expect(!gauges.week.minor.isHidden)
        gauges.draw(.waiting, now: .now, width: 200, tokens: Appearance.day.tokens, type: type, scale: 2)
        #expect(gauges.week.minor.isHidden)
        #expect(gauges.fable.frame.maxX == 200 - Metrics.Sidebar.padding)
    }

    // MARK: The sidebar

    @Test func theBandSitsAboveThePlateAndTheListStopsAboveIt() throws {
        let view = PliUI.SidebarView(frame: NSRect(x: 0, y: 0, width: 260, height: 900))
        view.layoutSubtreeIfNeeded()
        let before = view.listArea
        #expect(view.gaugesRect == nil, "no gauges until the app hands in a state")
        view.showUsage(.waiting)
        view.layoutSubtreeIfNeeded()
        let band = try #require(view.gaugesRect)
        #expect(band.maxY == view.plateRect.minY - Metrics.Wordmark.clearance)
        #expect(view.listArea.maxY == band.minY - Metrics.Wordmark.clearance)
        #expect(before.height - view.listArea.height == band.height + Metrics.Wordmark.clearance)
        #expect(!view.gauges.isHidden && view.gauges.frame == band)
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
        let type = GaugeType(numeral: Fonts.gaugeNumeral, label: Fonts.label, kern: Fonts.labelKern)
        let face = GaugeDial.Face.value(.init(used: 0.5, elapsed: 0.5))
        dial.draw(face, diameter: 184, tokens: Appearance.graphite.tokens, type: type, scale: 2)
        #expect(dial.fill.lineWidth == Metrics.Gauge.fillWeight * 2)
        #expect(dial.major.lineWidth == Metrics.Gauge.majorWeight * 2)
        #expect(dial.numeral.face?.pointSize == Fonts.gaugeNumeral.pointSize * 2)
        #expect(dial.label.face?.pointSize == Fonts.label.pointSize * 2)
        dial.draw(face, diameter: 92, tokens: Appearance.graphite.tokens, type: type, scale: 2)
        #expect(dial.fill.lineWidth == Metrics.Gauge.fillWeight && dial.numeral.face?.pointSize == Fonts.gaugeNumeral.pointSize)
    }
}
