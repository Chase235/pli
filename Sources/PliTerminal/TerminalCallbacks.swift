import GhosttyVt

// libghostty-vt calls these synchronously inside vt_write, resize, reset and paste. All but
// renderHold only copy data into the terminal's queues, and their handlers run once the C call
// has returned.
enum TerminalCallbacks {
    static func terminal(_ userdata: UnsafeMutableRawPointer?) -> Terminal? {
        guard let userdata else { return nil }
        return Unmanaged<Terminal>.fromOpaque(userdata).takeUnretainedValue()
    }

    static let writePTY: GhosttyTerminalWritePtyFn = { _, userdata, data, length in
        guard let data, length > 0 else { return }
        terminal(userdata)?.receive(output: UnsafeBufferPointer(start: data, count: length))
    }

    // Until a resize gives the cell size, no report is better than one that says 0 pixels.
    static let size: GhosttyTerminalSizeFn = { _, userdata, out in
        guard let terminal = terminal(userdata), let out,
              terminal.cellWidthPixels > 0, terminal.cellHeightPixels > 0
        else { return false }
        out.pointee = GhosttySizeReportSize(
            rows: UInt16(clamping: terminal.rows),
            columns: UInt16(clamping: terminal.columns),
            cell_width: UInt32(clamping: terminal.cellWidthPixels),
            cell_height: UInt32(clamping: terminal.cellHeightPixels))
        return true
    }

    static let colorScheme: GhosttyTerminalColorSchemeFn = { _, userdata, out in
        guard let scheme = terminal(userdata)?.colorScheme, let out else { return false }
        out.pointee = scheme.ghostty
        return true
    }

    static let bell: GhosttyTerminalBellFn = { _, userdata in
        terminal(userdata)?.enqueue(.bell)
    }

    // The value is read here, while the stream stands where the change happened.
    static let titleChanged: GhosttyTerminalTitleChangedFn = { _, userdata in
        guard let terminal = terminal(userdata) else { return }
        terminal.enqueue(.title(terminal.title))
    }

    static let pwdChanged: GhosttyTerminalPwdChangedFn = { _, userdata in
        guard let terminal = terminal(userdata) else { return }
        terminal.enqueue(.workingDirectory(terminal.workingDirectory))
    }

    static let reset: GhosttyTerminalResetFn = { _, userdata in
        terminal(userdata)?.enqueueResetTitleAndDirectory()
    }

    static let desktopNotification: GhosttyTerminalDesktopNotificationFn = { _, userdata, notification in
        guard let notification else { return }
        terminal(userdata)?.enqueue(.desktopNotification(DesktopNotification(
            title: notification.pointee.title.string,
            body: notification.pointee.body.string)))
    }

    static let progressReport: GhosttyTerminalProgressReportFn = { _, userdata, report in
        guard let report, let value = ProgressReport(report.pointee) else { return }
        terminal(userdata)?.enqueue(.progressReport(value))
    }

    static let programStatus: GhosttyTerminalProgramStatusFn = { _, userdata, report in
        guard let report, let value = ProgramStatus(report.pointee) else { return }
        terminal(userdata)?.enqueue(.programStatus(value))
    }

    static let semanticPrompt: GhosttyTerminalSemanticPromptFn = { _, userdata, event in
        guard let event, let value = SemanticPrompt(event.pointee) else { return }
        terminal(userdata)?.enqueue(.semanticPrompt(value))
    }

    // The one handler called in place: a hold must be seen before the bytes it holds.
    static let renderHold: GhosttyTerminalRenderHoldFn = { _, userdata, held in
        terminal(userdata)?.onRenderHold?(held)
    }
}
