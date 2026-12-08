import CoreGraphics
import Testing
import PliDesign

/// Each size is held to the row of SPEC 15.2 that names its role.
@Suite struct TypographyTests {
    let rows: [[String]]

    init() throws {
        rows = try Spec.rows(under: "| Role | Face | Color |", in: Spec().section("### 15.2 Type"))
    }

    private func face(_ role: String) throws -> String {
        try #require(rows.first { $0.first == role }, "15.2 has no row for \(role)")[1]
    }

    @Test func eachRoleTakesTheSizeItsRowGives() throws {
        #expect(try face("The terminal grid") == "SF Mono \(written(Typography.grid)) pt")
        #expect(try face("Label strip name") == "SF Mono \(written(Typography.data)) pt")
        #expect(try face("A folder's count") == "SF Mono \(written(Typography.data)) pt")
        #expect(try face("Sidebar frame and folder names") == "SF Pro \(written(Typography.name)) pt")
        let tracking = Int((Typography.labelTracking * 100).rounded())
        #expect(try face("A section label, in settings and the usage card") == "SF Pro \(written(Typography.label)) pt, \(tracking) percent tracking")
        #expect(try face("Empty states, settings titles, the palette header") == "New York \(written(Typography.display)) pt")
    }

    @Test func eachFamilyKeepsTwoSizesAtMost() {
        let mono: Set<CGFloat> = [Typography.grid, Typography.data]
        let sans: Set<CGFloat> = [Typography.name, Typography.label]
        #expect(mono.count <= 2 && sans.count <= 2)
    }

    @Test func theGridStartsInsideTheRangeTheFontCommandsKeep() {
        #expect(Typography.gridSizes.contains(Typography.grid))
        #expect(Typography.gridSizes.lowerBound > 0)
    }
}
