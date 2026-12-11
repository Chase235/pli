import CoreGraphics
import Foundation
import PliDesign

/// Logo A at rest as a standalone SVG, SPEC 11.4: the letters as the source drawing writes them, then the frame from
/// `Logo` with the prompt cut from it. The README, the app icons and the web page draw from these files, and
/// `swift run PliCapture <repository root> logo` writes them again after the drawing changes.
public enum LogoSVG {
    /// Each file the repository keeps, from its root, and the ink it is drawn in.
    public static let files: [(path: String, fill: String)] = [
        ("Resources/pli-logo.svg", "#000000"),
        ("docs/logo-light.svg", "#1A1917"),
        ("docs/logo-dark.svg", "#ECE6DE"),
    ]

    @MainActor public static func document(fill: String) -> String {
        let width = number(Logo.size.width), height = number(Logo.size.height)
        var lines = ["<svg width=\"\(width)\" height=\"\(height)\" viewBox=\"0 0 \(width) \(height)\" fill=\"none\" xmlns=\"http://www.w3.org/2000/svg\">"]
        for data in WordmarkLayer.pathData + [pathData(Logo.framePath(.rest))] {
            lines.append("<path d=\"\(data)\" fill=\"\(fill)\"/>")
        }
        lines.append("</svg>")
        return lines.joined(separator: "\n") + "\n"
    }

    static func pathData(_ path: CGPath) -> String {
        var data = ""
        path.applyWithBlock { pointer in
            let element = pointer.pointee
            func point(_ index: Int) -> String { "\(number(element.points[index].x)) \(number(element.points[index].y))" }
            switch element.type {
            case .moveToPoint: data += "M" + point(0)
            case .addLineToPoint: data += "L" + point(0)
            case .addQuadCurveToPoint: data += "Q" + point(0) + " " + point(1)
            case .addCurveToPoint: data += "C" + point(0) + " " + point(1) + " " + point(2)
            case .closeSubpath: data += "Z"
            @unknown default: break
            }
        }
        return data
    }

    /// Four places, the precision the letters' source writes, with trailing zeros dropped.
    static func number(_ value: CGFloat) -> String {
        var text = String(format: "%.4f", Double(value))
        while text.hasSuffix("0") { text.removeLast() }
        if text.hasSuffix(".") { text.removeLast() }
        return text == "-0" ? "0" : text
    }
}
