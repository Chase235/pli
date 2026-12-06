import AppKit
import PliProtocol
import PliState

/// Bounces the Dock icon once when a session starts to wait for the user while pli is not the active app (SPEC 9.3).
/// Nothing else interrupts: a session that is already waiting, a session that appears, and any change while pli is
/// active make no sound and no bounce. A first bounce is the whole alert, so it never asks again for the same wait.
@MainActor
final class AttentionBell {
    private var marks: [SessionID: Mark]?
    private var observation: Observation?
    private let isAppActive: () -> Bool
    private let bounce: () -> Void

    init(model: SessionsModel, isAppActive: @escaping () -> Bool = { NSApp.isActive }, bounce: @escaping () -> Void = {
        NSApp.requestUserAttention(.informationalRequest)
    }) {
        self.isAppActive = isAppActive
        self.bounce = bounce
        observation = model.observe { [weak self] model in self?.heard(model) }
        heard(model)
    }

    /// The first state heard is the baseline, so a session restored as waiting at launch is not news.
    private func heard(_ model: SessionsModel) {
        let now = Dictionary(model.sessions.map { ($0.id, $0.mark) }) { first, _ in first }
        defer { marks = now }
        guard let before = marks, !isAppActive() else { return }
        if now.contains(where: { id, mark in mark == .ring && before[id].map { $0 != .ring } == true }) { bounce() }
    }
}
