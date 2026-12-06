import simd

/// Layouts shared with Shaders.swift. Swift lays out these trivial structs in declaration
/// order with natural alignment, the C rule. `Renderer.init` checks the offsets at runtime.
struct Uniforms {
    var viewport: SIMD2<Float> = .zero
    var origin: SIMD2<Float> = .zero
    var cell: SIMD2<Float> = .zero
    var cursorColumn: UInt16 = .max
    var cursorRow: UInt16 = .max
    var cursorSpan: UInt16 = 0
    var reserved: UInt16 = 0
    var cursorText: SIMD4<Float> = .zero
}

struct RectInstance {
    var x: Int16
    var y: Int16
    var width: UInt16
    var height: UInt16
    var color: UInt32
}

struct GlyphInstance {
    var x: Int16
    var y: Int16
    var width: UInt16
    var height: UInt16
    var atlasX: UInt16
    var atlasY: UInt16
    var column: UInt16
    var row: UInt16
    var color: UInt32
    var flags: UInt16
    var span: UInt16
}

enum GlyphFlag {
    static let grayscale: UInt16 = 0
    static let color: UInt16 = 1
    static let solid: UInt16 = 2
    static let clipX: UInt16 = 4
    static let recolor: UInt16 = 8
    static let resolved: UInt16 = 0x8000
    static let shaderMask: UInt16 = 0x7FFF
}

enum InstanceLayout {
    static var matchesShaders: Bool {
        MemoryLayout<RectInstance>.stride == 12
            && MemoryLayout<GlyphInstance>.stride == 24
            && MemoryLayout<GlyphInstance>.offset(of: \.color) == 16
            && MemoryLayout<GlyphInstance>.offset(of: \.flags) == 20
            && MemoryLayout<Uniforms>.size == 48
            && MemoryLayout<Uniforms>.offset(of: \.cursorColumn) == 24
            && MemoryLayout<Uniforms>.offset(of: \.cursorText) == 32
    }
}
