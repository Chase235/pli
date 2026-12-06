import Foundation
import IOSurface
import Metal

/// The last image of a leaf that left the canvas: the surface it presented, kept as it is and marked volatile, so
/// the system may take its memory back and a leaf that stays away holds none of it (SPEC 6.3). Nothing is copied.
///
/// A frame whose GPU work has not finished goes volatile when it has, from a background queue, and never while
/// the GPU may still write it. ``claim()`` takes the surface back for the leaf's return.
public final class HeldImage: @unchecked Sendable {
    public let surface: IOSurfaceRef
    private let lock = NSLock()
    private var volatile = false
    private var claimed = false

    /// The command buffer that drew the surface, so the wait for it stays off the caller's thread.
    private struct Work: @unchecked Sendable {
        let buffer: any MTLCommandBuffer
    }

    public init(surface: IOSurfaceRef, after work: (any MTLCommandBuffer)?) {
        self.surface = surface
        guard let work, work.status != .completed, work.status != .error else {
            markVolatile()
            return
        }
        let pending = Work(buffer: work)
        DispatchQueue.global(qos: .utility).async { [self] in
            pending.buffer.waitUntilCompleted()
            markVolatile()
        }
    }

    public var isVolatile: Bool {
        lock.withLock { volatile }
    }

    /// The surface for the leaf's return, or nil when the system purged it. A claimed image is never marked again.
    public func claim() -> IOSurfaceRef? {
        lock.withLock {
            claimed = true
            guard volatile else { return surface }
            var previous: UInt32 = 0
            IOSurfaceSetPurgeable(surface, Purgeable.nonVolatile, &previous)
            volatile = false
            return previous == Purgeable.empty ? nil : surface
        }
    }

    private func markVolatile() {
        lock.withLock {
            guard !claimed, !volatile else { return }
            volatile = IOSurfaceSetPurgeable(surface, Purgeable.volatile, nil) == KERN_SUCCESS
        }
    }
}
