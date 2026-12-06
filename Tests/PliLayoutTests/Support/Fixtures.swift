import CoreGraphics
import Testing
import PliLayout

struct Display: Sendable, CustomTestStringConvertible {
    let name: String
    let window: CGSize
    let scale: CGFloat

    var testDescription: String { name }

    static let laptop = Display(name: "14-inch 1800 x 1131 at 2x", window: CGSize(width: 1800, height: 1131), scale: 2)
    static let laptopDefault = Display(name: "14-inch 1512 x 950 at 2x", window: CGSize(width: 1512, height: 950), scale: 2)
    static let odyssey = Display(name: "Odyssey 2560 x 1440 at 1x", window: CGSize(width: 2560, height: 1440), scale: 1)
    static let fourK = Display(name: "4K 2560 x 1440 at 2x", window: CGSize(width: 2560, height: 1440), scale: 2)
    static let all = [laptop, laptopDefault, odyssey, fourK]

    /// SF Mono's cell as Ghostty rounds it: the native-geometry research, section 5, from CoreText metrics.
    func cell(points size: Int) -> CGSize {
        let pixels: (Int, Int) = switch (size, scale) {
        case (11, 1): (7, 13)
        case (11, _): (14, 26)
        case (12, 1): (7, 14)
        case (12, _): (15, 28)
        case (13, 1): (8, 15)
        case (13, _): (16, 31)
        case (14, 1): (9, 16)
        case (14, _): (17, 33)
        case (16, 1): (10, 19)
        default: (20, 38)
        }
        return CGSize(width: CGFloat(pixels.0) / scale, height: CGFloat(pixels.1) / scale)
    }

    func input(
        leaves: Int,
        size: Int? = 13,
        style: SplitStyle = .spiral,
        rounding: SplitRounding = .pixel,
        showsSidebar: Bool = true
    ) -> LayoutInput {
        LayoutInput(
            window: window,
            leafCount: leaves,
            cell: size.map { cell(points: $0) },
            scale: scale,
            style: style,
            rounding: rounding,
            showsSidebar: showsSidebar
        )
    }
}
