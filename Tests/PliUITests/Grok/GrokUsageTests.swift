import Foundation
@testable import PliUI
import Testing

/// Grok's dials read Grok Build usage: Tokens and Cost over the last 7 days, each against a weekly budget, from the
/// usage of every agent touched in that week, dated run by run. A refusal or any failure reads No reading, never zero.
/// No test reaches the network.
@MainActor @Suite struct GrokUsageTests {
    private let defaults = TestDefaults()
    private static let now = ISO8601DateFormatter().date(from: "2026-12-21T17:40:00Z")!
    private static let fresh = "bc-fresh"
    private static let old = "bc-old"
    private static let stale = "bc-stale"
    private static let budget = GrokUsage.Budget(tokens: 20_000_000, dollars: 25)

    /// One page of `GET /v1/agents`, in the shape the fixtures carry.
    nonisolated static func agents(_ items: [(id: String, created: String, updated: String)]) -> Data {
        let rows = items.map { item in
            #"{"id":"\#(item.id)","name":"Fern_\#(item.id)","status":"ACTIVE","createdAt":"\#(item.created)","updatedAt":"\#(item.updated)"}"#
        }
        return Data(#"{"items":[\#(rows.joined(separator: ","))]}"#.utf8)
    }

    /// `GET /v1/agents/{id}/usage` as the API answered it on 2026-12-21, cost included. A nil cost leaves the run's out.
    nonisolated static func usage(_ runs: [(id: String, tokens: Int, cents: Double?)]) -> Data {
        func tokens(_ total: Int) -> String {
            #"{"inputTokens":\#(total / 2),"outputTokens":\#(total / 4),"cacheWriteTokens":0,"cacheReadTokens":\#(total - total / 2 - total / 4),"totalTokens":\#(total)}"#
        }
        let rows = runs.map { run in
            let cost = run.cents.map { #","cost":{"rawCostCents":\#($0),"chargedCents":0}"# } ?? ""
            return #"{"id":"\#(run.id)","usageUuid":"u-\#(run.id)","usage":\#(tokens(run.tokens))\#(cost)}"#
        }
        let total = runs.reduce(0) { $0 + $1.tokens }, cents = runs.reduce(0.0) { $0 + ($1.cents ?? 0) }
        return Data(#"{"totalUsage":\#(tokens(total)),"cost":{"rawCostCents":\#(cents),"chargedCents":0},"runs":[\#(rows.joined(separator: ","))]}"#.utf8)
    }

    /// One page of `GET /v1/agents/{id}/runs`, newest first.
    nonisolated static func runs(_ items: [(id: String, created: String)], next: String? = nil) -> Data {
        let rows = items.map { #"{"id":"\#($0.id)","status":"FINISHED","createdAt":"\#($0.created)","updatedAt":"\#($0.created)"}"# }
        let cursor = next.map { #","nextCursor":"\#($0)""# } ?? ""
        return Data(#"{"items":[\#(rows.joined(separator: ","))]\#(cursor)}"#.utf8)
    }

    /// Three agents: one begun inside the week, one begun before it and worked inside it, and one untouched since.
    private func api() async throws -> FakeGrokAPI {
        let api = try FakeGrokAPI()
        await api.set(
            page: Self.agents([
                (Self.fresh, "2026-12-20T10:00:00Z", "2026-12-21T17:00:00Z"),
                (Self.old, "2026-12-01T10:00:00Z", "2026-12-19T12:00:00Z"),
                (Self.stale, "2026-12-01T10:00:00Z", "2026-12-10T12:00:00Z"),
            ]))
        await api.set(usage: .ok(Self.usage([("run-f1", 1_400_000, 150.5), ("run-f2", 400_000, 60.25)])), agent: Self.fresh)
        await api.set(usage: .ok(Self.usage([("run-o1", 100_000, 31.45), ("run-o2", 9_000_000, 900)])), agent: Self.old)
        await api.set(runs: Self.runs([("run-o1", "2026-12-19T11:00:00Z"), ("run-o2", "2026-12-10T11:00:00Z")]), agent: Self.old)
        return api
    }

    private func fetch(_ api: FakeGrokAPI, key: String? = "test-key", now: Date = now) async -> UsageAnswer {
        await GrokUsage.fetch(client: GrokClient(key: { key }, transport: api.transport), budget: Self.budget, now: now)
    }

    private func reading(_ api: FakeGrokAPI) async throws -> UsageReading {
        guard case .reading(let reading) = await fetch(api) else { throw Failed() }
        return reading
    }

    private struct Failed: Error {}

    // MARK: What the dials read

    @Test func theDialsSumTheWeeksRunsAgainstTheWeeklyBudgets() async throws {
        let api = try await api()
        let reading = try await reading(api)
        let tokens = try #require(reading.week), cost = try #require(reading.fable)
        #expect(tokens.numeral == "1.9M" && abs(tokens.used - 1_900_000 / 20_000_000.0) < 1e-9, "run-o2 began before the week")
        #expect(cost.numeral == "$2.42" && abs(cost.used - 2.422 / 25) < 1e-9, "the raw cost, not the charged one")
    }

    @Test func theWeekIsAlwaysWholeSoThePaceMarkStandsAtTheBudget() async throws {
        let reading = try await reading(try await api())
        for window in [reading.week, reading.fable] {
            let window = try #require(window)
            #expect(window.length == 7 * 24 * 60 * 60)
            #expect(window.elapsed(at: Self.now) == 1 && window.elapsed(at: Self.now.addingTimeInterval(3 * 86_400)) == 1)
        }
    }

    @Test func onlyAgentsTouchedThisWeekAreAskedAndOnlyOlderOnesAreDated() async throws {
        let api = try await api()
        _ = try await reading(api)
        #expect(await api.usageReads == [Self.fresh, Self.old], "the stale agent costs no request")
        #expect(await api.runListCursors(Self.fresh).isEmpty, "every run of an agent begun this week is this week's")
        #expect(await api.runListCursors(Self.old) == [nil])
        let list = try #require(await api.lists.first?.url)
        let query = URLComponents(url: list, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(query.contains(URLQueryItem(name: "includeArchived", value: "true")), "an agent archived this week still spent")
    }

    @Test func datingStopsAtTheFirstPageThatReachesBeforeTheWeek() async throws {
        let api = try await api()
        await api.set(runs: Self.runs([("run-o3", "2026-12-20T11:00:00Z")], next: "p2"), agent: Self.old)
        await api.set(runs: Self.runs([("run-o1", "2026-12-19T11:00:00Z"), ("run-o2", "2026-12-10T11:00:00Z")], next: "p3"), agent: Self.old, cursor: "p2")
        _ = try await reading(api)
        #expect(await api.runListCursors(Self.old) == [nil, "p2"])
    }

    @Test func aRunWithNoCostLeavesCostUnreadAndTokensRead() async throws {
        let api = try await api()
        await api.set(usage: .ok(Self.usage([("run-f1", 1_400_000, nil)])), agent: Self.fresh)
        let reading = try await reading(api)
        #expect(reading.week?.numeral == "1.5M" && reading.fable == nil)
    }

    @Test func aWeekWithNoAgentsReadsATrueZero() async throws {
        let api = try FakeGrokAPI()
        await api.set(page: Self.agents([(Self.stale, "2026-12-01T10:00:00Z", "2026-12-10T12:00:00Z")]))
        let reading = try await reading(api)
        #expect(reading.week?.numeral == "0" && reading.fable?.numeral == "$0.00")
        #expect(await api.usageReads.isEmpty)
    }

    // MARK: No reading, never zero

    @Test func earlyAccessRefusedReadsNothing() async throws {
        let api = try await api()
        await api.set(usage: .status(403), agent: Self.old)
        #expect(await fetch(api) == .unavailable)
    }

    @Test func anyFailureReadsNothing() async throws {
        let undated = try await api()
        await undated.set(runs: Self.runs([("run-o1", "2026-12-19T11:00:00Z")], next: "missing"), agent: Self.old)
        #expect(await fetch(undated) == .unavailable, "a page of runs that does not come")
        let offline = try await api()
        await offline.set(answer: .offline)
        #expect(await fetch(offline) == .unavailable)
        let garbled = try await api()
        await garbled.set(usage: .ok(Data("{}".utf8)), agent: Self.fresh)
        #expect(await fetch(garbled) == .unavailable)
    }

    @Test func noKeyReadsNothingAndAsksNothing() async throws {
        let api = try await api()
        #expect(await fetch(api, key: nil) == .unavailable)
        #expect(await api.requests.isEmpty)
    }

    // MARK: Numerals and budgets

    @Test func tokensReadCompactly() {
        let cases: [(Int, String)] = [
            (0, "0"), (950, "950"), (1_000, "1K"), (2_400, "2.4K"), (240_000, "240K"), (999_999, "1M"), (1_940_000, "1.9M"),
            (9_960_000, "10M"), (12_500_000, "13M"), (2_000_000_000, "2B"),
        ]
        for (count, text) in cases { #expect(GrokUsage.tokens(count) == text, "\(count)") }
    }

    @Test func theBudgetsComeFromTheDefaults() {
        let defaults = self.defaults.defaults
        #expect(GrokUsage.Budget(defaults) == GrokUsage.Budget(tokens: 20_000_000, dollars: 25))
        defaults.set(5_000_000, forKey: GrokUsage.tokenBudgetKey)
        defaults.set(40.0, forKey: GrokUsage.costBudgetKey)
        #expect(GrokUsage.Budget(defaults) == GrokUsage.Budget(tokens: 5_000_000, dollars: 40))
        defaults.set(-1, forKey: GrokUsage.tokenBudgetKey)
        #expect(GrokUsage.Budget(defaults).tokens == 20_000_000, "a budget below zero reads as unset")
    }
}
