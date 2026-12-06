import Darwin
import PliProtocol
import PliState
import PliTerminal

extension Helper {
    /// Set before the child starts, so the first OSC 7501 probe and the first query are answered.
    func installHandlers() {
        terminal.onWritePTY = { [unowned self] reply in queueReply(reply) }
        terminal.onProgramStatus = { [unowned self] status in received(status) }
        terminal.onTitleChange = { [unowned self] text in
            title = text
            emit(.title(text))
        }
        terminal.onWorkingDirectoryChange = { [unowned self] report in workingDirectoryReported(report) }
        terminal.onBell = { [unowned self] in
            emit(.bell)
            apply(.bell)
        }
        terminal.onDesktopNotification = { [unowned self] note in
            emit(.notification(PliProtocol.DesktopNotification(title: note.title, body: note.body)))
            apply(.notification)
        }
        terminal.onProgressReport = { [unowned self] report in progressReported(report) }
        terminal.onSemanticPrompt = { [unowned self] prompt in
            guard case .promptStart = prompt else { return }
            foregroundChanged(to: .shell, inBand: true)
            apply(.promptStart)
        }
    }

    /// Takes new colors for the terminal's answers. A program that has set mode 2031 hears of a change of scheme, and
    /// only of a change, since an app sends its colors again each time it connects.
    func adopt(_ next: HelperColors) {
        guard next != colors else { return }
        do {
            try next.apply(to: terminal)
        } catch {
            log?.write("the new colors were not applied: \(error)")
            return
        }
        let before = colors.scheme
        colors = next
        if next.scheme != before, terminal.isEnabled(.reportColorScheme) {
            next.scheme.report.withUnsafeBytes { queueReply($0) }
        }
    }

    /// A client that takes output is bounded in ``deliver(_:)`` instead, since an event can fire partway through
    /// the terminal's read, where no snapshot can be taken.
    func emit(_ change: Event.Change) {
        let event = Event(stamp: clock.tick(), change: change)
        for client in clients.values where client.isAttached && !client.isDead {
            client.send(.event(event))
            markDirty(client)
            if !client.receivesOutput { bound(client) }
        }
    }

    func apply(_ input: AgentInput) {
        guard reducer.apply(input, at: .now()) else { return }
        emit(.agent(reducer.state, revision: reducer.revision, since: reducer.since))
    }

    func currentState() -> SessionState {
        SessionState(
            stamp: clock.current, session: spec.session, agent: reducer.state, agentRevision: reducer.revision,
            agentSince: reducer.since, title: title, workingDirectory: workingDirectory, progress: progress, foreground: foreground?.name,
            outputOffset: ring.endOffset, inputAcked: lastInputAcked, size: size)
    }

    private func received(_ status: PliTerminal.ProgramStatus) {
        let state: PliState.ProgramStatus.State = switch status.state {
        case .idle: .idle
        case .working: .working
        case .done: .done
        case .error: .error
        case .clear: .clear
        case .blocked:
            switch status.kind {
            case .permission: .blocked(.permission)
            case .question: .blocked(.question)
            case .auth: .blocked(.auth)
            case nil: .blocked(.unspecified)
            }
        }
        apply(.report(PliState.ProgramStatus(state, id: status.id)))
    }

    private func workingDirectoryReported(_ report: String) {
        if report.isEmpty {
            guard workingDirectory != nil else { return }
            workingDirectory = nil
            emit(.workingDirectory(""))
        } else if let path = WorkingDirectory.path(fromReport: report), path != workingDirectory {
            workingDirectory = path
            emit(.workingDirectory(path))
        }
    }

    private func progressReported(_ report: PliTerminal.ProgressReport) {
        let percent = report.percent.map { UInt8(clamping: $0) }
        let next: PliProtocol.ProgressReport? = switch report.state {
        case .remove: nil
        case .set: PliProtocol.ProgressReport(state: .normal, percent: percent)
        case .error: PliProtocol.ProgressReport(state: .error, percent: percent)
        case .indeterminate: PliProtocol.ProgressReport(state: .indeterminate, percent: nil)
        case .pause: PliProtocol.ProgressReport(state: .paused, percent: percent)
        }
        guard next != progress else { return }
        progress = next
        emit(.progress(next))
    }

    /// Output prompts a probe at most once per interval, compared by timestamp. A probe due inside the interval
    /// is owed, and the next wakeup past it pays it.
    func noteOutput(now: UInt64) {
        if now &- lastProbe >= Self.nanoseconds(options.foregroundInterval) {
            probeForeground(now: now)
        } else {
            probeOwed = true
        }
    }

    func probeForeground(now: UInt64) {
        lastProbe = now
        probeOwed = false
        guard childAlive, var reader = probe, let found = reader.read() else { return }
        probe = reader
        foregroundChanged(to: found, inBand: false)
    }

    /// A program in front is watched for its exit, so the shell's return is seen when it happens, not at the
    /// next output. A program that leaves the front has exited for the reducer, after the new sample. A process
    /// event can come before the program's last output is read, so that output is read first. A prompt start
    /// arrives in the stream at its place and reads nothing more.
    func foregroundChanged(to found: Foreground, inBand: Bool) {
        let before = foreground
        guard found != before else { return }
        foreground = found
        if found.name != before?.name {
            emit(.foreground(found.name))
        }
        let isProgram = found.pid != nil
        if before == nil || isProgram != (before?.pid != nil) {
            apply(.foreground(isProgram ? .program : .shell))
        }
        if before?.pid != nil {
            if !inBand { drainPTY() }
            apply(.programExit)
        }
        watch(found.pid)
    }

    func watch(_ pid: pid_t?) {
        let target = pid == childPID ? nil : pid
        guard target != watchedPID else { return }
        if let old = watchedPID { queue.unwatchProcess(old) }
        if let target { queue.watchProcess(target, notes: UInt32(NOTE_EXIT)) }
        watchedPID = target
    }

    /// The kernel's exit status stands in when the child was reaped elsewhere, as a parent that ignores SIGCHLD
    /// would cause.
    func childExited(kernelStatus: Int32) {
        var status: Int32 = 0
        var result: pid_t
        repeat { result = waitpid(childPID, &status, 0) } while result < 0 && errno == EINTR
        if result != childPID { status = kernelStatus }
        childAlive = false
        drainPTY()
        let exit: ProcessExit = status & 0x7F == 0 ? .code((status >> 8) & 0xFF) : .signal(status & 0x7F)
        exitStatus = exit
        watch(nil)
        if foreground?.name != nil {
            emit(.foreground(nil))
        }
        foreground = .shell
        clearInput()
        apply(.exit(exit))
        log?.write("the child exited: \(exit)")
        if closing {
            finish()
        }
    }
}
