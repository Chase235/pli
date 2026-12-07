import AppKit
import PliDesign
import QuartzCore

/// The faces the gauges set, made on the main actor by the sidebar and handed in.
struct GaugeType {
    let numeral: NSFont
    let label: NSFont
    let kern: CGFloat

    /// The same faces at `factor` times their size, for a grown dial.
    func grown(_ factor: CGFloat) -> GaugeType {
        guard factor != 1 else { return self }
        func sized(_ font: NSFont) -> NSFont { NSFont(descriptor: font.fontDescriptor, size: font.pointSize * factor) ?? font }
        return GaugeType(numeral: sized(numeral), label: sized(label), kern: kern * factor)
    }
}

/// One dial of SPEC 11.12. The pace mark sits under the fill, so the fill reads first where they cross.
final class GaugeDial: QuietLayer {
    struct Value: Equatable {
        var used: Double
        var elapsed: Double
    }

    enum Face: Equatable {
        case blank
        case noReading
        case value(Value)
    }

    let minor = QuietShapeLayer()
    let major = QuietShapeLayer()
    let limitTick = QuietShapeLayer()
    let pace = QuietShapeLayer()
    let fill = QuietShapeLayer()
    let label = TextLayer()
    let numeral = TextLayer()
    private(set) var title = ""
    private var ticksDiameter: CGFloat = 0

    init(title: String) {
        self.title = title
        super.init()
        for layer in [minor, major, limitTick, pace, fill] {
            layer.fillColor = nil
            layer.lineCap = .butt
            addSublayer(layer)
        }
        addSublayer(label)
        addSublayer(numeral)
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func draw(_ face: Face, diameter: CGFloat, tokens: AppearanceTokens, type: GaugeType, scale: CGFloat) {
        let gauge = Metrics.Gauge.self
        let size = gauge.scale(diameter)
        let grow = gauge.growth(diameter)
        let type = type.grown(grow)
        let center = CGPoint(x: diameter / 2, y: gauge.center * size)
        if ticksDiameter != diameter {
            ticksDiameter = diameter
            minor.path = Self.ticks(gauge.minors, from: gauge.minorInner * size, to: gauge.tickOuter * size, center: center)
            major.path = Self.ticks(gauge.majors, from: gauge.majorInner * size, to: gauge.tickOuter * size, center: center)
            limitTick.path = Self.ticks([gauge.limit], from: gauge.majorInner * size, to: gauge.tickOuter * size, center: center)
        }
        minor.isHidden = diameter < gauge.minorTicksFloor
        stroke(minor, tokens[.textFaint], gauge.minorWeight * grow, scale)
        stroke(major, tokens[.textFaint], gauge.majorWeight * grow, scale)
        stroke(limitTick, tokens[.textDim], gauge.majorWeight * grow, scale)

        label.set(title, font: type.label, color: tokens[.textFaint], kern: type.kern, alignment: .center, scale: scale)
        label.place(x: 0, baseline: center.y - gauge.labelRise * grow, width: diameter, font: type.label)

        guard case .value(let value) = face else {
            pace.isHidden = true
            fill.isHidden = true
            numeral.isHidden = face == .blank
            numeral.set("No reading", font: type.label, color: tokens[.textFaint], alignment: .center, scale: scale)
            numeral.place(x: 0, baseline: center.y + type.label.capHeight / 2, width: diameter, font: type.label)
            return
        }
        let warns = gauge.warns(used: value.used, elapsed: value.elapsed)
        let ink = warns ? tokens[.limit] : tokens[.text]
        pace.isHidden = !gauge.showsPace(elapsed: value.elapsed)
        pace.path = Self.ticks([value.elapsed], from: gauge.paceInner * size, to: gauge.paceOuter * size, center: center)
        stroke(pace, tokens[.textDim], gauge.paceWeight * grow, scale)
        fill.isHidden = value.used <= 0
        fill.path = Self.arc(to: value.used, radius: gauge.fillRadius * size, center: center)
        stroke(fill, ink, gauge.fillWeight * grow, scale)
        numeral.isHidden = false
        numeral.set(Self.percent(value.used), font: type.numeral, color: ink, alignment: .center, scale: scale)
        numeral.place(x: 0, baseline: center.y + type.numeral.capHeight / 2, width: diameter, font: type.numeral)
    }

    static func percent(_ used: Double) -> String { "\(Int((max(used, 0) * 100).rounded()))%" }

    private func stroke(_ layer: CAShapeLayer, _ color: CGColor, _ width: CGFloat, _ scale: CGFloat) {
        layer.strokeColor = color
        layer.lineWidth = width
        layer.contentsScale = scale
    }

    static func ticks(_ shares: [Double], from inner: CGFloat, to outer: CGFloat, center: CGPoint) -> CGPath {
        let path = CGMutablePath()
        for share in shares {
            path.move(to: Metrics.Gauge.point(share, radius: inner, center: center))
            path.addLine(to: Metrics.Gauge.point(share, radius: outer, center: center))
        }
        return path
    }

    /// Angles here run clockwise from 12, and y grows downward, so a CGPath angle is the gauge's less a quarter turn.
    static func arc(to share: Double, radius: CGFloat, center: CGPoint) -> CGPath {
        let radians = { (degrees: CGFloat) in (degrees - 90) * .pi / 180 }
        let path = CGMutablePath()
        path.addArc(
            center: center, radius: radius, startAngle: radians(Metrics.Gauge.angle(0)), endAngle: radians(Metrics.Gauge.angle(share)),
            clockwise: false)
        return path
    }
}

/// The week and Fable dials with the reset line and the updated line centered under the pair, above the wordmark
/// plate.
final class UsageGauges: QuietLayer {
    let week = GaugeDial(title: "Week")
    let fable = GaugeDial(title: "Fable")
    let reset = TextLayer()
    let updated = TextLayer()

    override init() {
        super.init()
        addSublayer(week)
        addSublayer(fable)
        addSublayer(reset)
        addSublayer(updated)
    }

    override init(layer: Any) {
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// The band's height in a card `width` across, or nil when two dials no longer fit beside each other.
    static func height(cardWidth width: CGFloat) -> CGFloat? {
        let diameter = Metrics.Gauge.diameter(cardWidth: width)
        return diameter >= Metrics.Gauge.smallest ? Metrics.Gauge.band(diameter).rounded(.up) : nil
    }

    func draw(
        _ state: UsageMonitor.State, readAt: Date? = nil, now: Date, width: CGFloat, tokens: AppearanceTokens, type: GaugeType, scale: CGFloat
    ) {
        let diameter = Metrics.Gauge.diameter(cardWidth: width)
        let padding = Metrics.Sidebar.padding
        let cell = Metrics.Gauge.cell(diameter)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        week.frame = CGRect(x: padding, y: 0, width: diameter, height: cell)
        fable.frame = CGRect(x: width - padding - diameter, y: 0, width: diameter, height: cell)
        let faces = Self.faces(state, now: now)
        week.draw(faces.week, diameter: diameter, tokens: tokens, type: type, scale: scale)
        fable.draw(faces.fable, diameter: diameter, tokens: tokens, type: type, scale: scale)
        var lines: [(TextLayer, String)] = []
        if case .reading(let reading) = state {
            if let date = reading.reset { lines.append((reset, Self.resetText(date))) }
            if let readAt { lines.append((updated, Self.updatedText(readAt, now: now))) }
        }
        reset.isHidden = true
        updated.isHidden = true
        // The lines stack from the reset line's place, so the updated line rises when no reset is known.
        for (index, (layer, text)) in lines.enumerated() {
            layer.isHidden = false
            layer.set(text, font: type.label, color: tokens[.textFaint], kern: type.kern, alignment: .center, scale: scale)
            let baseline = Metrics.Gauge.resetBaseline(diameter) + CGFloat(index) * Metrics.Gauge.lineGap
            layer.place(x: padding, baseline: baseline, width: width - 2 * padding, font: type.label)
        }
        CATransaction.commit()
    }

    /// When the reading was taken, in the owner's clock, with its day when it was not taken today. The usage card's
    /// foot uses the same words.
    static func updatedText(
        _ date: Date, now: Date, locale: Locale = .autoupdatingCurrent, calendar: Calendar = .autoupdatingCurrent
    ) -> String {
        let time = UsageCardText.time(date, locale: locale, calendar: calendar)
        guard !calendar.isDate(date, inSameDayAs: now) else { return "updated " + time }
        return "updated " + UsageCardText.day(date, locale: locale, calendar: calendar) + " " + time
    }

    static func faces(_ state: UsageMonitor.State, now: Date) -> (week: GaugeDial.Face, fable: GaugeDial.Face) {
        switch state {
        case .waiting: return (.blank, .blank)
        case .none: return (.noReading, .noReading)
        case .reading(let reading):
            func face(_ window: UsageReading.Window?) -> GaugeDial.Face {
                guard let window else { return .noReading }
                return .value(GaugeDial.Value(used: window.used, elapsed: window.elapsed(at: now)))
            }
            return (face(reading.week), face(reading.fable))
        }
    }

    /// The `j` skeleton keeps the owner's clock: "Sat 4:59 PM" on a 12-hour Mac, "Sat 16:59" on a 24-hour one.
    static func resetText(_ date: Date, locale: Locale = .autoupdatingCurrent, timeZone: TimeZone = .autoupdatingCurrent) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEEjmm")
        return "resets " + formatter.string(from: date)
    }
}
