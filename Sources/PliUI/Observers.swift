import Foundation

/// Ends one observation when cancelled or released, whichever comes first.
@MainActor
public final class Observation {
    private(set) var isCancelled = false

    nonisolated init() {}

    public func cancel() {
        isCancelled = true
    }
}

/// The handlers of one observable thing, called in the order they were added. A handler runs only while its
/// observation is held and not cancelled, so an owner ends its observation by letting go of it.
@MainActor
final class Observers<Value> {
    private struct Entry {
        weak var token: Observation?
        let handler: @MainActor (Value) -> Void
    }

    private var entries: [Entry] = []

    func add(_ handler: @escaping @MainActor (Value) -> Void) -> Observation {
        let token = Observation()
        entries.append(Entry(token: token, handler: handler))
        return token
    }

    func notify(_ value: Value) {
        entries.removeAll { entry in entry.token?.isCancelled ?? true }
        // A handler may add or cancel others, so the walk runs over the entries as they stood.
        for entry in entries {
            guard let token = entry.token, !token.isCancelled else { continue }
            entry.handler(value)
        }
    }
}

/// Runs `body` on the main actor: at once from the main thread, or on the main queue's next turn from any other.
func onMainActor(_ body: @escaping @MainActor @Sendable () -> Void) {
    if Thread.isMainThread {
        MainActor.assumeIsolated(body)
    } else {
        DispatchQueue.main.async { MainActor.assumeIsolated(body) }
    }
}
