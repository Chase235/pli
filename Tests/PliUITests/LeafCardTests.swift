import AppKit
import PliDesign
import PliState
@testable import PliUI
import Testing

private func layers(_ root: CALayer) -> [CALayer] {
    [root] + (root.sublayers ?? []).flatMap(layers)
}

private func animated(_ root: CALayer) -> [(layer: CALayer, key: String)] {
    layers(root).flatMap { layer in (layer.animationKeys() ?? []).map { (layer, $0) } }
}

/// A frame's layers in a tree that runs top down, as a capture builds them.
@MainActor
private struct Stand {
    let scene = CALayer()
    let root = CALayer()
    let card = CardLayer()
    let leaf: LeafCard

    init(_ appearance: Appearance = .graphite, size: CGSize = CGSize(width: 600, height: 400)) {
        scene.isGeometryFlipped = true
        scene.frame = CGRect(x: 0, y: 0, width: 700, height: 500)
        leaf = LeafCard(root: root, card: card)
        root.addSublayer(card)
        scene.addSublayer(root)
        root.frame = CGRect(origin: CGPoint(x: 50, y: 50), size: size)
        card.frame = CGRect(origin: .zero, size: size)
        leaf.appearance = appearance
        leaf.place(
            strip: CGRect(x: 20, y: 0, width: size.width - 40, height: Metrics.strip),
            grid: CGRect(x: 20, y: Metrics.strip, width: size.width - 40, height: size.height - Metrics.strip - 20))
        card.layoutIfNeeded()
    }
}

@MainActor @Suite struct LeafCardTests {
    @Test func theTerminalAndTheStripSitInTheFadedContentAndTheMarkAboveTheScrim() {
        let stand = Stand()
        let card = stand.card
        #expect(stand.leaf.surface.superlayer === card.content)
        #expect(stand.leaf.strip.nameLayer.superlayer === card.content)
        #expect(stand.leaf.strip.numberLayer.superlayer === card.content)
        #expect(stand.leaf.strip.markLayer.superlayer === card.steadyContent, "a ring that needs the user never fades")
        let order = card.stack.sublayers ?? []
        let scrim = order.firstIndex(of: card.scrim), content = order.firstIndex(of: card.content)
        let steady = order.firstIndex(of: card.steadyContent)
        #expect(content != nil && scrim != nil && steady != nil)
        #expect(content! < scrim! && scrim! < steady!)
        #expect(card.shadowStyle == .slice, "a frame's shadows follow it on the spring")
    }

    @Test func theSurfaceFillsTheGridAndShowsItsLayerUpright() {
        let stand = Stand()
        #expect(stand.leaf.surface.frame == CGRect(x: 20, y: 48, width: 560, height: 332))
        #expect(stand.leaf.surface.isGeometryFlipped, "the renderer's IOSurface turns over in a top-down tree")
    }

    @Test func theStripCentersItsMarkNameAndNumberOnTheMidline() {
        let stand = Stand()
        let strip = stand.leaf.strip
        let mark = strip.markLayer.frame
        #expect(mark.minX == 20)
        #expect(mark.width == Metrics.Mark.diameter && mark.height == Metrics.Mark.diameter)
        #expect(mark.midY == 24, "the strip's midline sits 24 pt below the frame's top edge")
        for text in [strip.nameLayer, strip.numberLayer] {
            #expect(abs(text.frame.midY - 24) <= 1, "text centers on the midline within a point")
        }
        #expect(strip.nameLayer.frame.minX > mark.maxX)
        #expect(strip.numberLayer.frame.maxX == 580, "20 pt from the right edge")
        #expect(strip.numberLayer.alignmentMode == .right)
        #expect(strip.nameLayer.frame.maxX <= strip.numberLayer.frame.minX)
    }

    @Test(arguments: Appearance.allCases)
    func theStripSetsItsTextInSFMonoElevenInTheTextTokens(_ appearance: Appearance) throws {
        let stand = Stand(appearance)
        stand.leaf.strip.name = "atlas / fix-ledger-totals"
        stand.leaf.strip.number = 3
        let name = stand.leaf.strip.nameLayer
        let number = stand.leaf.strip.numberLayer
        #expect(name.string as? String == "atlas / fix-ledger-totals")
        #expect(number.string as? String == "3")
        let font = Fonts.data
        #expect(font.pointSize == Typography.data)
        #expect(font.isFixedPitch)
        for (text, token) in [(name, ColorToken.textDim), (number, .textFaint)] {
            #expect(text.font as? NSFont == font)
            #expect(text.fontSize == Typography.data)
            #expect(text.foregroundColor == appearance.tokens[token])
        }
    }

    @Test func anAppearanceChangeRecolorsTheTextAndEveryPartAtOnce() throws {
        let stand = Stand(.graphite)
        stand.leaf.strip.name = "a"
        stand.leaf.strip.number = 1
        stand.leaf.appearance = .day
        #expect(stand.leaf.strip.nameLayer.foregroundColor == Appearance.day.tokens[.textDim])
        #expect(stand.card.fill.backgroundColor == Appearance.day.tokens[.surface])
        #expect(stand.leaf.strip.markLayer.appearance == .day)
        #expect(animated(stand.root).isEmpty, "nothing animates on an appearance change")
    }

    @Test(arguments: Appearance.allCases)
    func anInactiveFrameFadesItsContentUnderTheScrimAndTheActiveOneDoesNot(_ appearance: Appearance) {
        let stand = Stand(appearance)
        #expect(stand.card.fades)
        #expect(stand.card.scrim.opacity == Float(Motion.inactiveScrim(appearance)))
        stand.leaf.isActive = true
        #expect(stand.card.isActive && !stand.card.fades)
        #expect(stand.card.scrim.opacity == 0)
        #expect(stand.card.accent.opacity == 1)
        stand.leaf.isActive = false
        #expect(stand.card.accent.opacity == 0)
        #expect(animated(stand.root).isEmpty, "the accent and the fade cut on the keystroke")
    }

    @Test func aMarkChangeAfterTheFirstRunsTheMarkTransition() {
        let stand = Stand()
        stand.leaf.strip.mark = .filledDot
        #expect(stand.leaf.strip.markLayer.shape.animationKeys() == nil, "the first mark lands at once")
        stand.leaf.strip.mark = .ring
        #expect(stand.leaf.strip.markLayer.mark == .ring)
        #expect(stand.leaf.strip.markLayer.shape.animationKeys()?.isEmpty == false)
    }

    @Test func aLiftThatCutsTakesTheToneAndTheShadowAtOnceWithoutTheRise() {
        let stand = Stand()
        stand.leaf.setLifted(true, animated: false)
        #expect(stand.leaf.isLifted && stand.card.level == .lifted)
        #expect(stand.card.liftedFill.opacity == 1)
        #expect(stand.card.activeHairline.opacity == 1)
        #expect(stand.card.scrim.opacity == Float(Motion.liftedScrim))
        #expect(stand.root.sublayerTransform.m42 == 0, "Reduce Motion drops the rise")
        #expect(animated(stand.root).isEmpty)
        stand.leaf.setLifted(false, animated: false)
        #expect(stand.card.level == .rest && stand.card.liftedFill.opacity == 0)
        #expect(stand.card.scrim.opacity == Float(Motion.inactiveScrim(.graphite)))
        #expect(animated(stand.root).isEmpty)
    }

    @Test func aLiftRisesTwoPointsUpTheScreenOnTheRelayoutSpring() throws {
        let stand = Stand()
        let before = stand.card.convert(CGPoint.zero, to: stand.scene)
        stand.leaf.setLifted(true, animated: true)
        #expect(stand.root.sublayerTransform.m42 == -Metrics.liftRise)
        let after = stand.card.convert(CGPoint.zero, to: stand.scene)
        #expect(after.y == before.y - Metrics.liftRise, "up the screen in a tree that runs top down")
        let keys = animated(stand.root)
        let rise = try #require(keys.first { $0.key.hasPrefix("pli.sublayerTransform.translation.y.") })
        let spring = try #require(rise.layer.animation(forKey: rise.key) as? CASpringAnimation)
        let expected = Motion.relayout.animation(keyPath: "x")
        #expect(spring.isAdditive)
        #expect(spring.stiffness == expected.stiffness && spring.damping == expected.damping && spring.mass == expected.mass)
        #expect((spring.fromValue as? NSNumber)?.doubleValue == Double(Metrics.liftRise), "it starts where the layer was, so nothing jumps")
        #expect((spring.toValue as? NSNumber)?.doubleValue == 0)
        let fills = try #require(keys.first { $0.layer === stand.card.liftedFill })
        #expect(fills.key.hasPrefix("pli.opacity."))
        #expect(keys.contains { $0.layer === stand.card.plates[.lifted]?.first })
        #expect(keys.contains { $0.layer === stand.card.plates[.rest]?.first })
        #expect(keys.contains { $0.layer === stand.card.scrim })
    }

    @Test func settlingRidesTheFasterExitSpring() throws {
        let stand = Stand()
        stand.leaf.setLifted(true, animated: true)
        stand.leaf.finishMotion()
        stand.leaf.setLifted(false, animated: true)
        let rise = try #require(animated(stand.root).first { $0.key.hasPrefix("pli.sublayerTransform.translation.y.") })
        let spring = try #require(rise.layer.animation(forKey: rise.key) as? CASpringAnimation)
        let expected = Motion.exit.animation(keyPath: "x")
        #expect(spring.stiffness == expected.stiffness && spring.damping == expected.damping)
        #expect(spring.stiffness > Motion.relayout.animation(keyPath: "x").stiffness, "exits run faster than entrances")
        #expect((spring.fromValue as? NSNumber)?.doubleValue == -Double(Metrics.liftRise))
        #expect(stand.root.sublayerTransform.m42 == 0)
    }

    @Test func aSettleInFlightStartsFromWhatShowsAndKeepsItsVelocity() throws {
        let stand = Stand()
        stand.leaf.setLifted(true, animated: true)
        stand.leaf.setLifted(false, animated: true)
        let rises = animated(stand.root).filter { $0.key.hasPrefix("pli.sublayerTransform.translation.y.") }
        #expect(rises.count == 2, "the rise stays in flight and the settle adds its own, so the two sum")
        #expect(stand.root.sublayerTransform.m42 == 0)
    }

    @Test func liftingWhatIsLiftedAndSettlingWhatIsSettledChangeNothing() {
        let stand = Stand()
        stand.leaf.setLifted(false, animated: true)
        #expect(animated(stand.root).isEmpty)
        stand.leaf.setLifted(true, animated: false)
        stand.leaf.setLifted(true, animated: true)
        #expect(animated(stand.root).isEmpty)
    }

    @Test func everySpringIsFiniteAndRemovesItselfSoNothingRunsOnceItSettles() throws {
        let stand = Stand()
        stand.leaf.setLifted(true, animated: true)
        stand.leaf.setLifted(false, animated: true)
        let found = animated(stand.root)
        #expect(!found.isEmpty)
        for (layer, key) in found {
            let animation = try #require(layer.animation(forKey: key))
            #expect(animation.isRemovedOnCompletion, "it goes when it settles")
            #expect(animation.repeatCount == 0 && animation.repeatDuration == 0 && !animation.autoreverses)
            #expect(animation.duration.isFinite && animation.duration <= Motion.relayout.settlingDuration)
            #expect(animation is CASpringAnimation)
        }
    }

    @Test func nothingRasterizesAndEveryShadowComesFromAnImage() {
        let stand = Stand()
        stand.leaf.setLifted(true, animated: true)
        for layer in layers(stand.scene) {
            #expect(!layer.shouldRasterize)
            #expect(layer.shadowPath != nil || layer.shadowOpacity == 0, "no pathless layer shadow")
        }
    }

    @Test func aMoveCarriesEveryLayerOfTheCardOnAdditiveSprings() throws {
        let stand = Stand()
        let snapshot = GeometrySnapshot(stand.root)
        stand.root.frame = CGRect(x: 80, y: 50, width: 300, height: 400)
        stand.card.frame = CGRect(x: 0, y: 0, width: 300, height: 400)
        stand.leaf.place(strip: CGRect(x: 20, y: 0, width: 260, height: 48), grid: CGRect(x: 20, y: 48, width: 260, height: 332))
        stand.card.layoutIfNeeded()
        snapshot.animateChanges(spring: Motion.relayout)
        func deltas(_ layer: CALayer) -> [String: Double] {
            Dictionary(uniqueKeysWithValues: (layer.animationKeys() ?? []).compactMap { key -> (String, Double)? in
                guard let spring = layer.animation(forKey: key) as? CASpringAnimation, spring.isAdditive,
                      let name = spring.keyPath, let from = (spring.fromValue as? NSNumber)?.doubleValue else { return nil }
                #expect((spring.toValue as? NSNumber)?.doubleValue == 0)
                return (name, from)
            })
        }
        #expect(deltas(stand.root)["position.x"] == 120, "the root's center moved from 350 to 230")
        #expect(deltas(stand.card.fill)["bounds.size.width"] == 300)
        #expect(deltas(stand.card.hairline)["bounds.size.width"] == 300)
        #expect(deltas(stand.card.content)["bounds.size.width"] == 300)
        #expect(deltas(stand.leaf.surface)["bounds.size.width"] == 300)
        #expect(deltas(stand.card.plates[.rest]![0])["bounds.size.width"] == 300, "the shadow follows the size")
        let number = deltas(stand.leaf.strip.numberLayer)
        #expect(number["position.x"] == 300)
        #expect(number["bounds.size.width"] == nil, "text moves but is never stretched")
        let name = deltas(stand.leaf.strip.nameLayer)
        #expect(name["bounds.size.width"] == nil)
    }

    @Test func aLayerBornAfterTheSnapshotAppearsWithoutMoving() {
        let stand = Stand()
        let snapshot = GeometrySnapshot(stand.root)
        let born = CALayer()
        stand.leaf.surface.addSublayer(born)
        born.frame = CGRect(x: 0, y: 0, width: 10, height: 10)
        stand.leaf.surface.frame = CGRect(x: 20, y: 48, width: 100, height: 100)
        snapshot.animateChanges(spring: Motion.relayout)
        #expect(born.animationKeys() == nil)
        #expect(stand.leaf.surface.animationKeys()?.isEmpty == false)
    }

    @Test func aMoveThatChangesNothingAddsNothing() {
        let stand = Stand()
        GeometrySnapshot(stand.root).animateChanges(spring: Motion.relayout)
        #expect(animated(stand.root).isEmpty)
    }
}
