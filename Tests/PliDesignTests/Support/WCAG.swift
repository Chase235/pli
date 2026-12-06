import Foundation
import PliDesign

/// Relative luminance and contrast ratio as WCAG 2.2 defines them, with its 0.04045 threshold
/// (https://www.w3.org/TR/WCAG22/#dfn-relative-luminance).
enum WCAG {
    static func luminance(_ color: SRGB) -> Double {
        func linear(_ channel: UInt8) -> Double {
            let value = Double(channel) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)
    }

    static func contrast(_ first: SRGB, _ second: SRGB) -> Double {
        let (a, b) = (luminance(first), luminance(second))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

/// Blended in sRGB and stored in eight bits a channel, the way SPEC 15.4 measures a faded leaf.
func blend(_ content: SRGB, opacity: Double, over ground: SRGB) -> SRGB {
    func mix(_ top: UInt8, _ bottom: UInt8) -> UInt8 {
        UInt8((opacity * Double(top) + (1 - opacity) * Double(bottom)).rounded())
    }
    return SRGB(red: mix(content.red, ground.red), green: mix(content.green, ground.green), blue: mix(content.blue, ground.blue))
}
