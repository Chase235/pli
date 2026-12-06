import Metal

/// The Metal device, command queue, pipelines and glyph atlas that every leaf shares.
/// Not thread safe: create it and its leaves on one thread and keep them there.
public final class Renderer {
    public let device: any MTLDevice
    public let atlas: GlyphAtlas
    let queue: any MTLCommandQueue
    let rectPipeline: any MTLRenderPipelineState
    let glyphPipeline: any MTLRenderPipelineState
    let blendTables = BlendTables()
    let glyphBudget = GlyphBudget()
    private var fontSets: [FontKey: WeakFontSet] = [:]
    private var nextFontID: UInt32 = 1

    private struct FontKey: Hashable {
        let pointSize: Double
        let scale: Double
    }

    private struct WeakFontSet {
        weak var value: FontSet?
    }

    public init(
        device: (any MTLDevice)? = MTLCreateSystemDefaultDevice(),
        grayscaleAtlasSide: Int = 512, colorAtlasSide: Int = 256, maxAtlasSide: Int = 4096
    ) throws(RenderError) {
        guard InstanceLayout.matchesShaders else { throw .pipelineCreation("instance layout differs from the shaders") }
        guard let device else { throw .noMetalDevice }
        guard let queue = device.makeCommandQueue() else { throw .commandQueueUnavailable }
        let library: any MTLLibrary
        do {
            library = try device.makeLibrary(source: Shaders.source, options: nil)
        } catch {
            throw .shaderCompilation(String(describing: error))
        }
        self.device = device
        self.queue = queue
        rectPipeline = try Self.pipeline(device, library, vertex: "rect_vertex", fragment: "rect_fragment", blend: false)
        glyphPipeline = try Self.pipeline(device, library, vertex: "glyph_vertex", fragment: "glyph_fragment", blend: true)
        atlas = try GlyphAtlas(
            device: device, grayscaleSide: grayscaleAtlasSide, colorSide: colorAtlasSide, maxSide: maxAtlasSide)
    }

    /// How many glyphs one refresh may shape and rasterize for the first time, 100 or so at the app's display link. A
    /// glyph past it draws blank and its rows build again on the next refresh, so one screen of new glyphs spreads
    /// over several refreshes and none takes a long turn (SPEC 8.2). Unlimited until set, as a capture is.
    public var newGlyphLimit: Int {
        get { glyphBudget.limit }
        set { glyphBudget.limit = max(1, newValue) }
    }

    /// Starts a display refresh's allowance of new glyphs. Call it once before the refresh draws its leaves.
    public func beginRefresh() {
        glyphBudget.begin()
    }

    /// The faces and caches for one size, shared by every leaf drawn at that size.
    func fontSet(pointSize: Double, scale: Double) throws(RenderError) -> FontSet {
        let key = FontKey(pointSize: pointSize, scale: scale)
        if let existing = fontSets[key]?.value { return existing }
        let set = try FontSet(id: nextFontID, pointSize: pointSize, scale: scale, atlas: atlas, budget: glyphBudget)
        nextFontID &+= 1
        fontSets = fontSets.filter { $0.value.value != nil }
        fontSets[key] = WeakFontSet(value: set)
        return set
    }

    private static func pipeline(
        _ device: any MTLDevice, _ library: any MTLLibrary, vertex: String, fragment: String, blend: Bool
    ) throws(RenderError) -> any MTLRenderPipelineState {
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: vertex)
        descriptor.fragmentFunction = library.makeFunction(name: fragment)
        guard descriptor.vertexFunction != nil, descriptor.fragmentFunction != nil else {
            throw .pipelineCreation("missing \(vertex) or \(fragment)")
        }
        let attachment = descriptor.colorAttachments[0]
        attachment?.pixelFormat = .bgra8Unorm
        if blend {
            attachment?.isBlendingEnabled = true
            attachment?.sourceRGBBlendFactor = .one
            attachment?.sourceAlphaBlendFactor = .one
            attachment?.destinationRGBBlendFactor = .oneMinusSourceAlpha
            attachment?.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        }
        do {
            return try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            throw .pipelineCreation(String(describing: error))
        }
    }
}
