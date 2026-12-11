import Foundation
import PliGit

/// SPEC 11.12 sets when the gauges ask: at start, after a frame finishes a reply, and on a slow period, or, for a room
/// with no period, when it shows instead of at start and on the period. A monitor that asks only `whileShown` asks when
/// its room shows and on its period until the room leaves, and never before it first shows. Two asks never
/// fall inside `spacing`, and a reply that lands inside it waits for the spacing to pass instead of being dropped. A
/// failed ask holds the next one for `backoff`, which doubles to `longestBackoff`: the usage endpoint answers 429 when a
/// login asks too often, and every Claude Code session on that login shares its limit with pli.
@MainActor
final class UsageMonitor {
    enum State: Equatable {
        case waiting
        case reading(UsageReading)
        case none
    }

    typealias Fetch = @Sendable () async -> UsageAnswer

    private(set) var state: State = .waiting
    /// When the last reading came, for the usage card's foot.
    private(set) var readAt: Date?
    private let fetch: Fetch
    private let clock: @Sendable () -> Date
    private let spacing: Duration
    private let period: Duration?
    private let whileShown: Bool
    private let firstBackoff: Duration
    private let longestBackoff: Duration
    private(set) var backoff: Duration
    private var heldUntil: ContinuousClock.Instant?
    private let changes = Observers<State>()
    private var asking: Task<Void, Never>?
    private var deferred: Task<Void, Never>?
    private var ticking: Task<Void, Never>?
    private var lastAsked: ContinuousClock.Instant?

    init(
        fetch: @escaping Fetch, spacing: Duration = .seconds(300), period: Duration? = .seconds(900), whileShown: Bool = false,
        backoff: Duration = .seconds(900), longestBackoff: Duration = .seconds(3600), clock: @escaping @Sendable () -> Date = Date.init
    ) {
        self.fetch = fetch
        self.clock = clock
        self.spacing = spacing
        self.period = period
        self.whileShown = whileShown
        firstBackoff = backoff
        self.longestBackoff = longestBackoff
        self.backoff = backoff
    }

    func observe(_ handler: @escaping @MainActor (State) -> Void) -> Observation { changes.add(handler) }

    /// A monitor with no period, or one that asks only while shown, never asks while its room is out of sight;
    /// ``shown()`` asks for it.
    func start() {
        guard period != nil, !whileShown else { return }
        refresh()
        tick()
    }

    private func tick() {
        guard let period, ticking == nil else { return }
        ticking = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: period)
                self?.refresh()
            }
        }
    }

    var isTicking: Bool { ticking != nil }
    var isAsking: Bool { asking != nil }

    /// Its room came on screen. A monitor with no period asks now, within the spacing; one that asks only while shown
    /// asks now and starts its period; any other leaves it to the period.
    func shown() {
        if whileShown {
            refresh()
            tick()
        } else if period == nil {
            refresh()
        }
    }

    /// Its room left the screen. One that asks only while shown stops its period; an ask under way still lands.
    func hidden() {
        guard whileShown else { return }
        ticking?.cancel()
        ticking = nil
    }

    func stop() {
        for task in [asking, deferred, ticking] { task?.cancel() }
        asking = nil
        deferred = nil
        ticking = nil
    }

    func refresh() {
        guard asking == nil else { return }
        let now = ContinuousClock.now
        let earliest = [lastAsked.map { $0 + spacing }, heldUntil].compactMap(\.self).max()
        if let earliest, now < earliest {
            guard deferred == nil else { return }
            let wait = earliest - now
            deferred = Task { [weak self] in
                try? await Task.sleep(for: wait)
                self?.deferred = nil
                self?.refresh()
            }
            return
        }
        lastAsked = now
        heldUntil = nil
        let fetch = fetch
        asking = Task { [weak self] in
            let answer = await fetch()
            self?.receive(answer)
        }
    }

    /// A failed request keeps the last reading, so one dropped request never empties the dials.
    func receive(_ answer: UsageAnswer) {
        asking = nil
        switch answer {
        case .reading(let reading):
            state = .reading(reading)
            readAt = clock()
            backoff = firstBackoff
        case .recorded(let record, let refused):
            state = .reading(record.reading)
            readAt = record.at
            if refused { hold() } else { backoff = firstBackoff }
        case .unavailable:
            state = .none
            backoff = firstBackoff
        case .failed:
            if state == .waiting { state = .none }
            hold()
        }
        changes.notify(state)
    }

    private func hold() {
        heldUntil = ContinuousClock.now + backoff
        backoff = min(backoff * 2, longestBackoff)
    }
}

/// Runs `claude` once for its usage answer. CLAUDE_CONFIG_DIR picks the account, so a room can read its own login.
enum ClaudeUsage {
    private static let resolver = ToolResolver()

    static let arguments = [
        "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose", "--no-session-persistence",
        "--strict-mcp-config", "--settings", #"{"disableAllHooks":true}"#,
    ]

    /// The heredoc lets `exec` hand the process to `claude`, so a timeout's signal reaches it rather than a shell.
    static let script = "request=$1; shift; exec \"$@\" <<EOF\n$request\nEOF\n"

    /// A kept reading younger than this answers without an ask: the sessions on a login refresh it as they work.
    static let fresh: TimeInterval = 300

    static func fetch(configDirectory: String?, runner: Runner = Runner()) -> UsageMonitor.Fetch {
        { () async -> UsageAnswer in
            let tools = await resolver.resolve()
            let home = tools.environment["HOME"] ?? NSHomeDirectory()
            let now = Date()
            let record = UsageRecord.load(path: UsageRecord.path(configDirectory: configDirectory, home: home), now: now)
            return await answer(record: record, now: now, fresh: fresh) {
                guard let command = command(tools: tools, configDirectory: configDirectory),
                      let result = try? await runner.run(command)
                else { return .failed }
                return answer(in: result.output)
            }
        }
    }

    /// Takes Claude Code's kept reading while it is fresh, asks otherwise, and falls back on the kept reading when
    /// the endpoint refuses.
    static func answer(
        record: UsageRecord?, now: Date, fresh: TimeInterval, ask: @Sendable () async -> UsageAnswer
    ) async -> UsageAnswer {
        if let record, now.timeIntervalSince(record.at) < fresh { return .recorded(record, refused: false) }
        let live = await ask()
        guard live == .failed, let record else { return live }
        return .recorded(record, refused: true)
    }

    static func command(tools: ResolvedTools, configDirectory: String?) -> PliGit.Command? {
        let home = tools.environment["HOME"] ?? NSHomeDirectory()
        let lookup = tools.searchPath + [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
        guard let claude = lookup.map({ $0 + "/claude" }).first(where: FileManager.default.isExecutableFile(atPath:)) else {
            return nil
        }
        var environment = tools.environment
        // Inside a frame these name the parent session or an API key, and either would answer for the wrong login.
        for key in ["CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT", "ANTHROPIC_API_KEY", "CLAUDE_CONFIG_DIR"] {
            environment[key] = nil
        }
        if let configDirectory { environment["CLAUDE_CONFIG_DIR"] = configDirectory }
        return PliGit.Command(
            "/bin/sh", ["-c", script, "sh", UsageProtocol.request, claude] + arguments, environment: environment,
            workingDirectory: home, timeout: .seconds(20), outputLimit: 1 << 20)
    }

    static func answer(in output: [UInt8]) -> UsageAnswer {
        for line in output.split(separator: UInt8(ascii: "\n")) {
            if let answer = UsageProtocol.answer(line: Data(line)) { return answer }
        }
        return .failed
    }
}
