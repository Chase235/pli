import CoreGraphics
import Testing
import PliLayout

@Suite struct PropertyTests {
    static func randomInput(_ rng: inout SplitMix64) -> LayoutInput {
        let scale = CGFloat([1, 1, 2, 2, 2, 3, 4].randomElement(using: &rng) ?? 2)
        let width = CGFloat(Int.random(in: 0...24_000, using: &rng)) / 4
        let height = CGFloat(Int.random(in: 0...12_000, using: &rng)) / 4
        let cell: CGSize? = Int.random(in: 0..<5, using: &rng) == 0 ? nil : CGSize(
            width: CGFloat(Int.random(in: 1...40, using: &rng)) / scale,
            height: CGFloat(Int.random(in: 1...80, using: &rng)) / scale
        )
        let count = Int.random(in: 0..<10, using: &rng) < 7
            ? Int.random(in: 0...4, using: &rng)
            : Int.random(in: 5...12, using: &rng)
        // Quarter points fall between device pixels at 1x, 2x and 3x, so the metric rounding gets exercised.
        let metrics = Int.random(in: 0..<4, using: &rng) > 0 ? LayoutMetrics.standard : LayoutMetrics(
            inset: CGFloat(Int.random(in: 0...80, using: &rng)) / 4,
            gap: CGFloat(Int.random(in: 0...80, using: &rng)) / 4,
            padding: CGFloat(Int.random(in: 0...160, using: &rng)) / 4,
            strip: CGFloat(Int.random(in: 0...240, using: &rng)) / 4,
            mark: CGFloat(Int.random(in: 0...40, using: &rng)) / 4
        )
        return LayoutInput(
            window: CGSize(width: width, height: height),
            leafCount: count,
            activeIndex: count > 0 ? Int.random(in: 0..<count, using: &rng) : 0,
            cell: cell,
            scale: scale,
            style: Bool.random(using: &rng) ? .spiral : .stacked,
            rounding: Bool.random(using: &rng) ? .pixel : .cell,
            metrics: metrics,
            showsSidebar: Int.random(in: 0..<4, using: &rng) > 0
        )
    }

    static let hostileLengths: [CGFloat] = [
        0, -0.0, 0.25, 0.5, 1, 1.5, 2, 3, 7.99, 8, 8.5, 9, 13, 15.5, 1131, 1800, 2560,
        CGFloat(LayoutInput.maxPixels) / 2, CGFloat(LayoutInput.maxPixels), CGFloat(LayoutInput.maxPixels) + 1,
        -1, -1e-300, 1e-300, 1e9, 1e300, .leastNonzeroMagnitude, .greatestFiniteMagnitude,
        .infinity, -.infinity, .nan,
    ]

    static let hostileCounts = [
        Int.min, -1, 0, 1, 2, 3, 4, 5, 9,
        LayoutInput.maxLeaves - 1, LayoutInput.maxLeaves, LayoutInput.maxLeaves + 1, Int.max,
    ]

    static func malformed(_ out: LayoutOutput, _ input: LayoutInput, floor: LeafFloor = .standard) -> [String] {
        var found: [String] = []
        let rects = [out.sidebar, out.canvas] + out.leaves.flatMap { [$0.frame, $0.labelStrip, $0.grid] }
        let sound = rects.allSatisfy { rect in
            [rect.origin.x, rect.origin.y, rect.size.width, rect.size.height].allSatisfy(\.isFinite)
                && rect.size.width >= 0 && rect.size.height >= 0
        }
        if !sound { found.append("a rect is not finite or has a negative size") }
        if !(0...LayoutInput.maxFrames).contains(out.cap) { found.append("cap \(out.cap)") }
        if !(0...out.cap).contains(out.textCap) { found.append("text cap \(out.textCap) of \(out.cap)") }
        switch out.issue {
        case .invalidScale?, .invalidWindow?, .invalidCell?:
            let empty = out.sidebar == .zero && out.canvas == .zero && out.leaves.isEmpty
            if !empty || out.cap != 0 || out.textCap != 0 || out.activeIndex != 0 { found.append("a rejected input kept geometry") }
        case .invalidLeafCount?, .activeIndexOutOfRange?, .canvasTooSmall?:
            if !out.leaves.isEmpty { found.append("a rejected count kept leaves") }
        case nil:
            found += TilingCheck(input, floor: floor)?.problems(out) ?? ["an invalid scale laid out"]
            if input.leafCount > 0, out.activeLeaf != out.leaves[input.activeIndex] { found.append("active leaf") }
        }
        return found
    }

    @Test func randomLayoutsKeepEveryRule() {
        var rng = SplitMix64(seed: SplitMix64.seed)
        var laidOut = 0
        for index in 0..<20_000 {
            let input = Self.randomInput(&rng)
            let out = layout(input)
            var problems = TilingCheck(input)?.problems(out) ?? ["the generator made an invalid scale"]
            if let issue = out.issue, issue != .canvasTooSmall { problems.append("\(issue) for a valid input") }
            if out.issue == .canvasTooSmall, out.cap >= input.leafCount { problems.append("cap \(out.cap) holds more") }
            guard problems.isEmpty else {
                Issue.record("PLI_SEED=\(SplitMix64.seed) case \(index) \(input): \(problems)")
                return
            }
            if out.issue == nil, input.leafCount > 0 { laidOut += 1 }
        }
        #expect(laidOut > 11_000, "\(laidOut) laid out")
    }

    @Test func hostileInputsNeverTrapAndStayWellFormed() {
        var rng = SplitMix64(seed: SplitMix64.seed &+ 1)
        func hostile() -> Bool { Int.random(in: 0..<3, using: &rng) == 0 }
        func length(or sane: CGFloat) -> CGFloat {
            hostile() ? Self.hostileLengths.randomElement(using: &rng) ?? 0 : sane
        }
        func count(or sane: Int) -> Int {
            hostile() ? Self.hostileCounts.randomElement(using: &rng) ?? 0 : sane
        }
        var laidOut = 0
        for index in 0..<50_000 {
            let sane = Self.randomInput(&rng)
            let cell = sane.cell.map { CGSize(width: length(or: $0.width), height: length(or: $0.height)) }
            let metrics = LayoutMetrics(
                inset: length(or: sane.metrics.inset),
                gap: length(or: sane.metrics.gap),
                padding: length(or: sane.metrics.padding),
                strip: length(or: sane.metrics.strip),
                mark: length(or: sane.metrics.mark)
            )
            let input = LayoutInput(
                window: CGSize(width: length(or: sane.window.width), height: length(or: sane.window.height)),
                leafCount: count(or: sane.leafCount),
                activeIndex: count(or: sane.activeIndex),
                cell: cell,
                scale: length(or: sane.scale),
                style: sane.style,
                rounding: sane.rounding,
                metrics: metrics,
                showsSidebar: sane.showsSidebar
            )
            let floor = LeafFloor(columns: count(or: 45), rows: count(or: 8))
            let out = layout(input, floor: floor)
            let problems = Self.malformed(out, input, floor: floor)
            guard problems.isEmpty else {
                Issue.record("PLI_SEED=\(SplitMix64.seed) case \(index) \(input): \(problems)")
                return
            }
            if out.issue == nil, !out.leaves.isEmpty { laidOut += 1 }
        }
        #expect(laidOut > 2_500, "\(laidOut) laid out")
    }

    /// The spiral's pieces do not depend on the count, so a frame added to a layout leaves every text frame before
    /// the last one where it was, and while all of them show their text it splits only the last.
    /// A slot never depends on how many leaves follow it, except that the last takes the remainder: one more leaf
    /// leaves every slot before the last as it was and cuts the last into the new last and the one before it.
    @Test func addingALeafKeepsEverySlotButTheLastAndSplitsIt() {
        var rng = SplitMix64(seed: SplitMix64.seed &+ 2)
        for index in 0..<2_000 {
            var input = Self.randomInput(&rng)
            input.scale = Bool.random(using: &rng) ? 1 : 2
            input.activeIndex = 0
            for count in 1..<LayoutInput.maxFrames {
                input.leafCount = count
                let before = layout(input)
                input.leafCount = count + 1
                let after = layout(input)
                guard before.issue == nil, after.issue == nil else { break }
                let held = before.leaves.dropLast().map(\.frame) == after.leaves.prefix(count - 1).map(\.frame)
                let joined = after.leaves[count - 1].frame.union(after.leaves[count].frame) == before.leaves[count - 1].frame
                guard held, joined else {
                    Issue.record("PLI_SEED=\(SplitMix64.seed) case \(index), \(count) to \(count + 1) leaves \(input)")
                    return
                }
            }
        }
    }

    /// The text leaves of a layout are the leading run of slots that keep the floor, a count within the text cap shows
    /// only text, and slot 0 shows text whenever the layout holds more than one leaf.
    @Test func theTextLeavesAreTheLeadingRunThatKeepsTheFloor() {
        var rng = SplitMix64(seed: SplitMix64.seed &+ 7)
        for index in 0..<4_000 {
            var input = Self.randomInput(&rng)
            input.activeIndex = 0
            guard input.cell != nil else { continue }
            for count in 1...LayoutInput.maxFrames {
                input.leafCount = count
                let out = layout(input)
                guard out.issue == nil else { break }
                let kinds = out.leaves.map(\.isMiniature)
                let ordered = kinds == kinds.sorted { !$0 && $1 }
                let within = count > out.textCap || !kinds.contains(true)
                guard ordered, within, !kinds[0] else {
                    Issue.record("PLI_SEED=\(SplitMix64.seed) case \(index), \(count) leaves \(input)")
                    return
                }
            }
        }
    }

    @Test(arguments: SplitRounding.allCases)
    func spiralAndStackAgreeUpToThreeLeaves(rounding: SplitRounding) {
        var rng = SplitMix64(seed: SplitMix64.seed &+ 5)
        for index in 0..<20_000 {
            var input = Self.randomInput(&rng)
            input.leafCount = Int.random(in: 0...3, using: &rng)
            input.activeIndex = 0
            input.rounding = rounding
            input.style = .spiral
            let spiral = layout(input)
            input.style = .stacked
            guard spiral.leaves == layout(input).leaves else {
                Issue.record("PLI_SEED=\(SplitMix64.seed) case \(index) \(input)")
                return
            }
        }
    }

    @Test(arguments: Display.all)
    func spiralAndStackAgreeUpToThreeLeavesAtAnyFullHeightWidth(display: Display) {
        for size in [12, 13, 14] {
            for width in 500...2600 {
                for count in 2...3 {
                    var input = LayoutInput(window: CGSize(width: CGFloat(width), height: display.window.height),
                                            leafCount: count, cell: display.cell(points: size), scale: display.scale)
                    let spiral = layout(input)
                    input.style = .stacked
                    guard spiral.leaves == layout(input).leaves else {
                        Issue.record("\(width) pt wide, \(size) pt, \(count) leaves")
                        return
                    }
                }
            }
        }
    }

    @Test func snappingNeverShowsFewerLeavesThanPixelRounding() {
        var rng = SplitMix64(seed: SplitMix64.seed &+ 6)
        for index in 0..<20_000 {
            var input = Self.randomInput(&rng)
            let floor = LeafFloor(columns: Int.random(in: 1...120, using: &rng), rows: Int.random(in: 1...40, using: &rng))
            input.rounding = .cell
            let snapped = layout(input, floor: floor)
            input.rounding = .pixel
            let pixel = layout(input, floor: floor)
            guard snapped.cap >= pixel.cap, snapped.textCap >= pixel.textCap else {
                Issue.record("PLI_SEED=\(SplitMix64.seed) case \(index) caps \(snapped.cap), \(snapped.textCap) under \(pixel.cap), \(pixel.textCap) \(floor) \(input)")
                return
            }
        }
    }

    @Test(arguments: Display.all, SplitStyle.allCases)
    func snappingNeverShowsFewerLeavesAtAnyFullHeightWidth(display: Display, style: SplitStyle) {
        for size in [12, 13, 14] {
            for width in 500...2600 {
                var input = LayoutInput(window: CGSize(width: CGFloat(width), height: display.window.height), leafCount: 0,
                                        cell: display.cell(points: size), scale: display.scale, style: style)
                let snapped = layout(input)
                input.rounding = .pixel
                let pixel = layout(input)
                guard snapped.cap >= pixel.cap, snapped.textCap >= pixel.textCap else {
                    Issue.record("\(width) pt wide, \(size) pt: caps \(snapped.cap), \(snapped.textCap) under \(pixel.cap), \(pixel.textCap)")
                    return
                }
            }
        }
    }

    @Test func capsAgreeWithTheFloorOnRandomCanvases() {
        var rng = SplitMix64(seed: SplitMix64.seed &+ 3)
        for index in 0..<3_000 {
            let input = Self.randomInput(&rng)
            let floor = LeafFloor(columns: Int.random(in: -2...120, using: &rng), rows: Int.random(in: -2...40, using: &rng))
            func laid(_ count: Int) -> LayoutOutput {
                var copy = input
                copy.leafCount = count
                copy.activeIndex = 0
                return layout(copy, floor: floor)
            }
            func showsText(_ count: Int) -> Bool {
                let out = laid(count)
                return out.issue == nil && out.leaves.allSatisfy {
                    !$0.isMiniature && $0.columns >= max(floor.columns, 1) && $0.rows >= max(floor.rows, 1)
                }
            }
            let caps = laid(0)
            let (cap, textCap) = (caps.cap, caps.textCap)
            let textAgrees = if input.cell == nil {
                textCap == (1...3).last { laid($0).issue == nil } ?? 0
            } else if textCap == 0 {
                laid(1).issue == .canvasTooSmall
            } else if textCap == 1 {
                laid(1).issue == nil && !showsText(2)
            } else {
                showsText(textCap) && !showsText(textCap + 1)
            }
            let capAgrees = cap >= textCap && (1...max(cap, 1)).allSatisfy { cap == 0 || laid($0).issue == nil }
                && (cap == LayoutInput.maxFrames || input.cell == nil || laid(cap + 1).issue == .canvasTooSmall)
                && (input.cell != nil || cap == textCap)
            guard textAgrees, capAgrees else {
                Issue.record("PLI_SEED=\(SplitMix64.seed) case \(index) caps \(cap), \(textCap) floor \(floor) \(input)")
                return
            }
        }
    }

    @Test(arguments: SplitStyle.allCases, SplitRounding.allCases)
    func everyCanvasWidthUpToFourThousandPointsTiles(style: SplitStyle, rounding: SplitRounding) {
        for width in 0...4000 {
            for count in 0...LayoutInput.maxFrames {
                let input = LayoutInput(
                    window: CGSize(width: CGFloat(width), height: 1131),
                    leafCount: count,
                    cell: CGSize(width: 8, height: 15.5),
                    scale: 2,
                    style: style,
                    rounding: rounding
                )
                let problems = Self.malformed(layout(input), input)
                guard problems.isEmpty else {
                    Issue.record("\(width) pt wide, \(count) leaves: \(problems)")
                    return
                }
            }
        }
    }

    @Test(arguments: [\LayoutMetrics.inset, \.gap, \.padding, \.strip, \.mark], SplitRounding.allCases)
    func everyMetricUpToFortyPointsTiles(metric: WritableKeyPath<LayoutMetrics, CGFloat> & Sendable,
                                         rounding: SplitRounding) {
        for half in 0...80 {
            for count in 0...LayoutInput.maxFrames {
                var input = Display.laptop.input(leaves: count, rounding: rounding)
                input.metrics[keyPath: metric] = CGFloat(half) / 2
                let problems = Self.malformed(layout(input), input)
                guard problems.isEmpty else {
                    Issue.record("\(metric) at \(CGFloat(half) / 2) pt, \(count) leaves: \(problems)")
                    return
                }
            }
        }
    }

    @Test func sameInputGivesTheSameOutputOnEveryThread() async {
        var rng = SplitMix64(seed: SplitMix64.seed &+ 4)
        let inputs = (0..<500).map { _ in Self.randomInput(&rng) }
        let expected = inputs.map { layout($0) }
        await withTaskGroup(of: Bool.self) { group in
            for _ in 0..<8 {
                group.addTask { inputs.map { layout($0) } == expected }
            }
            for await same in group {
                #expect(same)
            }
        }
    }
}
