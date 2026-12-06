import CoreGraphics

/// A card's outline: a rectangle with continuous corners, the curve Core Animation draws for
/// `cornerCurve = .continuous`, for the shadow path and the edges that follow the top corners.
enum CardShape {
    /// How far a continuous corner reaches along each edge, in radii.
    static let extent: CGFloat = 1.52866483

    /// The outline of `rect` with continuous corners. A rectangle too small for the radius takes the largest one
    /// it can hold.
    static func path(in rect: CGRect, radius: CGFloat) -> CGPath {
        let path = CGMutablePath()
        guard rect.width > 0, rect.height > 0 else { return path }
        let r = max(0, min(radius, min(rect.width, rect.height) / 2 / extent))
        guard r > 0 else {
            path.addRect(rect)
            return path
        }
        // Each corner runs from the edge it leaves to the edge it meets, in radii measured in from the corner.
        typealias Corner = (_ along: CGFloat, _ across: CGFloat) -> CGPoint
        let topRight: Corner = { CGPoint(x: rect.maxX - $0 * r, y: rect.minY + $1 * r) }
        let bottomRight: Corner = { CGPoint(x: rect.maxX - $1 * r, y: rect.maxY - $0 * r) }
        let bottomLeft: Corner = { CGPoint(x: rect.minX + $0 * r, y: rect.maxY - $1 * r) }
        let topLeft: Corner = { CGPoint(x: rect.minX + $1 * r, y: rect.minY + $0 * r) }
        func turn(_ p: Corner) {
            path.addLine(to: p(extent, 0))
            path.addCurve(to: p(0.66993427, 0.06549600), control1: p(1.08849323, 0), control2: p(0.86840689, 0))
            path.addLine(to: p(0.63149399, 0.07491100))
            path.addCurve(to: p(0.07491100, 0.63149399), control1: p(0.37282392, 0.16905899), control2: p(0.16905899, 0.37282392))
            path.addLine(to: p(0.06549600, 0.66993427))
            path.addCurve(to: p(0, extent), control1: p(0, 0.86840689), control2: p(0, 1.08849323))
        }
        path.move(to: CGPoint(x: rect.minX + extent * r, y: rect.minY))
        turn(topRight)
        turn(bottomRight)
        turn(bottomLeft)
        turn(topLeft)
        path.closeSubpath()
        return path
    }

    /// The card's outline from `top` down to its bottom edge, with a straight top edge and the card's own continuous
    /// bottom corners, counted from that top edge's left end. The plate at a sidebar's foot is this shape.
    static func foot(cardSize: CGSize, top: CGFloat, radius: CGFloat) -> CGPath {
        let strip = CGRect(x: 0, y: top, width: cardSize.width, height: max(0, cardSize.height - top))
        let outline = path(in: CGRect(origin: .zero, size: cardSize), radius: radius)
        var up = CGAffineTransform(translationX: 0, y: -top)
        return outline.intersection(CGPath(rect: strip, transform: nil)).copy(using: &up) ?? CGMutablePath()
    }

    /// Where a top corner piece ends and the straight run of a top band begins: past the corner's reach, on a whole
    /// point, so the two pieces meet on a pixel edge at any whole scale.
    static func cornerWidth(radius: CGFloat) -> CGFloat {
        (extent * radius).rounded(.up)
    }

    /// The part of a band `depth` deep along the inside of a card's top edge that follows its top left corner, as
    /// the card's outline less the same outline moved down by `depth`. It sits in a space whose y grows down from
    /// the corner and spans ``cornerWidth(radius:)`` across. The top right piece is its mirror.
    static func topCorner(radius: CGFloat, depth: CGFloat) -> CGPath {
        let width = cornerWidth(radius: radius)
        let side = 4 * width + 4 * depth
        let outline = path(in: CGRect(x: 0, y: 0, width: side, height: side), radius: radius)
        var down = CGAffineTransform(translationX: 0, y: depth)
        guard let moved = outline.copy(using: &down) else { return CGMutablePath() }
        let band = outline.subtracting(moved)
        return band.intersection(CGPath(rect: CGRect(x: 0, y: 0, width: width, height: width + depth), transform: nil))
    }
}
