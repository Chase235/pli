import CoreGraphics
import Foundation
import PliDesign
import Testing

/// The SVG path reader the marks and icons draw through.
@Suite struct SVGPathTests {
    private func near(_ a: CGFloat, _ b: CGFloat, _ tolerance: CGFloat) -> Bool { abs(a - b) <= tolerance }

    @Test func arcsBecomeCurvesWithinHalfAPoint() throws {
        let path = try SVGPath.path("M0,50a50,50,0,1,1,100,0a50,50,0,1,1-100,0Z")
        let box = path.boundingBox
        #expect(near(box.minX, 0, 0.5), "\(box)")
        #expect(near(box.maxX, 100, 0.5), "\(box)")
        #expect(near(box.minY, 0, 0.5), "\(box)")
        #expect(near(box.maxY, 100, 0.5), "\(box)")
        for t in stride(from: 0.0, to: 2 * Double.pi, by: 0.1) {
            let p = CGPoint(x: 50 + 50 * cos(t), y: 50 + 50 * sin(t))
            #expect(path.contains(CGPoint(x: 50 + 49 * cos(t), y: 50 + 49 * sin(t))), "\(p)")
            #expect(!path.contains(CGPoint(x: 50 + 51 * cos(t), y: 50 + 51 * sin(t))), "\(p)")
        }
    }

    @Test func tooSmallRadiiScaleUpAndAZeroRadiusIsALine() throws {
        let scaled = try SVGPath.path("M0,0A1,1,0,0,1,100,0").boundingBox
        #expect(near(scaled.width, 100, 0.5) && near(scaled.height, 50, 0.5), "\(scaled)")
        let line = try SVGPath.path("M0,0A0,0,0,0,1,40,30").boundingBox
        #expect(near(line.width, 40, 0.01) && near(line.height, 30, 0.01), "\(line)")
    }

    @Test func relativeAndAbsoluteAgree() throws {
        let absolute = try SVGPath.path("M10,20L30,20L30,50H10V20ZM60,60C70,60,80,70,80,80S90,100,100,100Q110,100,110,90T130,70")
        let relative = try SVGPath.path("M10,20l20,0l0,30h-20v-30zm50,40c10,0,20,10,20,20s10,20,20,20q10,0,10-10t20-20")
        #expect(absolute.boundingBox == relative.boundingBox)
        #expect(absolute.currentPoint == relative.currentPoint)
    }

    @Test func compactNumbersParse() throws {
        let spaced = try SVGPath.path("M1.5 2.5L3.5 4.5a8 8 0 0 1 -8 8")
        let minusSeparated = try SVGPath.path("M1.5,2.5L3.5,4.5a8,8,0,0,1-8,8")
        let packedFlags = try SVGPath.path("M1.5,2.5L3.5,4.5a8,8,0,01-8,8")
        #expect(spaced.boundingBox == minusSeparated.boundingBox)
        #expect(spaced.boundingBox == packedFlags.boundingBox)
        let decimals = try SVGPath.path("M.5.5L1.5.5")
        #expect(near(decimals.boundingBox.width, 1, 0.0001))
        #expect(near(decimals.currentPoint.x, 1.5, 0.0001) && near(decimals.currentPoint.y, 0.5, 0.0001))
    }

    @Test(arguments: ["", "L10,10", "M10", "M0,0X5,5", "M0,0L10,", "M0,0A5,5,0,2,1,10,0", "M0,0 1e", "M0,0L--5,5"])
    func malformedThrows(_ d: String) {
        #expect(throws: SVGPath.Error.malformed) { try SVGPath.path(d) }
    }
}
