#if DEBUG
import Darwin
import os

// Debug builds only: detects two threads inside one terminal at the same time.
// Re-entry from the owning thread is allowed, since handlers may call back in.
final class ThreadConfinement: @unchecked Sendable {
    // @unchecked: `owner` and `depth` are only read and written while holding `lock`.
    private let lock: UnsafeMutablePointer<os_unfair_lock_s>
    private var owner: pthread_t?
    private var depth = 0

    init() {
        lock = .allocate(capacity: 1)
        lock.initialize(to: os_unfair_lock_s())
    }

    deinit {
        lock.deinitialize(count: 1)
        lock.deallocate()
    }

    func enter() -> Bool {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        let current = pthread_self()
        if let owner, pthread_equal(owner, current) == 0 { return false }
        owner = current
        depth += 1
        return true
    }

    func leave() {
        os_unfair_lock_lock(lock)
        defer { os_unfair_lock_unlock(lock) }
        guard depth > 0, let owner, pthread_equal(owner, pthread_self()) != 0 else { return }
        depth -= 1
        if depth == 0 { self.owner = nil }
    }
}
#endif
