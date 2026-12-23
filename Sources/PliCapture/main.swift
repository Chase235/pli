import AppKit
import PliDesign
import PliState
import PliUI

let arguments = CommandLine.arguments
guard arguments.count == 2 || arguments.count == 3 && ["palette", "settings", "splash", "ten-frames", "canvas-refill", "sidebar-states", "shell-frames", "wordmark-plate", "quit-confirm", "frame-rename", "spiral-cascade", "usage-gauges", "usage-card", "setup-panel", "logo", "model-pill"].contains(arguments[2]),
      arguments[1].hasPrefix("/")
else {
    FileHandle.standardError.write(Data("usage: pli-capture <absolute folder> [palette|settings|splash|ten-frames|canvas-refill|sidebar-states|shell-frames|wordmark-plate|quit-confirm|frame-rename|spiral-cascade|usage-gauges|usage-card|setup-panel|logo|model-pill]\n".utf8))
    exit(2)
}
let folder = URL(fileURLWithPath: arguments[1], isDirectory: true)
if arguments.count == 3 && arguments[2] == "logo" {
    for file in LogoSVG.files {
        let url = folder.appending(path: file.path)
        try LogoSVG.document(fill: file.fill).write(to: url, atomically: true, encoding: .utf8)
        print(url.path)
    }
    exit(0)
}
let paletteOnly = arguments.count == 3 && arguments[2] == "palette"
let settingsOnly = arguments.count == 3 && arguments[2] == "settings"
let tenFramesOnly = arguments.count == 3 && arguments[2] == "ten-frames"
let canvasRefillOnly = arguments.count == 3 && arguments[2] == "canvas-refill"
let sidebarStatesOnly = arguments.count == 3 && arguments[2] == "sidebar-states"
let splashOnly = arguments.count == 3 && arguments[2] == "splash"
let shellFramesOnly = arguments.count == 3 && arguments[2] == "shell-frames"
let wordmarkPlateOnly = arguments.count == 3 && arguments[2] == "wordmark-plate"
let quitConfirmOnly = arguments.count == 3 && arguments[2] == "quit-confirm"
let frameRenameOnly = arguments.count == 3 && arguments[2] == "frame-rename"
let spiralCascadeOnly = arguments.count == 3 && arguments[2] == "spiral-cascade"
let usageGaugesOnly = arguments.count == 3 && arguments[2] == "usage-gauges"
let usageCardOnly = arguments.count == 3 && arguments[2] == "usage-card"
let setupPanelOnly = arguments.count == 3 && arguments[2] == "setup-panel"
let modelPillOnly = arguments.count == 3 && arguments[2] == "model-pill"

let shell = "\u{1b}[32m~/src/harbor\u{1b}[0m \u{1b}[2mcache-eviction\u{1b}[0m\r\n$ swift test\r\n"
    + "Building for debugging...\r\n[42/42] Linking HarborPackageTests\r\n\u{1b}[1mTest Suite 'All tests' passed.\u{1b}[0m\r\n"
    + "\u{1b}[2m    Executed 128 tests, with 0 failures in 2.413 s\u{1b}[0m\r\n$ "
let agent = "\u{1b}[?25l\u{1b}[1;34m\u{1b}[0m \u{1b}[1m* Claude Code\u{1b}[0m\r\n\r\n"
    + "> Fix the rounding in the ledger totals\r\n\r\n"
    + "  \u{1b}[2mRead Sources/Ledger/Totals.swift\u{1b}[0m\r\n  \u{1b}[2mUpdate Sources/Ledger/Totals.swift\u{1b}[0m\r\n"
    + "  \u{1b}[31m- let total = items.reduce(0, +)\u{1b}[0m\r\n"
    + "  \u{1b}[32m+ let total = items.reduce(Decimal.zero) { $0 + $1.amount }\u{1b}[0m\r\n\r\n"
    + "* Working (12s, esc to interrupt)"
let prompt = "\u{1b}[?25l  \u{1b}[2mUpdate Sources/Pricing/Tiers.swift\u{1b}[0m\r\n\r\n"
    + "Do you want to make this edit to Tiers.swift?\r\n> 1. Yes\r\n"
    + "  \u{1b}[2m2. Yes, and don't ask again this session\u{1b}[0m\r\n"
    + "  \u{1b}[2m3. No, and tell Claude what to do differently\u{1b}[0m"
let catalog = [
    CaptureLeaf(name: "atlas / fix-ledger-totals", mark: .filledDot, content: agent),
    CaptureLeaf(name: "atlas / pricing-v2", mark: .ring, content: prompt),
    CaptureLeaf(name: "harbor / cache-eviction", mark: .smallDimDot, content: shell),
    CaptureLeaf(name: "atlas / onboarding-flow", mark: .dash, content: "$ exit\r\n"),
]
/// Ten synthetic frames named as the sidebar's synthetic sessions are. The fourth shows a ring, so a frame that needs
/// the owner reads the same in a miniature as in a frame.
let tenCatalog: [CaptureLeaf] = [
    (agent, "atlas / fix-ledger-totals", Mark.filledDot), (prompt, "atlas / pricing-v2", .ring),
    (shell, "harbor / cache-eviction", .smallDimDot), (prompt, "atlas / onboarding-flow", .ring),
    (shell, "harbor / lint-pass", .smallDimDot), (agent, "atlas / release-notes", .filledDot),
    (shell, "harbor / search-index", .smallDimDot), (agent, "atlas / auth-refactor", .filledDot),
    (shell, "harbor / docs-sweep", .smallDimDot), ("$ exit\r\n", "atlas / rate-limits", .dash),
].map { CaptureLeaf(name: $0.1, mark: $0.2, content: $0.0) }
let geometries: [(name: String, window: CGSize, scale: CGFloat)] = [
    ("14in", CGSize(width: 1800, height: 1131), 2),
    ("odyssey", CGSize(width: 2560, height: 1440), 1),
]

@MainActor
func write(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
    else { throw CaptureError.noContext }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw CaptureError.noContext }
}

/// The palette open over the three-frame canvas, empty and on a query, in each palette.
let paletteFrames = [("pli", "ui-commands"), ("atlas", "main"), ("atlas", "fix-invoice-totals"), ("harbor", "release")]
let paletteQueries = [("open", ""), ("query", "new")]

@MainActor
func runPalette() throws {
    let geometry = geometries[0]
    for appearance in Appearance.allCases {
        let capture = try CanvasCapture(pointSize: 13, scale: geometry.scale, appearance: appearance)
        let scene = try capture.render(window: geometry.window, leaves: Array(catalog.prefix(3)), sidebar: .frames)
        let entries = CanvasCapture.sampleEntries(frames: paletteFrames)
        for (name, query) in paletteQueries {
            let image = try capture.renderPalette(over: scene, window: geometry.window, entries: entries, query: query)
            let url = folder.appending(path: "palette-\(name)-\(appearance).png")
            try write(image, to: url)
            print(url.path)
        }
    }
}

/// Settings open in each palette with Field and Moon chosen, a hovered tile and an off-default text size, and the
/// wordmark hovered with settings closed. Each scene reports whether the renderer drew the scrim's blur itself.
@MainActor
func runSettings() throws {
    let geometry = geometries[0]
    for appearance in Appearance.allCases {
        let capture = try CanvasCapture(pointSize: 13, scale: geometry.scale, appearance: appearance)
        let leaves = Array(catalog.prefix(3))
        let scene = try capture.render(window: geometry.window, leaves: leaves, sidebar: .frames)
        var field = SettingsScene()
        field.focusIcon = true
        var moon = SettingsScene()
        moon.icon = .moon
        moon.pointSize = 15
        moon.framesShowingText = 2
        moon.option = .left
        var hover = SettingsScene()
        hover.hoveredIcon = .petals
        for (name, state) in [("field", field), ("moon", moon), ("hover", hover)] {
            let result = try capture.renderSettings(over: scene, window: geometry.window, state: state)
            let url = folder.appending(path: "settings-\(name)-\(appearance).png")
            try write(result.image, to: url)
            print("\(url.path) blur drawn by the renderer: \(result.blurDrawn)")
        }
        let hovered = try capture.render(window: geometry.window, leaves: leaves, sidebar: .frames, wordmarkHovered: true)
        let url = folder.appending(path: "wordmark-hover-\(appearance).png")
        try write(hovered.image, to: url)
        print(url.path)
    }
}

/// The usage card (SPEC 11.14) over the three-frame canvas: each tab in each room's own palette, a reading running
/// ahead, a refused reading, a login with no stats, and Done focused, on synthetic readings and stats.
@MainActor
func runUsageCard() throws {
    let scenes: [(String, UsageCardScene)] = [
        ("personal-usage", UsageCardScene(room: .personal, reading: .personal)),
        ("personal-stats", UsageCardScene(room: .personal, tab: 1, reading: .personal)),
        ("personal-models", UsageCardScene(room: .personal, tab: 2, reading: .personal)),
        ("personal-ahead", UsageCardScene(room: .personal, reading: .ahead)),
        ("personal-refused", UsageCardScene(room: .personal, reading: .refused)),
        ("work-usage", UsageCardScene(room: .work, reading: .work, focusDone: true)),
        ("work-stats", UsageCardScene(room: .work, tab: 1, reading: .work)),
        ("work-models", UsageCardScene(room: .work, tab: 2, reading: .work)),
        ("work-no-stats", UsageCardScene(room: .work, tab: 1, reading: .work, hasStats: false)),
    ]
    for geometry in geometries {
        for (name, scene) in scenes {
            let appearance: Appearance = scene.room == .work ? .day : .graphite
            let capture = try CanvasCapture(pointSize: 13, scale: geometry.scale, appearance: appearance)
            let ground = try capture.render(window: geometry.window, leaves: Array(catalog.prefix(3)), sidebar: scene.room == .work ? .work : .frames)
            let result = try capture.renderUsageCard(over: ground, window: geometry.window, card: scene)
            let url = folder.appending(path: "usage-\(name)-\(geometry.name)-\(appearance).png")
            try write(result.image, to: url)
            print(url.path)
        }
    }
}

/// The quit confirmation over the three-frame canvas in each palette, on both displays: focus on Quit as it opens, focus
/// on Cancel as after a Tab, and a crop of the card alone at its own scale for reading its type and edges.
@MainActor
func runQuitConfirm() throws {
    for geometry in geometries {
        for appearance in Appearance.allCases {
            let capture = try CanvasCapture(pointSize: 13, scale: geometry.scale, appearance: appearance)
            let scene = try capture.render(window: geometry.window, leaves: Array(catalog.prefix(3)), sidebar: .frames)
            var cancel = QuitScene()
            cancel.cancelFocused = true
            for (name, state) in [("quit-focus", QuitScene()), ("cancel-focus", cancel)] {
                let result = try capture.renderQuitConfirm(over: scene, window: geometry.window, state: state)
                let url = folder.appending(path: "quit-confirm-\(name)-\(geometry.name)-\(appearance).png")
                try write(result.image, to: url)
                print("\(url.path) blur drawn by the renderer: \(result.blurDrawn)")
                if name == "quit-focus" {
                    let card = QuitCardSize.rect(in: geometry.window, scale: geometry.scale, margin: 40)
                    if let crop = result.image.cropping(to: card) {
                        let cropURL = folder.appending(path: "quit-confirm-card-\(geometry.name)-\(appearance).png")
                        try write(crop, to: cropURL)
                        print(cropURL.path)
                    }
                }
            }
        }
    }
}

/// The card's rectangle in a capture's pixels, with a margin of points around it.
enum QuitCardSize {
    @MainActor
    static func rect(in window: CGSize, scale: CGFloat, margin: CGFloat) -> CGRect {
        let size = QuitScene.cardSize
        let origin = CGPoint(x: ((window.width - size.width) / 2).rounded(), y: ((window.height - size.height) / 2).rounded())
        return CGRect(
            x: (origin.x - margin) * scale, y: (origin.y - margin) * scale, width: (size.width + 2 * margin) * scale,
            height: (size.height + 2 * margin) * scale)
    }
}

/// Four, seven and ten frames on the 14-inch, a hovered folder that holds a named frame, and settings over ten frames
/// with the text size line, in each palette. Frames the display cannot show with their text show their names.
@MainActor
func runTenFrames() throws {
    let geometry = geometries[0]
    for appearance in Appearance.allCases {
        let capture = try CanvasCapture(pointSize: 13, scale: geometry.scale, appearance: appearance)
        for count in [4, 7, 10] {
            let scene = try capture.render(
                window: geometry.window, leaves: Array(tenCatalog.prefix(count)), sidebar: .frames, sidebarFrames: count)
            let url = folder.appending(path: "frames-\(count)-\(geometry.name)-\(appearance).png")
            try write(scene.image, to: url)
            let minis = scene.geometry.placements.filter(\.isMiniature).count
            print("\(url.path) \(count - minis) frames show their text, \(minis) are miniatures")
        }
        var hovered = Array(tenCatalog.prefix(7))
        for index in 1...3 { hovered[index].isLifted = true }
        let lifted = try capture.render(window: geometry.window, leaves: hovered, sidebar: .folderHover, sidebarFrames: 7)
        let url = folder.appending(path: "lifted-folder-named-\(geometry.name)-\(appearance).png")
        try write(lifted.image, to: url)
        print("\(url.path) lifts \(lifted.geometry.placements[1...3].map { $0.isMiniature ? "a miniature" : "a frame" })")
        let ten = try capture.render(window: geometry.window, leaves: tenCatalog, sidebar: .frames, sidebarFrames: 10)
        var state = SettingsScene()
        state.focusIcon = true
        state.framesShowingText = ten.geometry.textCap
        let result = try capture.renderSettings(over: ten, window: geometry.window, state: state)
        let settings = folder.appending(path: "settings-text-line-\(geometry.name)-\(appearance).png")
        try write(result.image, to: settings)
        print("\(settings.path) says \("\"\(state.note)\"")")
    }
}

/// The spiral past the text frames (SPEC 5 and 8.5), in each palette on both displays: four, seven and ten frames with the
/// sidebar shown and hidden, and a miniature swapped into slot 0 as stills sampled from the relayout spring, joined into
/// one sheet, four to a row. The sessions are synthetic, and a miniature's image is its frame's content drawn at the second text frame's
/// size, as a frame that fell past the text slots from there would hold it.
@MainActor
func runSpiralCascade() throws {
    let times: [Double] = [0, 0.03, 0.06, 0.1, 0.15, 0.22, 0.4]
    for appearance in Appearance.allCases {
        for geometry in geometries {
            let capture = try CanvasCapture(pointSize: 13, scale: geometry.scale, appearance: appearance)
            for count in [4, 7, 10] {
                for hidden in [false, true] {
                    let scene = try capture.render(
                        window: geometry.window, leaves: Array(tenCatalog.prefix(count)), sidebar: .frames, sidebarFrames: count,
                        sidebarHidden: hidden)
                    let url = folder.appending(path: "frames-\(count)-\(hidden ? "hidden" : "shown")-\(geometry.name)-\(appearance).png")
                    try write(scene.image, to: url)
                    let minis = scene.geometry.placements.filter(\.isMiniature)
                    let forms = Dictionary(grouping: minis, by: { "\($0.layout.label)" }).mapValues(\.count).sorted { $0.key < $1.key }
                    print("\(url.path) \(count - minis.count) text, \(minis.count) miniatures \(forms)")
                }
            }
            let swapped = 10
            let stills = try capture.renderSwap(
                window: geometry.window, leaves: Array(tenCatalog.prefix(swapped)), slot: 4,
                progress: times.map { CanvasCapture.relayoutProgress(at: $0) }, sidebar: .frames, sidebarFrames: swapped)
            var paths: [String] = []
            for (index, image) in stills.enumerated() {
                let url = folder.appending(path: "swap-\(geometry.name)-\(appearance)-\(index).png")
                try write(image, to: url)
                paths.append(url.path)
            }
            let strip = folder.appending(path: "swap-strip-\(geometry.name)-\(appearance).png")
            try write(try joined(stills, width: 900, columns: 4), to: strip)
            print("\(strip.path) stills at \(times.map { "\(Int($0 * 1000)) ms" }), progress \(times.map { String(format: "%.2f", CanvasCapture.relayoutProgress(at: $0)) })")
        }
    }
}

/// Stills in reading order, `columns` to a row, each scaled to `width` pixels across.
@MainActor
func joined(_ images: [CGImage], width: Int, columns: Int) throws -> CGImage {
    guard let first = images.first else { throw CaptureError.noContext }
    let height = Int((Double(first.height) * Double(width) / Double(first.width)).rounded())
    let gutter = 8
    let rows = (images.count + columns - 1) / columns
    let totalWidth = columns * width + (columns - 1) * gutter, totalHeight = rows * height + (rows - 1) * gutter
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: totalWidth, height: totalHeight, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    else { throw CaptureError.noContext }
    context.setFillColor(gray: 0.5, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: totalWidth, height: totalHeight))
    context.interpolationQuality = .high
    for (index, image) in images.enumerated() {
        let row = index / columns, column = index % columns
        context.draw(image, in: CGRect(x: column * (width + gutter), y: totalHeight - (row + 1) * height - row * gutter, width: width, height: height))
    }
    guard let result = context.makeImage() else { throw CaptureError.noContext }
    return result
}


/// Five frames in a window that holds one, which is where the canvas sits when the first layout runs small, and the
/// same five at the full screen sizes, where every one is back (SPEC 6.3). The sidebar lists all five in both.
@MainActor
func runCanvasRefill() throws {
    let five = Array(tenCatalog.prefix(5))
    for appearance in Appearance.allCases {
        let narrow = try CanvasCapture(pointSize: 13, scale: 2, appearance: appearance)
        let small = CGSize(width: 700, height: 900)
        let held = try narrow.render(window: small, leaves: five, sidebar: .frames, sidebarFrames: 5)
        let heldURL = folder.appending(path: "narrow-one-frame-\(appearance).png")
        try write(held.image, to: heldURL)
        print("\(heldURL.path) \(held.geometry.placements.count) on canvas, \(held.offCanvas) off canvas")
        for geometry in geometries {
            let capture = try CanvasCapture(pointSize: 13, scale: geometry.scale, appearance: appearance)
            let scene = try capture.render(window: geometry.window, leaves: five, sidebar: .frames, sidebarFrames: 5)
            let url = folder.appending(path: "full-five-frames-\(geometry.name)-\(appearance).png")
            try write(scene.image, to: url)
            let minis = scene.geometry.placements.filter(\.isMiniature).count
            print("\(url.path) \(scene.geometry.placements.count) on canvas, \(scene.offCanvas) off canvas, \(minis) miniatures")
        }
    }
}

/// The sidebar's states and Cmd-S (SPEC 11, 11.13 and 14), in each palette: the Personal room, the Work room, Personal with a
/// Work session waiting, frame 3 active with every row where it was and a hovered frame row, the same window with the
/// third frame active, and the window at 4 and 10 frames with the sidebar shown and hidden on both displays.
@MainActor
func runSidebarStates() throws {
    for appearance in Appearance.allCases {
        for scene in [SidebarScene.frames, .work, .otherRoomWaiting, .thirdActive, .rowHover] {
            let url = folder.appending(path: "sidebar-\(scene.rawValue)-\(appearance).png")
            try write(try SidebarCapture.render(scene, appearance: appearance), to: url)
            print(url.path)
        }
        let geometry = geometries[0]
        let capture = try CanvasCapture(pointSize: 13, scale: geometry.scale, appearance: appearance)
        let third = try capture.render(window: geometry.window, leaves: Array(catalog.prefix(3)), sidebar: .thirdActive)
        let thirdURL = folder.appending(path: "window-third-active-\(geometry.name)-\(appearance).png")
        try write(third.image, to: thirdURL)
        print(thirdURL.path)
        let hover = try capture.render(window: geometry.window, leaves: Array(catalog.prefix(3)), sidebar: .rowHover)
        let hoverURL = folder.appending(path: "window-row-hover-\(geometry.name)-\(appearance).png")
        try write(hover.image, to: hoverURL)
        print(hoverURL.path)
        for geometry in geometries {
            let capture = try CanvasCapture(pointSize: 13, scale: geometry.scale, appearance: appearance)
            for count in [4, 10] {
                for hidden in [false, true] {
                    let scene = try capture.render(
                        window: geometry.window, leaves: Array(tenCatalog.prefix(count)), sidebar: .frames, sidebarFrames: count,
                        sidebarHidden: hidden)
                    let url = folder.appending(path: "\(hidden ? "hidden" : "shown")-\(count)-\(geometry.name)-\(appearance).png")
                    try write(scene.image, to: url)
                    let minis = scene.geometry.placements.filter(\.isMiniature).count
                    let canvas = scene.geometry.canvas
                    print("\(url.path) canvas \(canvas.width) x \(canvas.height), \(count - minis) frames show their text, \(minis) are miniatures")
                }
            }
        }
    }
    // Each room in the palette it shows, on both displays: Personal with a Work session waiting, and Work.
    for (room, scene, appearance) in [("personal", SidebarScene.otherRoomWaiting, Appearance.graphite), ("work", .work, .day)] {
        for geometry in geometries {
            let capture = try CanvasCapture(pointSize: 13, scale: geometry.scale, appearance: appearance)
            let shot = try capture.render(window: geometry.window, leaves: Array(catalog.prefix(3)), sidebar: scene)
            let url = folder.appending(path: "window-\(room)-\(geometry.name)-\(appearance).png")
            try write(shot.image, to: url)
            print(url.path)
        }
    }
}

/// Renaming a frame from the sidebar (SPEC 11.1), in each palette: the Frames view with the editor open on the third row and
/// after the rename with one name too long for its row, the window the same two ways on both displays, and the third
/// frame's label strip before and after, cropped from the windows. Four frames hold the names the sidebar's synthetic
/// sessions have, so the third reads "harbor / cache-eviction" until it is renamed and then "pricing work" alone.
@MainActor
func runFrameRename() throws {
    let before = catalog
    var after = catalog
    after[2] = .frame(repository: "harbor", worktree: "cache-eviction", name: SidebarCapture.renamedFrame, mark: .smallDimDot, content: shell)
    after[3] = .frame(repository: "atlas", worktree: "onboarding-flow", name: SidebarCapture.longFrameName, mark: .dash, content: "$ exit\r\n")
    for appearance in Appearance.allCases {
        for scene in [SidebarScene.frameRenameEditing, .frameRenamed] {
            let url = folder.appending(path: "sidebar-\(scene.rawValue)-\(appearance).png")
            try write(try SidebarCapture.render(scene, appearance: appearance), to: url)
            print(url.path)
        }
        for geometry in geometries {
            let capture = try CanvasCapture(pointSize: 13, scale: geometry.scale, appearance: appearance)
            for (name, leaves, sidebar) in [("editing", before, SidebarScene.frameRenameEditing), ("renamed", after, .frameRenamed)] {
                let scene = try capture.render(window: geometry.window, leaves: leaves, sidebar: sidebar)
                let url = folder.appending(path: "window-\(name)-\(geometry.name)-\(appearance).png")
                try write(scene.image, to: url)
                print(url.path)
                for (index, part) in [(2, "third"), (3, "fourth")] {
                    guard scene.geometry.placements.indices.contains(index) else { continue }
                    let strip = scene.geometry.placements[index].layout.labelStrip
                    let box = CGRect(
                        x: strip.minX * geometry.scale, y: strip.minY * geometry.scale, width: strip.width * geometry.scale,
                        height: strip.height * geometry.scale)
                    guard let cropped = scene.image.cropping(to: box) else { continue }
                    let stripURL = folder.appending(path: "strip-\(part)-\(name)-\(geometry.name)-\(appearance).png")
                    try write(cropped, to: stripURL)
                    print("\(stripURL.path) \(scene.geometry.placements[index].isMiniature ? "miniature" : "frame")")
                }
            }
        }
    }
}

/// The wordmark's plate at the sidebar's foot (SPEC 11.4), in each palette: the sidebar alone at rest and hovered, and the
/// window at rest and hovered on the 14-inch at 2x and on the Odyssey at 1x, where the plate's top edge snaps to whole
/// points.
@MainActor
func runWordmarkPlate() throws {
    for appearance in Appearance.allCases {
        for scene in [SidebarScene.frames, .wordmarkHover] {
            let url = folder.appending(path: "sidebar-\(scene == .frames ? "rest" : "hover")-\(appearance).png")
            try write(try SidebarCapture.render(scene, appearance: appearance), to: url)
            print(url.path)
        }
        for geometry in geometries {
            let capture = try CanvasCapture(pointSize: 13, scale: geometry.scale, appearance: appearance)
            for hovered in [false, true] {
                let scene = try capture.render(
                    window: geometry.window, leaves: Array(catalog.prefix(3)), sidebar: .frames, wordmarkHovered: hovered)
                let url = folder.appending(path: "window-\(hovered ? "hover" : "rest")-\(geometry.name)-\(appearance).png")
                try write(scene.image, to: url)
                print("\(url.path) plate \(scene.plate.height) pt tall, top edge at \(scene.plate.minY) pt")
            }
        }
    }
}

/// The usage gauges above the plate (SPEC 11.12) in each of their states, in each palette, at 2x.
@MainActor
func runUsageGauges() throws {
    for appearance in Appearance.allCases {
        for scene in UsageScene.allCases {
            let url = folder.appending(path: "sidebar-\(scene.rawValue)-\(appearance).png")
            try write(try SidebarCapture.renderUsage(scene, appearance: appearance), to: url)
            print(url.path)
        }
    }
}

/// A login shell's prompt in a worktree, as a new frame shows it before anything runs.
let loginShellPrompt = "\u{1b}[2m~/src/harbor/.claude/worktrees/cache-eviction\u{1b}[0m\r\n% "

/// A new frame (SPEC 6.2): the login shell with nothing running and its idle mark, beside two frames running Claude
/// Code, in each palette. The sidebar scene's own rows say which frame is which: frame 3 is idle. Its name is the
/// repository and worktree, as for any frame.
@MainActor
func runShellFrames() throws {
    let geometry = geometries[0]
    let leaves = [
        CaptureLeaf(name: "atlas / fix-ledger-totals", mark: .filledDot, content: agent),
        CaptureLeaf(name: "atlas / pricing-v2", mark: .ring, content: prompt),
        CaptureLeaf(name: "harbor / cache-eviction", mark: .smallDimDot, content: loginShellPrompt),
    ]
    for appearance in Appearance.allCases {
        let capture = try CanvasCapture(pointSize: 13, scale: geometry.scale, appearance: appearance)
        let scene = try capture.render(window: geometry.window, leaves: leaves, sidebar: .frames)
        let url = folder.appending(path: "shell-frame-\(geometry.name)-\(appearance).png")
        try write(scene.image, to: url)
        print("\(url.path) on canvas \(scene.geometry.placements.count)")
    }
}

/// A first launch with no `claude` (SPEC 11.15): Personal on screen and the one Setup frame covered by the install
/// panel, at the shell-frames scene's size, in each palette, for a side-by-side read with Figma C (2098:425589).
@MainActor
func runSetupPanel() throws {
    let geometry = geometries[0]
    let leaves = [CaptureLeaf(name: "~ / Setup", mark: .filledDot, content: loginShellPrompt, setupPanel: true)]
    for appearance in Appearance.allCases {
        let capture = try CanvasCapture(pointSize: 13, scale: geometry.scale, appearance: appearance)
        let scene = try capture.render(window: geometry.window, leaves: leaves, sidebar: .frames, sidebarFrames: 1)
        let url = folder.appending(path: "setup-panel-\(geometry.name)-\(appearance).png")
        try write(scene.image, to: url)
        print(url.path)
    }
}

/// The splash at six moments of its timeline at 2x, and once under Reduce Motion as it starts.
let splashMoments: [(name: String, time: Double)] = [
    ("1.0s-typing", 1.0), ("2.2s-typed", 2.2), ("2.5s-printing", 2.5), ("2.8s-shapes", 2.8), ("3.2s-warm", 3.2), ("3.6s", 3.6),
]

@MainActor
func runSplash() throws {
    for (name, time) in splashMoments {
        let url = folder.appending(path: "splash-\(name).png")
        try write(try SplashCapture.render(at: time, scale: 2), to: url)
        print(url.path)
    }
    let reduced = folder.appending(path: "splash-reduced-1.0s.png")
    try write(try SplashCapture.render(at: 1.0, scale: 2, reducesMotion: true), to: reduced)
    print(reduced.path)
}

@MainActor
func run() -> Int32 {
    do {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if canvasRefillOnly {
            try runCanvasRefill()
            return 0
        }
        if frameRenameOnly {
            try runFrameRename()
            return 0
        }
        if spiralCascadeOnly {
            try runSpiralCascade()
            return 0
        }
        if usageGaugesOnly {
            try runUsageGauges()
            return 0
        }
        if sidebarStatesOnly {
            try runSidebarStates()
            return 0
        }
        if modelPillOnly {
            for appearance in Appearance.allCases {
                let url = folder.appending(path: "sidebar-models-\(appearance).png")
                try write(try SidebarCapture.render(.models, appearance: appearance), to: url)
                print(url.path)
            }
            return 0
        }
        if wordmarkPlateOnly {
            try runWordmarkPlate()
            return 0
        }
        if shellFramesOnly {
            try runShellFrames()
            return 0
        }
        if setupPanelOnly {
            try runSetupPanel()
            return 0
        }
        if tenFramesOnly {
            try runTenFrames()
            return 0
        }
        if settingsOnly {
            try runSettings()
            return 0
        }
        if usageCardOnly {
            try runUsageCard()
            return 0
        }
        if quitConfirmOnly {
            try runQuitConfirm()
            return 0
        }
        if splashOnly {
            try runSplash()
            return 0
        }
        try runPalette()
        if paletteOnly { return 0 }
        for geometry in geometries {
            for appearance in Appearance.allCases {
                let capture = try CanvasCapture(pointSize: 13, scale: geometry.scale, appearance: appearance)
                var scenes: [(String, [CaptureLeaf], SidebarScene)] = (0...catalog.count).map { count in
                    ("leaves-\(count)", Array(catalog.prefix(count)), .frames)
                }
                // A hovered folder holds the second and third frames, as in the design round's folder hover.
                var hovered = Array(catalog.prefix(3))
                for index in 1...2 { hovered[index].isLifted = true }
                scenes.append(("lifted-folder", hovered, .folderHover))
                scenes.append(("work-room", Array(catalog.prefix(3)), .work))
                for (name, leaves, sidebar) in scenes {
                    let scene = try capture.render(window: geometry.window, leaves: leaves, sidebar: sidebar)
                    let url = folder.appending(path: "\(name)-\(geometry.name)-\(appearance).png")
                    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)
                    else { throw CaptureError.noContext }
                    CGImageDestinationAddImage(destination, scene.image, nil)
                    guard CGImageDestinationFinalize(destination) else { throw CaptureError.noContext }
                    print("\(url.path) on canvas \(scene.geometry.placements.count), off canvas \(scene.offCanvas)")
                }
            }
        }
        return 0
    } catch {
        FileHandle.standardError.write(Data("pli-capture: \(error)\n".utf8))
        return 1
    }
}

exit(MainActor.assumeIsolated { run() })
