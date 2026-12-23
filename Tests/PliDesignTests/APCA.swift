import Foundation
import PliDesign

/// APCA's lightness contrast, SAPC 0.0.98G-4g, the measure the room palettes' designs give. Returned as a magnitude.
enum APCA {
    static func lightness(text: SRGB, ground: SRGB) -> Double {
        func y(_ color: SRGB) -> Double {
            func channel(_ value: UInt8) -> Double { pow(Double(value) / 255, 2.4) }
            let raw = 0.2126729 * channel(color.red) + 0.7151522 * channel(color.green) + 0.0721750 * channel(color.blue)
            return raw < 0.022 ? raw + pow(0.022 - raw, 1.414) : raw
        }
        let (textY, groundY) = (y(text), y(ground))
        if groundY > textY {
            let sapc = (pow(groundY, 0.56) - pow(textY, 0.57)) * 1.14
            return sapc < 0.1 ? 0 : (sapc - 0.027) * 100
        }
        let sapc = (pow(groundY, 0.65) - pow(textY, 0.62)) * 1.14
        return sapc > -0.1 ? 0 : abs((sapc + 0.027) * 100)
    }
}
