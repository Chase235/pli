import AppKit
import PliDesign
import PliState

/// What a room that holds no frames draws in the sidebar in place of a frame list, under whichever navigator the build
/// uses. Frames and bounds are in the list body's coordinates.
@MainActor
protocol RoomContentHeader: AnyObject {
    /// Set by the registry, so a change reaches the sidebar.
    var onChange: () -> Void { get set }
    /// What VoiceOver reads, which the navigator lays over the list so it scrolls with the rows.
    var accessibilityView: NSView { get }
    func height(width: CGFloat) -> CGFloat
    func layout(in frame: CGRect, palette: Appearance, scale: CGFloat, into layer: CALayer)
    func click(at point: CGPoint, in frame: CGRect) -> Bool
    func band(in frame: CGRect) -> CGRect
    func detach()
}

/// The headers a build's rooms without frames bring, by what the room holds, with the working counts and the marks
/// their content adds to the navigator's own. The app holds one and the edition fills it.
@MainActor
final class RoomHeaders {
    private struct Entry {
        let header: any RoomContentHeader
        let running: () -> [Room: Int]
        let waiting: () -> [Room: Mark]
    }

    private var entries: [RoomContent: Entry] = [:]
    var onChange: () -> Void = {}

    func set(
        _ header: any RoomContentHeader, for content: RoomContent, running: @escaping () -> [Room: Int] = { [:] },
        waiting: @escaping () -> [Room: Mark] = { [:] }
    ) {
        header.onChange = { [weak self] in self?.onChange() }
        entries[content] = Entry(header: header, running: running, waiting: waiting)
    }

    subscript(content: RoomContent) -> (any RoomContentHeader)? { entries[content]?.header }

    var running: [Room: Int] {
        entries.values.reduce(into: [:]) { counts, entry in counts.merge(entry.running(), uniquingKeysWith: +) }
    }

    var waiting: [Room: Mark] {
        entries.values.reduce(into: [:]) { marks, entry in
            marks.merge(entry.waiting()) { FramesList.rollUp([$0, $1]) ?? $0 }
        }
    }

    /// Takes every header off the sidebar except the one `content` shows.
    func detach(except content: RoomContent?) {
        for (kind, entry) in entries where kind != content { entry.header.detach() }
    }

    /// Lays out the header `content` brings, with VoiceOver's view over `sidebar`'s list where it scrolls with the rows.
    /// Returns whether there was one.
    func layout(_ content: RoomContent, in frame: CGRect, drawing: SidebarDrawing, into layer: CALayer, sidebar: SidebarView?) -> Bool {
        detach(except: content)
        guard let header = self[content] else { return false }
        header.layout(in: frame, palette: drawing.palette, scale: drawing.scale, into: layer)
        guard let sidebar, let controller = sidebar.controller else { return true }
        let view = header.accessibilityView
        if view.superview !== sidebar.list { sidebar.list.addSubview(view) }
        view.frame = header.band(in: frame).offsetBy(dx: 0, dy: -controller.scroll - controller.clip.minY)
        return true
    }
}
