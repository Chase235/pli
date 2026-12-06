import AppKit
import PliDesign
import PliRender
import PliTerminal
@testable import PliUI
import Testing

private func layers(_ root: CALayer) -> [CALayer] {
    [root] + (root.sublayers ?? []).flatMap(layers)
}

private extension SRGB {
    var rgb: RGB { RGB(red: red, green: green, blue: blue) }
}

private extension RGB {
    func steps(from other: RGB) -> Int {
        max(abs(Int(red) - Int(other.red)), abs(Int(green) - Int(other.green)), abs(Int(blue) - Int(other.blue)))
    }

    var level: Int { Int(red) + Int(green) + Int(blue) }
}

/// A card in a parent whose geometry runs top down, as in a flipped view, laid out at once.
private func joined(_ card: CardLayer, size: CGSize = CGSize(width: 400, height: 300), flipped: Bool = true) -> CALayer {
    let parent = CALayer()
    parent.isGeometryFlipped = flipped
    parent.bounds = CGRect(origin: .zero, size: CGSize(width: size.width + 80, height: size.height + 80))
    parent.addSublayer(card)
    card.frame = CGRect(origin: CGPoint(x: 40, y: 40), size: size)
    card.layoutIfNeeded()
    return parent
}

@MainActor @Suite struct CardLayerTests {
    @Test func thePartsStackFromTheShadowsUpToTheAccentEdge() throws {
        let card = CardLayer()
        #expect(card.sublayers == [card.stack])
        let stack = try #require(card.stack.sublayers)
        let plates = Elevation.allCases.flatMap { card.plates[$0] ?? [] }
        #expect(Array(stack.prefix(plates.count)) == plates)
        let rest = Array(stack.dropFirst(plates.count))
        let named: [CALayer] = [
            card.fill, card.liftedFill, card.hairline, card.activeHairline, card.highlight, card.content, card.scrim,
            card.steadyContent, card.accent,
        ]
        #expect(rest == named)
        #expect(Elevation.allCases.map { card.plates[$0]?.count } == Elevation.allCases.map { Appearance.graphite.depth[$0].count })
    }

    @Test func shadowsWaitUntilTheCardJoinsAParent() {
        let card = CardLayer()
        card.frame = CGRect(x: 0, y: 0, width: 200, height: 100)
        card.layoutIfNeeded()
        for plate in card.plates.values.flatMap({ $0 }) {
            #expect(plate.shadowOpacity == 0)
            #expect(plate.shadowPath == nil)
        }
        _ = joined(card)
        for plate in card.plates.values.flatMap({ $0 }) {
            #expect(plate.shadowOpacity > 0)
            #expect(plate.shadowPath != nil)
        }
    }

    @Test(arguments: Appearance.allCases)
    func everyShadowComesFromAPathAndNothingIsRasterized(_ appearance: Appearance) {
        let card = CardLayer()
        card.appearance = appearance
        let parent = joined(card)
        for layer in layers(parent) {
            #expect(!layer.shouldRasterize)
            if layer.shadowOpacity > 0 { #expect(layer.shadowPath != nil) }
        }
        for level in Elevation.allCases {
            for (plate, shadow) in zip(card.plates[level] ?? [], appearance.depth[level]) {
                #expect(plate.shadowRadius == shadow.blur / 2)
                #expect(plate.shadowOpacity == Float(shadow.alpha))
                #expect(plate.shadowOffset == CGSize(width: 0, height: shadow.offsetY), "down the screen in a flipped tree")
                #expect(plate.shadowColor == shadow.color.cgColor())
                #expect(plate.shadowPath?.boundingBoxOfPath == CGRect(x: 0, y: 0, width: 400, height: 300).insetBy(dx: -shadow.spread, dy: -shadow.spread))
                #expect(plate.frame == card.bounds)
            }
        }
    }

    @Test(arguments: [true, false])
    func theStackRunsTopDownInAnyTree(_ flipped: Bool) {
        let card = CardLayer()
        _ = joined(card, flipped: flipped)
        #expect(card.contentsAreFlipped() == flipped)
        #expect(card.stack.contentsAreFlipped(), "content, the scrim and the parts count y down")
        #expect(card.content.contentsAreFlipped() && card.steadyContent.contentsAreFlipped())
        card.isGeometryFlipped.toggle()
        #expect(card.needsLayout())
        card.layoutIfNeeded()
        #expect(card.stack.contentsAreFlipped(), "the stack turns over with the card")
    }

    @Test func theShadowPathIsTheCardsContinuousOutline() throws {
        let card = CardLayer()
        _ = joined(card)
        let plate = try #require(card.plates[.rest]?.first)
        let outline = CardShape.path(in: CGRect(x: 0, y: 0, width: 400, height: 300), radius: Metrics.cardRadius)
        #expect(plate.shadowPath == outline)
        for layer in [card.fill, card.liftedFill, card.hairline, card.activeHairline] {
            #expect(layer.cornerRadius == Metrics.cardRadius)
            #expect(layer.cornerCurve == .continuous)
        }
        #expect(card.hairline.borderWidth == Metrics.hairline)
    }

    @Test func eachLevelShowsItsOwnFixedPlates() {
        let card = CardLayer()
        _ = joined(card)
        let shapes = card.plates.values.flatMap { $0 }.map { ($0.shadowPath, $0.shadowRadius, $0.shadowOffset) }
        for level in [Elevation.lifted, .overlay, .rest] {
            card.setLevel(level)
            for shown in Elevation.allCases {
                #expect(card.plates[shown]?.allSatisfy { $0.opacity == (shown == level ? 1 : 0) } == true, "\(level)")
            }
        }
        let after = card.plates.values.flatMap { $0 }.map { ($0.shadowPath, $0.shadowRadius, $0.shadowOffset) }
        #expect(zip(shapes, after).allSatisfy { $0.0 == $1.0 && $0.1 == $1.1 && $0.2 == $1.2 }, "a level never reshapes a plate")
    }

    @Test(arguments: Appearance.allCases)
    func aLiftRaisesTheToneAndTheEdgeAndClearsTheFade(_ appearance: Appearance) {
        let card = CardLayer()
        card.appearance = appearance
        _ = joined(card)
        card.setFades(true)
        #expect(card.liftedFill.opacity == 0)
        #expect(card.activeHairline.opacity == 0)
        #expect(card.scrim.opacity == Float(Motion.inactiveScrim(appearance)))
        card.setLevel(.lifted)
        #expect(card.liftedFill.opacity == 1)
        #expect(card.activeHairline.opacity == 1)
        #expect(card.scrim.opacity == Float(Motion.liftedScrim))
        card.setLevel(.rest)
        #expect(card.scrim.opacity == Float(Motion.inactiveScrim(appearance)))
        card.setFades(false)
        #expect(card.scrim.opacity == 0)
    }

    @Test(arguments: Appearance.allCases)
    func everyColorIsTheAppearancesToken(_ appearance: Appearance) throws {
        let card = CardLayer()
        let other: Appearance = appearance == .graphite ? .day : .graphite
        card.appearance = other
        _ = joined(card)
        card.appearance = appearance
        let tokens = AppearanceTokens.of(appearance)
        #expect(card.fill.backgroundColor == tokens[.surface])
        #expect(card.liftedFill.backgroundColor == tokens[.surfaceLifted])
        #expect(card.hairline.borderColor == tokens[.hairline])
        #expect(card.activeHairline.borderColor == tokens[.hairlineActive])
        #expect(card.scrim.backgroundColor == tokens[.surface], "the scrim takes the card's tone")
        for piece in card.accent.sublayers ?? [] {
            #expect(((piece as? CAShapeLayer)?.fillColor ?? piece.backgroundColor) == tokens[.accent])
        }
        for piece in card.highlight.sublayers ?? [] {
            #expect(((piece as? CAShapeLayer)?.fillColor ?? piece.backgroundColor) == tokens.highlight)
        }
        for (plate, shadow) in zip(card.plates[.rest] ?? [], appearance.depth.rest) {
            #expect(plate.shadowColor == shadow.color.cgColor())
            #expect(plate.shadowOpacity == Float(shadow.alpha))
        }
        card.setLevel(.overlay)
        #expect(card.fill.backgroundColor == tokens[appearance.depth.overlayFill])
    }

    @Test(arguments: Appearance.allCases)
    func theScrimTakesTheToneOfTheCardsCurrentFill(_ appearance: Appearance) {
        let card = CardLayer()
        card.appearance = appearance
        let tokens = AppearanceTokens.of(appearance)
        card.setLevel(.lifted)
        #expect(card.scrim.backgroundColor == tokens[.surfaceLifted], "a lifted card fades into its lifted tone")
        card.setLevel(.rest)
        #expect(card.scrim.backgroundColor == tokens[.surface])
        card.setLevel(.lifted)
        card.appearance = appearance == .day ? .graphite : .day
        #expect(card.scrim.backgroundColor == AppearanceTokens.of(card.appearance)[.surfaceLifted], "a new palette keeps the lifted tone")
    }

    @Test func theActiveEdgeCutsAndNeverAnimates() {
        let card = CardLayer()
        _ = joined(card)
        #expect(card.accent.opacity == 0)
        card.setLevel(.lifted, spring: Motion.relayout)
        card.isActive = true
        #expect(card.accent.opacity == 1)
        #expect(card.accent.animationKeys() == nil)
        #expect(card.activeHairline.opacity == 1)
        card.isActive = false
        #expect(card.accent.opacity == 0)
        #expect(card.accent.animationKeys() == nil)
        #expect(card.activeHairline.opacity == 1, "a lifted card keeps the active hairline")
    }

    @Test func nothingAnimatesUnlessACallerAsks() {
        let card = CardLayer()
        let parent = joined(card)
        CATransaction.begin()
        card.appearance = .day
        card.isActive = true
        card.setLevel(.lifted)
        card.setFades(true)
        card.frame = CGRect(x: 10, y: 10, width: 300, height: 200)
        card.layoutIfNeeded()
        CATransaction.commit()
        for layer in layers(parent) where layer !== parent {
            #expect(layer.animationKeys() == nil, "\(layer)")
        }
    }

    @Test func onlyTheScrimFadesTheContent() {
        let card = CardLayer()
        let parent = joined(card)
        card.setFades(true)
        card.setLevel(.lifted)
        for layer in layers(parent) where layer !== card.scrim {
            #expect(layer.opacity == 0 || layer.opacity == 1, "\(layer) fades by opacity")
        }
        #expect(card.opacity == 1 && card.content.opacity == 1 && card.steadyContent.opacity == 1)
    }

    @Test func aSpringCrossfadesEachPartAdditivelyUnderAKeyOfItsOwn() throws {
        let card = CardLayer()
        _ = joined(card)
        card.setLevel(.lifted, spring: Motion.relayout)
        let keys = try #require(card.liftedFill.animationKeys())
        #expect(keys.count == 1)
        let rise = try #require(card.liftedFill.animation(forKey: keys[0]) as? CASpringAnimation)
        #expect(rise.isAdditive)
        #expect(rise.keyPath == "opacity")
        #expect((rise.fromValue as? NSNumber)?.doubleValue == -1)
        #expect((rise.toValue as? NSNumber)?.doubleValue == 0)
        #expect(abs(rise.stiffness - 631.7) < 0.5 && abs(rise.damping - 50.27) < 0.05, "SPEC 12.1's relayout spring")
        #expect(rise.duration == rise.settlingDuration)
        #expect(card.liftedFill.opacity == 1, "the model holds the target")
        for plate in card.plates[.rest] ?? [] { #expect(plate.animationKeys()?.count == 1) }
        card.setLevel(.rest, spring: Motion.exit)
        let both = try #require(card.liftedFill.animationKeys())
        #expect(both.count == 2, "a retarget adds to the spring in flight")
        let fall = try #require(both.compactMap { card.liftedFill.animation(forKey: $0) as? CASpringAnimation }.first { $0 !== rise && ($0.fromValue as? NSNumber)?.doubleValue == 1 })
        #expect(abs(fall.stiffness - 1218.5) < 0.5 && abs(fall.damping - 69.81) < 0.05, "SPEC 12.1's exit spring")
        #expect(card.liftedFill.opacity == 0)
    }

    @Test func aCutEndsTheSpringsAlreadyInFlight() {
        func moves(_ layer: CALayer) -> [String] { (layer.animationKeys() ?? []).filter { $0.hasPrefix("pli.opacity.") } }
        let card = CardLayer()
        _ = joined(card)
        card.setFades(true)
        card.setLevel(.lifted, spring: Motion.relayout)
        card.setLevel(.rest, spring: Motion.exit)
        #expect(moves(card.liftedFill).count == 2)
        card.setLevel(.lifted)
        for layer in [card.liftedFill, card.activeHairline, card.scrim] + card.plates.values.flatMap({ $0 }) {
            #expect(moves(layer).isEmpty, "a cut leaves no spring playing over the new value")
        }
        #expect(card.liftedFill.opacity == 1)
        card.setLevel(.rest, spring: Motion.exit)
        card.appearance = card.appearance == .day ? .graphite : .day
        for layer in [card.liftedFill, card.activeHairline, card.scrim] + card.plates.values.flatMap({ $0 }) {
            #expect(moves(layer).isEmpty, "nothing animates on an appearance change")
        }
    }

    @Test(arguments: [true, false])
    func theActiveEdgeAndTheHighlightFollowTheTopEdge(_ flipped: Bool) throws {
        let card = CardLayer()
        _ = joined(card, flipped: flipped)
        let width = CardShape.cornerWidth(radius: Metrics.cardRadius)
        let pieces = try #require(card.accent.sublayers)
        #expect(pieces.count == 3)
        #expect(pieces[1].frame == CGRect(x: width, y: 0, width: 400 - 2 * width, height: Metrics.activeEdge))
        #expect(pieces[0].frame.minX == 0 && pieces[2].frame.maxX == 400)
        #expect(pieces[0].frame.minY == 0 && pieces[2].frame.minY == 0)
        let left = try #require((pieces[0] as? CAShapeLayer)?.path)
        #expect(abs(left.boundingBoxOfPath.width - width) < 0.01)
        #expect(left.boundingBoxOfPath.height > Metrics.activeEdge, "the edge follows the corner down")
        let light = try #require(card.highlight.sublayers)
        let inset = Metrics.hairline
        #expect(light[1].frame.height == Appearance.graphite.depth.highlight.width)
        #expect(light[1].frame.minY == inset, "the highlight sits inside the hairline")
    }

    /// Drawn by Core Animation: the fill, the edges, the light inside the top and a shadow that falls only down.
    @Test(arguments: Appearance.allCases)
    func aCardDrawsAsTheDepthNotesSay(_ appearance: Appearance) throws {
        let colors = appearance.colors
        let scene = CALayer()
        scene.frame = CGRect(x: 0, y: 0, width: 200, height: 160)
        let card = CardLayer()
        card.appearance = appearance
        scene.addSublayer(card)
        card.frame = CGRect(x: 40, y: 40, width: 120, height: 80)
        let rest = try LayerRender(scene, size: scene.bounds.size, scale: 2, ground: colors.bg.cgColor())
        rest.save("card-rest-\(appearance)")
        #expect(rest[100, 80].steps(from: colors.surface.rgb) <= 1)
        #expect(rest[100, 40.25].steps(from: colors.hairline.rgb) <= 1, "the hairline at the top")
        #expect(rest[40.25, 80].steps(from: colors.hairline.rgb) <= 1, "the hairline at the side")
        let light = appearance.depth.highlight
        #expect(rest[100, 41.25].level > colors.surface.rgb.level, "the highlight under the top hairline")
        #expect(rest[100, 41.25].steps(from: colors.surface.rgb) <= Int((light.alpha * 255).rounded()) + 1)
        #expect(rest[100, 38].level <= colors.bg.rgb.level, "no light outside the card")
        #expect(rest[100, 38].steps(from: colors.bg.rgb) <= 1, "and next to no shade above it")
        #expect(rest[100, 121.5].level < colors.bg.rgb.level, "the shadow falls below")
        #expect(rest[100, 135].steps(from: colors.bg.rgb) <= 1, "and stays inside half the gap")

        scene.addSublayer(card)
        card.isActive = true
        let active = try LayerRender(scene, size: scene.bounds.size, scale: 2, ground: colors.bg.cgColor())
        active.save("card-active-\(appearance)")
        #expect(active[100, 40.25].steps(from: colors.accent.rgb) <= 1, "the accent edge across the top")
        #expect(active[100, 40.75].steps(from: colors.hairlineActive.rgb) <= 1, "half a point deep, then the active hairline")
        #expect(active[100, 119.75].steps(from: colors.hairlineActive.rgb) <= 1, "the active hairline below")

        // Inside a tree that runs bottom up, the edge still crowns the card and the shadow still falls.
        let upright = CALayer()
        upright.isGeometryFlipped = true
        upright.frame = scene.bounds
        scene.addSublayer(upright)
        upright.addSublayer(card)
        card.frame = CGRect(x: 40, y: 40, width: 120, height: 80)
        let turned = try LayerRender(scene, size: scene.bounds.size, scale: 2, ground: colors.bg.cgColor())
        #expect(turned[100, 40.25].steps(from: colors.accent.rgb) <= 1, "the accent edge at the top on screen")
        #expect(turned[100, 121.5].level < colors.bg.rgb.level, "the shadow below on screen")
        #expect(turned[100, 38].level <= colors.bg.rgb.level)
        upright.removeFromSuperlayer()

        scene.addSublayer(card)
        card.frame = CGRect(x: 40, y: 40, width: 120, height: 80)
        card.isActive = false
        card.setLevel(.lifted)
        let lifted = try LayerRender(scene, size: scene.bounds.size, scale: 2, ground: colors.bg.cgColor())
        lifted.save("card-lifted-\(appearance)")
        #expect(lifted[100, 80].steps(from: colors.surfaceLifted.rgb) <= 1)
        #expect(lifted[100, 128].level < rest[100, 128].level, "a lifted card casts farther")
    }
}
