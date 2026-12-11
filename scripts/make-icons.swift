// swift scripts/make-icons.swift [sources folder] [output folder]
// Builds <name>.png (1024 grid with shadow) and <name>-tile.png for field, petals and moon, and the full square of
// Field for Resources/AppIcon.icon, from the 512 pt sources. Defaults: captures/out/icons-src and Resources/AppIcons.
// docs/handoff-settings.md has the geometry.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Icon {
    let name: String
    /// The wordmark's origin in the 512 pt artwork, from its top left.
    let wordmark: CGPoint
}

let icons = [
    Icon(name: "field", wordmark: CGPoint(x: 57, y: 426)),
    Icon(name: "petals", wordmark: CGPoint(x: 65, y: 426)),
    Icon(name: "moon", wordmark: CGPoint(x: 59, y: 426)),
]

let artSize: CGFloat = 512
let canvas: CGFloat = 1024
/// The macOS icon grid: an 824 px square centered on the 1024 px canvas.
let body: CGFloat = 824
/// The corner's nominal radius on that square, in the continuous curve Core Animation draws for `.continuous`.
let cornerRadius: CGFloat = 185.4
let tile: CGFloat = 384
/// The system's shadow under an icon: straight down, soft, black.
let shadowOffset: CGFloat = 12
let shadowBlur: CGFloat = 24
let shadowAlpha: CGFloat = 0.30
let wordmarkColor = CGColor(srgbRed: 0xEC / 255.0, green: 0xE7 / 255.0, blue: 0xE0 / 255.0, alpha: 1)

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0])
let root = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let sources = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : root.appending(path: "captures/out/icons-src").path)
let output = URL(fileURLWithPath: CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : root.appending(path: "Resources/AppIcons").path)
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("make-icons: \(message)\n".utf8))
    exit(1)
}

// MARK: Shapes

/// A rectangle with continuous corners, as Core Animation draws them. Each corner runs from the edge it leaves to the
/// edge it meets, in radii measured in from the corner.
func continuous(_ rect: CGRect, radius r: CGFloat) -> CGPath {
    let extent: CGFloat = 1.52866483
    let path = CGMutablePath()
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

/// Logo A's four paths from Resources/pli-logo.svg, the letters and the frame, read from the file so the icon and the
/// app cannot differ. The letters sit where the wordmark sat and the frame runs on to their right.
func wordmark() -> CGPath {
    let file = root.appending(path: "Resources/pli-logo.svg")
    guard let svg = try? String(contentsOf: file, encoding: .utf8) else { fail("cannot read \(file.path)") }
    let paths = svg.components(separatedBy: " d=\"").dropFirst().compactMap { $0.components(separatedBy: "\"").first }
    guard paths.count == 4 else { fail("the logo should hold four paths, found \(paths.count)") }
    let out = CGMutablePath()
    for data in paths { out.addPath(parse(data)) }
    return out
}

/// Move, line, horizontal, vertical, cubic and close, absolute, as the logo's source writes them.
func parse(_ data: String) -> CGPath {
    var tokens: [String] = []
    var number = ""
    func flush() {
        if !number.isEmpty { tokens.append(number) }
        number = ""
    }
    for character in data {
        if character.isLetter {
            flush()
            tokens.append(String(character))
        } else if character == " " || character == "," {
            flush()
        } else if character == "-" {
            flush()
            number = "-"
        } else {
            number.append(character)
        }
    }
    flush()
    let path = CGMutablePath()
    var index = 0
    var command = "M"
    var current = CGPoint.zero
    func next() -> CGFloat {
        guard index < tokens.count, let value = Double(tokens[index]) else { fail("bad path data near \(index)") }
        index += 1
        return CGFloat(value)
    }
    while index < tokens.count {
        if tokens[index].first?.isLetter == true {
            command = tokens[index]
            index += 1
        }
        switch command {
        case "M":
            current = CGPoint(x: next(), y: next())
            path.move(to: current)
            command = "L"
        case "L":
            current = CGPoint(x: next(), y: next())
            path.addLine(to: current)
        case "H":
            current.x = next()
            path.addLine(to: current)
        case "V":
            current.y = next()
            path.addLine(to: current)
        case "C":
            let c1 = CGPoint(x: next(), y: next()), c2 = CGPoint(x: next(), y: next())
            current = CGPoint(x: next(), y: next())
            path.addCurve(to: current, control1: c1, control2: c2)
        case "Z":
            path.closeSubpath()
        default:
            fail("unsupported path command \(command)")
        }
    }
    return path
}

// MARK: Drawing

func bitmap(_ size: CGFloat) -> CGContext {
    guard let context = CGContext(
        data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { fail("no bitmap context") }
    context.interpolationQuality = .high
    context.setShouldAntialias(true)
    // Count from the top left, as the artwork and the wordmark are measured.
    context.translateBy(x: 0, y: size)
    context.scaleBy(x: 1, y: -1)
    return context
}

/// The artwork and the wordmark drawn into `rect`, which the artwork fills.
func paint(_ context: CGContext, art: CGImage, icon: Icon, in rect: CGRect, mark: CGPath) {
    let scale = rect.width / artSize
    context.saveGState()
    // The image draws upright in a flipped context.
    context.translateBy(x: rect.minX, y: rect.maxY)
    context.scaleBy(x: 1, y: -1)
    context.draw(art, in: CGRect(x: 0, y: 0, width: rect.width, height: rect.height))
    context.restoreGState()
    context.saveGState()
    context.translateBy(x: rect.minX + icon.wordmark.x * scale, y: rect.minY + icon.wordmark.y * scale)
    context.scaleBy(x: scale, y: scale)
    context.addPath(mark)
    context.setFillColor(wordmarkColor)
    context.fillPath(using: .winding)
    context.restoreGState()
}

func write(_ context: CGContext, to name: String) {
    guard let image = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(output.appending(path: name) as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { fail("cannot write \(name)") }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fail("cannot finish \(name)") }
    print(output.appending(path: name).path)
}

func load(_ name: String) -> CGImage {
    let url = sources.appending(path: "\(name)-raw.png")
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        fail("cannot read \(url.path)")
    }
    guard image.width == 512, image.height == 512 else { fail("\(url.lastPathComponent) should be 512 px square") }
    return image
}

try? FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
let mark = wordmark()
for icon in icons {
    let art = load(icon.name)

    let grid = bitmap(canvas)
    let margin = (canvas - body) / 2
    let shape = continuous(CGRect(x: margin, y: margin, width: body, height: body), radius: cornerRadius)
    grid.saveGState()
    // Core Graphics counts the shadow's offset in device space, which this flipped context turns over.
    grid.setShadow(offset: CGSize(width: 0, height: -shadowOffset), blur: shadowBlur, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: shadowAlpha))
    grid.addPath(shape)
    grid.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
    grid.fillPath()
    grid.restoreGState()
    grid.saveGState()
    grid.addPath(shape)
    grid.clip()
    paint(grid, art: art, icon: icon, in: CGRect(x: margin, y: margin, width: body, height: body), mark: mark)
    grid.restoreGState()
    write(grid, to: "\(icon.name).png")

    let small = bitmap(tile)
    small.addPath(continuous(CGRect(x: 0, y: 0, width: tile, height: tile), radius: cornerRadius * tile / body))
    small.clip()
    paint(small, art: art, icon: icon, in: CGRect(x: 0, y: 0, width: tile, height: tile), mark: mark)
    write(small, to: "\(icon.name)-tile.png")

    guard icon.name == "field" else { continue }
    let bleed = bitmap(canvas)
    paint(bleed, art: art, icon: icon, in: CGRect(x: 0, y: 0, width: canvas, height: canvas), mark: mark)
    write(bleed, to: "../AppIcon.icon/Assets/\(icon.name).png")
}
