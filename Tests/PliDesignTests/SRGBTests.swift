import CoreGraphics
import Foundation
import Testing
import PliDesign

@Suite struct SRGBTests {
    @Test func hexSplitsIntoItsThreeChannels() {
        #expect(SRGB(hex: 0x1A1917) == SRGB(red: 0x1A, green: 0x19, blue: 0x17))
        #expect(SRGB(hex: 0xFFFFFF) == SRGB(red: 255, green: 255, blue: 255))
    }

    @Test func describesItselfAsTheSpecWritesIt() {
        #expect(SRGB(hex: 0xD4BC82).description == "#D4BC82")
        #expect("\(SRGB(hex: 0x0C0B09))" == "#0C0B09")
        #expect("\(SRGB(hex: 0x000000))" == "#000000")
    }

    @Test func theCGColorIsInSRGB() throws {
        let color = SRGB(hex: 0x336699).cgColor()
        #expect(color.colorSpace?.name as String? == CGColorSpace.sRGB as String)
        let components = try #require(color.components)
        #expect(components == [CGFloat(0x33) / 255, CGFloat(0x66) / 255, CGFloat(0x99) / 255, 1])
    }

    @Test func theCGColorCarriesItsAlpha() {
        #expect(SRGB(hex: 0x000000).cgColor(alpha: 0.4).alpha == 0.4)
    }
}
