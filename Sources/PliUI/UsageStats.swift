import Foundation

/// What Claude Code records about a login's own work, in its stats cache file in the config folder (SPEC 11.14).
/// Claude Code computes it through the day before, never today, and pli only reads it.
struct UsageStats: Sendable, Equatable {
    struct Day: Sendable, Equatable {
        var messages = 0
        var sessions = 0
        var toolCalls = 0
    }

    struct Totals: Sendable, Equatable {
        var sessions = 0
        var messages = 0
        var toolCalls = 0
        var activeDays = 0
    }

    /// Tokens count cached context, so a model's count runs to billions; the share between models is what reads.
    struct Model: Sendable, Equatable {
        var id: String
        var recent: Int
        var allTime: Int
    }

    var through: Date
    var days: [Date: Day]
    var totalSessions: Int
    var totalMessages: Int
    var hours: [Int: Int]
    var models: [Model]

    static let fileName = "stats-cache.json"
    static let recentDays = 30

    /// The stats in a config folder, or nil when Claude Code has written none there or wrote what this build cannot read.
    static func load(configFolder: String, calendar: Calendar = .autoupdatingCurrent) -> UsageStats? {
        let url = URL(filePath: configFolder).appending(path: fileName)
        return (try? Data(contentsOf: url)).flatMap { parse($0, calendar: calendar) }
    }

    static func parse(_ data: Data, calendar: Calendar) -> UsageStats? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let through = day(object["lastComputedDate"], calendar)
        else { return nil }
        var days: [Date: Day] = [:]
        for entry in object["dailyActivity"] as? [[String: Any]] ?? [] {
            guard let date = day(entry["date"], calendar) else { continue }
            days[date] = Day(
                messages: entry["messageCount"] as? Int ?? 0, sessions: entry["sessionCount"] as? Int ?? 0,
                toolCalls: entry["toolCallCount"] as? Int ?? 0)
        }
        let recentStart = calendar.date(byAdding: .day, value: 1 - recentDays, to: through) ?? through
        var recent: [String: Int] = [:]
        var allTime: [String: Int] = [:]
        for entry in object["dailyModelTokens"] as? [[String: Any]] ?? [] {
            guard let date = day(entry["date"], calendar), let tokens = entry["tokensByModel"] as? [String: Int] else { continue }
            for (model, count) in tokens {
                allTime[model, default: 0] += count
                if date >= recentStart, date <= through { recent[model, default: 0] += count }
            }
        }
        // A room on another provider can share a Claude login's folder, and its models are not Claude Code's to count.
        // A Claude model reached through a cloud provider carries that provider's prefix, so the name is found anywhere.
        let models = allTime.filter { $0.key.lowercased().contains("claude") }.map { Model(id: $0.key, recent: recent[$0.key] ?? 0, allTime: $0.value) }
            .sorted { ($0.recent, $0.allTime, $1.id) > ($1.recent, $1.allTime, $0.id) }
        var hours: [Int: Int] = [:]
        for (hour, count) in object["hourCounts"] as? [String: Int] ?? [:] {
            if let hour = Int(hour) { hours[hour] = count }
        }
        return UsageStats(
            through: through, days: days, totalSessions: object["totalSessions"] as? Int ?? days.values.reduce(0) { $0 + $1.sessions },
            totalMessages: object["totalMessages"] as? Int ?? days.values.reduce(0) { $0 + $1.messages }, hours: hours, models: models)
    }

    private static func day(_ value: Any?, _ calendar: Calendar) -> Date? {
        guard let text = value as? String else { return nil }
        let parts = text.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    func totals(lastDays count: Int, calendar: Calendar) -> Totals {
        let start = calendar.date(byAdding: .day, value: 1 - count, to: through) ?? through
        return Self.sum(days.filter { $0.key >= start && $0.key <= through }.values)
    }

    /// Every day on record, with the file's own session and message counts, which reach back before its daily list.
    var allTime: Totals {
        var totals = Self.sum(days.values)
        totals.sessions = max(totals.sessions, totalSessions)
        totals.messages = max(totals.messages, totalMessages)
        return totals
    }

    private static func sum(_ days: some Sequence<Day>) -> Totals {
        days.reduce(into: Totals()) { totals, day in
            totals.sessions += day.sessions
            totals.messages += day.messages
            totals.toolCalls += day.toolCalls
            if day.sessions > 0 || day.messages > 0 { totals.activeDays += 1 }
        }
    }

    func isActive(_ date: Date) -> Bool {
        guard let day = days[date] else { return false }
        return day.sessions > 0 || day.messages > 0
    }

    /// The run of active days that ends on the last computed day, or on the day before it when that one was quiet.
    func currentStreak(calendar: Calendar) -> Int {
        var date = isActive(through) ? through : calendar.date(byAdding: .day, value: -1, to: through) ?? through
        var count = 0
        while isActive(date) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: date) else { break }
            date = previous
        }
        return count
    }

    func longestStreak(calendar: Calendar) -> Int {
        var longest = 0
        for date in days.keys where isActive(date) {
            guard let previous = calendar.date(byAdding: .day, value: -1, to: date), !isActive(previous) else { continue }
            var run = 0
            var next: Date? = date
            while let current = next, isActive(current) {
                run += 1
                next = calendar.date(byAdding: .day, value: 1, to: current)
            }
            longest = max(longest, run)
        }
        return longest
    }

    var busiestDay: (date: Date, messages: Int)? {
        days.filter { $0.value.messages > 0 }.max { ($0.value.messages, $1.key) < ($1.value.messages, $0.key) }
            .map { ($0.key, $0.value.messages) }
    }

    var peakHour: Int? {
        hours.filter { $0.value > 0 }.max { ($0.value, $1.key) < ($1.value, $0.key) }?.key
    }

    /// The models used in the last 30 days, busiest first, each with its share of those days' tokens.
    var recentShares: [(model: Model, share: Double)] {
        let total = models.reduce(0) { $0 + $1.recent }
        guard total > 0 else { return [] }
        return models.filter { $0.recent > 0 }.map { ($0, Double($0.recent) / Double(total)) }
    }

    /// "claude-opus-5-5" reads "Opus 5.5", and a dated id such as "claude-haiku-4-5-20251001" drops its date.
    static func modelName(_ id: String) -> String {
        var parts = id.split(separator: "-").map(String.init)
        if parts.first == "claude" { parts.removeFirst() }
        if let last = parts.last, last.count == 8, Int(last) != nil { parts.removeLast() }
        guard let family = parts.first else { return id }
        let version = parts.dropFirst().filter { Int($0) != nil }
        let name = family.prefix(1).uppercased() + family.dropFirst()
        return version.isEmpty ? name : name + " " + version.joined(separator: ".")
    }
}
