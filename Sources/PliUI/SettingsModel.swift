import PliUsage
import AppKit
import PliDesign
import PliTerminal

/// The three app icons (SPEC 11.6), kept under the user defaults key `appIcon`.
public enum AppIcon: String, CaseIterable, Sendable {
    case field
    case petals
    case moon

    static let defaultsKey = "appIcon"

    public var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }

    static func stored(_ defaults: UserDefaults) -> AppIcon {
        defaults.string(forKey: defaultsKey).flatMap(AppIcon.init(rawValue:)) ?? .field
    }
}

/// Which Option keys send Alt (SPEC 8.4), kept under the user defaults key `optionKey`.
public enum OptionKey: String, CaseIterable, Sendable {
    case both
    case left
    case none

    static let defaultsKey = "optionKey"

    var title: String {
        switch self {
        case .both: "Both send Alt"
        case .left: "Left sends Alt"
        case .none: "Both compose"
        }
    }

    var alt: OptionAsAlt {
        switch self {
        case .both: .always
        case .left: .leftOnly
        case .none: .never
        }
    }

    static func stored(_ defaults: UserDefaults) -> OptionKey {
        defaults.string(forKey: defaultsKey).flatMap(OptionKey.init(rawValue:)) ?? .both
    }
}

/// What settings holds and changes. Each choice applies the moment it is made: the icon and the Option key are kept in
/// the user defaults and handed to the app, and the text size runs the commands behind Cmd-plus, Cmd-minus and Cmd-0.
/// The palette is the room's, so settings offers no choice of it (SPEC 11.13).
@MainActor
final class SettingsModel {
    private let defaults: UserDefaults
    private let commands: CommandRegistry
    private let size: () -> Double
    private let textFrames: () -> Int
    private let applyIcon: (AppIcon) -> Void
    private let applyOption: (OptionKey) -> Void
    private(set) var icon: AppIcon
    private(set) var optionKey: OptionKey
    private(set) var sharesUsage: Bool
    let version: String

    init(
        defaults: UserDefaults, commands: CommandRegistry, pointSize: @escaping () -> Double,
        framesShowingText: @escaping () -> Int, applyIcon: @escaping (AppIcon) -> Void, applyOption: @escaping (OptionKey) -> Void,
        bundle: Bundle = .main
    ) {
        self.defaults = defaults
        self.commands = commands
        size = pointSize
        textFrames = framesShowingText
        self.applyIcon = applyIcon
        self.applyOption = applyOption
        icon = AppIcon.stored(defaults)
        optionKey = OptionKey.stored(defaults)
        sharesUsage = UsageDefaults.isSharing(defaults)
        let info = bundle.infoDictionary ?? [:]
        let short = info["CFBundleShortVersionString"] as? String, build = info["CFBundleVersion"] as? String
        version = short.map { "pli \($0)" + (build.map { " (\($0))" } ?? "") } ?? "pli development build"
    }

    var pointSize: Double { size() }
    var framesShowingText: Int { textFrames() }
    var isDefaultSize: Bool { pointSize == Double(Typography.grid) }
    var canGrow: Bool { pointSize < Double(Typography.gridSizes.upperBound) }
    var canShrink: Bool { pointSize > Double(Typography.gridSizes.lowerBound) }

    func choose(_ icon: AppIcon) {
        self.icon = icon
        defaults.set(icon.rawValue, forKey: AppIcon.defaultsKey)
        applyIcon(icon)
    }

    func choose(_ key: OptionKey) {
        optionKey = key
        defaults.set(key.rawValue, forKey: OptionKey.defaultsKey)
        applyOption(key)
    }

    /// The usage counts (docs/analytics-design.md). The counter reads the key at its next check, so turning it off
    /// stops every send from that moment.
    func choose(sharing: Bool) {
        sharesUsage = sharing
        defaults.set(sharing, forKey: UsageDefaults.sharing)
    }

    func smaller() { commands.perform(.smallerFont) }
    func bigger() { commands.perform(.biggerFont) }
    func reset() { commands.perform(.actualFontSize) }

    /// "Up to 3 frames show their text on this display", for the size the canvas has now. The cap is the most frames that
    /// all show their text, and a canvas of more frames shows fewer, so the line is a ceiling. The canvas holds ten
    /// either way, and the frames past those show their names (SPEC 5).
    var textNote: String { Self.textNote(frames: framesShowingText) }

    nonisolated static func textNote(frames count: Int) -> String {
        count == 1 ? "Up to 1 frame shows its text on this display" : "Up to \(count) frames show their text on this display"
    }

    var sizeText: String { "\(Int(pointSize.rounded())) pt" }
}
