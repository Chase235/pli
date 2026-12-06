import AppKit

/// Keeps an overlay's card first responder while it shows. A relayout of the canvas may hand the keys back to a
/// frame, so the card takes them again one turn later.
@MainActor
final class KeyHold {
    private weak var window: NSWindow?
    private weak var card: NSView?
    private var watch: NSKeyValueObservation?

    /// Makes `card` first responder in `window` and watches for anything else becoming it.
    func hold(_ card: NSView, in window: NSWindow) {
        self.window = window
        self.card = card
        window.makeFirstResponder(card)
        watch = window.observe(\.firstResponder, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.reclaim() } }
        }
    }

    /// Stops watching and gives the keys up, if the card still holds them.
    func release() {
        watch = nil
        if let card, window?.firstResponder === card { window?.makeFirstResponder(nil) }
        card = nil
    }

    private func reclaim() {
        guard watch != nil, let card, let window, window.firstResponder !== card else { return }
        window.makeFirstResponder(card)
    }
}
