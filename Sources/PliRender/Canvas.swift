import CoreGraphics

/// A top-down R8 coverage bitmap with integer fills and antialiased Core Graphics paths.
struct Canvas {
    let width: Int
    let height: Int
    private(set) var pixels: [UInt8]

    init(width: Int, height: Int) {
        self.width = max(0, width)
        self.height = max(0, height)
        pixels = [UInt8](repeating: 0, count: self.width * self.height)
    }

    mutating func fill(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int, _ value: UInt8 = 255) {
        let left = max(0, x0), right = min(width, x1)
        let top = max(0, y0), bottom = min(height, y1)
        guard left < right, top < bottom else { return }
        for y in top..<bottom {
            let row = y * width
            for x in left..<right {
                pixels[row + x] = max(pixels[row + x], value)
            }
        }
    }

    /// Runs `body` with a context whose origin is the top-left corner and whose y axis points down.
    mutating func draw(_ body: (CGContext) -> Void) {
        let (w, h) = (width, height)
        guard w > 0, h > 0 else { return }
        pixels.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress,
                  let context = CGContext(
                    data: base, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
            else { return }
            context.setShouldAntialias(true)
            context.setFillColor(gray: 1, alpha: 1)
            context.setStrokeColor(gray: 1, alpha: 1)
            context.translateBy(x: 0, y: CGFloat(h))
            context.scaleBy(x: 1, y: -1)
            body(context)
        }
    }

    /// The smallest box holding every inked pixel, or nil when nothing is inked.
    func inkBounds() -> (x: Int, y: Int, width: Int, height: Int)? {
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            let row = y * width
            for x in 0..<width where pixels[row + x] != 0 {
                minX = min(minX, x)
                maxX = max(maxX, x)
                minY = min(minY, y)
                maxY = max(maxY, y)
            }
        }
        guard maxX >= 0 else { return nil }
        return (minX, minY, maxX - minX + 1, maxY - minY + 1)
    }

    func crop(x: Int, y: Int, width w: Int, height h: Int) -> [UInt8] {
        var out = [UInt8](repeating: 0, count: w * h)
        for row in 0..<h {
            let source = (y + row) * width + x
            for column in 0..<w {
                out[row * w + column] = pixels[source + column]
            }
        }
        return out
    }
}
