import CoreGraphics
import Foundation
import ImageIO
import PliRender
import PliTerminal
import Testing
import UniformTypeIdentifiers

struct TestError: Error, CustomStringConvertible {
    let description: String
}

/// Decoded sRGB pixels of a capture, read without color conversion.
struct Pixels {
    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init(_ image: CGImage) throws {
        width = image.width
        height = image.height
        var data = [UInt8](repeating: 0, count: width * height * 4)
        let info = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.noneSkipLast.rawValue
        let drawn = data.withUnsafeMutableBytes { raw -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                    data: raw.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width * 4, space: space, bitmapInfo: info)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return true
        }
        guard drawn else { throw TestError(description: "decode") }
        bytes = data
    }

    subscript(x: Int, y: Int) -> RGB {
        let i = (y * width + x) * 4
        return RGB(red: bytes[i], green: bytes[i + 1], blue: bytes[i + 2])
    }

    func all(in rect: (x: Int, y: Int, width: Int, height: Int), _ test: (RGB) -> Bool) -> Bool {
        for y in rect.y..<(rect.y + rect.height) {
            for x in rect.x..<(rect.x + rect.width) where !test(self[x, y]) { return false }
        }
        return true
    }

    func count(in rect: (x: Int, y: Int, width: Int, height: Int), _ test: (RGB) -> Bool) -> Int {
        var n = 0
        for y in rect.y..<(rect.y + rect.height) {
            for x in rect.x..<(rect.x + rect.width) where test(self[x, y]) { n += 1 }
        }
        return n
    }
}

extension RGB {
    init(hex: UInt32) {
        self.init(
            red: UInt8(truncatingIfNeeded: hex >> 16), green: UInt8(truncatingIfNeeded: hex >> 8),
            blue: UInt8(truncatingIfNeeded: hex))
    }

    func distance(to other: RGB) -> Int {
        max(abs(Int(red) - Int(other.red)), abs(Int(green) - Int(other.green)), abs(Int(blue) - Int(other.blue)))
    }

    var isGray: Bool { red == green && green == blue }
}

/// Writes a capture for a person to look at when PLI_RENDER_PNG_DIR names a folder.
func savePNG(_ image: CGImage, _ name: String) {
    guard let folder = ProcessInfo.processInfo.environment["PLI_RENDER_PNG_DIR"] else { return }
    let url = URL(fileURLWithPath: folder).appendingPathComponent("\(name).png")
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { return }
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
}

extension LeafRenderer {
    /// Renders, and renders again while the frame is deferred. Metal can report a frame
    /// complete while its surface still reads as in use, 3 times in 2,000 in a probe, so a
    /// tight loop sometimes defers. The app retries such a frame on the next refresh.
    func renderSettled() throws -> RenderOutcome {
        var outcome = try render()
        var attempts = 0
        while outcome == .deferred, attempts < 2000 {
            usleep(100)
            outcome = try render()
            attempts += 1
        }
        return outcome
    }
}

/// A leaf sized to hold its grid exactly, plus padding, with its terminal attached.
struct Fixture {
    let renderer: Renderer
    let terminal: Terminal
    let leaf: LeafRenderer
    let padding: Int

    init(columns: Int = 20, rows: Int = 6, scale: Double = 2, padding: Int = 4, renderer: Renderer? = nil) throws {
        let renderer = try renderer ?? Renderer()
        let metrics = try CellMetrics(pointSize: 13, scale: scale)
        self.renderer = renderer
        self.padding = padding
        terminal = try Terminal(columns: columns, rows: rows, scrollbackLimitBytes: 0)
        leaf = try LeafRenderer(
            renderer: renderer, pointSize: 13, scale: scale,
            width: columns * metrics.width + 2 * padding,
            height: rows * metrics.height + 2 * padding, padding: padding)
        try leaf.attach(terminal)
    }

    var metrics: CellMetrics { leaf.metrics }

    func cell(_ column: Int, _ row: Int, span: Int = 1) -> (x: Int, y: Int, width: Int, height: Int) {
        (padding + column * metrics.width, padding + row * metrics.height, span * metrics.width, metrics.height)
    }

    /// The last presented frame. Fails the test when nothing has been presented.
    func pixels() throws -> Pixels {
        try Pixels(try #require(try leaf.capture()))
    }

    @discardableResult
    func draw(_ text: String = "", name: String? = nil) throws -> Pixels {
        terminal.write(text)
        _ = try leaf.renderSettled()
        let image = try #require(try leaf.capture())
        if let name { savePNG(image, name) }
        return try Pixels(image)
    }
}

let pliBackground = RGB(hex: 0x111111)
let pliForeground = RGB(hex: 0xD9D9D9)
