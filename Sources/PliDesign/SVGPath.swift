import CoreGraphics
import Foundation

/// Reads SVG path data (the d attribute) into a CGPath, with y pointing down as in the SVG.
/// Arcs become cubic Béziers in segments of at most 90 degrees, after the SVG implementation notes (F.6).
public enum SVGPath {
    public enum Error: Swift.Error, Equatable {
        case malformed
    }

    public static func path(_ d: String) throws -> CGPath {
        var reader = Reader(Array(d.utf8))
        return try reader.read()
    }

    private struct Reader {
        let bytes: [UInt8]
        var i = 0
        let path = CGMutablePath()
        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        /// The last cubic or quadratic control point, for S and T to reflect.
        var lastControl: CGPoint?
        var lastCommand: UInt8 = 0

        init(_ bytes: [UInt8]) { self.bytes = bytes }

        mutating func read() throws -> CGPath {
            skipSeparators()
            guard i < bytes.count, bytes[i] == UInt8(ascii: "M") || bytes[i] == UInt8(ascii: "m") else { throw Error.malformed }
            var command: UInt8 = 0
            while true {
                skipSeparators()
                if i >= bytes.count { break }
                let byte = bytes[i]
                if Self.arity(of: byte) != nil {
                    command = byte
                    i += 1
                } else if command == 0 || Self.isClose(command) || !Self.startsNumber(byte) {
                    throw Error.malformed
                } else if command == UInt8(ascii: "M") {
                    command = UInt8(ascii: "L")
                } else if command == UInt8(ascii: "m") {
                    command = UInt8(ascii: "l")
                }
                try run(command)
            }
            return path
        }

        static func arity(of command: UInt8) -> Int? {
            switch command {
            case UInt8(ascii: "M"), UInt8(ascii: "m"), UInt8(ascii: "L"), UInt8(ascii: "l"),
                 UInt8(ascii: "T"), UInt8(ascii: "t"): 2
            case UInt8(ascii: "H"), UInt8(ascii: "h"), UInt8(ascii: "V"), UInt8(ascii: "v"): 1
            case UInt8(ascii: "C"), UInt8(ascii: "c"): 6
            case UInt8(ascii: "S"), UInt8(ascii: "s"), UInt8(ascii: "Q"), UInt8(ascii: "q"): 4
            case UInt8(ascii: "A"), UInt8(ascii: "a"): 7
            case UInt8(ascii: "Z"), UInt8(ascii: "z"): 0
            default: nil
            }
        }

        static func isClose(_ command: UInt8) -> Bool { command == UInt8(ascii: "Z") || command == UInt8(ascii: "z") }

        static func startsNumber(_ byte: UInt8) -> Bool {
            (byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")) || byte == UInt8(ascii: ".") || byte == UInt8(ascii: "-")
                || byte == UInt8(ascii: "+")
        }

        mutating func skipSeparators() {
            while i < bytes.count, bytes[i] == 0x20 || bytes[i] == 0x2C || (bytes[i] >= 0x09 && bytes[i] <= 0x0D) { i += 1 }
        }

        mutating func number() throws -> CGFloat {
            skipSeparators()
            let start = i
            if i < bytes.count, bytes[i] == UInt8(ascii: "-") || bytes[i] == UInt8(ascii: "+") { i += 1 }
            var digits = 0
            while i < bytes.count, isDigit(bytes[i]) { i += 1; digits += 1 }
            if i < bytes.count, bytes[i] == UInt8(ascii: ".") {
                i += 1
                while i < bytes.count, isDigit(bytes[i]) { i += 1; digits += 1 }
            }
            guard digits > 0 else { throw Error.malformed }
            if i < bytes.count, bytes[i] == UInt8(ascii: "e") || bytes[i] == UInt8(ascii: "E") {
                i += 1
                if i < bytes.count, bytes[i] == UInt8(ascii: "-") || bytes[i] == UInt8(ascii: "+") { i += 1 }
                var exponent = 0
                while i < bytes.count, isDigit(bytes[i]) { i += 1; exponent += 1 }
                guard exponent > 0 else { throw Error.malformed }
            }
            guard let text = String(bytes: bytes[start..<i], encoding: .utf8), let value = Double(text), value.isFinite else {
                throw Error.malformed
            }
            return CGFloat(value)
        }

        /// An arc flag is one character, 0 or 1, and may touch the number after it.
        mutating func flag() throws -> Bool {
            skipSeparators()
            guard i < bytes.count, bytes[i] == UInt8(ascii: "0") || bytes[i] == UInt8(ascii: "1") else { throw Error.malformed }
            defer { i += 1 }
            return bytes[i] == UInt8(ascii: "1")
        }

        func isDigit(_ byte: UInt8) -> Bool { byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9") }

        mutating func run(_ command: UInt8) throws {
            let relative = command >= UInt8(ascii: "a")
            let origin = relative ? current : .zero
            var control: CGPoint?
            switch command {
            case UInt8(ascii: "M"), UInt8(ascii: "m"):
                let p = CGPoint(x: try number() + origin.x, y: try number() + origin.y)
                path.move(to: p)
                current = p
                subpathStart = p
            case UInt8(ascii: "L"), UInt8(ascii: "l"):
                let p = CGPoint(x: try number() + origin.x, y: try number() + origin.y)
                path.addLine(to: p)
                current = p
            case UInt8(ascii: "H"), UInt8(ascii: "h"):
                let p = CGPoint(x: try number() + origin.x, y: current.y)
                path.addLine(to: p)
                current = p
            case UInt8(ascii: "V"), UInt8(ascii: "v"):
                let p = CGPoint(x: current.x, y: try number() + origin.y)
                path.addLine(to: p)
                current = p
            case UInt8(ascii: "C"), UInt8(ascii: "c"):
                let c1 = CGPoint(x: try number() + origin.x, y: try number() + origin.y)
                let c2 = CGPoint(x: try number() + origin.x, y: try number() + origin.y)
                let p = CGPoint(x: try number() + origin.x, y: try number() + origin.y)
                path.addCurve(to: p, control1: c1, control2: c2)
                current = p
                control = c2
            case UInt8(ascii: "S"), UInt8(ascii: "s"):
                let c2 = CGPoint(x: try number() + origin.x, y: try number() + origin.y)
                let p = CGPoint(x: try number() + origin.x, y: try number() + origin.y)
                let c1 = reflected(after: [UInt8(ascii: "C"), UInt8(ascii: "c"), UInt8(ascii: "S"), UInt8(ascii: "s")])
                path.addCurve(to: p, control1: c1, control2: c2)
                current = p
                control = c2
            case UInt8(ascii: "Q"), UInt8(ascii: "q"):
                let c = CGPoint(x: try number() + origin.x, y: try number() + origin.y)
                let p = CGPoint(x: try number() + origin.x, y: try number() + origin.y)
                path.addQuadCurve(to: p, control: c)
                current = p
                control = c
            case UInt8(ascii: "T"), UInt8(ascii: "t"):
                let p = CGPoint(x: try number() + origin.x, y: try number() + origin.y)
                let c = reflected(after: [UInt8(ascii: "Q"), UInt8(ascii: "q"), UInt8(ascii: "T"), UInt8(ascii: "t")])
                path.addQuadCurve(to: p, control: c)
                current = p
                control = c
            case UInt8(ascii: "A"), UInt8(ascii: "a"):
                let rx = try number(), ry = try number(), rotation = try number()
                let large = try flag(), sweep = try flag()
                let p = CGPoint(x: try number() + origin.x, y: try number() + origin.y)
                addArc(to: p, rx: rx, ry: ry, rotation: rotation, large: large, sweep: sweep)
                current = p
            default:
                path.closeSubpath()
                current = subpathStart
            }
            lastControl = control
            lastCommand = command
        }

        /// The previous control point mirrored through the current point, or the current point when the previous
        /// command was not of a kind that leaves one.
        func reflected(after kinds: [UInt8]) -> CGPoint {
            guard kinds.contains(lastCommand), let c = lastControl else { return current }
            return CGPoint(x: 2 * current.x - c.x, y: 2 * current.y - c.y)
        }

        /// Endpoint to center parameterization, then cubic segments of at most 90 degrees.
        mutating func addArc(to end: CGPoint, rx rawRx: CGFloat, ry rawRy: CGFloat, rotation: CGFloat, large: Bool, sweep: Bool) {
            let start = current
            if start == end { return }
            var rx = abs(rawRx), ry = abs(rawRy)
            if rx == 0 || ry == 0 {
                path.addLine(to: end)
                return
            }
            let phi = rotation * .pi / 180
            let cosPhi = cos(phi), sinPhi = sin(phi)
            let dx = (start.x - end.x) / 2, dy = (start.y - end.y) / 2
            let x1 = cosPhi * dx + sinPhi * dy
            let y1 = -sinPhi * dx + cosPhi * dy
            let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
            if lambda > 1 {
                let scale = lambda.squareRoot()
                rx *= scale
                ry *= scale
            }
            let numerator = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
            let denominator = rx * rx * y1 * y1 + ry * ry * x1 * x1
            var factor = denominator == 0 ? 0 : max(0, numerator / denominator).squareRoot()
            if large == sweep { factor = -factor }
            let cxp = factor * rx * y1 / ry
            let cyp = -factor * ry * x1 / rx
            let cx = cosPhi * cxp - sinPhi * cyp + (start.x + end.x) / 2
            let cy = sinPhi * cxp + cosPhi * cyp + (start.y + end.y) / 2

            let theta1 = atan2((y1 - cyp) / ry, (x1 - cxp) / rx)
            var delta = atan2((-y1 - cyp) / ry, (-x1 - cxp) / rx) - theta1
            if sweep && delta < 0 { delta += 2 * .pi }
            if !sweep && delta > 0 { delta -= 2 * .pi }

            let segments = max(1, Int((abs(delta) / (.pi / 2) - 1e-9).rounded(.up)))
            let step = delta / CGFloat(segments)
            let k = 4.0 / 3.0 * tan(step / 4)
            func point(_ angle: CGFloat, _ tangent: Bool) -> CGPoint {
                let c = cos(angle), s = sin(angle)
                let (ux, uy) = tangent ? (-rx * s, ry * c) : (rx * c, ry * s)
                return CGPoint(x: cosPhi * ux - sinPhi * uy, y: sinPhi * ux + cosPhi * uy)
            }
            for n in 0..<segments {
                let a = theta1 + CGFloat(n) * step, b = a + step
                let p0 = point(a, false), p3 = point(b, false)
                let t0 = point(a, true), t3 = point(b, true)
                let c1 = CGPoint(x: cx + p0.x + k * t0.x, y: cy + p0.y + k * t0.y)
                let c2 = CGPoint(x: cx + p3.x - k * t3.x, y: cy + p3.y - k * t3.y)
                let to = n == segments - 1 ? end : CGPoint(x: cx + p3.x, y: cy + p3.y)
                path.addCurve(to: to, control1: c1, control2: c2)
            }
        }
    }
}
