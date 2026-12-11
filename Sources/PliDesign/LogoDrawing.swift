import CoreGraphics
import Foundation

/// Logo A's frame, marks and sweep as paths, in the drawing's points, top down. Holes wind against the frame's
/// outline, so the even-odd and nonzero rules draw them alike and a signed area counts them out.
extension Logo {
    private struct Pen {
        let path = CGMutablePath()

        func polygon(_ points: [CGPoint]) {
            path.addLines(between: points.map(Logo.shear))
            path.closeSubpath()
        }

        /// A hole, wound the other way from the frame's outline.
        func hole(_ points: [CGPoint]) { polygon(points.reversed()) }

        func bar(_ bar: Bar, stroke: CGFloat) {
            let x = Frame.x + bar.x, top = bar.midline - stroke / 2
            hole([CGPoint(x: x, y: top), CGPoint(x: x + bar.width, y: top), CGPoint(x: x + bar.width, y: top + stroke), CGPoint(x: x, y: top + stroke)])
        }
    }

    /// Apple's continuous corner for a radius of one: on-curve points and the curves between them, from where the
    /// straight edge ends to the corner's middle and on.
    private static let corner: [[CGPoint]] = [
        [CGPoint(x: 1.52866483, y: 0)],
        [CGPoint(x: 1.08849323, y: 0), CGPoint(x: 0.86840689, y: 0.02181296), CGPoint(x: 0.66993427, y: 0.065496)],
        [CGPoint(x: 0.63149399, y: 0.074911)],
        [CGPoint(x: 0.37282392, y: 0.16905899), CGPoint(x: 0.16905899, y: 0.37282401), CGPoint(x: 0.074911, y: 0.63149399)],
        [CGPoint(x: 0.065496, y: 0.66993427)],
        [CGPoint(x: 0.02181296, y: 0.86840689), CGPoint(x: 0, y: 1.08849323), CGPoint(x: 0, y: 1.52866471)],
    ]

    private static func outline(_ path: CGMutablePath) {
        let (x, w, h, r) = (Frame.x, Frame.width, Frame.height, Frame.radius)
        let corners: [(CGPoint, CGVector, CGVector)] = [
            (CGPoint(x: x + w, y: 0), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: 1)),
            (CGPoint(x: x + w, y: h), CGVector(dx: 0, dy: 1), CGVector(dx: -1, dy: 0)),
            (CGPoint(x: x, y: h), CGVector(dx: -1, dy: 0), CGVector(dx: 0, dy: -1)),
            (CGPoint(x: x, y: 0), CGVector(dx: 0, dy: -1), CGVector(dx: 1, dy: 0)),
        ]
        var first = true
        for (vertex, along, across) in corners {
            func point(_ q: CGPoint) -> CGPoint {
                shear(CGPoint(x: vertex.x - q.x * r * along.dx + q.y * r * across.dx, y: vertex.y - q.x * r * along.dy + q.y * r * across.dy))
            }
            for item in corner {
                if item.count == 1 {
                    if first { path.move(to: point(item[0])) } else { path.addLine(to: point(item[0])) }
                    first = false
                } else {
                    path.addCurve(to: point(item[2]), control1: point(item[0]), control2: point(item[1]))
                }
            }
        }
        path.closeSubpath()
    }

    /// The frame with the prompt and the screen's text cut from it.
    public static func framePath(_ screen: Screen) -> CGPath {
        let pen = Pen()
        outline(pen.path)
        let x = Frame.x + Frame.inset, y = Frame.inset
        let (height, width, thickness) = (Prompt.height, Prompt.width, Prompt.thickness)
        pen.hole([
            CGPoint(x: x, y: y), CGPoint(x: x + thickness, y: y), CGPoint(x: x + width + thickness, y: y + height / 2),
            CGPoint(x: x + thickness, y: y + height), CGPoint(x: x, y: y + height), CGPoint(x: x + width, y: y + height / 2),
        ])
        let stroke = Prompt.stroke
        let command = screen.command
        for bar in command.bars { pen.bar(bar, stroke: stroke) }
        if screen.showsCursor {
            let floor = Frame.inset + height
            pen.bar(Bar(x: command.cursor, width: Prompt.cursorWidth, midline: floor - stroke / 2), stroke: stroke)
        }
        for bar in output.prefix(screen.printed) { pen.bar(bar, stroke: stroke) }
        return pen.path
    }

    /// The square, the circle and the triangle, leaned like the rest.
    public static func shapePaths() -> [CGPath] {
        let size = Shapes.size, mid = Shapes.midline
        let top = mid - size / 2, bottom = mid + size / 2
        let square = Pen()
        let left = Frame.x + Shapes.x[0]
        square.polygon([CGPoint(x: left, y: top), CGPoint(x: left + size, y: top), CGPoint(x: left + size, y: bottom), CGPoint(x: left, y: bottom)])
        let circle = CGMutablePath()
        let center = CGPoint(x: Frame.x + Shapes.x[1] + size / 2, y: mid), radius = size / 2
        let kappa: CGFloat = 0.5522847498
        let quarters: [(CGFloat, CGFloat)] = [(1, 0), (0, 1), (-1, 0), (0, -1), (1, 0)]
        circle.move(to: shear(CGPoint(x: center.x + radius, y: center.y)))
        for (from, to) in zip(quarters, quarters.dropFirst()) {
            let start = CGPoint(x: center.x + from.0 * radius, y: center.y + from.1 * radius)
            let end = CGPoint(x: center.x + to.0 * radius, y: center.y + to.1 * radius)
            circle.addCurve(
                to: shear(end),
                control1: shear(CGPoint(x: start.x + to.0 * kappa * radius, y: start.y + to.1 * kappa * radius)),
                control2: shear(CGPoint(x: end.x + from.0 * kappa * radius, y: end.y + from.1 * kappa * radius)))
        }
        circle.closeSubpath()
        let triangle = Pen()
        let base = Frame.x + Shapes.x[2], width = Shapes.triangleWidth
        triangle.polygon([CGPoint(x: base, y: bottom), CGPoint(x: base + width / 2, y: top), CGPoint(x: base + width, y: bottom)])
        return [square.path, circle, triangle.path]
    }

    /// The band the sweep has passed at `progress`, 0 to 1, or with `ahead` the band it has yet to reach. The edge
    /// between them leans with the letters.
    public static func sweepPath(_ progress: CGFloat, ahead: Bool = false) -> CGPath {
        let edge = sweepStart + (sweepEnd - sweepStart) * progress
        let (from, to) = ahead ? (edge, sweepEnd + 1) : (sweepStart - 1, edge)
        let pen = Pen()
        let top: CGFloat = -1, bottom = descender + 1
        pen.polygon([CGPoint(x: from, y: top), CGPoint(x: to, y: top), CGPoint(x: to, y: bottom), CGPoint(x: from, y: bottom)])
        return pen.path
    }
}
