import AppKit
import Foundation
import PliState
@testable import PliUI
import Testing

/// Each room gives its usage card the tabs, limit rows and closing line it shows, as SPEC 11.14 sets out. Work and
/// Personal keep the card as it was.
@MainActor @Suite(.serialized) struct UsageCardSpecTests {
    static let spend = UsageCardSpec(
        tabs: [.usage],
        rows: [
            UsageCardSpec.Row(name: "This month", window: .week, absent: UsageCardText.missing),
            UsageCardSpec.Row(name: "Today", window: .fable, absent: UsageCardText.missing),
        ],
        breakdown: "This month by model")

    @Test func theClaudeCardKeepsItsThreeLimits() {
        #expect(UsageCardText.limits(.none, now: .now).map(\.name) == ["Current session", "All models this week", "Fable this week"])
        #expect(RoomSpec.personal.dials.card == .claude && UsageCardSpec.claude.tabs == UsageTab.allCases)
    }

    @Test func aRoomsCardNamesItsOwnRowsAndACaptionReplacesThePercentage() {
        var reading = UsageReading()
        reading.week = UsageReading.Window(used: 0.25, resetsAt: .now.addingTimeInterval(3600), caption: "$12.40 of $50.00")
        let limits = UsageCardText.limits(.reading(reading), now: .now, rows: Self.spend.rows)
        #expect(limits.map(\.name) == ["This month", "Today"])
        #expect(limits[0].value == "$12.40 of $50.00")
        #expect(limits[1].value == UsageCardText.missing)
    }

    @Test func aLongWindowReadsItsDateAndADailyOneItsTime() {
        let now = ISO8601DateFormatter().date(from: "2026-12-07T18:00:00Z")!
        var reading = UsageReading()
        reading.week = UsageReading.Window(
            used: 0.2, resetsAt: ISO8601DateFormatter().date(from: "2027-01-01T00:00:00Z")!, length: 31 * 86400)
        reading.fable = UsageReading.Window(used: 0.2, resetsAt: ISO8601DateFormatter().date(from: "2026-12-08T00:00:00Z")!, length: 86400)
        reading.resetsDaily = true
        let limits = UsageCardText.limits(
            .reading(reading), now: now, locale: Locale(identifier: "en_US"), timeZone: TimeZone(identifier: "America/New_York")!,
            rows: Self.spend.rows)
        #expect(limits[0].detail.replacingOccurrences(of: "\u{202F}", with: " ") == "Resets Dec 31 at 7:00 PM")
        #expect(limits[1].detail.replacingOccurrences(of: "\u{202F}", with: " ") == "Resets 7:00 PM")
    }

    @Test func aBreakdownReadsItsThreeLargestParts() {
        var reading = UsageReading()
        reading.breakdown = [
            .init(name: "vendor/model-a", value: "$6.00", amount: 6), .init(name: "vendor/model-b", value: "$2.00", amount: 2),
            .init(name: "model-c", value: "$1.00", amount: 1), .init(name: "vendor/model-d", value: "$0.50", amount: 0.5),
        ]
        #expect(UsageCardText.breakdown(.reading(reading)) == "model-a $6.00 · model-b $2.00 · model-c $1.00")
        #expect(UsageCardText.breakdown(.reading(UsageReading())) == "Nothing yet")
        #expect(UsageCardText.breakdown(.none) == UsageCardText.missing)
    }

    @Test func aCardWithOneTabShowsNoTabsAndKeepsFocusOnDone() {
        RoomCatalog.install([
            .work, RoomSpec(room: .personal, name: "Personal", appearance: .graphite, dials: DialSpec(
                titles: ("Month", "Today"), fetch: { _ in { .unavailable } }, period: nil, card: Self.spend)),
        ])
        defer { RoomCatalog.install(RoomCatalog.publicRooms) }
        let rig = UsageCardTests.Rig()
        rig.presenter.open()
        #expect(rig.panel.drawing.focused == .done, "focus never starts on a tab the card does not show")
        rig.click(.tab(.models))
        #expect(rig.panel.drawing.tab == .usage, "a tab the card does not show takes no click")
        rig.key(48)
        #expect(rig.panel.drawing.focused == .done)
        rig.key(48)
        #expect(rig.panel.drawing.focused == .done, "with one tab, Tab has nowhere else to go")
        rig.key(123)
        #expect(rig.panel.drawing.tab == .usage)
    }
}
