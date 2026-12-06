import AppKit
import PliProtocol
import PliRender
import PliTerminal
@testable import PliUI
import Testing

/// SPEC 8.3 and 16.3: a refresh that draws several leaves on the GPU does not block the main thread once per leaf. It
/// commits every leaf's work, then waits for the work to be scheduled, and does both before its layer changes commit.
@MainActor @Suite struct FrameDriverSchedulingTests {
    @MainActor
    private final class Crowd {
        let driver: FrameDriver
        let window: NSWindow
        let surface = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        let ids: [SessionID]
        private(set) var hosts: [SessionID: CALayer] = [:]
        private var terminals: [SessionID: Terminal] = [:]

        init(count: Int) throws {
            _ = NSApplication.shared
            driver = FrameDriver(renderer: try Renderer())
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            surface.wantsLayer = true
            window.contentView?.addSubview(surface)
            ids = (0..<count).map { _ in SessionID() }
            let metrics = try CellMetrics(pointSize: 13, scale: 2)
            for id in ids {
                let host = CALayer()
                host.frame = surface.bounds
                surface.layer?.addSublayer(host)
                hosts[id] = host
                let terminal = try Terminal(columns: 40, rows: 20, scrollbackLimitBytes: 0)
                terminal.write("\u{1b}[?25l" + (1 ... 20).map { "line \($0)" }.joined(separator: "\r\n"))
                terminals[id] = terminal
            }
            driver.terminal = { [weak self] id in self?.terminals[id] }
            driver.start(on: surface)
            for id in ids {
                try driver.show(
                    id, in: hosts[id]!, width: 40 * metrics.width, height: 20 * metrics.height, pointSize: 13, scale: 2,
                    active: true)
            }
        }

        func close() {
            driver.stop()
            window.close()
        }
    }

    @Test func aRefreshCommitsEveryLeafBeforeItWaitsOnAnyAndLeavesNothingPending() throws {
        let crowd = try Crowd(count: 3)
        defer { crowd.close() }
        var committedBefore: [[Bool]] = []
        var order: [SessionID] = []
        crowd.driver.onPresent = { id in
            committedBefore.append(order.map { crowd.driver.isAwaitingScheduling($0) })
            order.append(id)
        }
        let due = crowd.driver.refresh()
        #expect(due.count == 3)
        #expect(order.count == 3)
        for (index, earlier) in committedBefore.enumerated() {
            #expect(earlier.count == index)
            #expect(earlier.allSatisfy { $0 }, "a leaf was waited on before the next one drew")
        }
        for id in crowd.ids {
            #expect(!crowd.driver.isAwaitingScheduling(id))
            #expect(crowd.hosts[id]?.sublayers?.first?.contents != nil)
        }
        #expect(crowd.driver.frames.gpu == 3)
    }
}
