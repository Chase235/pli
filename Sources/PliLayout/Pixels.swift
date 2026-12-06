import CoreGraphics

enum Pixels {
    static func scale(_ value: CGFloat) -> Int? {
        let whole = value.rounded()
        guard whole >= 1, whole <= 8 else { return nil }
        return Int(whole)
    }

    static func window(_ points: CGFloat, scale: Int) -> Int? {
        guard points.isFinite, points >= 0 else { return nil }
        let pixels = (points * CGFloat(scale)).rounded()
        guard pixels <= CGFloat(LayoutInput.maxPixels) else { return nil }
        return Int(pixels)
    }

    static func metric(_ points: CGFloat, scale: Int) -> Int {
        guard points.isFinite, points > 0 else { return 0 }
        return Int(min((points * CGFloat(scale)).rounded(), CGFloat(LayoutInput.maxPixels)))
    }

    /// The tolerance only absorbs the error of a whole pixel count divided by a scale such as 3.
    static func cell(_ points: CGFloat, scale: Int) -> Int? {
        guard points.isFinite, points > 0 else { return nil }
        let exact = points * CGFloat(scale)
        let pixels = exact.rounded()
        guard pixels >= 1, pixels <= CGFloat(LayoutInput.maxPixels), abs(exact - pixels) <= 1e-6 else { return nil }
        return Int(pixels)
    }
}
