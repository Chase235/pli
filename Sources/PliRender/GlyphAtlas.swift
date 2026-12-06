import Metal

/// The one atlas every leaf shares: R8 coverage for text and sprites, BGRA8 for color glyphs.
/// Each page packs shelves and doubles its side when full. Growth and reset swap in new
/// textures, so frames already in flight keep the pixels they were encoded with. Each page also
/// keeps a CPU copy of its pixels, which the CPU path draws from.
public final class GlyphAtlas {
    public enum Kind: Sendable, Hashable {
        case grayscale
        case color
    }

    public struct Key: Hashable, Sendable {
        public var font: UInt32
        public var glyph: UInt32
        public var variant: UInt32

        public init(font: UInt32, glyph: UInt32, variant: UInt32 = 0) {
            self.font = font
            self.glyph = glyph
            self.variant = variant
        }
    }

    public struct Region: Hashable, Sendable {
        public let kind: Kind
        public let x: Int
        public let y: Int
        public let width: Int
        public let height: Int
    }

    public let maxSide: Int
    /// BGRA texels cost four times as much, so the color page stops at half the side.
    public let maxColorSide: Int
    public private(set) var generation: UInt64 = 0
    public var grayscaleTexture: any MTLTexture { gray.texture }
    public var colorTexture: any MTLTexture { color.texture }
    public var grayscaleSide: Int { gray.packer.side }
    public var colorSide: Int { color.packer.side }
    public var count: Int { regions.count }

    private let device: any MTLDevice
    private let initialSides: (gray: Int, color: Int)
    private var gray: Page
    private var color: Page
    private var regions: [Key: Region] = [:]

    public init(
        device: any MTLDevice, grayscaleSide: Int = 512, colorSide: Int = 256, maxSide: Int = 4096
    ) throws(RenderError) {
        for side in [grayscaleSide, colorSide, maxSide] {
            guard side >= 16, side <= 16384, side & (side - 1) == 0 else { throw .invalidAtlasSize(side) }
        }
        guard grayscaleSide <= maxSide else { throw .invalidAtlasSize(grayscaleSide) }
        guard colorSide <= maxSide else { throw .invalidAtlasSize(colorSide) }
        self.device = device
        self.maxSide = maxSide
        maxColorSide = max(colorSide, maxSide / 2)
        initialSides = (grayscaleSide, colorSide)
        gray = try Page(device: device, side: grayscaleSide, kind: .grayscale)
        color = try Page(device: device, side: colorSide, kind: .color)
    }

    public func region(for key: Key) -> Region? {
        regions[key]
    }

    /// Stores a bitmap under `key` and returns where it lives. A key already stored returns its region.
    /// R8 bitmaps hold coverage, BGRA8 bitmaps hold premultiplied sRGB.
    public func insert(
        _ key: Key, kind: Kind, width: Int, height: Int, pixels: UnsafeRawBufferPointer, bytesPerRow: Int
    ) throws(RenderError) -> Region {
        if let existing = regions[key] { return existing }
        guard width >= 0, height >= 0 else { throw .invalidGlyphBitmap }
        if width == 0 || height == 0 {
            let empty = Region(kind: kind, x: 0, y: 0, width: 0, height: 0)
            regions[key] = empty
            return empty
        }
        let limit = kind == .grayscale ? maxSide : maxColorSide
        guard width <= limit, height <= limit else { throw .glyphTooLarge(width: width, height: height) }
        let page = kind == .grayscale ? gray : color
        guard bytesPerRow >= width * page.bytesPerPixel,
              pixels.count >= bytesPerRow * (height - 1) + width * page.bytesPerPixel,
              let base = pixels.baseAddress
        else { throw .invalidGlyphBitmap }

        var origin = page.packer.allocate(width: width, height: height)
        while origin == nil {
            let side = page.packer.side * 2
            guard side <= limit else { throw .atlasFull }
            try page.grow(device: device, to: side)
            origin = page.packer.allocate(width: width, height: height)
        }
        guard let origin else { throw .atlasFull }
        page.write(x: origin.x, y: origin.y, width: width, height: height, from: base, bytesPerRow: bytesPerRow)
        let region = Region(kind: kind, x: origin.x, y: origin.y, width: width, height: height)
        regions[key] = region
        return region
    }

    /// The CPU copy of a page, valid until the next insert or reset. Rows are `side` pixels apart.
    func pixels(_ kind: Kind) -> (base: UnsafePointer<UInt8>, side: Int) {
        let page = kind == .grayscale ? gray : color
        return (UnsafePointer(page.pixels), page.packer.side)
    }

    /// Drops every glyph and starts over at the initial sides. Callers rebuild from `generation`.
    public func reset() throws(RenderError) {
        gray = try Page(device: device, side: initialSides.gray, kind: .grayscale)
        color = try Page(device: device, side: initialSides.color, kind: .color)
        regions.removeAll(keepingCapacity: true)
        generation &+= 1
    }
}

private final class Page {
    var texture: any MTLTexture
    var packer: ShelfPacker
    private(set) var pixels: UnsafeMutablePointer<UInt8>
    let format: MTLPixelFormat
    let bytesPerPixel: Int

    init(device: any MTLDevice, side: Int, kind: GlyphAtlas.Kind) throws(RenderError) {
        format = kind == .grayscale ? .r8Unorm : .bgra8Unorm
        bytesPerPixel = kind == .grayscale ? 1 : 4
        texture = try Self.makeTexture(device: device, side: side, format: format)
        packer = ShelfPacker(side: side)
        pixels = .allocate(capacity: side * side * bytesPerPixel)
        pixels.initialize(repeating: 0, count: side * side * bytesPerPixel)
    }

    deinit {
        pixels.deallocate()
    }

    /// Copies a bitmap into the CPU copy, then from there into the texture.
    func write(x: Int, y: Int, width: Int, height: Int, from source: UnsafeRawPointer, bytesPerRow: Int) {
        let rowBytes = width * bytesPerPixel
        let pageRow = packer.side * bytesPerPixel
        let origin = pixels + y * pageRow + x * bytesPerPixel
        for row in 0..<height {
            (origin + row * pageRow).update(
                from: (source + row * bytesPerRow).assumingMemoryBound(to: UInt8.self), count: rowBytes)
        }
        texture.replace(
            region: MTLRegionMake2D(x, y, width, height), mipmapLevel: 0, withBytes: origin, bytesPerRow: pageRow)
    }

    func grow(device: any MTLDevice, to side: Int) throws(RenderError) {
        let replacement = try Self.makeTexture(device: device, side: side, format: format)
        let oldSide = packer.side
        let grown = UnsafeMutablePointer<UInt8>.allocate(capacity: side * side * bytesPerPixel)
        grown.initialize(repeating: 0, count: side * side * bytesPerPixel)
        for row in 0..<oldSide {
            (grown + row * side * bytesPerPixel).update(
                from: pixels + row * oldSide * bytesPerPixel, count: oldSide * bytesPerPixel)
        }
        replacement.replace(
            region: MTLRegionMake2D(0, 0, oldSide, oldSide), mipmapLevel: 0, withBytes: grown,
            bytesPerRow: side * bytesPerPixel)
        pixels.deallocate()
        pixels = grown
        texture = replacement
        packer.grow(to: side)
    }

    static func makeTexture(device: any MTLDevice, side: Int, format: MTLPixelFormat) throws(RenderError) -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: side, height: side, mipmapped: false)
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else { throw .textureCreationFailed }
        return texture
    }
}

/// Best-fit shelves: a glyph joins the lowest shelf that is tall enough and not far too tall.
struct ShelfPacker {
    private(set) var side: Int
    private var shelves: [Shelf] = []
    private var bottom = 0

    private struct Shelf {
        let y: Int
        let height: Int
        var x: Int
    }

    init(side: Int) {
        self.side = side
    }

    mutating func allocate(width: Int, height: Int) -> (x: Int, y: Int)? {
        guard width > 0, height > 0, width <= side, height <= side else { return nil }
        var chosen: Int?
        for index in shelves.indices {
            let shelf = shelves[index]
            guard shelf.height >= height, shelf.height <= height + height / 2 + 2, side - shelf.x >= width else {
                continue
            }
            if let best = chosen, shelves[best].height <= shelf.height { continue }
            chosen = index
        }
        if let index = chosen {
            let x = shelves[index].x
            shelves[index].x += width
            return (x, shelves[index].y)
        }
        guard side - bottom >= height else { return nil }
        let y = bottom
        shelves.append(Shelf(y: y, height: height, x: width))
        bottom += height
        return (0, y)
    }

    mutating func grow(to newSide: Int) {
        side = max(side, newSide)
    }
}
