import CoreGraphics
import Foundation

enum Decoration: UInt32, CaseIterable {
    case underline, doubleUnderline, curlyUnderline, dottedUnderline, dashedUnderline, strikethrough, overline
}

/// Box drawing, block elements, powerline triangles and text decorations, drawn on the pixel
/// grid so neighbors join. Techniques follow Ghostty's src/font/sprite/draw (MIT).
enum Sprites {
    static func contains(_ cp: UInt32) -> Bool {
        (0x2500...0x259F).contains(cp) || (0xE0B0...0xE0B3).contains(cp) || (0xE0B8...0xE0BF).contains(cp)
    }

    static func render(_ cp: UInt32, metrics m: CellMetrics, span: Int) -> Canvas? {
        guard contains(cp) else { return nil }
        var canvas = Canvas(width: m.width * max(1, span), height: m.height)
        switch cp {
        case 0x2500...0x257F: box(cp, &canvas, m)
        case 0x2580...0x259F: block(cp, &canvas)
        default: powerline(cp, &canvas, m)
        }
        return canvas
    }

    static func decoration(_ kind: Decoration, metrics m: CellMetrics) -> Canvas {
        var c = Canvas(width: m.width, height: m.height)
        let w = m.width, h = m.height, thick = m.underlineThickness
        switch kind {
        case .underline:
            let y = min(m.underlinePosition, h - thick)
            c.fill(0, y, w, y + thick)
        case .doubleUnderline:
            let y = max(thick, min(m.underlinePosition, h - 2 * thick))
            c.fill(0, y - thick, w, y)
            c.fill(0, y + thick, w, y + 2 * thick)
        case .curlyUnderline:
            let line = CGFloat(thick)
            let amplitude = CGFloat(w) / .pi
            let top = max(line / 2, min(CGFloat(m.underlinePosition), CGFloat(h) - amplitude - line))
            let bottom = top + amplitude
            let center = CGFloat(w) / 2, r: CGFloat = 0.4
            c.draw { ctx in
                ctx.setLineWidth(line)
                ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: 0, y: bottom))
                ctx.addCurve(to: CGPoint(x: center, y: top),
                             control1: CGPoint(x: center * r, y: bottom), control2: CGPoint(x: center - center * r, y: top))
                ctx.addCurve(to: CGPoint(x: CGFloat(w), y: bottom),
                             control1: CGPoint(x: center + center * r, y: top),
                             control2: CGPoint(x: CGFloat(w) - center * r, y: bottom))
                ctx.strokePath()
            }
        case .dottedUnderline:
            let radius = CGFloat(thick) * 0.5.squareRoot()
            let y = min(CGFloat(m.underlinePosition) + CGFloat(thick) / 2, CGFloat(h) - radius.rounded(.up))
            let width = CGFloat(w)
            let count = max(1, min((width / (4 * radius)).rounded(.up), (width / (3 * radius)).rounded(.down),
                                   (width / (2 * radius + 1)).rounded(.down)))
            c.draw { ctx in
                var x = width / count / 2
                for _ in 0..<Int(count) {
                    ctx.addEllipse(in: CGRect(x: x - radius, y: y - radius, width: 2 * radius, height: 2 * radius))
                    x += width / count
                }
                ctx.fillPath()
            }
        case .dashedUnderline:
            dashRow(&c, y: min(m.underlinePosition, h - thick), thick: thick, count: 2, gap: max(1, w / 4), halfGaps: true)
        case .strikethrough:
            c.fill(0, m.strikethroughPosition, w, m.strikethroughPosition + m.strikethroughThickness)
        case .overline:
            c.fill(0, 0, w, thick)
        }
        return c
    }

    // Ghostty, src/font/sprite/draw/box.zig:50-637. Each entry lists up, right, down, left:
    // "-" none, "l" light, "h" heavy, "d" double. "*" marks a glyph drawn by its own code.
    private static let lineTable: [String] = [
        "-l-l", "-h-h", "l-l-", "h-h-", "*", "*", "*", "*", "*", "*", "*", "*", "-ll-", "-hl-", "-lh-", "-hh-",
        "--ll", "--lh", "--hl", "--hh", "ll--", "lh--", "hl--", "hh--", "l--l", "l--h", "h--l", "h--h", "lll-", "lhl-", "hll-", "llh-",
        "hlh-", "hhl-", "lhh-", "hhh-", "l-ll", "l-lh", "h-ll", "l-hl", "h-hl", "h-lh", "l-hh", "h-hh", "-lll", "-llh", "-hll", "-hlh",
        "-lhl", "-lhh", "-hhl", "-hhh", "ll-l", "ll-h", "lh-l", "lh-h", "hl-l", "hl-h", "hh-l", "hh-h", "llll", "lllh", "lhll", "lhlh",
        "hlll", "llhl", "hlhl", "hllh", "hhll", "llhh", "lhhl", "hhlh", "lhhh", "hlhh", "hhhl", "hhhh", "*", "*", "*", "*",
        "-d-d", "d-d-", "-dl-", "-ld-", "-dd-", "--ld", "--dl", "--dd", "ld--", "dl--", "dd--", "l--d", "d--l", "d--d", "ldl-", "dld-",
        "ddd-", "l-ld", "d-dl", "d-dd", "-dld", "-ldl", "-ddd", "ld-d", "dl-l", "dd-d", "ldld", "dldl", "dddd", "*", "*", "*",
        "*", "*", "*", "*", "---l", "l---", "-l--", "--l-", "---h", "h---", "-h--", "--h-", "-h-l", "l-h-", "-l-h", "h-l-",
    ]

    private enum Line: Character {
        case none = "-", light = "l", heavy = "h", double = "d"
    }

    private static func box(_ cp: UInt32, _ c: inout Canvas, _ m: CellMetrics) {
        let light = m.boxThickness, heavy = 2 * m.boxThickness
        switch cp {
        case 0x2504: dashRow(&c, y: (c.height - light) / 2, thick: light, count: 3, gap: max(4, light), halfGaps: true)
        case 0x2505: dashRow(&c, y: (c.height - heavy) / 2, thick: heavy, count: 3, gap: max(4, light), halfGaps: true)
        case 0x2506: dashColumn(&c, thick: light, count: 3, gap: max(4, light))
        case 0x2507: dashColumn(&c, thick: heavy, count: 3, gap: max(4, light))
        case 0x2508: dashRow(&c, y: (c.height - light) / 2, thick: light, count: 4, gap: max(4, light), halfGaps: true)
        case 0x2509: dashRow(&c, y: (c.height - heavy) / 2, thick: heavy, count: 4, gap: max(4, light), halfGaps: true)
        case 0x250A: dashColumn(&c, thick: light, count: 4, gap: max(4, light))
        case 0x250B: dashColumn(&c, thick: heavy, count: 4, gap: max(4, light))
        case 0x254C: dashRow(&c, y: (c.height - light) / 2, thick: light, count: 2, gap: light, halfGaps: true)
        case 0x254D: dashRow(&c, y: (c.height - heavy) / 2, thick: heavy, count: 2, gap: heavy, halfGaps: true)
        case 0x254E: dashColumn(&c, thick: light, count: 2, gap: heavy)
        case 0x254F: dashColumn(&c, thick: heavy, count: 2, gap: heavy)
        case 0x256D...0x2570: arc(cp, &c, thick: light)
        case 0x2571: diagonal(&c, thick: light, rising: true)
        case 0x2572: diagonal(&c, thick: light, rising: false)
        case 0x2573:
            diagonal(&c, thick: light, rising: true)
            diagonal(&c, thick: light, rising: false)
        default:
            let entry = Array(lineTable[Int(cp - 0x2500)])
            guard entry.count == 4 else { return }
            lines(up: Line(rawValue: entry[0]) ?? .none, right: Line(rawValue: entry[1]) ?? .none,
                  down: Line(rawValue: entry[2]) ?? .none, left: Line(rawValue: entry[3]) ?? .none, &c, light: light)
        }
    }

    private static func lines(up: Line, right: Line, down: Line, left: Line, _ c: inout Canvas, light: Int) {
        let w = c.width, h = c.height, heavy = 2 * light
        let hLightTop = max(0, h - light) / 2, hLightBottom = hLightTop + light
        let hHeavyTop = max(0, h - heavy) / 2, hHeavyBottom = hHeavyTop + heavy
        let hDoubleTop = max(0, hLightTop - light), hDoubleBottom = hLightBottom + light
        let vLightLeft = max(0, w - light) / 2, vLightRight = vLightLeft + light
        let vHeavyLeft = max(0, w - heavy) / 2, vHeavyRight = vHeavyLeft + heavy
        let vDoubleLeft = max(0, vLightLeft - light), vDoubleRight = vLightRight + light

        let anyHeavyH = left == .heavy || right == .heavy
        let anyDoubleH = left == .double || right == .double
        let anyHeavyV = up == .heavy || down == .heavy
        let anyDoubleV = up == .double || down == .double
        let upBottom = anyHeavyH ? hHeavyBottom
            : (left != right || down == up) ? (anyDoubleH ? hDoubleBottom : hLightBottom)
            : (left == .none && right == .none) ? hLightBottom : hLightTop
        let downTop = anyHeavyH ? hHeavyTop
            : (left != right || up == down) ? (anyDoubleH ? hDoubleTop : hLightTop)
            : (left == .none && right == .none) ? hLightTop : hLightBottom
        let leftRight = anyHeavyV ? vHeavyRight
            : (up != down || left == right) ? (anyDoubleV ? vDoubleRight : vLightRight)
            : (up == .none && down == .none) ? vLightRight : vLightLeft
        let rightLeft = anyHeavyV ? vHeavyLeft
            : (up != down || right == left) ? (anyDoubleV ? vDoubleLeft : vLightLeft)
            : (up == .none && down == .none) ? vLightLeft : vLightRight

        switch up {
        case .none: break
        case .light: c.fill(vLightLeft, 0, vLightRight, upBottom)
        case .heavy: c.fill(vHeavyLeft, 0, vHeavyRight, upBottom)
        case .double:
            c.fill(vDoubleLeft, 0, vLightLeft, left == .double ? hLightTop : upBottom)
            c.fill(vLightRight, 0, vDoubleRight, right == .double ? hLightTop : upBottom)
        }
        switch right {
        case .none: break
        case .light: c.fill(rightLeft, hLightTop, w, hLightBottom)
        case .heavy: c.fill(rightLeft, hHeavyTop, w, hHeavyBottom)
        case .double:
            c.fill(up == .double ? vLightRight : rightLeft, hDoubleTop, w, hLightTop)
            c.fill(down == .double ? vLightRight : rightLeft, hLightBottom, w, hDoubleBottom)
        }
        switch down {
        case .none: break
        case .light: c.fill(vLightLeft, downTop, vLightRight, h)
        case .heavy: c.fill(vHeavyLeft, downTop, vHeavyRight, h)
        case .double:
            c.fill(vDoubleLeft, left == .double ? hLightBottom : downTop, vLightLeft, h)
            c.fill(vLightRight, right == .double ? hLightBottom : downTop, vDoubleRight, h)
        }
        switch left {
        case .none: break
        case .light: c.fill(0, hLightTop, leftRight, hLightBottom)
        case .heavy: c.fill(0, hHeavyTop, leftRight, hHeavyBottom)
        case .double:
            c.fill(0, hDoubleTop, up == .double ? vLightLeft : leftRight, hLightTop)
            c.fill(0, hLightBottom, down == .double ? vLightLeft : leftRight, hDoubleBottom)
        }
    }

    /// Dashes sized to tile: half gaps at both ends make neighbors read as one even line.
    private static func dashRow(_ c: inout Canvas, y: Int, thick: Int, count: Int, gap: Int, halfGaps: Bool) {
        guard c.width >= 2 * count else {
            c.fill(0, y, c.width, y + thick)
            return
        }
        let gapWidth = min(gap, c.width / (2 * count))
        let totalDash = c.width - count * gapWidth
        let dash = totalDash / count
        var extra = totalDash % count
        var x = halfGaps ? gapWidth / 2 : 0
        for _ in 0..<count {
            var end = x + dash
            if extra > 0 {
                extra -= 1
                end += 1
            }
            c.fill(x, y, end, y + thick)
            x = end + gapWidth
        }
    }

    private static func dashColumn(_ c: inout Canvas, thick: Int, count: Int, gap: Int) {
        let x = max(0, c.width - thick) / 2
        guard c.height >= 2 * count else {
            c.fill(x, 0, x + thick, c.height)
            return
        }
        let gapHeight = min(gap, c.height / (2 * count))
        let totalDash = c.height - count * gapHeight
        let dash = totalDash / count
        var extra = totalDash % count
        var y = 0
        for _ in 0..<count {
            var end = y + dash
            if extra > 0 {
                extra -= 1
                end += 1
            }
            c.fill(x, y, x + thick, end)
            y = end + gapHeight
        }
    }

    private static func arc(_ cp: UInt32, _ c: inout Canvas, thick: Int) {
        let w = CGFloat(c.width), h = CGFloat(c.height), t = CGFloat(thick)
        let cx = CGFloat(max(0, c.width - thick) / 2) + t / 2
        let cy = CGFloat(max(0, c.height - thick) / 2) + t / 2
        let r = min(w, h) / 2, s: CGFloat = 0.25
        let fromTop = cp == 0x256F || cp == 0x2570
        let toLeft = cp == 0x256E || cp == 0x256F
        let dy: CGFloat = fromTop ? -1 : 1
        let dx: CGFloat = toLeft ? -1 : 1
        c.draw { ctx in
            ctx.setLineWidth(t)
            ctx.setLineCap(.butt)
            ctx.move(to: CGPoint(x: cx, y: fromTop ? 0 : h))
            ctx.addLine(to: CGPoint(x: cx, y: cy + dy * r))
            ctx.addCurve(to: CGPoint(x: cx + dx * r, y: cy),
                         control1: CGPoint(x: cx, y: cy + dy * s * r), control2: CGPoint(x: cx + dx * s * r, y: cy))
            ctx.addLine(to: CGPoint(x: toLeft ? 0 : w, y: cy))
            ctx.strokePath()
        }
    }

    private static func diagonal(_ c: inout Canvas, thick: Int, rising: Bool) {
        let w = CGFloat(c.width), h = CGFloat(c.height)
        let sx = min(1, w / h), sy = min(1, h / w)
        c.draw { ctx in
            ctx.setLineWidth(CGFloat(thick))
            if rising {
                ctx.move(to: CGPoint(x: w + 0.5 * sx, y: -0.5 * sy))
                ctx.addLine(to: CGPoint(x: -0.5 * sx, y: h + 0.5 * sy))
            } else {
                ctx.move(to: CGPoint(x: -0.5 * sx, y: -0.5 * sy))
                ctx.addLine(to: CGPoint(x: w + 0.5 * sx, y: h + 0.5 * sy))
            }
            ctx.strokePath()
        }
    }

    // Ghostty, src/font/sprite/draw/common.zig:211-235: the min edge rounds from the far side
    // so that the two halves of an odd cell split it without overlap.
    private static func minEdge(_ fraction: Double, _ size: Int) -> Int {
        size - Int(((1 - fraction) * Double(size)).rounded())
    }

    private static func maxEdge(_ fraction: Double, _ size: Int) -> Int {
        Int((fraction * Double(size)).rounded())
    }

    private static func block(_ cp: UInt32, _ c: inout Canvas) {
        let w = c.width, h = c.height
        func lower(_ f: Double) { c.fill(0, h - Int((Double(h) * f).rounded()), w, h) }
        func leftPart(_ f: Double) { c.fill(0, 0, Int((Double(w) * f).rounded()), h) }
        func quadrants(_ tl: Bool, _ tr: Bool, _ bl: Bool, _ br: Bool) {
            if tl { c.fill(0, 0, maxEdge(0.5, w), maxEdge(0.5, h)) }
            if tr { c.fill(minEdge(0.5, w), 0, w, maxEdge(0.5, h)) }
            if bl { c.fill(0, minEdge(0.5, h), maxEdge(0.5, w), h) }
            if br { c.fill(minEdge(0.5, w), minEdge(0.5, h), w, h) }
        }
        switch cp {
        case 0x2580: c.fill(0, 0, w, Int((Double(h) * 0.5).rounded()))
        case 0x2581...0x2587: lower(Double(cp - 0x2580) / 8)
        case 0x2588: c.fill(0, 0, w, h)
        case 0x2589...0x258F: leftPart(Double(0x2590 - cp) / 8)
        case 0x2590: c.fill(w - Int((Double(w) * 0.5).rounded()), 0, w, h)
        case 0x2591: c.fill(0, 0, w, h, 0x40)
        case 0x2592: c.fill(0, 0, w, h, 0x80)
        case 0x2593: c.fill(0, 0, w, h, 0xC0)
        case 0x2594: c.fill(0, 0, w, Int((Double(h) * 0.125).rounded()))
        case 0x2595: c.fill(w - Int((Double(w) * 0.125).rounded()), 0, w, h)
        case 0x2596: quadrants(false, false, true, false)
        case 0x2597: quadrants(false, false, false, true)
        case 0x2598: quadrants(true, false, false, false)
        case 0x2599: quadrants(true, false, true, true)
        case 0x259A: quadrants(true, false, false, true)
        case 0x259B: quadrants(true, true, true, false)
        case 0x259C: quadrants(true, true, false, true)
        case 0x259D: quadrants(false, true, false, false)
        case 0x259E: quadrants(false, true, true, false)
        default: quadrants(false, true, true, true)
        }
    }

    private static func powerline(_ cp: UInt32, _ c: inout Canvas, _ m: CellMetrics) {
        let w = CGFloat(c.width), h = CGFloat(c.height)
        func triangle(_ a: CGPoint, _ b: CGPoint, _ d: CGPoint) {
            c.draw { ctx in
                ctx.move(to: a)
                ctx.addLine(to: b)
                ctx.addLine(to: d)
                ctx.closePath()
                ctx.fillPath()
            }
        }
        func chevron(pointingRight: Bool) {
            c.draw { ctx in
                ctx.setLineWidth(CGFloat(m.boxThickness))
                ctx.setLineCap(.butt)
                ctx.move(to: CGPoint(x: pointingRight ? 0 : w, y: 0))
                ctx.addLine(to: CGPoint(x: pointingRight ? w : 0, y: h / 2))
                ctx.addLine(to: CGPoint(x: pointingRight ? 0 : w, y: h))
                ctx.strokePath()
            }
        }
        switch cp {
        case 0xE0B0: triangle(CGPoint(x: 0, y: 0), CGPoint(x: w, y: h / 2), CGPoint(x: 0, y: h))
        case 0xE0B1: chevron(pointingRight: true)
        case 0xE0B2: triangle(CGPoint(x: w, y: 0), CGPoint(x: 0, y: h / 2), CGPoint(x: w, y: h))
        case 0xE0B3: chevron(pointingRight: false)
        case 0xE0B8: triangle(CGPoint(x: 0, y: 0), CGPoint(x: w, y: h), CGPoint(x: 0, y: h))
        case 0xE0BA: triangle(CGPoint(x: w, y: 0), CGPoint(x: w, y: h), CGPoint(x: 0, y: h))
        case 0xE0BC: triangle(CGPoint(x: 0, y: 0), CGPoint(x: w, y: 0), CGPoint(x: 0, y: h))
        case 0xE0BE: triangle(CGPoint(x: 0, y: 0), CGPoint(x: w, y: 0), CGPoint(x: w, y: h))
        case 0xE0B9, 0xE0BF: diagonal(&c, thick: m.boxThickness, rising: false)
        default: diagonal(&c, thick: m.boxThickness, rising: true)
        }
    }
}
