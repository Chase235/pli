import AppKit
import PliDesign
import PliState
@testable import PliUI
import Testing

/// The New Frame list over a canvas in each palette, for review. It writes `captures/out/new-frame-<palette>-<state>.png`.
@MainActor @Suite struct NewFramePickerCaptureTests {
    private let window = CGSize(width: 1800, height: 1131)
    private let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "captures/out", directoryHint: .isDirectory)

    @Test(arguments: [Appearance.graphite, .day])
    func theListDrawsWithAndWithoutFavorites(_ appearance: Appearance) throws {
        let home = "/Users/owner"
        let favorites = ["Desktop/atelier", "src/core-app", "src/bedford", "src/pli"].map {
            Favorite(worktree: "\(home)/\($0)", repository: "\(home)/\($0)")
        }
        let here = SessionPlace(worktree: "\(home)/src/core-app/.claude/worktrees/email-settings", repository: "\(home)/src/core-app")
        let capture = try CanvasCapture(pointSize: 13, scale: 2, appearance: appearance)
        let leaves = (0..<3).map { CaptureLeaf(name: "leaf \($0 + 1)", mark: .filledDot, content: "\u{1b}[?25lleaf\($0 + 1)$ ") }
        let scene = try capture.render(window: window, leaves: leaves, sidebar: .frames)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let states: [(String, NewFramePickerContent)] = [
            ("favorites", NewFramePickerContent(kind: .shell, favorites: favorites, active: here, home: home)),
            ("empty", NewFramePickerContent(kind: .claude, favorites: [], active: nil, home: home)),
        ]
        for (name, content) in states {
            let image = try capture.renderPalette(
                over: scene, window: window, entries: content.entries, query: "", header: content.header, hint: content.hint,
                empty: "")
            #expect(image.width == 3600)
            #expect(SidebarCapture.write(image, to: folder.appending(path: "new-frame-\(appearance)-\(name).png")))
        }
    }
}
