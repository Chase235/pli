import Foundation

/// The Settings switch for usage counts, kept where the counter and Settings both read it.
public enum UsageDefaults {
    public static let sharing = "shareUsage"

    public static func isSharing(_ defaults: UserDefaults) -> Bool {
        defaults.object(forKey: sharing) as? Bool ?? true
    }
}

/// pli's two usage counts, `installed` once and `active` once a day, sent to the owner's PostHog project
/// (docs/analytics-design.md). It keeps no queue and no timer: the app asks it to check at launch, on activation and on
/// wake, and a count is marked sent only when PostHog answers 2xx, so a failure waits for the next check.
@MainActor
public final class UsageCounter {
    public typealias Transport = @Sendable (URLRequest) async -> Bool

    nonisolated public static let endpoint = URL(string: "https://us.i.posthog.com/i/v0/e/")!

    enum Key {
        static let id = "usageID"
        static let installedSent = "usageInstalledSent"
        static let lastActiveDay = "usageLastActiveDay"
    }

    private let token: String
    private let version: String
    private let macos: String
    private let defaults: UserDefaults
    private let calendar: Calendar
    private let now: @Sendable () -> Date
    private let transport: Transport
    private var checking = false

    public init(
        token: String, version: String, macos: String, defaults: UserDefaults, calendar: Calendar = .autoupdatingCurrent,
        now: @escaping @Sendable () -> Date = { Date() }, transport: @escaping Transport = UsageCounter.urlSession
    ) {
        self.token = token
        self.version = version
        self.macos = macos
        self.defaults = defaults
        self.calendar = calendar
        self.now = now
        self.transport = transport
    }

    /// Only a release build carries the token, so a bundle without one never counts.
    public static func token(in info: [String: Any]?) -> String? {
        guard let token = info?["PliUsageToken"] as? String, !token.isEmpty else { return nil }
        return token
    }

    /// The events PostHog accepted on this check, in order.
    @discardableResult
    public func check() async -> [String] {
        guard !checking, UsageDefaults.isSharing(defaults) else { return [] }
        checking = true
        defer { checking = false }
        let id = installID()
        var sent: [String] = []
        if !defaults.bool(forKey: Key.installedSent) {
            guard await send("installed", id: id) else { return sent }
            defaults.set(true, forKey: Key.installedSent)
            sent.append("installed")
        }
        let today = day(now())
        if defaults.string(forKey: Key.lastActiveDay) != today {
            guard UsageDefaults.isSharing(defaults), await send("active", id: id) else { return sent }
            defaults.set(today, forKey: Key.lastActiveDay)
            sent.append("active")
        }
        return sent
    }

    private func installID() -> String {
        if let stored = defaults.string(forKey: Key.id), UUID(uuidString: stored) != nil { return stored }
        let made = UUID().uuidString
        defaults.set(made, forKey: Key.id)
        return made
    }

    private func day(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private func send(_ event: String, id: String) async -> Bool {
        var request = URLRequest(url: Self.endpoint, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Self.body(event: event, distinctID: id, version: version, macos: macos, at: now(), token: token)
        return await transport(request)
    }

    static func body(event: String, distinctID: String, version: String, macos: String, at date: Date, token: String) -> Data {
        let object: [String: Any] = [
            "api_key": token, "event": event, "distinct_id": distinctID,
            "timestamp": ISO8601DateFormatter().string(from: date),
            "properties": ["version": version, "macos": macos, "$process_person_profile": false],
        ]
        return (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
    }

    /// No cookies, no cache, nothing kept between requests.
    nonisolated public static let urlSession: Transport = { request in
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let work = Task.detached(priority: .utility) { try await session.data(for: request) }
        guard let (_, response) = try? await work.value, let http = response as? HTTPURLResponse else { return false }
        return (200..<300).contains(http.statusCode)
    }
}
