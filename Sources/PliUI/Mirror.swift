import PliDesign
import PliProtocol
import PliRender
import PliTerminal

enum MirrorFault: Error, Hashable, Sendable {
    case snapshot(SnapshotError)
    case outputGap(expected: UInt64, received: UInt64)
    case unreadableSnapshot
    case snapshotTooLarge
    case terminal(TerminalError)
}

/// The app's copy of one on-canvas session's screen, rebuilt from each snapshot and kept current by output.
///
/// A mirror never answers the program: it sets no PTY writer, so only the helper's terminal replies to queries.
/// While a snapshot arrives the previous screen stays up, and output is applied only from the offset the newest
/// snapshot covers. Anything that breaks that chain asks the session for a fresh attach.
@MainActor
final class Mirror {
    enum Outcome: Hashable, Sendable {
        case none
        case updated
        case replaced
        case needsAttach(MirrorFault)
    }

    let scrollbackBytes: Int
    let maxSnapshotBytes: Int
    private(set) var terminal: Terminal?
    private(set) var offset: UInt64 = 0
    /// The palette the screen takes, which a snapshot's own colors never override.
    private(set) var appearance: Appearance
    var onRenderHold: ((Bool) -> Void)?
    private var holdsQuietly = false
    private var receiver = SnapshotReceiver()
    private var replay: Terminal?
    private var assembled: [UInt8] = []
    private var awaiting = true
    private let compactor: HistoryCompactor

    init(
        scrollbackBytes: Int, maxSnapshotBytes: Int = 64 << 20, appearance: Appearance = .graphite,
        compactor: HistoryCompactor = HistoryCompactor()
    ) {
        self.scrollbackBytes = scrollbackBytes
        self.maxSnapshotBytes = maxSnapshotBytes
        self.appearance = appearance
        self.compactor = compactor
        compactor.terminal = { [weak self] in self?.terminal }
    }

    isolated deinit { compactor.stop() }

    /// The screen takes the appearance's defaults and 256 colors, the ones the renderer draws with, as the helper's
    /// terminal does, so a color read from either is the same.
    func setAppearance(_ appearance: Appearance) {
        self.appearance = appearance
        if let terminal { Self.apply(appearance, to: terminal) }
    }

    private static func apply(_ appearance: Appearance, to terminal: Terminal) {
        let theme = RenderTheme(appearance)
        // The theme's palette holds all 256 colors and a color is always valid, so neither call can fail.
        try? terminal.setDefaultColors(foreground: theme.foreground, background: theme.background, cursor: theme.cursor)
        if let palette = theme.palette { try? terminal.setPalette(palette) }
    }

    /// `size` is the helper's grid, which a vt-replay was written for.
    func receive(_ piece: SnapshotPiece, size: TerminalSize) -> Outcome {
        let chunk = SnapshotChunk(format: piece.format, offset: piece.offset, index: piece.index, isLast: piece.isLast, data: piece.data)
        let step: SnapshotReceiver.Step
        do {
            step = try receiver.accept(chunk)
        } catch {
            return fail(.snapshot(error))
        }
        if piece.index == 0 {
            awaiting = true
            replay = nil
            assembled = []
            if piece.format == .vtReplay {
                do {
                    replay = try Terminal(columns: Int(size.columns), rows: Int(size.rows), scrollbackLimitBytes: scrollbackBytes)
                } catch {
                    return fail(.terminal(error))
                }
            }
        }
        switch piece.format {
        case .vtReplay:
            replay?.write(piece.data)
        case .ghosttySnapshot:
            guard assembled.count + piece.data.count <= maxSnapshotBytes else { return fail(.snapshotTooLarge) }
            assembled += piece.data
        }
        guard case .complete(let covered) = step else { return .none }
        let restored: Terminal
        switch piece.format {
        case .vtReplay:
            guard let replay else { return fail(.unreadableSnapshot) }
            restored = replay
        case .ghosttySnapshot:
            do {
                restored = try Terminal(snapshot: assembled, scrollbackLimitBytes: scrollbackBytes)
            } catch {
                return fail(.unreadableSnapshot)
            }
        }
        install(restored, offset: covered)
        return .replaced
    }

    func receive(output bytes: [UInt8], at start: UInt64) -> Outcome {
        guard !awaiting, let terminal else { return .none }
        guard start <= offset else { return .needsAttach(.outputGap(expected: offset, received: start)) }
        let end = start &+ UInt64(bytes.count)
        guard end > offset else { return .none }
        let skip = Int(offset - start)
        bytes[skip...].withUnsafeBytes { terminal.write($0) }
        offset = end
        compactor.noteActivity()
        return .updated
    }

    /// The helper dropped output this side never saw. The current screen stays until the next snapshot lands.
    func resync() {
        awaiting = true
        receiver.reset()
        replay = nil
        assembled = []
    }

    /// Gives a screen just restored from a snapshot the leaf's grid. libghostty-vt ends a hold on resize, so that a
    /// resized screen shows at once, but a snapshot taken inside a program's update has only part of it, and the
    /// leaf keeps its last image until the program ends it (SPEC 8.2).
    func fit(to size: TerminalSize) throws(TerminalError) {
        guard let terminal, terminal.isEnabled(.synchronizedOutput) else { return try resize(to: size) }
        holdsQuietly = true
        defer { holdsQuietly = false }
        try resize(to: size)
        try terminal.setMode(.synchronizedOutput, true)
    }

    /// A fresh screen of `size` holding `text`, for a frame whose program never started, so the frame says why.
    func notice(_ text: String, size: TerminalSize) throws(TerminalError) {
        let screen = try Terminal(columns: Int(size.columns), rows: Int(size.rows), scrollbackLimitBytes: scrollbackBytes)
        install(screen, offset: 0)
        try resize(to: size)
        Array(text.utf8).withUnsafeBytes { screen.write($0) }
    }

    func resize(to size: TerminalSize) throws(TerminalError) {
        guard let terminal, terminal.columns != Int(size.columns) || terminal.rows != Int(size.rows)
            || terminal.cellWidthPixels != Int(size.cellWidth) || terminal.cellHeightPixels != Int(size.cellHeight)
        else { return }
        try terminal.resize(
            columns: Int(size.columns), rows: Int(size.rows),
            cellWidthPixels: max(1, Int(size.cellWidth)), cellHeightPixels: max(1, Int(size.cellHeight)))
    }

    private func install(_ restored: Terminal, offset covered: UInt64) {
        restored.onRenderHold = { [weak self] held in
            guard let self, !self.holdsQuietly else { return }
            self.onRenderHold?(held)
        }
        Self.apply(appearance, to: restored)
        terminal = restored
        offset = covered
        compactor.terminalReplaced()
        awaiting = false
        replay = nil
        assembled = []
    }

    private func fail(_ fault: MirrorFault) -> Outcome {
        receiver.reset()
        replay = nil
        assembled = []
        awaiting = true
        return .needsAttach(fault)
    }
}
