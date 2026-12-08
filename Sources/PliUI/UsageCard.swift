import CoreGraphics
import Foundation
import PliDesign
import PliState

enum UsageTab: Int, CaseIterable, Hashable {
    case usage, stats, models

    var title: String {
        switch self {
        case .usage: "Usage"
        case .stats: "Stats"
        case .models: "Models"
        }
    }
}

/// What a room's usage card shows (SPEC 11.14): its tabs, its limit rows, and a heading for the reading's breakdown,
/// which takes the extra-usage line's place.
struct UsageCardSpec: Equatable, Sendable {
    enum Window: Sendable {
        case session, week, fable

        func of(_ reading: UsageReading) -> UsageReading.Window? {
            switch self {
            case .session: reading.session
            case .week: reading.week
            case .fable: reading.fable
            }
        }
    }

    struct Row: Equatable, Sendable {
        let name: String
        let window: Window
        let absent: String
    }

    let tabs: [UsageTab]
    let rows: [Row]
    let breakdown: String?

    static let claude = UsageCardSpec(
        tabs: UsageTab.allCases,
        rows: [
            Row(name: "Current session", window: .session, absent: "No session limit"),
            Row(name: "All models this week", window: .week, absent: UsageCardText.missing),
            Row(name: "Fable this week", window: .fable, absent: UsageCardText.missing),
        ],
        breakdown: nil)

    /// The card of the room it opens for.
    @MainActor static func of(_ room: Room) -> UsageCardSpec { RoomCatalog.spec(room)?.dials.card ?? .claude }
}

enum UsageCardControl: Hashable {
    case tab(UsageTab)
    case done
}

/// Everything the usage card draws, apart from where it sits.
struct UsageCardDrawing: Equatable {
    var palette: Appearance = .graphite
    var room: Room = .personal
    /// The owner's name for the room, when he gave one (SPEC 11.13).
    var roomName: String?
    var tab: UsageTab = .usage
    var state: UsageMonitor.State = .waiting
    var readAt: Date?
    var stats: UsageStats?
    var now = Date()
    var focused: UsageCardControl?
    var showsFocus = false
    var scale: CGFloat = 2
}

/// The card's words and numbers (SPEC 11.14), in the owner's clock and his Mac's number style.
enum UsageCardText {
    struct Limit: Equatable {
        var name: String
        var value: String
        var detail: String
        var used: Double?
        var elapsed: Double?
        var hasBar = true
    }

    static let missing = "No reading"

    static func plan(_ type: String?) -> String? {
        guard let type, let first = type.first else { return nil }
        return first.uppercased() + type.dropFirst() + " plan"
    }

    /// When the reading was taken, in the owner's clock, with its day when it was not taken today, for the card's foot.
    static func updatedText(
        _ date: Date, now: Date, locale: Locale = .autoupdatingCurrent, calendar: Calendar = .autoupdatingCurrent
    ) -> String {
        let time = UsageCardText.time(date, locale: locale, calendar: calendar)
        guard !calendar.isDate(date, inSameDayAs: now) else { return "updated " + time }
        return "updated " + UsageCardText.day(date, locale: locale, calendar: calendar) + " " + time
    }

    /// The `j` skeleton keeps the owner's clock: "Sat 4:59 PM" on a 12-hour Mac, "Sat 16:59" on a 24-hour one.
    static func resetText(
        _ date: Date, showsDay: Bool = true, showsDate: Bool = false, locale: Locale = .autoupdatingCurrent,
        timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate(!showsDay ? "jmm" : showsDate ? "MMMdjmm" : "EEEjmm")
        return "resets " + formatter.string(from: date)
    }

    static func foot(_ drawing: UsageCardDrawing, calendar: Calendar = .autoupdatingCurrent, locale: Locale = .autoupdatingCurrent) -> String {
        var parts: [String] = []
        if case .reading(let reading) = drawing.state, let plan = plan(reading.plan) { parts.append(plan) }
        if drawing.tab == .usage {
            parts.append(drawing.readAt.map { updatedText($0, now: drawing.now, locale: locale, calendar: calendar) } ?? "not updated yet")
        } else if let stats = drawing.stats {
            parts.append("through " + day(stats.through, locale: locale, calendar: calendar))
        }
        return parts.joined(separator: " · ")
    }

    static func limits(
        _ state: UsageMonitor.State, now: Date, locale: Locale = .autoupdatingCurrent, timeZone: TimeZone = .autoupdatingCurrent,
        rows: [UsageCardSpec.Row] = UsageCardSpec.claude.rows
    ) -> [Limit] {
        guard case .reading(let reading) = state else {
            let value = state == .none ? missing : ""
            return rows.map { Limit(name: $0.name, value: value, detail: "") }
        }
        return rows.map { row in
            guard let window = row.window.of(reading) else {
                return Limit(name: row.name, value: row.absent, detail: "", hasBar: row.absent == missing)
            }
            // A window longer than a week names its date, and a daily one its time; a week's keeps its weekday.
            let daily = reading.resetsDaily && row.window == .fable
            let reset = resetText(
                window.resetsAt, showsDay: !daily, showsDate: window.length > UsageReading.window, locale: locale, timeZone: timeZone)
            return Limit(
                name: row.name, value: window.caption ?? "\(Int((window.used * 100).rounded()))% used",
                detail: reset.prefix(1).uppercased() + reset.dropFirst(), used: window.used, elapsed: window.elapsed(at: now))
        }
    }

    /// The reading's three largest parts, each named by the last part of its id.
    static func breakdown(_ state: UsageMonitor.State) -> String {
        switch state {
        case .waiting: return ""
        case .none: return missing
        case .reading(let reading):
            guard !reading.breakdown.isEmpty else { return "Nothing yet" }
            return reading.breakdown.prefix(3).map { share in
                (share.name.split(separator: "/").last.map(String.init) ?? share.name) + " " + share.value
            }.joined(separator: " · ")
        }
    }

    /// Nil hides the section: a reading that says nothing about extra usage has nothing to show there.
    static func extra(_ state: UsageMonitor.State, locale: Locale = .autoupdatingCurrent) -> String? {
        switch state {
        case .waiting: return ""
        case .none: return missing
        case .reading(let reading):
            guard let extra = reading.extra else { return nil }
            guard extra.enabled else { return extra.reason == "out_of_credits" ? "Off, out of credits" : "Off" }
            let money = { (minor: Int) in self.money(minor, currency: extra.currency, exponent: extra.exponent, locale: locale) }
            switch (extra.used, extra.limit) {
            case (let used?, let limit?): return "\(money(used)) of \(money(limit)) used"
            case (let used?, nil): return "\(money(used)) used"
            default: return "On"
            }
        }
    }

    static func money(_ minor: Int, currency: String, exponent: Int, locale: Locale) -> String {
        let amount = Decimal(minor) / pow(Decimal(10), exponent)
        return amount.formatted(.currency(code: currency).locale(locale))
    }

    static func count(_ value: Int, locale: Locale = .autoupdatingCurrent) -> String {
        value.formatted(.number.locale(locale))
    }

    static func days(_ value: Int) -> String { value == 1 ? "1 day" : "\(value) days" }

    /// 17,543,000,000 reads "17.5B", one decimal under 100 and none above.
    static func tokens(_ value: Int) -> String {
        let steps: [(Double, String)] = [(1e12, "T"), (1e9, "B"), (1e6, "M"), (1e3, "K")]
        let number = Double(value)
        guard let (size, suffix) = steps.first(where: { number >= $0.0 }) else { return "\(value)" }
        let scaled = number / size
        let text = scaled < 99.95 ? String(format: "%.1f", scaled) : String(format: "%.0f", scaled)
        return (text.hasSuffix(".0") ? String(text.dropLast(2)) : text) + suffix
    }

    static func percent(_ share: Double) -> String {
        share > 0 && share < 0.005 ? "<1%" : "\(Int((share * 100).rounded()))%"
    }

    static func time(_ date: Date, locale: Locale, calendar: Calendar) -> String {
        formatted(date, "jmm", locale: locale, calendar: calendar)
    }

    static func day(_ date: Date, locale: Locale, calendar: Calendar) -> String {
        formatted(date, "MMMd", locale: locale, calendar: calendar)
    }

    static func hour(_ hour: Int, locale: Locale, calendar: Calendar) -> String {
        let date = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: hour)) ?? Date()
        return formatted(date, "j", locale: locale, calendar: calendar)
    }

    private static func formatted(_ date: Date, _ template: String, locale: Locale, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }
}

/// Where each part of the usage card sits, in points with the origin at its top left, per SPEC 11.14. Every tab
/// shares the tallest tab's height, so the card holds still while the tabs change.
struct UsageCardGeometry: Equatable {
    typealias Metric = Metrics.UsageCard

    var size: CGSize { CGSize(width: Metric.width, height: foot.maxY + Metric.padding) }

    var minimumHost: CGSize {
        let margin = Metrics.Settings.windowMargin
        return CGSize(width: size.width + 2 * margin, height: size.height + 2 * margin)
    }

    var left: CGFloat { Metric.padding }
    var content: CGFloat { Metric.contentWidth }

    var title: CGRect {
        CGRect(x: left, y: Metric.padding, width: content - Metric.tabsWidth - Metric.labelGap, height: Metric.titleLine)
    }

    var tabs: CGRect {
        let height = Metrics.ViewSwitch.height
        return CGRect(x: left + content - Metric.tabsWidth, y: title.midY - height / 2, width: Metric.tabsWidth, height: height)
    }

    func tab(_ tab: UsageTab) -> CGRect { SettingsGeometry.segment(tab.rawValue, of: UsageTab.allCases.count, in: tabs) }

    var top: CGFloat { title.maxY + Metric.titleGap }

    static var limitHeight: CGFloat { Metric.nameLine + Metric.detailGap + Metric.detailLine + Metric.barGap + Metric.bar }

    func limit(_ index: Int, from start: CGFloat? = nil) -> CGRect {
        CGRect(
            x: left, y: (start ?? top) + CGFloat(index) * (Self.limitHeight + Metric.rowGap), width: content, height: Self.limitHeight)
    }

    var extraLabel: CGRect { CGRect(x: left, y: limit(2).maxY + Metric.sectionGap, width: content, height: Metric.labelLine) }
    var extraValue: CGRect { CGRect(x: left, y: extraLabel.maxY + Metric.labelGap, width: content, height: Metric.nameLine) }

    var activityLabel: CGRect { CGRect(x: left, y: top, width: content, height: Metric.labelLine) }
    var columns: Int { Int((content + Metric.cellGap) / (Metric.cell + Metric.cellGap)) }
    var grid: CGRect {
        let pitch = Metric.cell + Metric.cellGap
        return CGRect(
            x: left, y: activityLabel.maxY + Metric.labelGap, width: CGFloat(columns) * pitch - Metric.cellGap, height: 7 * pitch - Metric.cellGap)
    }

    func cell(column: Int, row: Int) -> CGRect {
        let pitch = Metric.cell + Metric.cellGap
        return CGRect(x: grid.minX + CGFloat(column) * pitch, y: grid.minY + CGFloat(row) * pitch, width: Metric.cell, height: Metric.cell)
    }

    var dates: CGRect { CGRect(x: left, y: grid.maxY + Metric.datesGap, width: grid.width, height: Metric.detailLine) }
    func tableRow(_ index: Int) -> CGRect {
        CGRect(x: left, y: dates.maxY + Metric.sectionGap + CGFloat(index) * Metric.tableRow, width: content, height: Metric.tableRow)
    }

    func factRow(_ index: Int) -> CGRect {
        CGRect(x: left, y: tableRow(4).maxY + Metric.factsGap + CGFloat(index) * Metric.tableRow, width: content, height: Metric.tableRow)
    }

    /// The two number columns of the figures table, right-aligned at their edges.
    func column(_ index: Int, in row: CGRect) -> CGRect {
        CGRect(x: row.maxX - CGFloat(2 - index) * Metric.tableColumn, y: row.minY, width: Metric.tableColumn, height: row.height)
    }

    var modelsLabel: CGRect { activityLabel }
    func model(_ index: Int) -> CGRect { limit(index, from: modelsLabel.maxY + Metric.labelGap) }
    /// The note sits under the last model listed, so it moves up when fewer than five list.
    func modelsNote(after count: Int) -> CGRect {
        CGRect(x: left, y: model(max(count, 1) - 1).maxY + Metric.rowGap, width: content, height: Metric.detailLine)
    }

    var bodyBottom: CGFloat { max(extraValue.maxY, factRow(3).maxY, modelsNote(after: Metric.models).maxY) }

    var foot: CGRect {
        CGRect(x: left, y: bodyBottom + Metric.sectionGap, width: content, height: Metrics.Settings.doneSize.height)
    }

    var done: CGRect {
        let size = Metrics.Settings.doneSize
        return CGRect(x: foot.maxX - size.width, y: foot.minY, width: size.width, height: size.height)
    }

    var footNote: CGRect { CGRect(x: left, y: foot.minY, width: done.minX - left - Metric.padding, height: foot.height) }

    func rect(of control: UsageCardControl) -> CGRect {
        switch control {
        case .tab(let tab): self.tab(tab)
        case .done: done
        }
    }

    func control(at point: CGPoint) -> UsageCardControl? {
        (UsageTab.allCases.map(UsageCardControl.tab) + [.done]).first { rect(of: $0).contains(point) }
    }
}

/// The activity grid's days: weeks as columns ending on the week of the last computed day, each day a level from 0,
/// quiet, to 4, the busiest quarter of the active days shown.
struct UsageHeat: Equatable {
    var first: Date
    var cells: [[Int?]]

    init(stats: UsageStats, columns: Int, calendar: Calendar) {
        let lastWeek = calendar.dateInterval(of: .weekOfYear, for: stats.through)?.start ?? stats.through
        let first = calendar.date(byAdding: .day, value: -7 * (columns - 1), to: lastWeek) ?? lastWeek
        self.first = first
        var dates: [[Date?]] = []
        for column in 0..<columns {
            dates.append((0..<7).map { row in
                let date = calendar.date(byAdding: .day, value: column * 7 + row, to: first)
                return date.flatMap { $0 <= stats.through ? $0 : nil }
            })
        }
        let counts = dates.joined().compactMap { $0 }.compactMap { stats.days[$0]?.messages }.filter { $0 > 0 }.sorted()
        let edges = counts.isEmpty ? [] : [1, 2, 3].map { counts[min(counts.count - 1, counts.count * $0 / 4)] }
        cells = dates.map { column in
            column.map { date in
                guard let date else { return nil }
                let messages = stats.days[date]?.messages ?? 0
                guard messages > 0 else { return 0 }
                return 1 + edges.filter { messages > $0 }.count
            }
        }
    }
}
