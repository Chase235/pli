import AppKit

/// What `pli --smoke <folder> --launch --quit-confirm` does to the real app (SPEC 16.3): Cmd-Q goes in as a key event
/// through the app's own event loop and the menu, the card shows for the rest while the run measures it, Escape
/// closes it, and a last Cmd-Q or Return ends pli. It runs on synthetic sessions only and reports what it saw.
@MainActor
final class QuitProbe {
    struct Window {
        var window: () -> NSWindow?
        var isShowing: () -> Bool
        var isAsking: () -> Bool
    }

    private unowned let smoke: SmokeRun
    private let subject: Window
    private var askedAt = ContinuousClock.now

    init(smoke: SmokeRun, window subject: Window) {
        self.smoke = smoke
        self.subject = subject
    }

    /// Cmd-Q as the keyboard sends it, which the menu's key equivalent answers.
    func ask() {
        askedAt = .now
        post(character: "q", code: 12, flags: [.command])
        poll(until: { [self] in subject.isShowing() }, within: .seconds(2)) { [self] shown in
            let wait = ContinuousClock.now - askedAt
            smoke.note("Cmd-Q went in as a key event: the card \(shown ? "showed" : "did not show") \(SmokeRun.milliseconds(wait)) later, and the app is waiting on the answer: \(subject.isAsking())")
            if !shown { smoke.finish(1, "Cmd-Q did not show the card") }
        }
    }

    /// After the rest: the card's state, Escape, the Dock's own way of asking, and then the plan's ending.
    func finish(ending: SmokeRun.QuitEnding) {
        note("while it showed")
        let escapeAt = ContinuousClock.now
        post(character: "\u{1b}", code: 53)
        poll(until: { [self] in !subject.isShowing() }, within: .seconds(2)) { [self] gone in
            smoke.note("Escape went in as a key event: the card \(gone ? "was gone" : "was still up") \(SmokeRun.milliseconds(ContinuousClock.now - escapeAt)) later, and the app is waiting: \(subject.isAsking())")
            guard gone else { return smoke.finish(1, "Escape did not close the card") }
            note("after Escape")
            smoke.note("the keys went back to \(subject.window()?.firstResponder.map { String(describing: type(of: $0)) } ?? "nothing")")
            askAsTheDockDoes(then: ending)
        }
    }

    /// The Dock's Quit is the quit Apple event with no reason, which AppKit hands the delegate as a terminate.
    private func askAsTheDockDoes(then ending: SmokeRun.QuitEnding) {
        let sentAt = ContinuousClock.now
        send(reason: nil)
        poll(until: { [self] in subject.isShowing() }, within: .seconds(2)) { [self] shown in
            smoke.note("the quit Apple event with no reason, as the Dock sends it: the card \(shown ? "showed" : "did not show") \(SmokeRun.milliseconds(ContinuousClock.now - sentAt)) later")
            guard shown else { return smoke.finish(1, "the Dock's quit did not show the card") }
            post(character: "\u{1b}", code: 53)
            poll(until: { [self] in !subject.isShowing() }, within: .seconds(2)) { [self] gone in
                guard gone else { return smoke.finish(1, "Escape did not close the Dock's card") }
                smoke.note("Escape closed that card too")
                end(ending)
            }
        }
    }

    private func end(_ ending: SmokeRun.QuitEnding) {
        smoke.quitExpected = true
        switch ending {
        case .logOut:
            smoke.note("the quit Apple event with a log out as its reason goes in, and no card should show")
            send(reason: "rlgo")
        case .secondCmdQ, .returnKey:
            post(character: "q", code: 12, flags: [.command])
            poll(until: { [self] in subject.isShowing() }, within: .seconds(2)) { [self, smoke] shown in
                guard shown else { return smoke.finish(1, "the last Cmd-Q did not show the card") }
                smoke.note("the card showed again; \(ending == .returnKey ? "Return" : "a second Cmd-Q") goes in as a key event")
                if ending == .returnKey { post(character: "\r", code: 36) } else { post(character: "q", code: 12, flags: [.command]) }
            }
        }
        let smoke = self.smoke
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            MainActor.assumeIsolated { smoke.finish(1, "pli was still running 3 s after the quit was chosen") }
        }
    }

    private func send(reason: String?) {
        let target = NSAppleEventDescriptor(processIdentifier: getpid())
        let event = NSAppleEventDescriptor(
            eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEQuitApplication), targetDescriptor: target,
            returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        if let reason {
            let code = reason.utf8.reduce(OSType(0)) { ($0 << 8) | OSType($1) }
            event.setParam(NSAppleEventDescriptor(enumCode: code), forKeyword: AEKeyword(kAEQuitReason))
        }
        do {
            _ = try event.sendEvent(options: [.neverInteract, .noReply], timeout: 1)
        } catch {
            smoke.finish(1, "the quit Apple event could not be sent: \(error)")
        }
    }

    /// Reported as pli ends, once AppKit has taken the answer.
    func ended() {
        smoke.note("pli ended on the answer it was given")
    }

    private func note(_ moment: String) {
        guard let layer = subject.window()?.contentView?.layer else { return }
        var count = 0, animating = 0, filtered = 0, rasterized = 0
        func walk(_ layer: CALayer) {
            count += 1
            if layer.animationKeys()?.isEmpty == false { animating += 1 }
            if layer.backgroundFilters?.isEmpty == false || layer.filters?.isEmpty == false { filtered += 1 }
            if layer.shouldRasterize { rasterized += 1 }
            for child in layer.sublayers ?? [] { walk(child) }
        }
        walk(layer)
        smoke.note("\(moment): \(count) layers in the window, \(animating) with an animation, \(filtered) with a filter, \(rasterized) rasterized")
    }

    private func post(character: String, code: UInt16, flags: NSEvent.ModifierFlags = []) {
        guard let window = subject.window(),
              let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: character, charactersIgnoringModifiers: character,
                isARepeat: false, keyCode: code)
        else { return smoke.finish(1, "no key event could be made") }
        NSApp.postEvent(event, atStart: false)
    }

    private func poll(until condition: @escaping @MainActor () -> Bool, within limit: Duration, then body: @escaping @MainActor (Bool) -> Void) {
        let start = ContinuousClock.now
        func check() {
            if condition() { return body(true) }
            if ContinuousClock.now - start > limit { return body(false) }
            DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(5)) { MainActor.assumeIsolated { check() } }
        }
        check()
    }
}
