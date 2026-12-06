import AppKit
import PliDesign
import PliProtocol
import PliState

/// Keeps every state mark on screen in step with its session (SPEC 9.2). The helper's agent-state events reach the
/// session manager, which publishes each session's mark through the ``SessionsModel``; this follows that model and
/// moves each bound ``MarkLayer`` on the 150 ms mark transition, so the strip of a frame and the row of the sidebar
/// show one state at one time. A layer follows its palette too. Layers are held weakly, so a view that goes away
/// leaves nothing behind, and nothing runs while no state changes.
@MainActor
public final class SessionMarks {
    private final class Weak {
        weak var layer: MarkLayer?
        init(_ layer: MarkLayer) { self.layer = layer }
    }

    private let model: SessionsModel
    private let appearance: AppearanceModel
    private let animates: () -> Bool
    private var bound: [SessionID: [Weak]] = [:]
    private var observations: [Observation] = []

    /// `animates` answers whether a change may animate, and is false under Reduce Motion.
    public init(
        model: SessionsModel, appearance: AppearanceModel,
        animates: @escaping () -> Bool = { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    ) {
        self.model = model
        self.appearance = appearance
        self.animates = animates
        observations = [
            model.observe { [weak self] _ in self?.sync() },
            appearance.observe { [weak self] palette in
                guard let self else { return }
                for layer in layers { layer.appearance = palette }
            },
        ]
    }

    /// A mark for this session in its current state and palette, kept current from now on.
    public func layer(for id: SessionID) -> MarkLayer {
        let layer = MarkLayer(mark: model[id]?.mark ?? .smallDimDot)
        layer.appearance = appearance.appearance
        bind(layer, to: id)
        return layer
    }

    /// Follows `id` with a layer the caller made, from its next change on.
    public func bind(_ layer: MarkLayer, to id: SessionID) {
        bound[id, default: []].append(Weak(layer))
        if let mark = model[id]?.mark { layer.setMark(mark, animated: false) }
    }

    /// How many layers follow sessions now.
    var count: Int { bound.values.reduce(0) { $0 + $1.count } }

    private var layers: [MarkLayer] { bound.values.flatMap { $0.compactMap(\.layer) } }

    private func sync() {
        let animated = animates()
        for id in Array(bound.keys) {
            bound[id]?.removeAll { $0.layer == nil }
            guard let entries = bound[id], !entries.isEmpty else {
                bound[id] = nil
                continue
            }
            guard let mark = model[id]?.mark else { continue }
            for entry in entries { entry.layer?.setMark(mark, animated: animated) }
        }
    }
}
