import Foundation
import PliDesign
import PliMatch
import PliProtocol
import PliState

/// One line of the palette: an action, or a place to go.
public struct PaletteEntry: Identifiable {
    public enum Kind: Sendable, Hashable {
        case command
        case frame
        case folder
        case worktree
        case favorite
    }

    /// Stable across launches, since use is remembered under it: `command.frame.new`, `frame.<session>`.
    public let id: String
    public var kind: Kind
    public var title: String
    /// The target the action lands on, such as a frame's repository and worktree.
    public var detail: String?
    public var shortcut: KeyEquivalent?
    /// Text at the row's right edge in the data face, where a shortcut would sit, such as a price.
    public var trailing: String?
    public var run: @MainActor () -> Void

    public init(
        id: String, kind: Kind, title: String, detail: String? = nil, shortcut: KeyEquivalent? = nil, trailing: String? = nil,
        run: @escaping @MainActor () -> Void
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.detail = detail
        self.shortcut = shortcut
        self.trailing = trailing
        self.run = run
    }

    /// What a query is matched against: the action, then its target.
    var searchText: String {
        detail.map { "\(title) \($0)" } ?? title
    }
}

/// How lately and how often each entry ran, so the ranking learns across launches (SPEC 13). The state file keeps it
/// as `PaletteUse` records (SPEC 17), which drop what has faded and cap the count on every save.
public struct PaletteRecency: Equatable {
    private var uses: [String: Recency] = [:]

    public init() {}

    public init(_ stored: [String: PaletteUse]) {
        for (id, use) in stored {
            let date = Date(timeIntervalSince1970: Double(use.lastUse.milliseconds) / 1000)
            if let recency = try? Recency(weight: use.weight, lastUse: date) { uses[id] = recency }
        }
    }

    public func recency(of id: String) -> Recency {
        uses[id] ?? Recency()
    }

    public mutating func recordUse(of id: String, at date: Date) {
        var recency = uses[id] ?? Recency()
        recency.recordUse(at: date)
        uses[id] = recency
    }

    public var stored: [String: PaletteUse] {
        uses.compactMapValues { recency in
            recency.lastUse.map { PaletteUse(weight: recency.weight, lastUse: Timestamp($0)) }
        }
    }
}

/// The palette's rows for a query, and the selection among them. Ranking is SPEC 13's: an exact prefix first, then
/// fzy's score, then use in the last ten days, then the order the entries came in. Everything is ranked before the
/// first draw, since the lists are small, and every keystroke re-ranks at once.
@MainActor
public final class PaletteModel {
    public struct Row {
        public let entry: PaletteEntry
        /// The characters of the entry's title the query matched, as offsets into it.
        public let titleHits: Set<Int>
        /// The characters of the entry's detail the query matched, as offsets into it.
        public let detailHits: Set<Int>
    }

    public private(set) var rows: [Row] = []
    public private(set) var selection = 0
    /// The first row the list shows. The list scrolls only as far as keeps the selection in view.
    public private(set) var scrollOffset = 0
    public private(set) var recency: PaletteRecency
    private let entries: [PaletteEntry]
    private var ranker: Ranker
    private let now: () -> Date
    private let visibleRows: Int

    public var query = "" {
        didSet { if query != oldValue { rank() } }
    }

    public init(
        entries: [PaletteEntry], recency: PaletteRecency, visibleRows: Int = Metrics.CommandPalette.maxRows,
        now: @escaping () -> Date = Date.init
    ) {
        self.entries = entries
        self.recency = recency
        self.visibleRows = max(visibleRows, 1)
        self.now = now
        ranker = Ranker(entries.map { Ranker.Entry($0.searchText, recency: recency.recency(of: $0.id)) })
        rank()
    }

    public var visible: ArraySlice<Row> {
        rows[scrollOffset..<min(rows.count, scrollOffset + visibleRows)]
    }

    public var selected: Row? {
        rows.indices.contains(selection) ? rows[selection] : nil
    }

    /// Moves the selection, wrapping at either end.
    public func moveSelection(by delta: Int) {
        guard !rows.isEmpty else { return }
        select(((selection + delta) % rows.count + rows.count) % rows.count)
    }

    public func select(_ row: Int) {
        guard rows.indices.contains(row) else { return }
        selection = row
        if row < scrollOffset { scrollOffset = row }
        if row >= scrollOffset + visibleRows { scrollOffset = row - visibleRows + 1 }
    }

    /// Takes the selected entry as used and returns it for the caller to close the palette and run.
    public func commitSelection() -> PaletteEntry? {
        guard let entry = selected?.entry else { return nil }
        recency.recordUse(of: entry.id, at: now())
        return entry
    }

    private func rank() {
        let query = Query(query)
        let ranked = ranker.rank(query, at: now())
        rows = ranked.map { hit in
            let entry = entries[hit.index]
            guard !query.text.isEmpty, let match = ranker.match(query, entry: hit.index) else {
                return Row(entry: entry, titleHits: [], detailHits: [])
            }
            let titleLength = entry.title.count
            return Row(
                entry: entry, titleHits: Set(match.positions.filter { $0 < titleLength }),
                detailHits: Set(match.positions.filter { $0 > titleLength }.map { $0 - titleLength - 1 }))
        }
        selection = 0
        scrollOffset = 0
    }
}
