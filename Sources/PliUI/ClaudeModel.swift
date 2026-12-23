import Foundation
import PliProtocol
import PliState

/// The model a Claude frame's session last answered with, as SPEC 11.1 has it, read from the transcript Claude Code
/// writes under the session id pli started it with. Anthropic does not document the layout; Claude Code 2.1.341
/// writes one JSON object a line to a session's file in its project folder, and each reply is a line whose `type`
/// is `assistant` and whose `message.model` names the model.
enum ClaudeModel {
    static let tailLimit = 4 << 20

    /// The model's name as the sidebar shows it, or nil for a session that has not answered yet or a model that is not
    /// one of Claude's families.
    static func read(configDirectory: String, worktree: String, session: UUID) -> String? {
        guard let transcript = transcript(configDirectory: configDirectory, worktree: worktree, session: session),
              let id = lastModel(in: transcript)
        else { return nil }
        return name(id)
    }

    /// Claude Code names a project's folder by its working directory, each character that is not a letter or a digit
    /// written as `-`. A path too long for one folder name is shortened by Claude Code's own rule, which pli does not
    /// repeat: it looks for the session's file in every project folder instead.
    static func folder(_ worktree: String) -> String {
        String(worktree.unicodeScalars.map { scalar in
            scalar.isASCII && CharacterSet.alphanumerics.contains(scalar) ? Character(scalar) : "-"
        })
    }

    static func transcript(configDirectory: String, worktree: String, session: UUID) -> URL? {
        let projects = URL(fileURLWithPath: configDirectory, isDirectory: true).appendingPathComponent("projects", isDirectory: true)
        let file = session.uuidString.lowercased() + ".jsonl"
        let direct = projects.appendingPathComponent(folder(worktree), isDirectory: true).appendingPathComponent(file)
        let manager = FileManager.default
        if manager.fileExists(atPath: direct.path) { return direct }
        guard let folders = try? manager.contentsOfDirectory(atPath: projects.path) else { return nil }
        return folders.lazy.map { projects.appendingPathComponent($0, isDirectory: true).appendingPathComponent(file) }
            .first { manager.fileExists(atPath: $0.path) }
    }

    /// The `message.model` of the last reply in the transcript, read from its end. A subagent's reply and a
    /// `<synthetic>` one, which Claude Code writes for an interruption or an error, do not count.
    static func lastModel(in url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let size = try? handle.seekToEnd(), size > 0 else { return nil }
        var span = UInt64(64 << 10)
        while true {
            let start = size > span ? size - span : 0
            guard (try? handle.seek(toOffset: start)) != nil, let data = try? handle.readToEnd() else { return nil }
            var lines = data.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: true)
            // A read that starts inside the file may start inside a line.
            if start > 0, !lines.isEmpty { lines.removeFirst() }
            for line in lines.reversed() {
                if let model = model(ofReply: line) { return model }
            }
            guard start > 0, span < UInt64(tailLimit) else { return nil }
            span *= 4
        }
    }

    private static let replyMarker = Data(#""type":"assistant""#.utf8)

    private static func model(ofReply line: Data.SubSequence) -> String? {
        guard line.range(of: replyMarker) != nil,
              let object = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
              object["type"] as? String == "assistant", object["isSidechain"] as? Bool != true,
              let message = object["message"] as? [String: Any], let model = message["model"] as? String,
              !model.hasPrefix("<")
        else { return nil }
        return model
    }

    static func name(_ id: String) -> String? {
        let words = id.lowercased().split { !$0.isLetter }
        return ["fable", "opus", "sonnet", "haiku"].first { words.contains(Substring($0)) }?.capitalized
    }

    /// One variable from the environment a process started with, read through `KERN_PROCARGS2`: the argument count,
    /// the executable's path and its padding, the arguments, then the environment, each string ending in a zero byte.
    /// Apple's platform binaries report no environment this way; Claude Code's does.
    static func environment(of pid: pid_t, named name: String) -> String? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0 else { return nil }
        return environment(in: Array(buffer.prefix(size)), named: name)
    }

    static func environment(in buffer: [UInt8], named name: String) -> String? {
        let size = buffer.count
        guard size > MemoryLayout<Int32>.size else { return nil }
        let argc = buffer.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        var index = MemoryLayout<Int32>.size
        while index < size, buffer[index] != 0 { index += 1 }
        while index < size, buffer[index] == 0 { index += 1 }
        var skipped: Int32 = 0
        while index < size, skipped < argc {
            while index < size, buffer[index] != 0 { index += 1 }
            index += 1
            skipped += 1
        }
        let prefix = Array((name + "=").utf8)
        while index < size {
            let start = index
            while index < size, buffer[index] != 0 { index += 1 }
            guard index > start else { return nil }
            let entry = buffer[start..<index]
            if entry.starts(with: prefix) { return String(decoding: entry.dropFirst(prefix.count), as: UTF8.self) }
            index += 1
        }
        return nil
    }
}

/// Finds the Claude Code process in a frame, whether pli started it or the owner typed `claude` into a shell frame.
/// Claude Code writes `sessions/<pid>.json` in its config folder for each live process, with its session id and the
/// folder it runs in, and every program in a frame inherits `PLI_SESSION`, the frame's id, from its helper.
final class ClaudeSessions: @unchecked Sendable {
    private struct Live: Decodable {
        let pid: Int32
        let sessionId: UUID
        let cwd: String
        let startedAt: Double?
        let updatedAt: Double?
    }

    /// The frame each live process runs in, by config folder, pid and start time, since a process's environment never
    /// changes. Only the session manager's io queue touches it.
    private var frames: [String: [String: String]] = [:]
    private let frameOf: (pid_t) -> String?

    init(frameOf: @escaping (pid_t) -> String? = { ClaudeModel.environment(of: $0, named: "PLI_SESSION") }) {
        self.frameOf = frameOf
    }

    func model(configDirectory: String, frame: SessionID, worktree: String, session: UUID?) -> String? {
        model(
            configDirectory: configDirectory, running: conversation(configDirectory: configDirectory, frame: frame), worktree: worktree,
            session: session)
    }

    /// The model of the conversation running in a frame, or with none of the session pli started the frame with.
    func model(configDirectory: String, running: Conversation?, worktree: String, session: UUID?) -> String? {
        if let running {
            return ClaudeModel.read(configDirectory: configDirectory, worktree: running.folder, session: running.session)
        }
        guard let session else { return nil }
        return ClaudeModel.read(configDirectory: configDirectory, worktree: worktree, session: session)
    }

    /// The conversation of the Claude Code process running in a frame, the one updated last when there are several.
    func conversation(configDirectory: String, frame: SessionID) -> Conversation? {
        live(configDirectory: configDirectory, frame: frame).map { Conversation(session: $0.sessionId, folder: $0.cwd) }
    }

    private func live(configDirectory: String, frame: SessionID) -> Live? {
        let folder = URL(fileURLWithPath: configDirectory, isDirectory: true).appendingPathComponent("sessions", isDirectory: true)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return nil }
        let known = frames[configDirectory] ?? [:]
        var seen: [String: String] = [:]
        var mine: [Live] = []
        for name in names where name.hasSuffix(".json") {
            guard let data = try? Data(contentsOf: folder.appendingPathComponent(name)),
                  let live = try? JSONDecoder().decode(Live.self, from: data), kill(live.pid, 0) == 0 || errno == EPERM
            else { continue }
            let key = "\(live.pid):\(live.startedAt ?? 0)"
            let owner = known[key] ?? frameOf(live.pid) ?? ""
            seen[key] = owner
            if owner == frame.description { mine.append(live) }
        }
        frames[configDirectory] = seen
        return mine.max { ($0.updatedAt ?? 0) < ($1.updatedAt ?? 0) }
    }
}
