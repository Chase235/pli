/// Compiled at runtime with `makeLibrary(source:)`, so building pli needs no Metal toolchain.
/// The structs mirror `Uniforms`, `RectInstance` and `GlyphInstance` in Instances.swift byte for byte.
enum Shaders {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float2 viewport;
        float2 origin;
        float2 cell;
        ushort2 cursor;
        ushort cursorSpan;
        ushort reserved;
        float4 cursorText;
    };

    struct RectInstance {
        short2 origin;
        ushort2 size;
        uchar4 color;
    };

    struct GlyphInstance {
        short2 origin;
        ushort2 size;
        ushort2 atlas;
        ushort2 cell;
        uchar4 color;
        ushort flags;
        ushort span;
    };

    constant ushort MODE_MASK = 3;
    constant ushort MODE_COLOR = 1;
    constant ushort MODE_SOLID = 2;
    constant ushort CLIP_X = 4;
    constant ushort RECOLOR = 8;

    static float4 clip_position(float2 p, constant Uniforms& u) {
        float2 s = u.origin + p;
        return float4(s.x / u.viewport.x * 2.0 - 1.0, 1.0 - s.y / u.viewport.y * 2.0, 0.0, 1.0);
    }

    struct RectOut {
        float4 position [[position]];
        half4 color [[flat]];
    };

    vertex RectOut rect_vertex(
        uint vid [[vertex_id]],
        uint iid [[instance_id]],
        const device RectInstance* rects [[buffer(0)]],
        constant Uniforms& u [[buffer(1)]]
    ) {
        RectInstance r = rects[iid];
        float2 corner = float2(float(vid & 1), float(vid >> 1));
        RectOut out;
        out.position = clip_position(float2(r.origin) + float2(r.size) * corner, u);
        out.color = half4(r.color) / 255.0h;
        return out;
    }

    fragment half4 rect_fragment(RectOut in [[stage_in]]) {
        return in.color;
    }

    struct GlyphOut {
        float4 position [[position]];
        float2 uv;
        half4 color [[flat]];
        ushort mode [[flat]];
    };

    vertex GlyphOut glyph_vertex(
        uint vid [[vertex_id]],
        uint iid [[instance_id]],
        const device GlyphInstance* glyphs [[buffer(0)]],
        constant Uniforms& u [[buffer(1)]]
    ) {
        GlyphInstance g = glyphs[iid];
        float2 corner = float2(float(vid & 1), float(vid >> 1));
        float2 origin = float2(g.origin);
        float2 p = origin + float2(g.size) * corner;
        float2 cell_min = float2(g.cell) * u.cell;
        float2 cell_max = cell_min + float2(u.cell.x * float(g.span), u.cell.y);
        p.y = clamp(p.y, cell_min.y, cell_max.y);
        if ((g.flags & CLIP_X) != 0) {
            p.x = clamp(p.x, cell_min.x, cell_max.x);
        }
        half4 c = half4(g.color) / 255.0h;
        bool under_cursor = g.cell.y == u.cursor.y && g.cell.x >= u.cursor.x
            && g.cell.x < u.cursor.x + u.cursorSpan;
        if ((g.flags & RECOLOR) != 0 && under_cursor) {
            c = half4(half3(u.cursorText.rgb), c.a);
        }
        GlyphOut out;
        out.position = clip_position(p, u);
        out.uv = float2(g.atlas) + (p - origin);
        out.color = half4(c.rgb * c.a, c.a);
        out.mode = g.flags & MODE_MASK;
        return out;
    }

    fragment half4 glyph_fragment(
        GlyphOut in [[stage_in]],
        texture2d<half> grayscale [[texture(0)]],
        texture2d<half> color [[texture(1)]]
    ) {
        constexpr sampler nearest(coord::pixel, address::clamp_to_edge, filter::nearest);
        if (in.mode == MODE_COLOR) {
            return color.sample(nearest, in.uv) * in.color.a;
        }
        if (in.mode == MODE_SOLID) {
            return in.color;
        }
        return in.color * grayscale.sample(nearest, in.uv).r;
    }
    """
}
