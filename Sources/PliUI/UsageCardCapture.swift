import CoreGraphics
import Foundation
import PliDesign
import PliState

/// What a usage card capture shows, on synthetic readings and stats at a fixed time (SPEC 16.2).
public struct UsageCardScene: Sendable {
    public enum Reading: Sendable, CaseIterable {
        case personal, work, ahead, refused, waiting
    }

    public var room: Room
    public var tab: Int
    public var reading: Reading
    public var hasStats: Bool
    public var focusDone: Bool

    public init(room: Room, tab: Int = 0, reading: Reading, hasStats: Bool = true, focusDone: Bool = false) {
        self.room = room
        self.tab = tab
        self.reading = reading
        self.hasStats = hasStats
        self.focusDone = focusDone
    }

    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .gmt
        return calendar
    }()

    static let locale = Locale(identifier: "en_US")

    var state: UsageMonitor.State {
        let now = SidebarCapture.usageNow
        func window(_ used: Double, resetsIn hours: Double, length: TimeInterval = UsageReading.window) -> UsageReading.Window {
            UsageReading.Window(used: used, resetsAt: now.addingTimeInterval(hours * 3600), length: length)
        }
        let off = UsageReading.Extra(enabled: false, reason: "out_of_credits")
        switch reading {
        case .personal:
            return .reading(UsageReading(week: window(0.41, resetsIn: 70), fable: window(0.12, resetsIn: 70), plan: "max", extra: off))
        case .work:
            return .reading(UsageReading(
                week: window(0.06, resetsIn: 70), fable: window(0.02, resetsIn: 70), session: window(0.34, resetsIn: 2.2, length: UsageReading.session),
                plan: "team", extra: UsageReading.Extra(enabled: true, used: 1240, limit: 5000)))
        case .ahead:
            return .reading(UsageReading(
                week: window(0.82, resetsIn: 70), fable: window(1, resetsIn: 70), session: window(0.97, resetsIn: 0.6, length: UsageReading.session),
                plan: "max", extra: off))
        case .refused: return .none
        case .waiting: return .waiting
        }
    }

    /// Thirty-four weeks of synthetic days, quieter at weekends, with four models in the last month.
    var stats: UsageStats? {
        guard hasStats else { return nil }
        let calendar = Self.calendar
        let today = calendar.startOfDay(for: SidebarCapture.usageNow)
        let through = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        var days: [Date: UsageStats.Day] = [:]
        var seed: UInt64 = 7
        for back in 0..<238 {
            guard let date = calendar.date(byAdding: .day, value: -back, to: through) else { continue }
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            let roll = Int(seed >> 33) % 100
            let weekend = calendar.isDateInWeekend(date)
            guard roll >= (weekend ? 55 : 12) else { continue }
            let messages = (weekend ? 300 : 900) + roll * (weekend ? 18 : 61)
            days[date] = UsageStats.Day(messages: messages, sessions: 3 + roll / 4, toolCalls: messages * 3 / 4)
        }
        let models = [
            UsageStats.Model(id: "claude-opus-5-5", recent: 17_540_000_000, allTime: 28_225_682_715),
            UsageStats.Model(id: "claude-fable-5-2", recent: 2_480_000_000, allTime: 2_485_901_200),
            UsageStats.Model(id: "claude-sonnet-5-5", recent: 610_000_000, allTime: 1_619_615_741),
            UsageStats.Model(id: "claude-haiku-5-5", recent: 120_000_000, allTime: 377_652_231),
        ]
        return UsageStats(
            through: through, days: days, totalSessions: days.values.reduce(0) { $0 + $1.sessions } + 140,
            totalMessages: days.values.reduce(0) { $0 + $1.messages } + 41_000, hours: [9: 410, 11: 820, 14: 1_310, 16: 990, 22: 120],
            models: models)
    }
}

extension CanvasCapture {
    /// The scene with the scrim and the usage card over it.
    public func renderUsageCard(
        over scene: CaptureScene, window: CGSize, card state: UsageCardScene
    ) throws(CaptureError) -> (image: CGImage, blurDrawn: Bool) {
        var drawing = UsageCardDrawing(
            palette: appearance, room: state.room, tab: UsageTab(rawValue: state.tab) ?? .usage, state: state.state,
            readAt: state.reading == .refused || state.reading == .waiting ? nil : SidebarCapture.usageNow.addingTimeInterval(-240),
            stats: state.stats, now: SidebarCapture.usageNow)
        drawing.focused = state.focusDone ? .done : .tab(drawing.tab)
        drawing.showsFocus = state.focusDone
        return try renderUsageCard(over: scene, window: window, drawing: drawing)
    }

    /// The card for a drawing given whole, as a room's own reading needs.
    func renderUsageCard(
        over scene: CaptureScene, window: CGSize, drawing: UsageCardDrawing
    ) throws(CaptureError) -> (image: CGImage, blurDrawn: Bool) {
        let layers = UsageCardLayer()
        var drawing = drawing
        drawing.scale = scale
        return try renderOverlayCard(over: scene, window: window, cardSize: UsageCardGeometry().size) { card in
            card.content.addSublayer(layers)
            layers.update(drawing, calendar: UsageCardScene.calendar, locale: UsageCardScene.locale)
        }
    }
}
