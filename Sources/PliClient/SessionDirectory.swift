import Foundation
import PliProtocol

/// A helper whose socket answered, with the state it reported.
public struct LiveSession: Hashable, Sendable {
    public var info: HelperInfo
    public var state: SessionState

    public init(info: HelperInfo, state: SessionState) {
        self.info = info
        self.state = state
    }
}

/// Reads the runtime directory, where each helper keeps its socket and info file.
public enum SessionDirectory {
    static let maxInfoBytes = 64 << 10

    /// Every readable info file, oldest helper first. A file whose name does not match its session is skipped.
    public static func infos(in runtime: RuntimeDirectory) -> [HelperInfo] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: runtime.path) else { return [] }
        let decoder = JSONDecoder()
        return names.filter(isInfoName).compactMap { name -> HelperInfo? in
            let path = runtime.path + "/" + name
            guard let handle = FileHandle(forReadingAtPath: path) else { return nil }
            defer { try? handle.close() }
            guard let data = try? handle.read(upToCount: maxInfoBytes + 1), data.count <= maxInfoBytes,
                  let info = try? decoder.decode(HelperInfo.self, from: data), name == info.session.short + ".json"
            else { return nil }
            return info
        }.sorted { ($0.started, $0.session) < ($1.started, $1.session) }
    }

    /// Asks a helper for its state. Nil when its socket does not answer as a pli helper within `timeout`.
    public static func probe(_ info: HelperInfo, in runtime: RuntimeDirectory, timeout: Duration = .seconds(1)) -> SessionState? {
        guard let path = try? runtime.socketPath(for: info.session), let connection = try? HelperConnection(path: path) else {
            return nil
        }
        defer { connection.close() }
        let deadline = ContinuousClock.now + timeout
        do {
            try connection.handshake(role: .events, timeout: timeout)
            try connection.send(.attach(Attach(output: false, formats: [])), timeout: timeout)
            while true {
                if case .state(let state) = try connection.receive(until: deadline), state.session == info.session {
                    return state
                }
            }
        } catch {
            return nil
        }
    }

    /// Every helper that answers, oldest first.
    public static func live(in runtime: RuntimeDirectory, timeout: Duration = .seconds(1)) -> [LiveSession] {
        infos(in: runtime).compactMap { info in
            probe(info, in: runtime, timeout: timeout).map { LiveSession(info: info, state: $0) }
        }
    }

    static func isInfoName(_ name: String) -> Bool {
        let bytes = Array(name.utf8)
        guard bytes.count == 13, name.hasSuffix(".json") else { return false }
        return bytes.prefix(8).allSatisfy { (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains($0) || (UInt8(ascii: "a") ... UInt8(ascii: "f")).contains($0) }
    }
}
