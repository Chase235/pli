import CoreGraphics
import Testing
import PliRender

@Suite struct CellMetricsTests {
    @Test func thirteenPointMatchesGhosttyAtOneX() throws {
        let m = try CellMetrics(pointSize: 13, scale: 1)
        #expect(m.width == 8)
        #expect(m.height == 15)
        #expect(m.baseline == 3)
    }

    @Test func thirteenPointMatchesGhosttyAtTwoX() throws {
        let m = try CellMetrics(pointSize: 13, scale: 2)
        #expect(m.width == 16)
        #expect(m.height == 31)
        #expect(m.baseline == 5)
    }

    @Test func pointSizesMatchTheLayoutTable() throws {
        #expect(try CellMetrics(pointSize: 13, scale: 1).sizeInPoints == CGSize(width: 8, height: 15))
        #expect(try CellMetrics(pointSize: 13, scale: 2).sizeInPoints == CGSize(width: 8, height: 15.5))
    }

    @Test(arguments: [
        (12.0, 1.0, 7, 14), (12.0, 2.0, 15, 28),
        (14.0, 1.0, 9, 16), (14.0, 2.0, 17, 33),
    ])
    func otherSizesMatchTheResearchTable(point: Double, scale: Double, width: Int, height: Int) throws {
        let m = try CellMetrics(pointSize: point, scale: scale)
        #expect(m.width == width)
        #expect(m.height == height)
    }

    @Test func decorationsFitInsideTheCell() throws {
        for scale in [1.0, 2.0] {
            for point in stride(from: 6.0, through: 40.0, by: 1.0) {
                let m = try CellMetrics(pointSize: point, scale: scale)
                #expect(m.underlineThickness >= 1)
                #expect(m.strikethroughThickness >= 1)
                #expect(m.underlinePosition >= 0)
                #expect(m.underlinePosition + m.underlineThickness <= m.height)
                #expect(m.strikethroughPosition >= 0)
                #expect(m.strikethroughPosition + m.strikethroughThickness <= m.height)
                #expect(m.baseline >= 0 && m.baseline < m.height)
            }
        }
    }

    @Test func strikethroughSitsAboveTheUnderline() throws {
        let m = try CellMetrics(pointSize: 13, scale: 2)
        #expect(m.strikethroughPosition < m.underlinePosition)
        #expect(m.underlinePosition > m.height - m.baseline - 1)
    }

    @Test func cursorThicknessIsOnePoint() throws {
        #expect(try CellMetrics(pointSize: 13, scale: 1).cursorThickness == 1)
        #expect(try CellMetrics(pointSize: 13, scale: 2).cursorThickness == 2)
    }

    @Test(arguments: [0.0, -1.0, 2.0, 500.0, .nan, .infinity])
    func rejectsUnusablePointSizes(point: Double) {
        #expect(throws: RenderError.self) {
            _ = try CellMetrics(pointSize: point, scale: 1)
        }
    }

    @Test(arguments: [0.0, -2.0, 9.0, .nan, .infinity])
    func rejectsUnusableScales(scale: Double) {
        #expect(throws: RenderError.self) {
            _ = try CellMetrics(pointSize: 13, scale: scale)
        }
    }
}
