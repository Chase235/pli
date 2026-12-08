import Foundation

/// One account's limits as Claude Code reports them (SPEC 11.12 and 11.14). `used` is a share, 1 at the limit.
struct UsageReading: Sendable, Equatable {
    struct Window: Sendable, Equatable {
        var used: Double
        var resetsAt: Date
        var length: TimeInterval = UsageReading.window
        /// What the dial shows in place of the percentage, such as a dollar amount.
        var numeral: String?
        /// What the usage card shows in place of "N% used", such as an amount of a budget.
        var caption: String?

        func elapsed(at now: Date) -> Double {
            min(max(1 - resetsAt.timeIntervalSince(now) / length, 0), 1)
        }
    }

    /// Extra usage, which pays past the plan's limits. Amounts are in the currency's minor unit.
    struct Extra: Sendable, Equatable {
        var enabled: Bool
        var reason: String?
        var used: Int?
        var limit: Int?
        var currency = "USD"
        var exponent = 2
    }

    static let window: TimeInterval = 7 * 24 * 60 * 60
    static let session: TimeInterval = 5 * 60 * 60

    var week: Window?
    var fable: Window?
    var session: Window?
    var plan: String?
    var extra: Extra?
    /// Whether the second window resets each day apart from the first, so the reset line names that reset by its time.
    var resetsDaily = false
    /// What the reading's total is made of, largest first, such as spend by model.
    var breakdown: [Share] = []

    struct Share: Sendable, Equatable {
        var name: String
        var value: String
        var amount: Double
    }

    var reset: Date? { week?.resetsAt ?? fable?.resetsAt }
}

enum UsageAnswer: Sendable, Equatable {
    case reading(UsageReading)
    /// Claude Code's own kept reading, taken in place of an ask, or after an ask the endpoint refused.
    case recorded(UsageRecord, refused: Bool)
    case unavailable
    case failed
}

/// The usage control request Claude Code answers over stream-json. Anthropic does not document it; it was checked
/// against Claude Code 2.1.337 on 2026-12-05.
enum UsageProtocol {
    static let requestID = "pli-usage"

    static let request = #"{"type":"control_request","request_id":"pli-usage","request":{"subtype":"get_usage","skip_behaviors":true}}"# + "\n"

    static func answer(line: Data) -> UsageAnswer? {
        guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              object["type"] as? String == "control_response",
              let response = object["response"] as? [String: Any],
              response["request_id"] as? String == requestID
        else { return nil }
        guard response["subtype"] as? String == "success", let body = response["response"] as? [String: Any] else { return .failed }
        if body["rate_limits_available"] as? Bool == false { return .unavailable }
        // An account with limits that sends none was refused by the usage endpoint, most often with a 429.
        guard let limits = body["rate_limits"] as? [String: Any] else { return .failed }
        return .reading(reading(limits, plan: body["subscription_type"] as? String))
    }

    /// The endpoint's limits, in the shape both Claude Code's answer and its kept reading carry. Fable's window is in
    /// `model_scoped` in the answer and only in `limits` in the kept reading.
    static func reading(_ limits: [String: Any], plan: String?) -> UsageReading {
        let scoped = limits["model_scoped"] as? [[String: Any]] ?? []
        let isFable = { (name: Any?) in (name as? String)?.caseInsensitiveCompare("Fable") == .orderedSame }
        var fable = window(scoped.first { isFable($0["display_name"]) })
        if fable == nil, let listed = limits["limits"] as? [[String: Any]] {
            let entry = listed.first { entry in
                let scope = entry["scope"] as? [String: Any]
                return entry["kind"] as? String == "weekly_scoped" && isFable((scope?["model"] as? [String: Any])?["display_name"])
            }
            fable = window(entry.map { ["utilization_precise": $0["percent_precise"] ?? $0["percent"] as Any, "resets_at": $0["resets_at"] as Any] })
        }
        var session = window(limits["five_hour"])
        session?.length = UsageReading.session
        return UsageReading(
            week: window(limits["seven_day"]), fable: fable, session: session, plan: plan,
            extra: extra(spend: limits["spend"], fallback: limits["extra_usage"]))
    }

    static func window(_ value: Any?) -> UsageReading.Window? {
        guard let record = value as? [String: Any],
              let percent = (record["utilization_precise"] as? Double) ?? (record["utilization"] as? Double),
              let reset = date(record["resets_at"])
        else { return nil }
        return UsageReading.Window(used: percent / 100, resetsAt: reset)
    }

    /// `spend` carries the amounts in minor units; `extra_usage` is read only for whether it is on and why not.
    static func extra(spend: Any?, fallback: Any?) -> UsageReading.Extra? {
        func minor(_ value: Any?) -> (Int, String, Int)? {
            guard let money = value as? [String: Any], let amount = money["amount_minor"] as? Int else { return nil }
            return (amount, money["currency"] as? String ?? "USD", money["exponent"] as? Int ?? 2)
        }
        if let spend = spend as? [String: Any], let enabled = spend["enabled"] as? Bool {
            let used = minor(spend["used"])
            return UsageReading.Extra(
                enabled: enabled, reason: spend["disabled_reason"] as? String, used: used?.0, limit: minor(spend["limit"])?.0,
                currency: used?.1 ?? "USD", exponent: used?.2 ?? 2)
        }
        guard let extra = fallback as? [String: Any], let enabled = extra["is_enabled"] as? Bool else { return nil }
        return UsageReading.Extra(enabled: enabled, reason: extra["disabled_reason"] as? String)
    }

    static func date(_ value: Any?) -> Date? {
        if let seconds = value as? Double { return Date(timeIntervalSince1970: seconds) }
        guard let text = value as? String else { return nil }
        // The server writes six digits of fractional seconds, which ISO8601DateFormatter refuses.
        let whole = text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        return ISO8601DateFormatter().date(from: whole)
    }
}

/// The last reading Claude Code took for a login, kept in that login's global config file and shared by every session
/// on it (SPEC 11.12). Reading it costs the usage endpoint nothing.
struct UsageRecord: Sendable, Equatable {
    var reading: UsageReading
    var at: Date

    static func path(configDirectory: String?, home: String) -> String {
        (configDirectory ?? home) + "/.claude.json"
    }

    static func load(path: String, now: Date) -> UsageRecord? {
        (try? Data(contentsOf: URL(filePath: path))).flatMap { parse($0, now: now) }
    }

    /// A window whose reset has passed since Claude Code took the reading is left out, as its share no longer holds.
    static func parse(_ data: Data, now: Date) -> UsageRecord? {
        guard let file = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let kept = file["cachedUsageUtilization"] as? [String: Any],
              let milliseconds = kept["fetchedAtMs"] as? Double,
              let limits = kept["utilization"] as? [String: Any]
        else { return nil }
        var reading = UsageProtocol.reading(limits, plan: nil)
        for path in [\UsageReading.week, \.fable, \.session] where reading[keyPath: path].map({ $0.resetsAt <= now }) == true {
            reading[keyPath: path] = nil
        }
        return UsageRecord(reading: reading, at: Date(timeIntervalSince1970: milliseconds / 1000))
    }
}
