import Foundation

/// Grok's dials: Tokens and Cost over the last 7 days, each against a weekly budget. The week rolls, so it is always
/// whole: the pace mark stands at the scale's end, the budget, and a dial takes the limit ink only past it. Cost is the
/// raw cost, since what a plan charges can read 0.
enum GrokUsage {
    static let window: TimeInterval = 7 * 24 * 60 * 60
    static let tokenBudgetKey = "grokWeeklyTokens"
    static let costBudgetKey = "grokWeeklyBudget"
    static let defaultTokenBudget = 20_000_000.0
    static let defaultCostBudget = 25.0

    struct Budget: Equatable, Sendable {
        var tokens: Double
        var dollars: Double
    }

    /// One run's line of `GET /v1/agents/{id}/usage`. The API's schema leaves cost out, though it answers with it.
    struct Run: Decodable, Sendable {
        struct Usage: Decodable, Sendable { let totalTokens: Int }
        struct Cost: Decodable, Sendable { let rawCostCents: Double }

        let id: String
        let usage: Usage
        let cost: Cost?
    }

    static func runs(_ data: Data) throws -> [Run] {
        try JSONDecoder().decode(Answer.self, from: data).runs
    }

    /// Every agent touched in the week, archived ones too, gives the runs it began in the week. An agent begun in the
    /// week began every run there, so only an older one's runs are dated. Any failure, the early-access refusal among
    /// them, reads nothing, so an unread agent never shows as a smaller week.
    static func fetch(client: GrokClient, budget: Budget, now: Date) async -> UsageAnswer {
        let client = client.holdingKey()
        let since = now.addingTimeInterval(-window)
        guard case .success(let agents) = await client.agents(archived: true) else { return .unavailable }
        var tokens = 0, cents = 0.0, priced = true
        for agent in agents where agent.updatedAt >= since {
            guard case .success(let runs) = await client.usage(agent: agent.id) else { return .unavailable }
            var dated: Set<String>?
            if agent.createdAt < since {
                guard case .success(let listed) = await client.runs(agent: agent.id, since: since) else { return .unavailable }
                dated = Set(listed.filter { $0.createdAt >= since }.map(\.id))
            }
            for run in runs where dated?.contains(run.id) ?? true {
                tokens += run.usage.totalTokens
                if let cost = run.cost { cents += cost.rawCostCents } else { priced = false }
            }
        }
        let dollars = cents / 100
        var reading = UsageReading()
        reading.week = UsageReading.Window(used: Double(tokens) / budget.tokens, resetsAt: now, length: window, numeral: Self.tokens(tokens))
        if priced {
            reading.fable = UsageReading.Window(
                used: dollars / budget.dollars, resetsAt: now, length: window, numeral: String(format: "$%.2f", dollars))
        }
        return .reading(reading)
    }

    /// A count as the dial shows it: 950, 2.4K, 240K, 1.9M. One decimal below ten of a unit, none from ten up.
    static func tokens(_ count: Int) -> String {
        var value = Double(count)
        for unit in ["", "K", "M"] {
            let shown = unit.isEmpty || value >= 10 ? value.rounded() : (value * 10).rounded() / 10
            if shown < 1000 { return digits(shown) + unit }
            value /= 1000
        }
        return digits(value < 10 ? (value * 10).rounded() / 10 : value.rounded()) + "B"
    }

    private static func digits(_ value: Double) -> String {
        value == value.rounded() ? String(Int(value)) : String(format: "%.1f", value)
    }

    private struct Answer: Decodable { let runs: [Run] }
}

extension GrokUsage.Budget {
    /// The budgets the defaults set, each its default until set above zero.
    init(_ defaults: UserDefaults) {
        let tokens = defaults.double(forKey: GrokUsage.tokenBudgetKey), dollars = defaults.double(forKey: GrokUsage.costBudgetKey)
        self.init(
            tokens: tokens > 0 ? tokens : GrokUsage.defaultTokenBudget, dollars: dollars > 0 ? dollars : GrokUsage.defaultCostBudget)
    }
}
