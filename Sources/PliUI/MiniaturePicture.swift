import CoreGraphics

/// Where a miniature's image goes in its grid area (SPEC 8.5): scaled down uniformly to fit, never past 1:1, from the
/// area's top left. The layer that shows it sits in a host that runs bottom up, so the frame counts y from the foot.
enum MiniaturePicture {
    /// The frame in the host's coordinates for an image of `pixels` at backing `scale`, in an `area` of points.
    static func frame(in area: CGSize, pixels: (width: Int, height: Int), scale: CGFloat) -> CGRect {
        guard area.width > 0, area.height > 0, scale > 0, pixels.width > 0, pixels.height > 0 else { return .zero }
        let width = CGFloat(pixels.width) / scale, height = CGFloat(pixels.height) / scale
        let fit = min(area.width / width, area.height / height, 1)
        return CGRect(x: 0, y: area.height - height * fit, width: width * fit, height: height * fit)
    }
}
