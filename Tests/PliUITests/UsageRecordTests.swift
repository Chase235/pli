import Foundation
@testable import PliUI
import Testing

/// Claude Code's own last usage reading, kept in the login's global config file, per SPEC 11.12: what pli reads in
/// it, and when pli takes it in place of asking the usage endpoint.
@MainActor @Suite struct UsageRecordTests {
    static let fetched = Date(timeIntervalSince1970: 1_796_503_193.318)

    static let file = #"""
    {"numStartups":617,"cachedUsageUtilization":{"fetchedAtMs":1796503193318,"accountUuid":"a","utilization":{
      "five_hour":null,
      "seven_day":{"utilization":80,"utilization_precise":79.1,"resets_at":"2026-12-06T22:00:00.999601+00:00"},
      "extra_usage":{"is_enabled":false,"disabled_reason":null,"user_disabled":true},
      "limits":[
        {"kind":"weekly_all","percent":80,"percent_precise":79.1,"resets_at":"2026-12-06T22:00:00.999601+00:00","scope":null},
        {"kind":"weekly_scoped","percent":21,"percent_precise":20.7,"resets_at":"2026-12-06T21:59:59.999741+00:00",
         "scope":{"model":{"id":null,"display_name":"Fable"},"surface":null}}],
      "spend":{"used":{"amount_minor":0,"currency":"USD","exponent":2},"limit":null,"enabled":false,"disabled_reason":null}}}}
    """#

    static func record(now: Date = fetched) throws -> UsageRecord {
        try #require(UsageRecord.parse(Data(file.utf8), now: now))
    }

    @Test func readsTheWeekFableAndExtraUsageClaudeCodeKept() throws {
        let record = try Self.record()
        #expect(record.at == Self.fetched)
        #expect(abs((record.reading.week?.used ?? 0) - 0.791) < 1e-9)
        #expect(abs((record.reading.fable?.used ?? 0) - 0.207) < 1e-9, "Fable comes from the scoped weekly limit when no model_scoped list is kept")
        #expect(record.reading.session == nil)
        #expect(record.reading.extra == UsageReading.Extra(enabled: false, used: 0))
    }

    @Test func aWindowThatHasResetSinceIsLeftOut() throws {
        let after = Date(timeIntervalSince1970: 1_796_594_500)
        let record = try Self.record(now: after)
        #expect(record.reading.week == nil && record.reading.fable == nil)
    }

    @Test func aFileWithoutAKeptReadingHasNone() {
        #expect(UsageRecord.parse(Data(#"{"numStartups":1}"#.utf8), now: Self.fetched) == nil)
        #expect(UsageRecord.parse(Data("{\"cachedUsage".utf8), now: Self.fetched) == nil, "a file caught mid-write reads as none")
    }

    @Test func theDefaultLoginKeepsItsFileInHome() {
        #expect(UsageRecord.path(configDirectory: nil, home: "/Users/o") == "/Users/o/.claude.json")
        #expect(UsageRecord.path(configDirectory: "/Users/o/.claude-work", home: "/Users/o") == "/Users/o/.claude-work/.claude.json")
    }

    // MARK: Asking

    final class Asks: @unchecked Sendable {
        var count = 0
    }

    @Test func aFreshRecordAnswersWithoutAsking() async throws {
        let record = try Self.record()
        let asks = Asks()
        let answer = await ClaudeUsage.answer(record: record, now: Self.fetched.addingTimeInterval(120), fresh: 300) {
            asks.count += 1
            return .failed
        }
        #expect(answer == .recorded(record, refused: false))
        #expect(asks.count == 0)
    }

    @Test func aRefusedAskFallsBackOnAnOlderRecord() async throws {
        let record = try Self.record()
        let asks = Asks()
        let answer = await ClaudeUsage.answer(record: record, now: Self.fetched.addingTimeInterval(7200), fresh: 300) {
            asks.count += 1
            return .failed
        }
        #expect(answer == .recorded(record, refused: true))
        #expect(asks.count == 1)
        let live = UsageAnswer.reading(UsageReading(week: .init(used: 0.8, resetsAt: Self.fetched)))
        #expect(await ClaudeUsage.answer(record: record, now: Self.fetched.addingTimeInterval(7200), fresh: 300) { live } == live)
        #expect(await ClaudeUsage.answer(record: nil, now: Self.fetched, fresh: 300) { .failed } == .failed)
    }

    @Test func aRefusedRecordShowsAndHoldsAFreshOneShowsAndClears() throws {
        let record = try Self.record()
        let monitor = UsageMonitor(fetch: { .failed }, backoff: .seconds(900), longestBackoff: .seconds(3600))
        monitor.receive(.recorded(record, refused: true))
        #expect(monitor.state == .reading(record.reading))
        #expect(monitor.readAt == record.at, "the card's foot reads when Claude Code took the reading")
        #expect(monitor.backoff == .seconds(1800), "a refusal still holds the next ask")
        monitor.receive(.recorded(record, refused: false))
        #expect(monitor.backoff == .seconds(900))
    }

    @Test func theFootNamesTheDayOfAReadingFromAnEarlierDay() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let locale = Locale(identifier: "en_US")
        var drawing = UsageCardDrawing(readAt: Self.fetched, now: Self.fetched.addingTimeInterval(3600))
        #expect(UsageCardText.foot(drawing, calendar: calendar, locale: locale) == "updated 3:39\u{202F}PM")
        drawing.now = Self.fetched.addingTimeInterval(86_400)
        #expect(UsageCardText.foot(drawing, calendar: calendar, locale: locale) == "updated Dec 5 3:39\u{202F}PM")
    }
}
