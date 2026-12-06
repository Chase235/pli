/// When a resized leaf shows its live screen again, as SPEC 12.4 sets it: at the end of the first render hold
/// that starts after the resize, or once output after the resize has been quiet for 4 ms, and never later than
/// 50 ms after the resize. A program's redraw lands 4 to 9 ms after its resize, so a leaf that has heard nothing
/// keeps holding its last image until the cap.
struct RevealGate: Sendable {
    static let quiet = Duration.milliseconds(4)
    static let cap = Duration.milliseconds(50)

    let resized: ContinuousClock.Instant
    private var lastOutput: ContinuousClock.Instant?
    private var holding = false

    init(resized: ContinuousClock.Instant) {
        self.resized = resized
    }

    var deadline: ContinuousClock.Instant {
        guard !holding, let lastOutput else { return resized + Self.cap }
        return min(lastOutput + Self.quiet, resized + Self.cap)
    }

    func isDue(at now: ContinuousClock.Instant) -> Bool { now >= deadline }

    mutating func output(at now: ContinuousClock.Instant) {
        lastOutput = max(lastOutput ?? now, now)
    }

    /// True when a hold that began after the resize has just ended, which reveals the leaf at once.
    mutating func hold(_ held: Bool) -> Bool {
        if held {
            holding = true
            return false
        }
        defer { holding = false }
        return holding
    }
}
