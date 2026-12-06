import AppKit
import CoreText

/// One terminal cell in device pixels, derived from SF Mono the way Ghostty derives it.
/// Positions count down from the top of the cell. The baseline counts up from its bottom.
public struct CellMetrics: Sendable, Hashable {
    public let pointSize: Double
    public let scale: Double
    public let width: Int
    public let height: Int
    public let baseline: Int
    public let underlinePosition: Int
    public let underlineThickness: Int
    public let strikethroughPosition: Int
    public let strikethroughThickness: Int
    public let faceWidth: Double
    public let faceHeight: Double

    public var pixelSize: Double { pointSize * scale }
    public var boxThickness: Int { underlineThickness }
    public var cursorThickness: Int { max(1, Int(scale.rounded())) }
    public var sizeInPoints: CGSize { CGSize(width: Double(width) / scale, height: Double(height) / scale) }

    public init(pointSize: Double, scale: Double) throws(RenderError) {
        let font = try Self.systemMonospacedFont(pointSize: pointSize, scale: scale, weight: .regular)
        try self.init(font: font, pointSize: pointSize, scale: scale)
    }

    static func validate(pointSize: Double, scale: Double) throws(RenderError) {
        guard scale.isFinite, scale >= 0.5, scale <= 8 else { throw .invalidScale(scale) }
        guard pointSize.isFinite, pointSize >= 4, pointSize <= 200 else { throw .invalidFontSize(pointSize) }
        guard pointSize * scale <= 512 else { throw .invalidFontSize(pointSize) }
    }

    static func systemMonospacedFont(
        pointSize: Double, scale: Double, weight: NSFont.Weight
    ) throws(RenderError) -> CTFont {
        try validate(pointSize: pointSize, scale: scale)
        let font = NSFont.monospacedSystemFont(ofSize: pointSize * scale, weight: weight) as CTFont
        guard CTFontGetSize(font) > 0 else { throw .fontUnavailable }
        return font
    }

    init(font: CTFont, pointSize: Double, scale: Double) throws(RenderError) {
        try Self.validate(pointSize: pointSize, scale: scale)
        let face = FaceMetrics(font: font)
        guard face.advance > 0, face.lineHeight > 0 else { throw .fontUnavailable }

        let cellWidth = max(1, face.advance.rounded())
        let cellHeight = max(1, face.lineHeight.rounded())
        // Ghostty, src/font/Metrics.zig:265-303: center the face in the rounded cell.
        let faceBaseline = face.lineGap / 2 - face.descent
        let baseline = (faceBaseline - (cellHeight - face.lineHeight) / 2).rounded()
        let topToBaseline = cellHeight - baseline

        let underlineThickness = max(1, face.underlineThickness.rounded(.up))
        let strikeThickness = max(1, face.strikethroughThickness.rounded(.up))
        let underlineTop = (topToBaseline - face.underlinePosition).rounded()
        let strikeTop = (topToBaseline - face.strikethroughPosition).rounded()

        let h = Int(cellHeight)
        let ulThick = min(Int(underlineThickness), h)
        let stThick = min(Int(strikeThickness), h)
        self.pointSize = pointSize
        self.scale = scale
        self.width = Int(cellWidth)
        self.height = h
        self.baseline = min(max(Int(baseline), 0), h - 1)
        self.underlineThickness = ulThick
        self.underlinePosition = min(max(Int(underlineTop), 0), h - ulThick)
        self.strikethroughThickness = stThick
        self.strikethroughPosition = min(max(Int(strikeTop), 0), h - stThick)
        self.faceWidth = face.advance
        self.faceHeight = face.lineHeight
    }
}

/// Unrounded face metrics in pixels, read from the font's own tables.
struct FaceMetrics {
    var advance: Double = 0
    var ascent: Double = 0
    var descent: Double = 0
    var lineGap: Double = 0
    var underlinePosition: Double = 0
    var underlineThickness: Double = 0
    var strikethroughPosition: Double = 0
    var strikethroughThickness: Double = 0

    var lineHeight: Double { ascent - descent + lineGap }

    // Ghostty, src/font/face/coretext.zig:570-806: hhea first unless the font asks for typo metrics.
    init(font: CTFont) {
        let size = CTFontGetSize(font)
        let head = FontTable(font, kCTFontTableHead)
        let unitsPerEm = Double(head?.uint16(at: 18) ?? UInt16(CTFontGetUnitsPerEm(font)))
        let perUnit = size / max(unitsPerEm, 1)
        let hhea = FontTable(font, kCTFontTableHhea)
        let os2 = FontTable(font, kCTFontTableOS2)
        let post = FontTable(font, kCTFontTablePost)

        let hheaMetrics = hhea.flatMap { t in
            t.int16(at: 4).flatMap { a in t.int16(at: 6).flatMap { d in t.int16(at: 8).map { (a, d, $0) } } }
        }
        let typo = os2.flatMap { t in
            t.int16(at: 68).flatMap { a in t.int16(at: 70).flatMap { d in t.int16(at: 72).map { (a, d, $0) } } }
        }
        let useTypo = ((os2?.uint16(at: 62) ?? 0) & (1 << 7)) != 0
        if let typo, useTypo {
            (ascent, descent, lineGap) = (Double(typo.0) * perUnit, Double(typo.1) * perUnit, Double(typo.2) * perUnit)
        } else if let h = hheaMetrics, h.0 != 0 || h.1 != 0 {
            (ascent, descent, lineGap) = (Double(h.0) * perUnit, Double(h.1) * perUnit, Double(h.2) * perUnit)
        } else if let typo, typo.0 != 0 || typo.1 != 0 {
            (ascent, descent, lineGap) = (Double(typo.0) * perUnit, Double(typo.1) * perUnit, Double(typo.2) * perUnit)
        } else {
            (ascent, descent, lineGap) = (CTFontGetAscent(font), -CTFontGetDescent(font), CTFontGetLeading(font))
        }

        let xHeight = os2.flatMap { $0.uint16(at: 0).map { $0 } }.flatMap { version in
            version >= 2 ? os2?.int16(at: 86).map { Double($0) * perUnit } : nil
        } ?? CTFontGetXHeight(font)
        let exHeight = xHeight > 0 ? xHeight : 0.75 * 0.75 * ascent

        let ulThickRaw = post?.int16(at: 10) ?? 0
        let ulPosRaw = post?.int16(at: 8) ?? 0
        underlineThickness = ulThickRaw > 0 ? Double(ulThickRaw) * perUnit : 0.15 * exHeight
        underlinePosition = (ulThickRaw == 0 && ulPosRaw == 0) ? -underlineThickness : Double(ulPosRaw) * perUnit

        let stThickRaw = os2?.int16(at: 26) ?? 0
        let stPosRaw = os2?.int16(at: 28) ?? 0
        strikethroughThickness = stThickRaw > 0 ? Double(stThickRaw) * perUnit : underlineThickness
        strikethroughPosition = (stThickRaw == 0 && stPosRaw == 0)
            ? (exHeight + strikethroughThickness) / 2 : Double(stPosRaw) * perUnit

        advance = Self.widestAsciiAdvance(font)
    }

    static func widestAsciiAdvance(_ font: CTFont) -> Double {
        var chars = (32..<127).map { UniChar($0) }
        var glyphs = [CGGlyph](repeating: 0, count: chars.count)
        _ = CTFontGetGlyphsForCharacters(font, &chars, &glyphs, chars.count)
        var advances = [CGSize](repeating: .zero, count: chars.count)
        CTFontGetAdvancesForGlyphs(font, .horizontal, &glyphs, &advances, chars.count)
        return advances.reduce(0) { max($0, $1.width) }
    }
}

/// A big-endian view of one sfnt table with every read bounds checked.
struct FontTable {
    private let bytes: [UInt8]

    init?(_ font: CTFont, _ tag: Int) {
        guard let data = CTFontCopyTable(font, CTFontTableTag(tag), []) else { return nil }
        let length = CFDataGetLength(data)
        guard length > 0, let base = CFDataGetBytePtr(data) else { return nil }
        bytes = Array(UnsafeBufferPointer(start: base, count: length))
    }

    func uint16(at offset: Int) -> UInt16? {
        guard offset >= 0, offset + 1 < bytes.count else { return nil }
        return UInt16(bytes[offset]) << 8 | UInt16(bytes[offset + 1])
    }

    func int16(at offset: Int) -> Int16? {
        uint16(at: offset).map { Int16(bitPattern: $0) }
    }
}
