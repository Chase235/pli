import GhosttyVt

/// One OSC 7501 program status report, as the program sent it.
/// Strings are decoded but untrusted; strip invisible formatting before showing them.
public struct ProgramStatus: Hashable, Sendable {
    public enum State: Hashable, Sendable {
        case idle, working, done, blocked, error
        /// Not a state: removes the record with this id and every record beneath it.
        case clear
    }

    public enum Kind: Hashable, Sendable {
        case permission, question, auth
    }

    public var state: State
    public var kind: Kind?
    public var progress: Int?
    public var id: String
    public var app: String
    public var title: String
    public var message: String

    public init(
        state: State,
        kind: Kind? = nil,
        progress: Int? = nil,
        id: String = "",
        app: String = "",
        title: String = "",
        message: String = ""
    ) {
        self.state = state
        self.kind = kind
        self.progress = progress
        self.id = id
        self.app = app
        self.title = title
        self.message = message
    }

    init?(_ report: GhosttyTerminalProgramStatus) {
        switch report.state {
        case GHOSTTY_PROGRAM_STATUS_STATE_IDLE: state = .idle
        case GHOSTTY_PROGRAM_STATUS_STATE_WORKING: state = .working
        case GHOSTTY_PROGRAM_STATUS_STATE_DONE: state = .done
        case GHOSTTY_PROGRAM_STATUS_STATE_BLOCKED: state = .blocked
        case GHOSTTY_PROGRAM_STATUS_STATE_ERROR: state = .error
        case GHOSTTY_PROGRAM_STATUS_STATE_CLEAR: state = .clear
        default: return nil
        }
        switch report.kind {
        case GHOSTTY_PROGRAM_STATUS_KIND_PERMISSION: kind = .permission
        case GHOSTTY_PROGRAM_STATUS_KIND_QUESTION: kind = .question
        case GHOSTTY_PROGRAM_STATUS_KIND_AUTH: kind = .auth
        default: kind = nil
        }
        progress = (0...100).contains(report.progress) ? Int(report.progress) : nil
        id = report.id.string
        app = report.app.string
        title = report.title.string
        message = report.message.string
    }
}

/// An OSC 9;4 progress report.
public struct ProgressReport: Hashable, Sendable {
    public enum State: Hashable, Sendable {
        case remove, set, error, indeterminate, pause
    }

    public var state: State
    public var percent: Int?

    public init(state: State, percent: Int? = nil) {
        self.state = state
        self.percent = percent
    }

    init?(_ report: GhosttyTerminalProgressReport) {
        switch report.state {
        case GHOSTTY_TERMINAL_PROGRESS_STATE_REMOVE: state = .remove
        case GHOSTTY_TERMINAL_PROGRESS_STATE_SET: state = .set
        case GHOSTTY_TERMINAL_PROGRESS_STATE_ERROR: state = .error
        case GHOSTTY_TERMINAL_PROGRESS_STATE_INDETERMINATE: state = .indeterminate
        case GHOSTTY_TERMINAL_PROGRESS_STATE_PAUSE: state = .pause
        default: return nil
        }
        percent = (0...100).contains(report.progress) ? Int(report.progress) : nil
    }
}

/// An OSC 9 or OSC 777 desktop notification. The title is empty when the protocol has none.
public struct DesktopNotification: Hashable, Sendable {
    public var title: String
    public var body: String

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }
}

/// One OSC 133 shell integration step.
public enum SemanticPrompt: Hashable, Sendable {
    public enum PromptKind: Hashable, Sendable {
        case primary, right, continuation, secondary
    }

    case promptStart(PromptKind)
    case inputStart
    case outputStart(command: String)
    case commandEnd(exitCode: Int32?, error: String)

    init?(_ event: GhosttyTerminalSemanticPrompt) {
        switch event.kind {
        case GHOSTTY_SEMANTIC_PROMPT_PROMPT_START:
            let kind: PromptKind = switch event.prompt_kind {
            case GHOSTTY_SEMANTIC_PROMPT_PROMPT_RIGHT: .right
            case GHOSTTY_SEMANTIC_PROMPT_PROMPT_CONTINUATION: .continuation
            case GHOSTTY_SEMANTIC_PROMPT_PROMPT_SECONDARY: .secondary
            default: .primary
            }
            self = .promptStart(kind)
        case GHOSTTY_SEMANTIC_PROMPT_INPUT_START:
            self = .inputStart
        case GHOSTTY_SEMANTIC_PROMPT_OUTPUT_START:
            self = .outputStart(command: event.command.string)
        case GHOSTTY_SEMANTIC_PROMPT_COMMAND_END:
            self = .commandEnd(exitCode: event.has_exit_code ? event.exit_code : nil, error: event.error.string)
        default:
            return nil
        }
    }
}

enum TerminalEvent {
    case bell
    case desktopNotification(DesktopNotification)
    case progressReport(ProgressReport)
    case programStatus(ProgramStatus)
    case semanticPrompt(SemanticPrompt)
    case title(String)
    case workingDirectory(String)

    // Must agree with Terminal.enqueue, which folds the next event of the same kind into these.
    var folds: Bool {
        switch self {
        case .bell, .title, .workingDirectory: true
        case .desktopNotification, .progressReport, .programStatus, .semanticPrompt: false
        }
    }
}

public struct RGB: Hashable, Sendable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    init(_ color: GhosttyColorRgb) {
        self.init(red: color.r, green: color.g, blue: color.b)
    }

    var ghostty: GhosttyColorRgb { GhosttyColorRgb(r: red, g: green, b: blue) }
}
