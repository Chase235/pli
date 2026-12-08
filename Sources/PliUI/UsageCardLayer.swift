import AppKit
import PliDesign
import QuartzCore

/// A limit or a model as the usage card lists it: the name with its value at the right, a faint line under, and a bar
/// whose fill is the share used, with the pace mark where an even spend would stand.
final class UsageBarLayer: QuietLayer {
    private let title = TextLayer()
    private let value = TextLayer()
    private let detail = TextLayer()
    private let track = QuietLayer()
    private let fill = QuietLayer()
    private let pace = QuietLayer()

    override init() {
        super.init()
        for layer in [title, value, detail, track, fill, pace] as [CALayer] { addSublayer(layer) }
        for bar in [track, fill] {
            bar.cornerRadius = Metrics.UsageCard.bar / 2
            bar.cornerCurve = .continuous
        }
    }

    override init(layer: Any) { super.init(layer: layer) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @MainActor
    func update(_ limit: UsageCardText.Limit, in rect: CGRect, tokens: AppearanceTokens, scale: CGFloat) {
        let m = Metrics.UsageCard.self
        frame = rect
        let width = rect.width
        let warns = limit.used.map { Metrics.Gauge.warns(used: $0, elapsed: limit.elapsed ?? 0) } ?? false
        title.set(limit.name, font: Fonts.name, color: tokens[.text], scale: scale)
        title.place(x: 0, centerY: m.nameLine / 2, width: width - m.tableColumn)
        let reads = limit.used != nil
        value.set(
            limit.value, font: Fonts.stepperValue, color: tokens[warns ? .limit : reads ? .text : .textFaint], alignment: .right,
            scale: scale)
        value.place(x: width - 2 * m.tableColumn, centerY: m.nameLine / 2, width: 2 * m.tableColumn)
        let detailTop = m.nameLine + m.detailGap
        detail.set(limit.detail, font: Fonts.data, color: tokens[.textFaint], scale: scale)
        detail.place(x: 0, centerY: detailTop + m.detailLine / 2, width: width)
        let barTop = detailTop + m.detailLine + m.barGap
        track.isHidden = !limit.hasBar
        track.frame = CGRect(x: 0, y: barTop, width: width, height: m.bar)
        track.backgroundColor = tokens[.hairline]
        let share = min(max(limit.used ?? 0, 0), 1)
        fill.isHidden = share <= 0
        fill.frame = CGRect(x: 0, y: barTop, width: max(m.bar, (width * share).rounded()), height: m.bar)
        fill.backgroundColor = tokens[warns ? .limit : .text]
        let elapsed = limit.elapsed ?? 0
        pace.isHidden = limit.elapsed == nil || !Metrics.Gauge.showsPace(elapsed: elapsed)
        pace.frame = CGRect(
            x: (width * elapsed - m.paceWidth / 2).rounded(), y: barTop - m.paceReach, width: m.paceWidth, height: m.bar + 2 * m.paceReach)
        pace.backgroundColor = tokens[.textDim]
    }
}

/// The usage card's content as layers in the card (SPEC 11.14). The tabs share the title row, and each tab's group
/// hides while another shows. Nothing in it animates.
final class UsageCardLayer: QuietLayer {
    private let geometry = UsageCardGeometry()
    private let title = TextLayer()
    private let tabs = SegmentedLayer(count: UsageTab.allCases.count)
    private let footNote = TextLayer()
    private let done = HairlineButtonLayer()
    private let focusRing = QuietShapeLayer()

    private let usage = QuietLayer()
    private let limits = (0..<3).map { _ in UsageBarLayer() }
    private let extraLabel = TextLayer()
    private let extraValue = TextLayer()

    private let stats = QuietLayer()
    private let activityLabel = TextLayer()
    private let heat = (0...4).map { _ in QuietShapeLayer() }
    private let firstDate = TextLayer()
    private let lastDate = TextLayer()
    private let tableText = (0..<(3 * 5 + 2 * 4)).map { _ in TextLayer() }
    private let statsEmpty = TextLayer()

    private let models = QuietLayer()
    private let modelsLabel = TextLayer()
    private let modelRows = (0..<Metrics.UsageCard.models).map { _ in UsageBarLayer() }
    private let modelsNote = TextLayer()

    override init() {
        super.init()
        for layer in [title, tabs, footNote, done, usage, stats, models] as [CALayer] { addSublayer(layer) }
        for layer in limits as [CALayer] + [extraLabel, extraValue] { usage.addSublayer(layer) }
        for layer in [activityLabel, firstDate, lastDate, statsEmpty] + heat as [CALayer] + tableText { stats.addSublayer(layer) }
        for layer in [modelsLabel, modelsNote] as [CALayer] + modelRows { models.addSublayer(layer) }
        focusRing.fillColor = nil
        addSublayer(focusRing)
    }

    override init(layer: Any) { super.init(layer: layer) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    @MainActor
    func update(_ drawing: UsageCardDrawing, calendar: Calendar = .autoupdatingCurrent, locale: Locale = .autoupdatingCurrent) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let tokens = drawing.palette.tokens
        let scale = drawing.scale
        frame = CGRect(origin: .zero, size: geometry.size)
        for group in [usage, stats, models] { group.frame = bounds }

        title.set(drawing.roomName ?? RoomCatalog.name(of: drawing.room), font: Fonts.display, color: tokens[.text], scale: scale)
        title.place(x: geometry.title.minX, centerY: geometry.title.midY, width: geometry.title.width)
        let card = UsageCardSpec.of(drawing.room)
        // A card of one tab has nothing to switch between, so the tabs leave the title row.
        tabs.isHidden = card.tabs.count < 2
        tabs.update(
            frame: geometry.tabs, titles: UsageTab.allCases.map(\.title), current: drawing.tab.rawValue, tokens: tokens, scale: scale)
        footNote.set(UsageCardText.foot(drawing, calendar: calendar, locale: locale), font: Fonts.data, color: tokens[.textFaint], scale: scale)
        footNote.place(x: geometry.footNote.minX, centerY: geometry.footNote.midY, width: geometry.footNote.width)
        done.update("Done", in: geometry.done, tokens: tokens, scale: scale)

        usage.isHidden = drawing.tab != .usage
        stats.isHidden = drawing.tab != .stats
        models.isHidden = drawing.tab != .models
        switch drawing.tab {
        case .usage: drawUsage(drawing, card: card, tokens: tokens, locale: locale)
        case .stats: drawStats(drawing, tokens: tokens, calendar: calendar, locale: locale)
        case .models: drawModels(drawing, tokens: tokens)
        }
        placeFocus(drawing, tokens: tokens)
    }

    @MainActor
    private func drawUsage(_ drawing: UsageCardDrawing, card: UsageCardSpec, tokens: AppearanceTokens, locale: Locale) {
        let rows = UsageCardText.limits(drawing.state, now: drawing.now, locale: locale, rows: card.rows)
        for (index, layer) in limits.enumerated() {
            layer.isHidden = index >= rows.count
            if index < rows.count { layer.update(rows[index], in: geometry.limit(index), tokens: tokens, scale: drawing.scale) }
        }
        let extra = card.breakdown == nil ? UsageCardText.extra(drawing.state, locale: locale) : UsageCardText.breakdown(drawing.state)
        for layer in [extraLabel, extraValue] { layer.isHidden = extra == nil }
        guard let extra else { return }
        label(extraLabel, card.breakdown ?? "Extra usage", in: geometry.extraLabel, tokens: tokens, scale: drawing.scale)
        extraValue.set(extra, font: Fonts.name, color: tokens[extra == UsageCardText.missing ? .textFaint : .text], scale: drawing.scale)
        extraValue.place(x: geometry.extraValue.minX, centerY: geometry.extraValue.midY, width: geometry.extraValue.width)
    }

    @MainActor
    private func drawStats(_ drawing: UsageCardDrawing, tokens: AppearanceTokens, calendar: Calendar, locale: Locale) {
        let scale = drawing.scale
        let parts: [CALayer] = [activityLabel, firstDate, lastDate] + heat + tableText
        for layer in parts { layer.isHidden = drawing.stats == nil }
        statsEmpty.isHidden = drawing.stats != nil
        guard let stats = drawing.stats else {
            statsEmpty.set("No stats for this login yet", font: Fonts.name, color: tokens[.textFaint], scale: scale)
            statsEmpty.place(x: geometry.activityLabel.minX, centerY: geometry.activityLabel.midY, width: geometry.activityLabel.width)
            return
        }
        label(activityLabel, "Activity", in: geometry.activityLabel, tokens: tokens, scale: scale)
        let grid = UsageHeat(stats: stats, columns: geometry.columns, calendar: calendar)
        let paths = (0...4).map { _ in CGMutablePath() }
        for (column, days) in grid.cells.enumerated() {
            for (row, level) in days.enumerated() {
                guard let level else { continue }
                let rect = geometry.cell(column: column, row: row)
                let radius = Metrics.UsageCard.cellRadius
                paths[level].addRoundedRect(in: rect, cornerWidth: radius, cornerHeight: radius)
            }
        }
        for (level, layer) in heat.enumerated() {
            layer.frame = bounds
            layer.path = paths[level]
            layer.fillColor = level == 0 ? tokens[.hairline] : tokens[.text].copy(alpha: Metrics.UsageCard.heat[level - 1])
        }
        let dates = geometry.dates
        firstDate.set(UsageCardText.day(grid.first, locale: locale, calendar: calendar), font: Fonts.data, color: tokens[.textFaint], scale: scale)
        firstDate.place(x: dates.minX, centerY: dates.midY, width: dates.width / 2)
        lastDate.set(
            UsageCardText.day(stats.through, locale: locale, calendar: calendar), font: Fonts.data, color: tokens[.textFaint], alignment: .right,
            scale: scale)
        lastDate.place(x: dates.midX, centerY: dates.midY, width: dates.width / 2)

        let recent = stats.totals(lastDays: UsageStats.recentDays, calendar: calendar)
        let all = stats.allTime
        let count = { UsageCardText.count($0, locale: locale) }
        let rows: [(String, String, String)] = [
            ("", "30 days", "All time"),
            ("Sessions", count(recent.sessions), count(all.sessions)),
            ("Messages", count(recent.messages), count(all.messages)),
            ("Tool calls", count(recent.toolCalls), count(all.toolCalls)),
            ("Active days", count(recent.activeDays), count(all.activeDays)),
        ]
        var text = tableText.makeIterator()
        for (index, row) in rows.enumerated() {
            let rect = geometry.tableRow(index)
            let header = index == 0
            for (column, value) in [row.0, row.1, row.2].enumerated() {
                guard let layer = text.next() else { return }
                let place = column == 0 ? rect : geometry.column(column - 1, in: rect)
                if header {
                    layer.set(
                        value, font: Fonts.label, color: tokens[.textFaint], kern: Fonts.labelKern, alignment: column == 0 ? .left : .right,
                        scale: scale)
                } else {
                    layer.set(
                        value, font: column == 0 ? Fonts.name : Fonts.stepperValue, color: tokens[column == 0 ? .textDim : .text],
                        alignment: column == 0 ? .left : .right, scale: scale)
                }
                layer.place(x: place.minX, centerY: place.midY, width: place.width)
            }
        }
        let busiest = stats.busiestDay.map {
            UsageCardText.day($0.date, locale: locale, calendar: calendar) + " · " + count($0.messages) + " messages"
        }
        let facts: [(String, String)] = [
            ("Current streak", UsageCardText.days(stats.currentStreak(calendar: calendar))),
            ("Longest streak", UsageCardText.days(stats.longestStreak(calendar: calendar))),
            ("Busiest day", busiest ?? "None yet"),
            ("Peak hour", stats.peakHour.map { UsageCardText.hour($0, locale: locale, calendar: calendar) } ?? "None yet"),
        ]
        for (index, fact) in facts.enumerated() {
            guard let name = text.next(), let value = text.next() else { return }
            let rect = geometry.factRow(index)
            name.set(fact.0, font: Fonts.name, color: tokens[.textDim], scale: scale)
            name.place(x: rect.minX, centerY: rect.midY, width: rect.width - 2 * Metrics.UsageCard.tableColumn)
            value.set(fact.1, font: Fonts.stepperValue, color: tokens[.text], alignment: .right, scale: scale)
            let wide = geometry.column(0, in: rect).union(geometry.column(1, in: rect))
            value.place(x: wide.minX, centerY: wide.midY, width: wide.width)
        }
    }

    @MainActor
    private func drawModels(_ drawing: UsageCardDrawing, tokens: AppearanceTokens) {
        let scale = drawing.scale
        let shares = drawing.stats?.recentShares ?? []
        label(
            modelsLabel, shares.isEmpty ? "No model use in the last 30 days" : "Last 30 days", in: geometry.modelsLabel, tokens: tokens,
            scale: scale)
        for (index, layer) in modelRows.enumerated() {
            layer.isHidden = index >= shares.count
            guard index < shares.count else { continue }
            let (model, share) = shares[index]
            let limit = UsageCardText.Limit(
                name: UsageStats.modelName(model.id), value: UsageCardText.percent(share),
                detail: UsageCardText.tokens(model.recent) + " tokens · " + UsageCardText.tokens(model.allTime) + " all time", used: share)
            layer.update(limit, in: geometry.model(index), tokens: tokens, scale: scale)
        }
        modelsNote.isHidden = shares.isEmpty
        modelsNote.set("Token counts include cached context.", font: Fonts.data, color: tokens[.textFaint], scale: scale)
        let note = geometry.modelsNote(after: shares.count)
        modelsNote.place(x: note.minX, centerY: note.midY, width: note.width)
    }

    @MainActor
    private func label(_ layer: TextLayer, _ text: String, in rect: CGRect, tokens: AppearanceTokens, scale: CGFloat) {
        layer.set(text, font: Fonts.label, color: tokens[.textFaint], kern: Fonts.labelKern, scale: scale)
        layer.place(x: rect.minX, centerY: rect.midY, width: rect.width)
    }

    private func placeFocus(_ drawing: UsageCardDrawing, tokens: AppearanceTokens) {
        guard drawing.showsFocus, let control = drawing.focused else {
            focusRing.isHidden = true
            return
        }
        focusRing.isHidden = false
        focusRing.frame = bounds
        focusRing.strokeColor = tokens[.text]
        focusRing.lineWidth = Metrics.Sidebar.focusRing
        let rect = geometry.rect(of: control)
        switch control {
        case .done: focusRing.path = CardShape.path(in: rect.insetBy(dx: -2, dy: -2), radius: Metrics.ViewSwitch.radius + 2)
        case .tab: focusRing.path = CardShape.path(in: rect, radius: Metrics.ViewSwitch.segmentRadius)
        }
    }
}
