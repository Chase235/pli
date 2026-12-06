import Darwin

/// The program in front of a session's PTY. A nil `pid` is the session's own shell.
struct Foreground: Hashable, Sendable {
    var pid: pid_t?
    var name: String?

    static let shell = Foreground(pid: nil, name: nil)
}

/// Reads which program holds a PTY's foreground.
///
/// Under `sh -c` the shell has no job control, so its children share its process group and `tcgetpgrp` alone names
/// the shell. A group other than the shell's is a job in front, named by its leader or, once the leader is gone,
/// by a live member. A job with no live member has ended and the shell is about to take the terminal back. In the
/// shell's own group the newest live child of the shell is in front, and with none the shell is.
struct ForegroundProbe {
    let master: Int32
    let shell: pid_t
    private var pids: [pid_t] = Array(repeating: 0, count: 256)

    init(master: Int32, shell: pid_t) {
        self.master = master
        self.shell = shell
    }

    /// Nil when the PTY has no foreground group, as after its session ended.
    mutating func read() -> Foreground? {
        let group = tcgetpgrp(master)
        guard group > 0 else { return nil }
        if group != shell {
            if let leader = Self.info(group), leader.pbi_status != UInt32(SZOMB) {
                return Foreground(pid: group, name: Self.name(leader))
            }
            let count = pids.withUnsafeMutableBytes { proc_listpgrppids(group, $0.baseAddress, Int32($0.count)) }
            return newest(count: count, group: group) ?? .shell
        }
        let count = pids.withUnsafeMutableBytes { proc_listchildpids(shell, $0.baseAddress, Int32($0.count)) }
        return newest(count: count, group: group) ?? .shell
    }

    /// The newest live process among the first `count` listed, in `group`.
    private func newest(count: Int32, group: pid_t) -> Foreground? {
        var newest: (pid: pid_t, info: proc_bsdinfo)?
        for pid in pids.prefix(max(0, min(Int(count), pids.count))) where pid > 0 {
            guard let info = Self.info(pid), info.pbi_pgid == UInt32(group), info.pbi_status != UInt32(SZOMB) else { continue }
            if let current = newest, Self.started(current.info) >= Self.started(info) { continue }
            newest = (pid, info)
        }
        return newest.map { Foreground(pid: $0.pid, name: Self.name($0.info)) }
    }

    private static func info(_ pid: pid_t) -> proc_bsdinfo? {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        return proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size ? info : nil
    }

    private static func started(_ info: proc_bsdinfo) -> (UInt64, UInt64) {
        (info.pbi_start_tvsec, info.pbi_start_tvusec)
    }

    private static func name(_ info: proc_bsdinfo) -> String? {
        var info = info
        let long = withUnsafeBytes(of: &info.pbi_name) { text($0) }
        if let long, !long.isEmpty { return long }
        return withUnsafeBytes(of: &info.pbi_comm) { text($0) }
    }

    private static func text(_ raw: UnsafeRawBufferPointer) -> String? {
        let bytes = raw.prefix { $0 != 0 }
        return bytes.isEmpty ? nil : String(decoding: bytes, as: UTF8.self)
    }
}
