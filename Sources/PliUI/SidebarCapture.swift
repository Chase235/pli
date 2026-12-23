import AppKit
import ImageIO
import Metal
import PliDesign
import PliProtocol
import PliState
import QuartzCore

/// The sidebar scenes of SPEC 16.2: each room, the hidden room's mark, a folder hovered, a folder collapsed and the
/// keyboard focus ring, the third frame active with every row where it was, a hovered frame row, and the wordmark's plate
/// hovered.
public enum SidebarScene: String, CaseIterable, Sendable {
    /// The Personal room.
    case frames
    /// The Work room, the same frames under the other segment.
    case work
    /// The Personal room while a Work session needs the owner, so the Work segment carries a ring (SPEC 11.13).
    case otherRoomWaiting
    case folderHover
    case folderCollapsed
    case focus
    case thirdActive
    case rowHover
    case wordmarkHover
    /// The editor open over the third frame's name, the whole name selected (SPEC 11.1).
    case frameRenameEditing
    /// The same view after the rename: the third frame has the name it was given, and the fourth one too long for its row.
    case frameRenamed
    case models
}

/// The usage gauges' states of SPEC 11.12 over the Frames view, on synthetic readings at a fixed time.
public enum UsageScene: String, CaseIterable, Sendable {
    case rest
    case ahead
    case spent
    case noReading
    case waiting
}

public enum SidebarCaptureError: Error, Equatable, Sendable {
    case noMetal
    case noTexture
    case noImage
}

/// Draws the sidebar offscreen the way pli shows it, through Core Animation's own renderer so the card's shadows and
/// edges draw too, for review (SPEC 16.2). It runs on synthetic sessions only: names that belong to no real project.
@MainActor
public enum SidebarCapture {
    public nonisolated static let size = CGSize(width: 260, height: 760)
    /// The names the frame-rename scenes give the third and the fourth frame. The second is wider than its row.
    public nonisolated static let renamedFrame = "pricing work"
    public nonisolated static let longFrameName = "onboarding flow rewrite for the spring launch"

    public static func render(_ scene: SidebarScene, appearance: Appearance, scale: CGFloat = 2) throws(SidebarCaptureError) -> CGImage {
        let stage = Stage(scene: scene, appearance: appearance, scale: scale, size: size)
        return try snapshot(stage.view.cardView.card, size: CGSize(width: size.width + 20, height: size.height + 20), scale: scale, appearance: appearance)
    }

    /// The sidebar with a scene's content at `size`, for a capture of the whole window to place its card. With `frames`
    /// it lists that many synthetic frames, all on canvas, as a canvas of that many shows them.
    static func view(_ scene: SidebarScene, appearance: Appearance, scale: CGFloat, size: CGSize, frames: Int? = nil) -> SidebarView {
        Stage(scene: scene, appearance: appearance, scale: scale, size: size, frames: frames).view
    }

    /// The scene's sidebar with the host that feeds it, for a test to look inside.
    static func stage(_ scene: SidebarScene, appearance: Appearance, scale: CGFloat, size: CGSize) -> Stage {
        Stage(scene: scene, appearance: appearance, scale: scale, size: size)
    }

    @MainActor final class Stage {
        let view: SidebarView
        let host: SyntheticHost

        init(scene: SidebarScene, appearance: Appearance, scale: CGFloat, size: CGSize, frames: Int? = nil) {
            host = SyntheticHost(
                frames: frames, active: scene == .thirdActive ? 2 : 0, otherRoom: scene == .otherRoomWaiting ? .ring : nil,
                models: scene == .models)
            view = SidebarView(frame: CGRect(origin: .zero, size: size))
            view.palette = appearance
            view.scaleOverride = scale
            view.connect(host: host, lifts: nil, commands: nil)
            guard let controller = view.controller else { return }
            controller.scale = scale
            switch scene {
            case .frames, .otherRoomWaiting:
                break
            case .work:
                controller.setChoice(.work)
            case .folderHover:
                controller.pointerEntered(host.folders[0].id)
            case .folderCollapsed:
                host.changeFolders(.collapse(host.folders[0].id))
            case .focus:
                controller.hasKeyboardFocus = true
                controller.focus(.frame(host.summaries[2].id))
            case .thirdActive:
                break
            case .rowHover, .models:
                controller.pointerEntered(.frame(host.summaries[1].id))
            case .wordmarkHover:
                // A still shows the hover run's held frame.
                view.wordmark.reducesMotion = { true }
                view.plate.isHighlighted = true
            case .frameRenameEditing:
                controller.beginRename(frame: host.summaries[2].id)
            case .frameRenamed:
                host.renameFrame(host.summaries[2].id, to: SidebarCapture.renamedFrame)
                host.renameFrame(host.summaries[3].id, to: SidebarCapture.longFrameName)
            }
            view.layoutSubtreeIfNeeded()
            view.cardView.card.layoutIfNeeded()
            if let renaming = controller.renaming, let frame = SidebarListView.editorFrame(renaming, in: controller),
               let text = controller.renamingText {
                let standIn = EditorStandIn(text: text, tokens: appearance.tokens, scale: scale)
                standIn.place(in: frame)
                standIn.zPosition = 20
                view.listLayer.addSublayer(standIn)
            }
        }
    }

    /// The stage's card with `overlay` over it on the card's frame, as a navigator draws over the sidebar.
    static func render(_ stage: Stage, overlay: CALayer, scale: CGFloat = 2) throws(SidebarCaptureError) -> CGImage {
        try render(stage.view, overlay: overlay, scale: scale)
    }

    /// Any sidebar's card, such as one on a host a test made, with `overlay` over it.
    static func render(_ view: SidebarView, overlay: CALayer? = nil, scale: CGFloat = 2) throws(SidebarCaptureError) -> CGImage {
        try snapshot(
            view.cardView.card, overlay: overlay, size: CGSize(width: size.width + 20, height: size.height + 20), scale: scale,
            appearance: view.palette)
    }

    private static func snapshot(
        _ card: CardLayer, overlay: CALayer? = nil, size: CGSize, scale: CGFloat, appearance: Appearance
    ) throws(SidebarCaptureError) -> CGImage {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw .noMetal }
        let width = Int((size.width * scale).rounded()), height = Int((size.height * scale).rounded())
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor), let space = CGColorSpace(name: CGColorSpace.sRGB) else { throw .noTexture }
        let renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue, kCARendererColorSpace: space])
        let root = CALayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        root.anchorPoint = .zero
        root.position = .zero
        root.bounds = CGRect(x: 0, y: 0, width: width, height: height)
        root.backgroundColor = appearance.tokens[.bg]
        root.isGeometryFlipped = true
        root.sublayerTransform = CATransform3DMakeScale(scale, scale, 1)
        card.removeFromSuperlayer()
        root.addSublayer(card)
        card.frame = CGRect(x: 10, y: 10, width: SidebarCapture.size.width, height: SidebarCapture.size.height)
        if let overlay {
            overlay.removeFromSuperlayer()
            root.addSublayer(overlay)
            overlay.frame = card.frame
        }
        CATransaction.commit()
        root.layoutIfNeeded()
        card.layoutIfNeeded()
        renderer.layer = root
        renderer.bounds = root.bounds
        CATransaction.flush()
        renderer.beginFrame(atTime: CACurrentMediaTime(), timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        guard let wait = queue.makeCommandBuffer() else { throw .noTexture }
        wait.commit()
        wait.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        // The renderer writes its first row at the bottom of the tree.
        var rows = [UInt8](repeating: 0, count: bytes.count)
        for row in 0..<height {
            let from = (height - 1 - row) * width * 4
            rows.replaceSubrange((row * width * 4)..<((row + 1) * width * 4), with: bytes[from..<(from + width * 4)])
        }
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let context = CGContext(
            data: &rows, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space, bitmapInfo: info),
            let image = context.makeImage()
        else { throw .noImage }
        return image
    }

    /// 2026-12-05 12:00 UTC. The rest scene's week resets 2026-12-06 21:59:59 UTC, as the owner's did that day.
    public nonisolated static let usageNow = Date(timeIntervalSince1970: 1_796_472_000)

    static func usageState(_ scene: UsageScene) -> UsageMonitor.State {
        let week = UsageReading.window
        func reading(week used: Double, fable: Double, elapsed: Double) -> UsageMonitor.State {
            let reset = usageNow.addingTimeInterval((1 - elapsed) * week)
            return .reading(UsageReading(
                week: UsageReading.Window(used: used, resetsAt: reset), fable: UsageReading.Window(used: fable, resetsAt: reset)))
        }
        switch scene {
        case .rest:
            let reset = Date(timeIntervalSince1970: 1_796_594_399)
            return .reading(UsageReading(
                week: UsageReading.Window(used: 0.79, resetsAt: reset), fable: UsageReading.Window(used: 0.21, resetsAt: reset)))
        case .ahead: return reading(week: 0.62, fable: 0.18, elapsed: 0.40)
        case .spent: return reading(week: 1, fable: 0.64, elapsed: 0.86)
        case .noReading: return .none
        case .waiting: return .waiting
        }
    }

    /// The Frames view with the gauges in a usage state.
    public static func renderUsage(_ scene: UsageScene, appearance: Appearance, scale: CGFloat = 2) throws(SidebarCaptureError) -> CGImage {
        let stage = Stage(scene: .frames, appearance: appearance, scale: scale, size: size)
        stage.view.now = { usageNow }
        stage.view.showUsage(usageState(scene))
        stage.view.layoutSubtreeIfNeeded()
        stage.view.cardView.card.layoutIfNeeded()
        return try snapshot(stage.view.cardView.card, size: CGSize(width: size.width + 20, height: size.height + 20), scale: scale, appearance: appearance)
    }

    /// Writes `image` as a PNG, for a person to look at.
    public static func write(_ image: CGImage, to url: URL) -> Bool {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination)
    }
}

/// Sessions with names that belong to no real project, in the shapes the reference renders show: a folder of three
/// frames, a collapsed folder of two, and a loose frame that is active. Up to ten frames, the rest loose.
@MainActor
final class SyntheticHost: SidebarHost {
    func roomName(_ room: Room) -> String { RoomCatalog.name(of: room) }
    func renameRoom(_ room: Room, to name: String) {}

    let sessionsModel = SessionsModel()
    var favorites = [
        Favorite(worktree: "/src/atlas", repository: "/src/atlas"),
        Favorite(worktree: "/src/pli", repository: "/src/pli"),
    ]
    private(set) var room = Room.personal
    let sidebarHidden = false
    private(set) var folders = Folders()
    private let otherRoom: Mark?
    private(set) var summaries: [SessionSummary] = []
    private var places: [SessionID: SessionPlace] = [:]

    /// With no `frames`, the six frames of the reference renders, three of them on canvas. With a count, that many
    /// frames, every one on canvas, as the canvas holds up to ten. `active` is the index of the frame made active, which
    /// swaps numbers with the first as the canvas does and moves no row. `otherRoom` is the hidden room's mark.
    init(frames: Int? = nil, active: Int = 0, otherRoom: Mark? = nil, models: Bool = false) {
        self.otherRoom = otherRoom
        let named: [String?] = ["Fable", "Opus", "Sonnet", "Fable", nil, "Haiku", "Opus", "Fable", "Sonnet", "Opus"]
        let specs: [(String, String, Mark, Bool)] = [
            ("fix-ledger-totals", "atlas", .filledDot, true), ("pricing-v2", "atlas", .ring, true),
            ("cache-eviction", "harbor", .smallDimDot, true), ("onboarding-flow", "atlas", .ring, false),
            ("lint-pass", "harbor", .smallDimDot, false), ("release-notes", "atlas", .filledDot, false),
            ("search-index", "harbor", .smallDimDot, false), ("auth-refactor", "atlas", .filledDot, false),
            ("docs-sweep", "harbor", .smallDimDot, false), ("rate-limits", "atlas", .smallDimDot, false),
        ]
        let shown = frames.map { Array(specs.prefix(max(1, min($0, specs.count)))) } ?? Array(specs.prefix(6))
        let lit = shown.indices.contains(active) ? active : 0
        for (index, spec) in shown.enumerated() {
            let id = SessionID()
            let slot = index == lit ? 0 : (index == 0 ? lit : index)
            summaries.append(SessionSummary(
                id: id, number: slot + 1, repository: spec.1, worktree: spec.0,
                isOnCanvas: frames != nil || spec.3 && index < 3, isActive: index == lit, mark: spec.2, folder: nil,
                creationOrder: index + 1, model: models ? named[index] : nil))
            let root = "/src/\(spec.1)"
            places[id] = SessionPlace(worktree: index == 0 ? root : "\(root)/.claude/worktrees/\(spec.0)", repository: root)
        }
        let launch = FolderID(), tooling = FolderID()
        if summaries.count >= 4 {
            folders.apply(.create(launch, name: "Pricing launch", holding: [summaries[1].id, summaries[2].id, summaries[3].id]))
        }
        if summaries.count >= 6 {
            folders.apply(.create(tooling, name: "Tooling", holding: [summaries[4].id, summaries[5].id]))
            folders.apply(.collapse(tooling))
        }
        publish()
    }

    /// The room on screen counts its frames with a program, and a waiting room its one frame.
    private var running: [Room: Int] {
        var running = [room: summaries.filter { $0.mark != .dash && $0.mark != .smallDimDot }.count]
        if otherRoom != nil { running[RoomCatalog.next(after: room)] = 1 }
        return running
    }

    private func publish() {
        let held = summaries.map { summary in
            SessionSummary(
                id: summary.id, number: summary.number, repository: summary.repository, worktree: summary.worktree,
                isOnCanvas: summary.isOnCanvas, isActive: summary.isActive, mark: summary.mark, folder: folders.folder(holding: summary.id)?.id,
                creationOrder: summary.creationOrder, model: summary.model)
        }
        // The model lists frames in number order, the active one first, as the session manager publishes them.
        sessionsModel.publish(
            held.sorted { $0.number < $1.number }, folders: folders,
            waiting: otherRoom.map { [RoomCatalog.next(after: room): $0] } ?? [:],
            running: running)
    }

    func setFavorites(_ favorites: [Favorite]) { self.favorites = favorites }
    func setRoom(_ room: Room) {
        self.room = room
        publish()
    }
    func changeFolders(_ input: FolderInput) {
        guard folders.apply(input) else { return }
        publish()
    }
    func renameFrame(_ id: SessionID, to name: String) {
        guard let index = summaries.firstIndex(where: { $0.id == id }), !name.isEmpty else { return }
        let item = summaries[index]
        summaries[index] = SessionSummary(
            id: item.id, number: item.number, repository: item.repository, worktree: name, isOnCanvas: item.isOnCanvas,
            isActive: item.isActive, mark: item.mark, folder: item.folder, creationOrder: item.creationOrder, model: item.model)
        publish()
    }
    func activate(_ id: SessionID) {}

    func place(of id: SessionID) -> SessionPlace? { places[id] }
    func openFrame(at place: SessionPlace, interactive: Bool) {}
}

/// The rename field drawn as layers, for a capture: the field is a view and a capture draws the card's layers. It holds
/// what the field holds when it opens, the name in `text` on `surfaceRaised` with the whole name selected.
@MainActor
final class EditorStandIn: QuietLayer {
    private let selection = QuietLayer()
    private let label = TextLayer()
    private let text: String

    init(text: String, tokens: AppearanceTokens, scale: CGFloat) {
        self.text = text
        super.init()
        EditorShape.apply(to: self, tokens: tokens)
        selection.backgroundColor = tokens[.hairlineActive]
        addSublayer(selection)
        label.set(text, font: Fonts.name, color: tokens[.text], scale: scale)
        addSublayer(label)
    }

    override init(layer: Any) {
        text = (layer as? EditorStandIn)?.text ?? ""
        super.init(layer: layer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func place(in rect: CGRect) {
        frame = rect
        let inset = Metrics.Sidebar.editorTextInset
        let width = min(rect.width - 2 * inset, SidebarText.width(text, font: Fonts.name))
        label.place(x: inset, centerY: rect.height / 2, width: rect.width - 2 * inset)
        selection.frame = CGRect(x: inset, y: label.frame.minY, width: width, height: label.lineHeight)
    }
}
