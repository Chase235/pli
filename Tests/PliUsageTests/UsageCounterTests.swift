import Foundation
@testable import PliUsage
import Testing

/// The usage counts, per docs/analytics-design.md: one `installed`, one `active` a day, only what the payload allows,
/// and nothing at all without a token or with sharing off.
@MainActor @Suite struct UsageCounterTests {
    final class Clock: @unchecked Sendable {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    final class Wire: @unchecked Sendable {
        private let lock = NSLock()
        private var _requests: [URLRequest] = []
        var answers: [Bool] = []
        var delay: Duration = .zero
        var requests: [URLRequest] { lock.withLock { _requests } }
        var events: [String] { requests.compactMap { Self.event(in: $0) } }

        func send(_ request: URLRequest) async -> Bool {
            let answer = lock.withLock { () -> Bool in
                _requests.append(request)
                return answers.isEmpty ? true : answers.removeFirst()
            }
            if delay > .zero { try? await Task.sleep(for: delay) }
            return answer
        }

        static func event(in request: URLRequest) -> String? {
            guard let body = request.httpBody,
                  let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return nil }
            return object["event"] as? String
        }
    }

    static let newYork: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        return calendar
    }()

    /// 2026-12-05 15:00 in New York.
    static let afternoon = Date(timeIntervalSince1970: 1_796_500_800)

    static func defaults() -> UserDefaults {
        UserDefaults(suiteName: "pli.usage.test.\(UUID().uuidString)")!
    }

    static func counter(
        _ defaults: UserDefaults, clock: Clock, wire: Wire, calendar: Calendar = newYork
    ) -> UsageCounter {
        UsageCounter(
            token: "phc_test", version: "0.2.0", macos: "26.1", defaults: defaults, calendar: calendar,
            now: { clock.now }, transport: { await wire.send($0) })
    }

    @Test func theFirstCheckSendsInstalledThenActive() async {
        let defaults = Self.defaults(), wire = Wire(), clock = Clock(Self.afternoon)
        let counter = Self.counter(defaults, clock: clock, wire: wire)
        #expect(await counter.check() == ["installed", "active"])
        #expect(await counter.check() == [])
        #expect(wire.events == ["installed", "active"])
    }

    @Test func activeSendsOncePerDay() async {
        let defaults = Self.defaults(), wire = Wire(), clock = Clock(Self.afternoon)
        let counter = Self.counter(defaults, clock: clock, wire: wire)
        await counter.check()
        clock.now = Self.afternoon.addingTimeInterval(10 * 3600)
        #expect(await counter.check() == ["active"])
        clock.now = Self.afternoon.addingTimeInterval(12 * 3600)
        #expect(await counter.check() == [])
    }

    @Test func thePayloadHoldsOnlyTheAllowedKeys() throws {
        let data = UsageCounter.body(
            event: "active", distinctID: "6B3E0C1A-0000-4000-8000-000000000000", version: "0.2.0", macos: "26.1",
            at: Self.afternoon, token: "phc_test")
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["api_key", "event", "distinct_id", "timestamp", "properties"])
        #expect(object["api_key"] as? String == "phc_test")
        #expect(object["distinct_id"] as? String == "6B3E0C1A-0000-4000-8000-000000000000")
        let properties = try #require(object["properties"] as? [String: Any])
        #expect(Set(properties.keys) == ["version", "macos", "$process_person_profile"])
        #expect(properties["version"] as? String == "0.2.0")
        #expect(properties["macos"] as? String == "26.1")
        #expect(properties["$process_person_profile"] as? Bool == false)
    }

    @Test func theRequestIsAJSONPostToPostHog() async throws {
        let wire = Wire()
        let counter = Self.counter(Self.defaults(), clock: Clock(Self.afternoon), wire: wire)
        await counter.check()
        let request = try #require(wire.requests.first)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.absoluteString == "https://us.i.posthog.com/i/v0/e/")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.timeoutInterval == 15)
    }

    @Test func aFailedDayRetriesAndMissedDaysAreNotBackfilled() async {
        let defaults = Self.defaults(), wire = Wire(), clock = Clock(Self.afternoon)
        defaults.set(true, forKey: "usageInstalledSent")
        let counter = Self.counter(defaults, clock: clock, wire: wire)
        wire.answers = [false]
        #expect(await counter.check() == [])
        clock.now = Self.afternoon.addingTimeInterval(2 * 86_400)
        #expect(await counter.check() == ["active"])
        #expect(wire.events == ["active", "active"])
        #expect(defaults.string(forKey: "usageLastActiveDay") == "2026-12-07")
    }

    @Test func concurrentChecksSendOnce() async {
        let defaults = Self.defaults(), wire = Wire(), clock = Clock(Self.afternoon)
        defaults.set(true, forKey: "usageInstalledSent")
        wire.delay = .milliseconds(50)
        let counter = Self.counter(defaults, clock: clock, wire: wire)
        async let first = counter.check()
        async let second = counter.check()
        let sent = await first + second
        #expect(sent == ["active"])
        #expect(wire.events == ["active"])
    }

    @Test(arguments: ["", "x"]) func aDamagedIDIsReplaced(_ damaged: String) async throws {
        let defaults = Self.defaults(), wire = Wire()
        defaults.set(damaged, forKey: "usageID")
        defaults.set(true, forKey: "usageInstalledSent")
        await Self.counter(defaults, clock: Clock(Self.afternoon), wire: wire).check()
        let id = try #require(defaults.string(forKey: "usageID"))
        #expect(UUID(uuidString: id) != nil)
        #expect(wire.events == ["active"])
    }

    @Test func theDayFollowsTheMacsTimeZone() async {
        var tokyo = Calendar(identifier: .gregorian)
        tokyo.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        let inNewYork = Self.defaults(), inTokyo = Self.defaults()
        await Self.counter(inNewYork, clock: Clock(Self.afternoon), wire: Wire()).check()
        await Self.counter(inTokyo, clock: Clock(Self.afternoon), wire: Wire(), calendar: tokyo).check()
        #expect(inNewYork.string(forKey: "usageLastActiveDay") == "2026-12-05")
        #expect(inTokyo.string(forKey: "usageLastActiveDay") == "2026-12-06")
    }

    @Test func sharingOffSendsNothing() async {
        let defaults = Self.defaults(), wire = Wire()
        defaults.set(false, forKey: UsageDefaults.sharing)
        #expect(!UsageDefaults.isSharing(defaults))
        #expect(await Self.counter(defaults, clock: Clock(Self.afternoon), wire: wire).check() == [])
        #expect(wire.requests.isEmpty)
        #expect(UsageDefaults.isSharing(Self.defaults()), "sharing is on when the key is absent")
    }

    @Test func turningSharingOffDuringASendStopsTheNextOne() async {
        let suite = "pli.usage.test.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let wire = Wire(), start = Self.afternoon
        let counter = UsageCounter(
            token: "phc_test", version: "0.2.0", macos: "26.1", defaults: defaults, calendar: Self.newYork,
            now: { start },
            transport: { request in
                let accepted = await wire.send(request)
                UserDefaults(suiteName: suite)?.set(false, forKey: UsageDefaults.sharing)
                return accepted
            })
        #expect(await counter.check() == ["installed"])
        #expect(wire.events == ["installed"], "Off, chosen while installed was on its way, stops active")
    }

    @Test func noTokenNoCounter() {
        #expect(UsageCounter.token(in: nil) == nil)
        #expect(UsageCounter.token(in: [:]) == nil)
        #expect(UsageCounter.token(in: ["PliUsageToken": ""]) == nil)
        #expect(UsageCounter.token(in: ["PliUsageToken": "phc_abc"]) == "phc_abc")
    }
}
