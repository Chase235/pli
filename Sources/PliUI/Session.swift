import Darwin
import Foundation
import PliProtocol
import PliState

/// Why a leaf cannot show its session. Each carries the error that caused it, for the leaf to show.
enum SessionFailure: Error, Hashable, Sendable {
    case noHelper
    case install(InstallError)
    case runtime(String)
    case spawn(SpawnError)
    case link(LinkError)
    case helperExited(ProcessExit)
    case wrongSession(SessionID)
    case mirror(MirrorFault)
    /// The frame's room would not start it, for the reason given.
    case refused(String)
}

/// Where a session's helper stands. `dormant` has no helper and starts one only when its leaf is opened.
enum SessionStatus: Hashable, Sendable {
    case dormant
    case starting
    case connecting
    case live
    case exited(ProcessExit?)
    case failed(SessionFailure)
}

/// What the canvas needs to hear from the session manager. Every call comes on the main thread.
@MainActor
protocol SessionObserver: AnyObject {
    func canvasDidChange()
    func sessionDidChange(_ id: SessionID)
    func mirrorDidChange(_ id: SessionID)
    func mirrorDidUpdate(_ id: SessionID)
    /// Called inside the write that starts or ends the hold, so the renderer can capture first.
    func mirror(_ id: SessionID, didHoldRendering held: Bool)
    /// The session's helper refused a paste as unsafe and waits for ``SessionManager/answerUnsafePaste(_:allow:)``.
    func sessionAsksAboutUnsafePaste(_ id: SessionID)
}

extension SessionObserver {
    func canvasDidChange() {}
    func sessionDidChange(_ id: SessionID) {}
    func mirrorDidChange(_ id: SessionID) {}
    func mirrorDidUpdate(_ id: SessionID) {}
    func mirror(_ id: SessionID, didHoldRendering held: Bool) {}
    func sessionAsksAboutUnsafePaste(_ id: SessionID) {}
}

/// One session as the app tracks it: its record, its helper's state, and while on canvas its mirror.
@MainActor
final class Session {
    var record: SessionRecord
    var status: SessionStatus
    var spawned = false
    /// Its helper answered on its socket as this session and has not been seen to go away, so a Close can reach
    /// it after the link is gone.
    var helperAnswered = false
    var restarting = false
    var link: HelperLink?
    var linkRole: Role?
    var linkID = 0
    var replacedHelper: (link: HelperLink, id: Int)?
    var mirror: Mirror?
    var process: HelperProcess?
    /// Counts the helpers started for this session, so a launch or an exit from an earlier one is ignored.
    var attempt = 0
    var typedAhead: [InputItem] = []
    var cursor = EventCursor()
    var revision: UInt64 = 0
    var acknowledged: UInt64?
    var foreground: String?
    var model: String?
    var title = ""
    var helperSize: TerminalSize?
    var sentSize: TerminalSize?
    var linkHasState = false
    var wantedSize: TerminalSize?
    var attachFailures = 0
    /// Words Claude Code takes on this session's first start only, such as the Setup frame's.
    var firstStart: [String] = []

    init(record: SessionRecord, status: SessionStatus) {
        self.record = record
        self.status = status
    }

    var isConnected: Bool { status == .live || status == .connecting }
    var isRunning: Bool { status == .starting || isConnected }
}

/// Starts helpers on the IO queue: installs the bundled binary once, checks the runtime folder, then spawns.
final class HelperLauncher: @unchecked Sendable {
    // @unchecked: `installed` is read and written only on `queue`; the rest are constants.
    let queue: DispatchQueue
    private let source: URL?
    private let directory: URL
    private let runtime: RuntimeDirectory
    private var installed: URL?

    init(queue: DispatchQueue, source: URL?, directory: URL, runtime: RuntimeDirectory) {
        self.queue = queue
        self.source = source
        self.directory = directory
        self.runtime = runtime
    }

    func launch(
        _ spec: LaunchSpec, events: @escaping @Sendable (HelperProcess.Event) -> Void
    ) -> Result<HelperProcess, SessionFailure> {
        dispatchPrecondition(condition: .onQueue(queue))
        do {
            try Self.prepare(runtime.path)
            let executable = try resolve()
            return .success(try HelperProcess.spawn(executable: executable.path, spec: spec, queue: queue, events: events))
        } catch let failure as SessionFailure {
            return .failure(failure)
        } catch let error as SpawnError {
            return .failure(.spawn(error))
        } catch {
            return .failure(.runtime(String(describing: error)))
        }
    }

    private func resolve() throws -> URL {
        if let installed { return installed }
        guard let source else { throw SessionFailure.noHelper }
        do {
            let url = try HelperInstaller(source: source, directory: directory).install()
            installed = url
            return url
        } catch {
            throw SessionFailure.install(error)
        }
    }

    /// The runtime folder holds every session's socket, so it must be this user's alone.
    static func prepare(_ path: String) throws(SessionFailure) {
        if mkdir(path, 0o700) != 0, errno != EEXIST {
            throw .runtime("cannot create \(path): \(String(cString: strerror(errno)))")
        }
        var info = stat()
        guard lstat(path, &info) == 0 else { throw .runtime("cannot read \(path): \(String(cString: strerror(errno)))") }
        guard info.st_mode & S_IFMT == S_IFDIR, info.st_uid == getuid(), info.st_mode & 0o077 == 0 else {
            throw .runtime("\(path) is not a private folder")
        }
    }
}
