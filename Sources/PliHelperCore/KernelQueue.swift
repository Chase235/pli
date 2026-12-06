import Darwin

/// One kqueue and the changes waiting for its next wait. Changes are sent with the wait, so a burst of them costs
/// one system call.
final class KernelQueue {
    static let stopIdent: UInt = 1

    let fd: Int32
    private var changes: [kevent] = []
    private var events: [kevent]

    init(capacity: Int = 64) throws(HelperError) {
        fd = kqueue()
        guard fd >= 0 else { throw .systemCall("kqueue", errno: errno) }
        events = Array(repeating: kevent(), count: capacity)
        changes.reserveCapacity(capacity)
    }

    deinit {
        close(fd)
    }

    func watchRead(_ descriptor: Int32) {
        add(UInt(descriptor), EVFILT_READ, EV_ADD | EV_ENABLE)
    }

    func setWrite(_ descriptor: Int32, enabled: Bool) {
        add(UInt(descriptor), EVFILT_WRITE, enabled ? EV_ADD | EV_ENABLE : EV_DISABLE)
    }

    func watchProcess(_ pid: pid_t, notes: UInt32) {
        add(UInt(pid), EVFILT_PROC, EV_ADD | EV_ENABLE, fflags: notes)
    }

    /// Registers at once rather than with the next wait, and returns the errno, zero when the watch is set. A
    /// process that has already exited cannot be watched, and the kernel answers ESRCH.
    func watchProcessNow(_ pid: pid_t, notes: UInt32) -> Int32 {
        var change = kevent(
            ident: UInt(pid), filter: Int16(EVFILT_PROC), flags: UInt16(EV_ADD | EV_ENABLE), fflags: notes, data: 0, udata: nil)
        return kevent(fd, &change, 1, nil, 0, nil) == 0 ? 0 : errno
    }

    func unwatchProcess(_ pid: pid_t) {
        add(UInt(pid), EVFILT_PROC, EV_DELETE)
    }

    func watchSignal(_ number: Int32) {
        add(UInt(number), EVFILT_SIGNAL, EV_ADD | EV_ENABLE)
    }

    func watchStop() {
        add(Self.stopIdent, EVFILT_USER, EV_ADD | EV_ENABLE | EV_CLEAR)
    }

    /// A descriptor about to close takes its kqueue registrations with it, so changes still queued for it go too.
    /// A later descriptor with the same number must not inherit them.
    func forget(_ descriptor: Int32) {
        changes.removeAll { $0.ident == UInt(descriptor) && ($0.filter == Int16(EVFILT_READ) || $0.filter == Int16(EVFILT_WRITE)) }
    }

    func submit() throws(HelperError) {
        guard !changes.isEmpty else { return }
        let result = changes.withUnsafeBufferPointer { kevent(fd, $0.baseAddress, Int32($0.count), nil, 0, nil) }
        guard result >= 0 else { throw .systemCall("kevent", errno: errno) }
        changes.removeAll(keepingCapacity: true)
    }

    /// A nil timeout waits with no limit.
    func wait(timeout nanoseconds: UInt64?) throws(HelperError) -> ArraySlice<kevent> {
        let count: Int32 = changes.withUnsafeBufferPointer { changeList in
            events.withUnsafeMutableBufferPointer { eventList in
                guard let nanoseconds else {
                    return kevent(fd, changeList.baseAddress, Int32(changeList.count), eventList.baseAddress, Int32(eventList.count), nil)
                }
                var limit = timespec(tv_sec: Int(nanoseconds / 1_000_000_000), tv_nsec: Int(nanoseconds % 1_000_000_000))
                return kevent(fd, changeList.baseAddress, Int32(changeList.count), eventList.baseAddress, Int32(eventList.count), &limit)
            }
        }
        if count < 0 {
            // An interrupted call has already applied the whole change list.
            if errno == EINTR {
                changes.removeAll(keepingCapacity: true)
                return events[0 ..< 0]
            }
            throw .systemCall("kevent", errno: errno)
        }
        changes.removeAll(keepingCapacity: true)
        return events[0 ..< Int(count)]
    }

    private func add(_ ident: UInt, _ filter: Int32, _ flags: Int32, fflags: UInt32 = 0) {
        changes.append(kevent(ident: ident, filter: Int16(filter), flags: UInt16(flags), fflags: fflags, data: 0, udata: nil))
    }
}
