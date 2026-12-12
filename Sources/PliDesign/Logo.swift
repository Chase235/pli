import CoreGraphics
import Foundation

/// Logo A (SPEC 11.4): the wordmark and a terminal frame after its i. Points run top down from the cap line. The frame
/// is laid out upright and sheared about the baseline like the letters, so its left side runs parallel to the i.
public enum Logo {
    public static let baseline: CGFloat = 28.2898
    public static let xHeight: CGFloat = 7.07246
    public static let descender: CGFloat = 35.3622

    /// Run over rise of the letters' stems, the mean of the l's and the i's right edges: 10.50 degrees.
    public static let slant: CGFloat = {
        let l = (37.6365 - 32.3991) / baseline
        let i = (45.7466 - 41.809) / (baseline - xHeight)
        return (l + i) / 2
    }()

    /// The l to i gap, the mean of its width at the baseline and at the x-height.
    public static let gap: CGFloat = {
        let l = (37.6365 - 32.3991) / baseline
        let atBaseline = 35.4629 - 32.3991
        let atXHeight = 39.4005 - (32.3991 + l * (baseline - xHeight))
        return (atBaseline + atXHeight) / 2
    }()

    /// The frame stands this far after the i: the l to i gap times the golden ratio, so the mark reads apart from the word.
    public static var frameGap: CGFloat { gap * Metrics.Plate.ratio }

    static let iRight: CGFloat = 41.809

    public static func shear(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x + slant * (baseline - point.y), y: point.y)
    }

    public static func unshear(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - slant * (baseline - point.y), y: point.y)
    }

    public enum Frame {
        public static var x: CGFloat { iRight + frameGap }
        public static let height: CGFloat = baseline
        public static var width: CGFloat { 1.25 * height }
        public static let radius: CGFloat = 4.6
        public static let inset: CGFloat = 5.2
    }

    public enum Prompt {
        public static let height: CGFloat = 7.6
        public static let width: CGFloat = 3.9
        public static let thickness: CGFloat = 2.7
        public static let space: CGFloat = 1.5
        public static let cursorWidth: CGFloat = 5.4
        /// The cursor's and every line's stroke: the chevron's arm measured square to it.
        public static var stroke: CGFloat { thickness * sin(atan2(height / 2, width)) }
        public static var midline: CGFloat { Frame.inset + height / 2 }
        public static var cursorStart: CGFloat { Frame.inset + width + thickness + space }
    }

    public struct Bar: Sendable, Hashable {
        public let x: CGFloat
        public let width: CGFloat
        public let midline: CGFloat
    }

    /// The command's two words, typed one key at a time. Each word's keys share its width evenly.
    public static let words: [(bar: Bar, keys: Int)] = [
        (Bar(x: Prompt.cursorStart, width: 5.0, midline: Prompt.midline), 3),
        (Bar(x: Prompt.cursorStart + 5.0 + Prompt.space, width: 3.2, midline: Prompt.midline), 2),
    ]

    public static var keyCount: Int { words.map(\.keys).reduce(0, +) + words.count - 1 }

    public static let output: [Bar] = [
        Bar(x: 5.2, width: 7.6, midline: 15.3), Bar(x: 14.3, width: 4.0, midline: 15.3), Bar(x: 19.8, width: 6.2, midline: 15.3),
        Bar(x: 5.2, width: 4.6, midline: 18.9), Bar(x: 11.3, width: 9.0, midline: 18.9),
    ]

    /// The last line prints a square, a circle and a triangle, Kandinsky's pairing from the Bauhaus.
    public enum Shapes {
        public static let size: CGFloat = 3.6
        public static let midline: CGFloat = 23.0
        public static let x: [CGFloat] = [5.2, 5.2 + size + 1.7, 5.2 + 2 * size + 3.4]
        /// The triangle is a little wider than tall, so it holds its own beside the other two.
        public static let triangleWidth: CGFloat = size * 1.12
    }

    /// The drawn box, from the p's foot to the frame's rightmost point on its top right curve.
    public static let size = CGSize(width: framePath(.rest).boundingBoxOfPath.maxX, height: descender)

    /// The sweep runs upright, from the p's descender foot, the drawing's leftmost point, to the frame's right edge.
    public static var sweepStart: CGFloat { unshear(CGPoint(x: 0, y: descender)).x }
    public static var sweepEnd: CGFloat { Frame.x + Frame.width }

    public struct Screen: Sendable, Hashable {
        public var typed: Int
        public var showsCursor: Bool
        public var printed: Int

        public init(typed: Int, showsCursor: Bool, printed: Int) {
            self.typed = typed
            self.showsCursor = showsCursor
            self.printed = printed
        }

        public static let rest = Screen(typed: 0, showsCursor: true, printed: 0)
        public static var done: Screen { Screen(typed: keyCount, showsCursor: false, printed: output.count) }

        public var command: (bars: [Bar], cursor: CGFloat) {
            var bars: [Bar] = []
            var left = typed
            var cursor = Prompt.cursorStart
            for (index, word) in words.enumerated() {
                guard left > 0 else { break }
                let keys = min(left, word.keys)
                let width = word.bar.width * CGFloat(keys) / CGFloat(word.keys)
                bars.append(Bar(x: word.bar.x, width: width, midline: word.bar.midline))
                cursor = word.bar.x + width
                left -= keys
                if left > 0, index + 1 < words.count {
                    cursor = words[index + 1].bar.x
                    left -= 1
                }
            }
            return (bars, cursor)
        }
    }

    public struct Beat: Sendable, Hashable {
        public let time: TimeInterval
        public let screen: Screen
    }

    public struct Run: Sendable, Hashable {
        public let fill: Splash.Keyframes
        public let beats: [Beat]
        public let landings: [TimeInterval]
        public let landing: TimeInterval

        public init(fill: Splash.Keyframes, beats: [Beat], landings: [TimeInterval], landing: TimeInterval) {
            self.fill = fill
            self.beats = beats
            self.landings = landings
            self.landing = landing
        }

        public var duration: TimeInterval { fill.duration }

        public func screen(at time: TimeInterval) -> Screen {
            beats.last { $0.time <= time + 1e-9 }?.screen ?? .rest
        }

        public func scaled(from start: TimeInterval, by factor: Double) -> Run {
            func map(_ time: TimeInterval) -> TimeInterval { max(0, time - start) * factor }
            var times: [TimeInterval] = [], values: [CGFloat] = [], curves: [TimingCurve] = []
            for (index, time) in fill.times.enumerated() {
                let mapped = map(time)
                if let last = times.last, last == mapped {
                    values[values.count - 1] = fill.values[index]
                    continue
                }
                if index > 0, !times.isEmpty { curves.append(fill.curves[index - 1]) }
                times.append(mapped)
                values.append(fill.values[index])
            }
            return Run(
                fill: Splash.Keyframes(times: times, values: values, curves: curves),
                beats: beats.map { Beat(time: map($0.time), screen: $0.screen) },
                landings: landings.map(map), landing: landing * factor)
        }

        /// SPEC 12.5: the command types in the slow eighth and the output prints in the fast part.
        public static let splash: Run = {
            let keys: [TimeInterval] = [0.55, 0.78, 1.01, 1.30, 1.53, 1.76]
            let prints: [TimeInterval] = [2.28, 2.34, 2.40, 2.47, 2.53]
            var beats = [Beat(time: 0, screen: .rest)]
            beats += keys.enumerated().map { Beat(time: $1, screen: Screen(typed: $0 + 1, showsCursor: true, printed: 0)) }
            beats.append(Beat(time: Splash.Time.firstEighthEnd, screen: Screen(typed: keyCount, showsCursor: false, printed: 0)))
            beats += prints.enumerated().map { Beat(time: $1, screen: Screen(typed: keyCount, showsCursor: false, printed: $0 + 1)) }
            let landing = Motion.markDuration
            let last = Splash.Time.fullEnd - 0.01 - landing
            return Run(
                fill: Splash.keyframes(.fill), beats: beats, landings: [last - 0.16, last - 0.08, last], landing: landing)
        }()

        /// SPEC 11.5 plays the splash's run on hover, from the end of its fade in to the full sweep, in this time.
        public static let hoverDuration: TimeInterval = 1.2

        public static var hover: Run {
            splash.scaled(
                from: Splash.Time.fadeInEnd, by: hoverDuration / (Splash.Time.fullEnd - Splash.Time.fadeInEnd))
        }
    }

    /// The room's bright red, blue and yellow. Graphite's yellow runs orange on Day's accent, so its brass stands in.
    public static func hues(onPlate plate: Appearance) -> [SRGB] {
        let room = plate.opposite
        let ansi = room.terminal.ansi
        let yellow = room == .graphite ? room.definition.colors.accent : ansi[11]
        return [ansi[9], ansi[12], yellow]
    }
}
