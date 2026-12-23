import AppKit
import PliDesign

/// A trackpad gesture runs from the fingers' touch to their lift, then glides as momentum. A wheel has no phase.
enum ScrollPhase: Equatable, Sendable {
    case began, changed, ended, momentum, wheel
}

/// What a sidebar drawer shows. The sidebar owns the drawer's panel, its rise and its pull; the content draws inside
/// the panel and answers for its own rows. Points are in the content's own coordinates, top left origin. Deltas count
/// toward the list's end as positive.
@MainActor
protocol SidebarDrawerContent: AnyObject {
    var layer: CALayer { get }
    func openHeight(width: CGFloat) -> CGFloat
    func layout(width: CGFloat, palette: Appearance, scale: CGFloat)
    func scrollRows(by delta: CGFloat)
    var rowsAtTop: Bool { get }
    func hover(at point: CGPoint?)
    func click(at point: CGPoint)
    func willOpen()
    /// Set by the sidebar: the content calls it when what it shows changes.
    var changed: () -> Void { get set }
    func accessibilityElements(parent: Any, frame: CGRect) -> [NSAccessibilityElement]
}

/// The drawer's pull: how far it has risen and whether it is open, fed by the scroll events the list and the drawer
/// pass on. Fingers raise it past the list's end point for point and lower it from the top of its rows; letting go
/// settles it open or closed by how far it got. Momentum never moves it, so a fling to the end leaves it shut.
@MainActor
final class SidebarDrawerPull {
    /// A wheel has no end to its gesture, so a pull by wheel settles this long after its last notch.
    static let wheelSettle: TimeInterval = 0.25
    /// Letting go settles the drawer at the end the fingers moved it toward once they carried it a third of its height,
    /// or this far for a tall one, so a tall drawer asks no longer a pull than a short one.
    static let longestReach: CGFloat = 96
    /// Past its full height the drawer gives this much of each further point.
    static let stretch: CGFloat = 0.25

    private enum State {
        case closed
        case rising
        case open
        case lowering
    }

    var height: CGFloat = 0 {
        didSet {
            guard height != oldValue, state == .open else { return }
            travel = height
            rise = height
            moved(rise, Motion.relayout)
        }
    }
    private(set) var rise: CGFloat = 0
    private(set) var isOpen = false
    /// Fingers are moving it, from the list or from its rows, and every scroll goes to it until they let go.
    var isPulling: Bool { state == .rising || state == .lowering }
    /// The spring is nil while the fingers move it and set when it settles.
    var moved: (_ rise: CGFloat, _ spring: Spring?) -> Void = { _, _ in }
    var willOpen: () -> Void = {}

    private var state = State.closed
    /// The fingers' own travel since the drawer was closed, before the stretch past full height.
    private var travel: CGFloat = 0
    private let timer: LiftTracker.Timer
    private var cancelSettle: (@MainActor () -> Void)?
    /// The fingers let go of a pull, so the glide after them belongs to it and moves neither the list nor the rows.
    private var glideAfterPull = false
    /// Whether the wheel burst under way began at the edge the drawer moves from; nil between bursts. A free-spinning
    /// wheel that only reaches the edge must not move it.
    private var burstFromEdge: Bool?
    private var cancelBurst: (@MainActor () -> Void)?

    init(timer: @escaping LiftTracker.Timer = LiftTracker.dispatchTimer) {
        self.timer = timer
    }

    /// A scroll the list could not take, or could. Returns whether the drawer took it.
    func fromList(_ delta: CGFloat, phase: ScrollPhase, listAtEnd: Bool) -> Bool {
        if takesGlide(phase) { return true }
        let fresh = phase != .wheel || wheelBurst(fromEdge: listAtEnd)
        switch state {
        case .rising, .lowering:
            return follow(delta, phase: phase)
        case .closed:
            guard Self.isFingers(phase), fresh, listAtEnd, delta > 0, height > 0 else { return false }
            state = .rising
            travel = 0
            willOpen()
            return follow(delta, phase: phase)
        case .open:
            return false
        }
    }

    /// A scroll over the open drawer. Returns whether the pull took it; when it does not, the rows scroll.
    func fromDrawer(_ delta: CGFloat, phase: ScrollPhase, rowsAtTop: Bool) -> Bool {
        if takesGlide(phase) { return true }
        let fresh = phase != .wheel || wheelBurst(fromEdge: rowsAtTop)
        switch state {
        case .rising, .lowering:
            return follow(delta, phase: phase)
        case .open:
            guard Self.isFingers(phase), fresh, rowsAtTop, delta < 0 else { return false }
            state = .lowering
            travel = height
            return follow(delta, phase: phase)
        case .closed:
            return false
        }
    }

    func close() {
        cancelSettle?()
        cancelSettle = nil
        guard state != .closed || rise != 0 else { return }
        state = .closed
        isOpen = false
        travel = 0
        rise = 0
        moved(0, Motion.exit)
    }

    /// Notes a wheel notch and answers whether its burst began at the edge. A burst ends after `wheelSettle` of quiet.
    private func wheelBurst(fromEdge atEdge: Bool) -> Bool {
        let began = burstFromEdge ?? atEdge
        burstFromEdge = began
        cancelBurst?()
        cancelBurst = timer(Self.wheelSettle) { [weak self] in
            self?.burstFromEdge = nil
            self?.cancelBurst = nil
        }
        return began
    }

    private func takesGlide(_ phase: ScrollPhase) -> Bool {
        if phase == .began || phase == .wheel { glideAfterPull = false }
        return phase == .momentum && glideAfterPull
    }

    private static func isFingers(_ phase: ScrollPhase) -> Bool {
        phase == .began || phase == .changed || phase == .wheel
    }

    private func follow(_ delta: CGFloat, phase: ScrollPhase) -> Bool {
        switch phase {
        case .momentum:
            return false
        case .ended:
            settle()
            glideAfterPull = true
            return true
        case .began, .changed, .wheel:
            travel = max(0, travel + delta)
            if travel == 0 {
                cancelSettle?()
                cancelSettle = nil
                state = .closed
                isOpen = false
                rise = 0
                moved(0, nil)
                return true
            }
            rise = travel <= height ? travel : height + (travel - height) * Self.stretch
            moved(rise, nil)
            if phase == .wheel {
                cancelSettle?()
                cancelSettle = timer(Self.wheelSettle) { [weak self] in
                    self?.cancelSettle = nil
                    self?.settle()
                }
            } else {
                cancelSettle?()
                cancelSettle = nil
            }
            return true
        }
    }

    private func settle() {
        cancelSettle?()
        cancelSettle = nil
        let reach = min(height / 3, Self.longestReach)
        if state == .lowering ? rise >= height - reach : rise >= reach {
            state = .open
            isOpen = true
            travel = height
            rise = height
            moved(rise, Motion.relayout)
        } else {
            close()
        }
    }
}

extension ScrollPhase {
    /// A scroll event's delta, toward the list's end as positive and in points for a wheel's notches, with its phase.
    static func reading(_ event: NSEvent) -> (delta: CGFloat, phase: ScrollPhase) {
        let delta = -(event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 10)
        if !event.momentumPhase.isEmpty { return (delta, .momentum) }
        if event.phase.contains(.ended) || event.phase.contains(.cancelled) { return (delta, .ended) }
        if event.phase.contains(.began) || event.phase.contains(.mayBegin) { return (delta, .began) }
        if event.phase.isEmpty { return (delta, .wheel) }
        return (delta, .changed)
    }
}
