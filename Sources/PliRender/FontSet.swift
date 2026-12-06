import AppKit
import CoreText

/// Where one cell's glyph lives in the shared atlas, placed relative to the cell's top-left corner.
struct AtlasGlyph {
    var atlasX: UInt16 = 0
    var atlasY: UInt16 = 0
    var width: UInt16 = 0
    var height: UInt16 = 0
    var offsetX: Int16 = 0
    var offsetY: Int16 = 0
    var flags: UInt16 = 0

    var isResolved: Bool { flags & GlyphFlag.resolved != 0 }
    var isEmpty: Bool { width == 0 || height == 0 }

    static let empty = AtlasGlyph(flags: GlyphFlag.resolved)
}

/// A grapheme cluster as a dictionary key. Most clusters fit inline, longer ones spill to an array.
struct ClusterKey: Hashable {
    var a: UInt32 = 0, b: UInt32 = 0, c: UInt32 = 0, d: UInt32 = 0
    var count: UInt8 = 0
    var style: UInt8 = 0
    var long: [UInt32]?

    init(_ codepoints: UnsafeBufferPointer<UInt32>, style: Int, wide: Bool) {
        self.style = UInt8(style) | (wide ? 0x80 : 0)
        count = UInt8(min(codepoints.count, 255))
        if codepoints.count > 4 {
            long = Array(codepoints)
            return
        }
        for (index, value) in codepoints.enumerated() {
            switch index {
            case 0: a = value
            case 1: b = value
            case 2: c = value
            default: d = value
            }
        }
    }
}

/// How a cluster asks to be drawn, after UTS #51: a variation selector decides, an emoji
/// modifier asks for emoji, and otherwise the first scalar's default holds.
enum Presentation: Sendable, Equatable {
    case text
    case emoji

    static func of(_ cp: UInt32) -> Presentation {
        Unicode.Scalar(cp)?.properties.isEmojiPresentation == true ? .emoji : .text
    }

    static func of(_ cps: UnsafeBufferPointer<UInt32>) -> Presentation {
        var modified = false
        for cp in cps {
            if cp == 0xFE0F { return .emoji }
            if cp == 0xFE0E { return .text }
            if (0x1F3FB...0x1F3FF).contains(cp) { modified = true }
        }
        if modified { return .emoji }
        return cps.first.map { of($0) } ?? .text
    }
}

/// The four SF Mono faces at one pixel size, the fallback faces SPEC 8.2 lists, and every glyph
/// cache built on them. Fallback walks that fixed list by cmap lookup and never asks Core Text
/// to search, because `CTFontCreateForString` grows a process-wide cache for every codepoint it
/// is asked about, about 155 bytes each in a probe. Text presentation never reaches the color
/// face. A codepoint no face draws shows U+FFFD.
///
/// Caches of atlas positions empty when the atlas generation moves on. Every cache also empties
/// at its limit, because codepoints that share one atlas entry, such as the replacement glyph,
/// never fill the atlas.
final class FontSet {
    let id: UInt32
    let metrics: CellMetrics
    let smoothing: Bool
    private let atlas: GlyphAtlas
    let budget: GlyphBudget
    private let primary: [Face]
    private var fallbacks: [FallbackSlot]
    let ascii: UnsafeMutablePointer<AtlasGlyph>
    private var codepoints: [UInt64: AtlasGlyph] = [:]
    private var clusters: [ClusterKey: AtlasGlyph] = [:]
    private var decorations: [AtlasGlyph]
    private var clusterCount: UInt32 = 0
    private var units: [UniChar] = [0, 0]
    private var glyphs: [CGGlyph] = [0, 0]
    private(set) var generation: UInt64

    static let styles = 4
    static let asciiCount = 128
    static let lookupLimit = 8192
    static let clusterLimit = 1024
    static let replacement: UInt32 = 0xFFFD

    /// SPEC 8.2's fallback order after SF Mono. The faces after PingFang SC serve Hangul, Hebrew
    /// and Arabic, Devanagari, Thai and Armenian, with Core Text's own choice for each where it
    /// loads by name. Only emoji presentation uses the last, the color face, and it searches that
    /// face first.
    static let fallbackNames = [
        "Menlo-Regular", "STIXTwoMath-Regular", "AppleSymbols", "HiraginoSans-W3", "PingFangSC-Regular",
        "AppleSDGothicNeo-Regular", "CourierNewPSMT", "KohinoorDevanagari-Regular", "Ayuthaya",
        "NotoSansArmenian-Regular", "AppleColorEmoji",
    ]
    private static let textFallbacks = styles..<(styles + fallbackNames.count - 1)
    private static let emojiFace = styles + fallbackNames.count - 1

    var cachedEntries: (codepoints: Int, clusters: Int) {
        (codepoints.count, clusters.count)
    }

    var cachedCapacity: (codepoints: Int, clusters: Int) {
        (codepoints.capacity, clusters.capacity)
    }

    private struct Face {
        let font: CTFont
        let isColor: Bool
        let isPrimary: Bool
        let name: String
    }

    private enum FallbackSlot {
        case unloaded
        case missing
        case loaded(Face)
    }

    init(id: UInt32, pointSize: Double, scale: Double, atlas: GlyphAtlas, budget: GlyphBudget = GlyphBudget()) throws(RenderError) {
        let regular = try CellMetrics.systemMonospacedFont(pointSize: pointSize, scale: scale, weight: .regular)
        let bold = try CellMetrics.systemMonospacedFont(pointSize: pointSize, scale: scale, weight: .bold)
        let size = CTFontGetSize(regular)
        let italic = CTFontCreateCopyWithSymbolicTraits(regular, size, nil, .traitItalic, .traitItalic) ?? regular
        let boldItalic = CTFontCreateCopyWithSymbolicTraits(bold, size, nil, .traitItalic, .traitItalic) ?? bold
        metrics = try CellMetrics(font: regular, pointSize: pointSize, scale: scale)
        self.id = id
        self.atlas = atlas
        self.budget = budget
        smoothing = scale < 1.5
        primary = [regular, bold, italic, boldItalic].map {
            Face(font: $0, isColor: false, isPrimary: true, name: CTFontCopyPostScriptName($0) as String)
        }
        fallbacks = Array(repeating: .unloaded, count: Self.fallbackNames.count)
        ascii = .allocate(capacity: Self.styles * Self.asciiCount)
        ascii.initialize(repeating: AtlasGlyph(), count: Self.styles * Self.asciiCount)
        decorations = [AtlasGlyph](repeating: AtlasGlyph(), count: Decoration.allCases.count)
        generation = atlas.generation
    }

    deinit {
        ascii.deinitialize(count: Self.styles * Self.asciiCount)
        ascii.deallocate()
    }

    /// Empties the caches of atlas positions when the atlas has been reset since they were filled.
    func synchronize() {
        guard generation != atlas.generation else { return }
        ascii.update(repeating: AtlasGlyph(), count: Self.styles * Self.asciiCount)
        codepoints.removeAll(keepingCapacity: true)
        clusters.removeAll(keepingCapacity: true)
        decorations = [AtlasGlyph](repeating: AtlasGlyph(), count: Decoration.allCases.count)
        clusterCount = 0
        generation = atlas.generation
    }

    func glyph(codepoint cp: UInt32, style: Int, wide: Bool) throws(RenderError) -> AtlasGlyph {
        if cp < 128, !wide {
            let slot = style * Self.asciiCount + Int(cp)
            if ascii[slot].isResolved { return ascii[slot] }
            guard allowed(cp) else { return AtlasGlyph() }
            let resolved = try resolve(cp, style: style, span: 1, presentation: .text)
            ascii[slot] = resolved
            return resolved
        }
        let key = UInt64(cp) << 8 | UInt64(style) << 1 | (wide ? 1 : 0)
        if let cached = codepoints[key] { return cached }
        guard allowed(cp) else { return AtlasGlyph() }
        let resolved = try resolve(cp, style: style, span: wide ? 2 : 1, presentation: .of(cp))
        Self.remember(resolved, for: key, in: &codepoints, limit: Self.lookupLimit)
        return resolved
    }

    func cluster(_ cps: UnsafeBufferPointer<UInt32>, style: Int, wide: Bool) throws(RenderError) -> AtlasGlyph {
        let key = ClusterKey(cps, style: style, wide: wide)
        if let cached = clusters[key] { return cached }
        guard budget.take() else { return AtlasGlyph() }
        let resolved = try resolveCluster(cps, style: style, span: wide ? 2 : 1)
        Self.remember(resolved, for: key, in: &clusters, limit: Self.clusterLimit)
        return resolved
    }

    /// Whether this refresh may make the glyph for `cp`. A blank codepoint makes none, so it never spends the
    /// allowance. A glyph refused is neither resolved nor cached, and the rows that asked for it build again.
    private func allowed(_ cp: UInt32) -> Bool {
        cp == 0 || cp == 0x20 || cp == 0xA0 || budget.take()
    }

    private static func remember<Key: Hashable, Value>(
        _ value: Value, for key: Key, in cache: inout [Key: Value], limit: Int
    ) {
        if cache.count >= limit { cache.removeAll(keepingCapacity: true) }
        cache[key] = value
    }

    func decoration(_ kind: Decoration) throws(RenderError) -> AtlasGlyph {
        let index = Int(kind.rawValue)
        if decorations[index].isResolved { return decorations[index] }
        let canvas = Sprites.decoration(kind, metrics: metrics)
        let key = GlyphAtlas.Key(font: id, glyph: kind.rawValue, variant: Variant.decoration)
        let glyph = try store(canvas, key: key)
        decorations[index] = glyph
        return glyph
    }

    func primaryFont(style: Int) -> CTFont {
        primary[min(max(style, 0), Self.styles - 1)].font
    }

    /// The face that draws `cp` and whether it draws U+FFFD in its place, or nil when nothing draws.
    func face(codepoint cp: UInt32, style: Int, presentation: Presentation) -> (name: String, replaced: Bool)? {
        guard let choice = choose(cp, style: style, presentation: presentation), let face = face(choice.face) else {
            return nil
        }
        return (face.name, choice.replaced)
    }

    private enum Variant {
        static let glyph: UInt32 = 0
        static let sprite: UInt32 = 1 << 4
        static let decoration: UInt32 = 2 << 4
        static let cluster: UInt32 = 3 << 4

        static func make(_ kind: UInt32, face: Int, span: Int) -> UInt32 {
            kind | UInt32(span & 0xF) | UInt32(face) << 8
        }
    }

    private func face(_ index: Int) -> Face? {
        if index < Self.styles { return primary[index] }
        let slot = index - Self.styles
        switch fallbacks[slot] {
        case .loaded(let face): return face
        case .missing: return nil
        case .unloaded:
            guard let font = Self.load(Self.fallbackNames[slot], size: CTFontGetSize(primary[0].font)) else {
                fallbacks[slot] = .missing
                return nil
            }
            let face = Face(
                font: font, isColor: CTFontGetSymbolicTraits(font).contains(.traitColorGlyphs), isPrimary: false,
                name: Self.fallbackNames[slot])
            fallbacks[slot] = .loaded(face)
            return face
        }
    }

    /// Loads a face by PostScript name, or nil when this Mac lacks it. A mandatory name keeps
    /// Core Text from substituting another family.
    private static func load(_ name: String, size: CGFloat) -> CTFont? {
        let descriptor = CTFontDescriptorCreateWithAttributes([kCTFontNameAttribute: name] as CFDictionary)
        let mandatory = Set([kCTFontNameAttribute as String]) as CFSet
        guard let matched = CTFontDescriptorCreateMatchingFontDescriptor(descriptor, mandatory) else { return nil }
        let font = CTFontCreateWithFontDescriptor(matched, size, nil)
        return CTFontCopyPostScriptName(font) as String == name ? font : nil
    }

    /// The glyph `face` maps `cp` to, or 0.
    private func glyphIndex(_ face: Face, _ cp: UInt32) -> CGGlyph {
        guard Unicode.Scalar(cp) != nil else { return 0 }
        var count = 1
        if cp > 0xFFFF {
            units[0] = UniChar(0xD800 + ((cp - 0x10000) >> 10))
            units[1] = UniChar(0xDC00 + ((cp - 0x10000) & 0x3FF))
            count = 2
        } else {
            units[0] = UniChar(cp)
        }
        glyphs[0] = 0
        guard CTFontGetGlyphsForCharacters(face.font, &units, &glyphs, count) else { return 0 }
        return glyphs[0]
    }

    /// Calls `body` with each face index in the order `presentation` searches, until it returns true.
    private func forEachFace(style: Int, presentation: Presentation, _ body: (Int) -> Bool) {
        if presentation == .emoji, body(Self.emojiFace) { return }
        if body(style) { return }
        for index in Self.textFallbacks where body(index) { return }
    }

    private func choose(_ cp: UInt32, style: Int, presentation: Presentation) -> (face: Int, glyph: CGGlyph, replaced: Bool)? {
        guard let scalar = Unicode.Scalar(cp), !Self.drawsNothing(scalar) else { return nil }
        var found: (Int, CGGlyph)?
        forEachFace(style: style, presentation: presentation) { index in
            guard let face = face(index) else { return false }
            let glyph = glyphIndex(face, cp)
            if glyph != 0 { found = (index, glyph) }
            return glyph != 0
        }
        if let found { return (found.0, found.1, false) }
        forEachFace(style: style, presentation: .text) { index in
            guard let face = face(index) else { return false }
            let glyph = glyphIndex(face, Self.replacement)
            if glyph != 0 { found = (index, glyph) }
            return glyph != 0
        }
        return found.map { ($0.0, $0.1, true) }
    }

    /// Spaces, controls and default-ignorable codepoints draw nothing, even where a face maps
    /// them to a visible placeholder.
    private static func drawsNothing(_ scalar: Unicode.Scalar) -> Bool {
        let properties = scalar.properties
        if properties.isDefaultIgnorableCodePoint || properties.isWhitespace { return true }
        switch properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .spaceSeparator: return true
        default: return false
        }
    }

    private func resolve(_ cp: UInt32, style: Int, span: Int, presentation: Presentation) throws(RenderError) -> AtlasGlyph {
        if cp == 0 || cp == 0x20 || cp == 0xA0 { return .empty }
        if let canvas = Sprites.render(cp, metrics: metrics, span: span) {
            let key = GlyphAtlas.Key(font: id, glyph: cp, variant: Variant.make(Variant.sprite, face: 0, span: span))
            return try store(canvas, key: key)
        }
        guard let choice = choose(cp, style: style, presentation: presentation) else { return .empty }
        return try rasterize(faceIndex: choice.face, glyph: choice.glyph, span: span)
    }

    private func rasterize(faceIndex: Int, glyph: CGGlyph, span: Int) throws(RenderError) -> AtlasGlyph {
        let key = GlyphAtlas.Key(
            font: id, glyph: UInt32(glyph), variant: Variant.make(Variant.glyph, face: faceIndex, span: span))
        guard let face = face(faceIndex) else { return .empty }
        if let region = atlas.region(for: key) {
            return placedGlyph(region, origin: placement(face: face, glyph: glyph, span: span))
        }
        let place = placement(face: face, glyph: glyph, span: span)
        guard place.width > 0, place.height > 0 else { return .empty }
        var g = glyph
        let bitmap = draw(place: place, color: face.isColor) { ctx in
            var position = CGPoint.zero
            CTFontDrawGlyphs(face.font, &g, &position, 1, ctx)
        }
        let region = try insert(bitmap, color: face.isColor, place: place, key: key)
        return placedGlyph(region, origin: place)
    }

    /// The pixel box a glyph occupies and the transform that draws it there.
    private struct Placement {
        var x = 0, y = 0, width = 0, height = 0
        var transform = CGAffineTransform.identity
        var clipX = true
    }

    // Ghostty, src/font/face/coretext.zig:336-420: center the face in the rounded cell,
    // keep subpixel position in the bitmap, pad by a pixel when smoothing thickens stems.
    private func placement(face: Face, glyph: CGGlyph, span: Int) -> Placement {
        var g = glyph
        var rect = CGRect.zero
        CTFontGetBoundingRectsForGlyphs(face.font, .horizontal, &g, &rect, 1)
        var advance = CGSize.zero
        CTFontGetAdvancesForGlyphs(face.font, .horizontal, &g, &advance, 1)
        return place(bounds: rect, advance: advance.width, isPrimary: face.isPrimary, isColor: face.isColor,
                     isItalic: CTFontGetSymbolicTraits(face.font).contains(.traitItalic), span: span)
    }

    private func place(
        bounds rect: CGRect, advance: CGFloat, isPrimary: Bool, isColor: Bool, isItalic: Bool, span: Int
    ) -> Placement {
        guard rect.width > 0, rect.height > 0, rect.width.isFinite, rect.height.isFinite else { return Placement() }
        let cellWidth = CGFloat(metrics.width), cellHeight = CGFloat(metrics.height)
        let spanWidth = cellWidth * CGFloat(span)
        let baseline = CGFloat(metrics.baseline)
        var x = rect.origin.x, y = rect.origin.y + baseline
        var width = rect.width, height = rect.height
        var scale: CGFloat = 1
        if isColor || (!isPrimary && (width > spanWidth || height > cellHeight)) {
            scale = min(spanWidth / width, cellHeight / height, 1)
            width *= scale
            height *= scale
            x = (spanWidth - width) / 2
            y = isColor ? (cellHeight - height) / 2
                : min(max(rect.origin.y * scale + baseline, 0), cellHeight - height)
        } else if isPrimary {
            var dx = (cellWidth - metrics.faceWidth) / 2
            if dx < 0 { dx -= dx.rounded(.towardZero) }
            x += dx + (spanWidth - cellWidth) / 2
        } else {
            // A fallback face's advance and baseline differ from the cell's, so the glyph is
            // centered by its advance and then pushed back inside the cell.
            x += (spanWidth - advance) / 2
            x = min(max(x, 0), spanWidth - width)
            y = min(max(y, 0), cellHeight - height)
        }
        if isColor {
            width = width.rounded()
            height = height.rounded()
            x = x.rounded()
            y = y.rounded()
        }
        let pad: CGFloat = smoothing && !isColor ? 1 : 0
        let fx = x - x.rounded(.down), fy = y - y.rounded(.down)
        var p = Placement()
        p.x = Int(x.rounded(.down) - pad)
        p.y = Int(y.rounded(.down) - pad)
        p.width = Int((width + fx).rounded(.up) + 2 * pad)
        p.height = Int((height + fy).rounded(.up) + 2 * pad)
        p.transform = CGAffineTransform(translationX: fx + pad, y: fy + pad)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -rect.origin.x, y: -rect.origin.y)
        p.clipX = !isItalic
        return p
    }

    private func draw(place: Placement, color: Bool, body: (CGContext) -> Void) -> [UInt8] {
        let bytesPerPixel = color ? 4 : 1
        var pixels = [UInt8](repeating: 0, count: place.width * place.height * bytesPerPixel)
        pixels.withUnsafeMutableBytes { raw in
            guard let base = raw.baseAddress else { return }
            let context: CGContext?
            if color {
                context = CGContext(
                    data: base, width: place.width, height: place.height, bitsPerComponent: 8,
                    bytesPerRow: place.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue)
            } else {
                context = CGContext(
                    data: base, width: place.width, height: place.height, bitsPerComponent: 8,
                    bytesPerRow: place.width, space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)
            }
            guard let ctx = context else { return }
            ctx.setAllowsFontSmoothing(true)
            ctx.setShouldSmoothFonts(smoothing && !color)
            ctx.setAllowsFontSubpixelPositioning(true)
            ctx.setShouldSubpixelPositionFonts(true)
            ctx.setAllowsFontSubpixelQuantization(false)
            ctx.setShouldSubpixelQuantizeFonts(false)
            ctx.setAllowsAntialiasing(true)
            ctx.setShouldAntialias(true)
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.concatenate(place.transform)
            body(ctx)
        }
        return pixels
    }

    private func insert(
        _ pixels: [UInt8], color: Bool, place: Placement, key: GlyphAtlas.Key
    ) throws(RenderError) -> GlyphAtlas.Region {
        let kind: GlyphAtlas.Kind = color ? .color : .grayscale
        return try Self.insert(pixels, into: atlas, key: key, kind: kind, width: place.width, height: place.height)
    }

    private static func insert(
        _ pixels: [UInt8], into atlas: GlyphAtlas, key: GlyphAtlas.Key, kind: GlyphAtlas.Kind, width: Int, height: Int
    ) throws(RenderError) -> GlyphAtlas.Region {
        let bytesPerRow = width * (kind == .color ? 4 : 1)
        let result: Result<GlyphAtlas.Region, RenderError> = pixels.withUnsafeBytes { raw in
            do throws(RenderError) {
                return .success(try atlas.insert(
                    key, kind: kind, width: width, height: height, pixels: raw, bytesPerRow: bytesPerRow))
            } catch {
                return .failure(error)
            }
        }
        return try result.get()
    }

    private func placedGlyph(_ region: GlyphAtlas.Region, origin place: Placement) -> AtlasGlyph {
        guard region.width > 0, region.height > 0 else { return .empty }
        var flags = GlyphFlag.resolved | (region.kind == .color ? GlyphFlag.color : GlyphFlag.grayscale)
        if place.clipX { flags |= GlyphFlag.clipX }
        return AtlasGlyph(
            atlasX: UInt16(region.x), atlasY: UInt16(region.y),
            width: UInt16(region.width), height: UInt16(region.height),
            offsetX: Int16(clamping: place.x),
            offsetY: Int16(clamping: metrics.height - (place.y + place.height)),
            flags: flags)
    }

    private func store(_ canvas: Canvas, key: GlyphAtlas.Key) throws(RenderError) -> AtlasGlyph {
        guard let ink = canvas.inkBounds() else { return .empty }
        let pixels = canvas.crop(x: ink.x, y: ink.y, width: ink.width, height: ink.height)
        let region = try Self.insert(pixels, into: atlas, key: key, kind: .grayscale, width: ink.width, height: ink.height)
        return AtlasGlyph(
            atlasX: UInt16(region.x), atlasY: UInt16(region.y),
            width: UInt16(region.width), height: UInt16(region.height),
            offsetX: Int16(clamping: ink.x), offsetY: Int16(clamping: ink.y),
            flags: GlyphFlag.resolved | GlyphFlag.grayscale | GlyphFlag.clipX)
    }

    /// Shapes a cluster with the first face, in presentation order, that maps every scalar
    /// other than default-ignorable ones, so Core Text never searches for a fallback. With no
    /// such face the cluster draws as its first visible scalar alone.
    private func resolveCluster(_ cps: UnsafeBufferPointer<UInt32>, style: Int, span: Int) throws(RenderError) -> AtlasGlyph {
        let presentation = Presentation.of(cps)
        var chosen: Int?
        forEachFace(style: style, presentation: presentation) { index in
            guard let face = face(index) else { return false }
            for cp in cps where glyphIndex(face, cp) == 0 {
                guard let scalar = Unicode.Scalar(cp), scalar.properties.isDefaultIgnorableCodePoint else { return false }
            }
            chosen = index
            return true
        }
        guard let index = chosen, let face = face(index) else {
            let base = cps.first { Unicode.Scalar($0).map { !$0.properties.isDefaultIgnorableCodePoint } ?? false }
            guard let base else { return .empty }
            return try resolve(base, style: style, span: span, presentation: presentation)
        }
        var string = ""
        for cp in cps {
            guard let scalar = Unicode.Scalar(cp) else { continue }
            if glyphIndex(face, cp) != 0 || !scalar.properties.isDefaultIgnorableCodePoint {
                string.unicodeScalars.append(scalar)
            }
        }
        guard !string.isEmpty,
              let attributed = CFAttributedStringCreate(nil, string as CFString, [kCTFontAttributeName: face.font] as CFDictionary)
        else { return .empty }
        let line = CTLineCreateWithAttributedString(attributed)
        let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
        let advance = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let place = self.place(
            bounds: bounds, advance: advance, isPrimary: face.isPrimary, isColor: face.isColor,
            isItalic: face.isPrimary && style >= 2, span: span)
        guard place.width > 0, place.height > 0 else { return .empty }
        clusterCount &+= 1
        let key = GlyphAtlas.Key(font: id, glyph: clusterCount, variant: Variant.make(Variant.cluster, face: index, span: span))
        let bitmap = draw(place: place, color: face.isColor) { ctx in
            ctx.textPosition = .zero
            CTLineDraw(line, ctx)
        }
        let region = try insert(bitmap, color: face.isColor, place: place, key: key)
        return placedGlyph(region, origin: place)
    }
}
