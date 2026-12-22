// 液态玻璃的着色器，从 Liquid Glass UI（https://github.com/bilalgursen/liquid-glass）的 engine.ts
// 由 WebGL2 翻成 Metal，公式和数值照原样（改过的几处写了原因）；Velos 用不到的部分（水滴、几块玻璃融合、网页周围的倒影）没有搬。
//
// MIT License
//
// Copyright (c) 2026 Bilal Abdullah Gürşen
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

/// 传给着色器的参数，字段顺序和下面 MSL 里的 Uniforms 必须一致。
/// 长度单位是「设计单位」（玻璃高度 = 120），y 轴向下
struct LiquidGlassUniforms {
    var color = SIMD4<Float>(0, 0, 0, 1)
    var surface = SIMD4<Float>(0, 0, 0, 1)
    /// 画布的像素大小
    var size = SIMD2<Float>(1, 1)
    var center = SIMD2<Float>(0, 0)
    var half = SIMD2<Float>(1, 1)
    /// 一个设计单位是多少像素
    var unit: Float = 1
    var radius: Float = 0
    var fieldRadius: Float = 0
    var bevel: Float = 50.4
    /// 弯折带的宽度；0 = 跟着斜面走
    var band: Float = 0
    /// 0 = 自带颜色的玻璃，1 = 透出后面的画面，2 = 只有光和影（叠在系统玻璃上），
    /// 3 = 选中透镜：只弯折图标和文字，其他地方透明
    var mode: Float = 0
    var refract: Float = 0
    var magnify: Float = 0
    var dispersion: Float = 0
    var blurCenter: Float = 0
    var blurEdge: Float = 0
    var blurShift: Float = 0
    /// 磨砂：后面的画面糊多少（设计单位，0 = 不糊），边缘乘上 blurRim
    var blur: Float = 0
    var blurRim: Float = 1
    /// 颜色盖住多少后面的画面
    var frost: Float = 0
    /// 染了色的透光玻璃：越靠边越厚，颜色越浓。0 = 各处一样浓
    var gather: Float = 0
    var rim: Float = 0.55
    var caustic: Float = 0.08
    var inner: Float = 0.1
    var topReflection: Float = 0.3
    var topBase: Float = 0.02
    var fresnel: Float = 0.02
    var edgeClear: Float = 0.2
    var shadow: Float = 0.066
    var shadowSoftness: Float = 20.4
    var shadowOffset: Float = 11
    /// 整块的不透明度
    var opacity: Float = 1
    /// 选中透镜（mode 3）的白盖在图标上面（开关）还是垫在下面（工具栏）
    var frostOnTop: Float = 0
    /// 大于 0：只有贴着外沿的这么厚一圈是玻璃，中间是空的（选区的边框）
    var ring: Float = 0
}

enum LiquidGlassShader {
    static let source = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float4 color, surface;
        float2 size, center, half_;
        float unit, radius, fieldRadius, bevel, band, mode;
        float refract_, magnify, dispersion, blurCenter, blurEdge, blurShift, blur, blurRim, frost, gather;
        float rim, caustic, inner, topReflection, topBase, fresnel, edgeClear;
        float shadow, shadowSoftness, shadowOffset, opacity, frostOnTop, ring;
    };

    vertex float4 glassVertex(uint i [[vertex_id]]) {
        return float4(float2((i << 1) & 2, i & 2) * 2.0 - 1.0, 0.0, 1.0);
    }

    constexpr sampler smp(filter::linear, mip_filter::linear, address::clamp_to_edge);

    static float roundRect(float2 p, float2 b, float r) {
        float2 q = abs(p) - b + r;
        return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
    }
    static float shape(float2 p, constant Uniforms &u) {
        float d = roundRect(p, u.half_, u.radius);
        return u.ring > 0.0 ? abs(d + u.ring * 0.5) - u.ring * 0.5 : d;
    }
    static float field(float2 p, constant Uniforms &u) { return roundRect(p, u.half_, u.fieldRadius); }
    static float dim(float k) { return pow(clamp(k, 0.0, 1.0), 1.0 / 2.2); }
    static float3 dim(float3 k) { return pow(clamp(k, 0.0, 1.0), float3(1.0 / 2.2)); }
    static float height(float2 p, constant Uniforms &u) {
        float t = pow(clamp(-shape(p, u) / u.bevel, 0.0, 1.0), 1.0 / 1.4);
        return sqrt(1.0 - (1.0 - t) * (1.0 - t));
    }
    static float3 backdrop(texture2d<float> back, float2 d, float lod, constant Uniforms &u) {
        float2 st = clamp(d * u.unit / u.size, float2(0.0005), float2(0.9995));
        float4 c = back.sample(smp, st, level(lod));
        return c.rgb + (1.0 - c.a) * u.surface.rgb;
    }
    static float4 icons(texture2d<float> back, float2 d, float lod, constant Uniforms &u) {
        return back.sample(smp, clamp(d * u.unit / u.size, float2(0.0005), float2(0.9995)), level(lod));
    }
    // Frosted glass: 32 taps on a golden-angle spiral out to 2.5 deviations.
    static float3 frosted(texture2d<float> back, float2 p, float sigma, constant Uniforms &u) {
        float lod = max(log2(sigma * 0.8 * u.unit) - 0.5, 0.0);
        float3 sum = float3(0.0);
        float total = 0.0;
        for (int i = 0; i < 32; i++) {
            float f = float(i) + 0.5;
            float r = sqrt(f / 32.0) * 2.5 * sigma;
            float a = f * 2.39996323;
            float w = exp(-0.5 * r * r / (sigma * sigma));
            sum += backdrop(back, p + r * float2(cos(a), sin(a)), lod, u) * w;
            total += w;
        }
        return sum / total;
    }

    fragment float4 glassFragment(float4 pos [[position]], constant Uniforms &u [[buffer(0)]],
                                  texture2d<float> back [[texture(0)]]) {
        float2 px = pos.xy;
        float2 local = px / u.unit - u.center;
        float dist = shape(local, u);
        float devicePx = 1.0 / u.unit;
        float ny = local.y / u.half_.y;
        float nx = local.x / u.half_.x;

        // Drop shadow: tight + ambient, kept near the glass, faded before the canvas edge.
        float vFade = smoothstep(-0.1, 0.9, ny) * 0.92 + 0.08;
        float outside = smoothstep(-4.0, 14.0, dist);
        float near = 1.0 - smoothstep(-6.0, u.shadowSoftness, shape(local - float2(0.0, u.shadowOffset), u));
        float far = 1.0 - smoothstep(-10.0, u.shadowSoftness * 1.5, shape(local - float2(0.0, u.shadowOffset * 1.6), u));
        float border = min(min(px.x, px.y), min(u.size.x - px.x, u.size.y - px.y));
        float sh = clamp((near + far) * u.shadow * vFade * outside, 0.0, 0.85) * smoothstep(0.0, 14.0, border);
        float4 outsideCol = float4(0.0, 0.0, 0.0, 1.0 - dim(1.0 - sh));

        float aa = max(fwidth(dist), 1e-4);
        float mask = 1.0 - smoothstep(-aa, aa, dist);
        if (mask <= 0.0) return outsideCol * u.opacity;

        // Surface normal from the bevel height field.
        float e = 1.25;
        float h = height(local, u);
        float2 grad = float2(height(local + float2(e, 0.0), u) - h, height(local + float2(0.0, e), u) - h) / e;
        float3 normal = normalize(float3(-grad * 42.0, 1.0));
        float depth = clamp(1.0 - h, 0.0, 1.0);
        float edge = 1.0 - smoothstep(0.0, u.bevel * 0.35, -dist);
        float2 dir = normalize(float2(shape(local + float2(e, 0.0), u) - dist, shape(local + float2(0.0, e), u) - dist) + 1e-6);

        // 后面的画面在 mode 2 里看不到：把所有的光写成「原来的颜色 × keep + add」，最后换算成叠加用的颜色和透明度
        float3 glass = float3(0.0), keep = float3(1.0);
        float cover = 0.0;   // mode 3：图标盖住多少
        if ((u.mode > 0.5 && u.mode < 1.5) || u.mode > 2.5) {
            // Refraction: magnify the middle, bend inwards at the rim, split colours slightly.
            float bendEdge = edge;
            float2 bendDir = dir;
            if (u.band > 0.0) {
                float fd = field(local, u);
                bendDir = normalize(float2(field(local + float2(e, 0.0), u) - fd, field(local + float2(0.0, e), u) - fd) + 1e-6);
                bendEdge = 1.0 - smoothstep(0.0, u.band, -fd);
            }
            float2 at = u.center + local / (u.magnify * h + 1.0);
            float2 bend = -bendDir * u.refract_ * pow(bendEdge, 1.6);
            float split = u.dispersion * 0.35;
            float lod = max(mix(u.blurCenter, u.blurEdge, pow(bendEdge, 1.3)) + u.blurShift, 0.0);
            if (u.mode > 2.5) {
                float4 r = icons(back, at + bend * (1.0 + split), lod, u);
                float4 g = icons(back, at + bend, lod, u);
                float4 b = icons(back, at + bend * (1.0 - split), lod, u);
                glass = float3(r.r, g.g, b.b);
                cover = max(max(r.a, g.a), b.a);
            } else if (u.blur > 0.0) {
                glass = frosted(back, at + bend, u.blur * mix(1.0, u.blurRim, pow(bendEdge, 1.3)), u);
            } else {
                glass = float3(backdrop(back, at + bend * (1.0 + split), lod, u).r,
                               backdrop(back, at + bend, lod, u).g,
                               backdrop(back, at + bend * (1.0 - split), lod, u).b);
            }
        } else if (u.mode < 0.5) {
            // Tinted glass: its own colour in the middle, thinning towards the rim.
            glass = mix(u.surface.rgb, u.color.rgb, 1.0 - edge * u.edgeClear);
        }

        // Top reflection.
        float top = (1.0 - smoothstep(-0.05, 0.75, ny)) * (1.0 - nx * 0.12) * u.topReflection * 0.6 + u.topBase;
        float3 topDim = dim(1.0 - float3(top));   // 原来是 (1, 1, 0.72)，浅色玻璃上会偏蓝
        glass *= topDim;
        keep *= topDim;
        if (u.mode > 0.5) {
            float thick = u.gather * (1.0 - smoothstep(0.0, u.bevel * 0.62, -dist));
            float3 body = pow(u.color.rgb, float3(1.0 + thick));
            float frost = mix(u.frost, 1.0, thick * 0.55);
            glass = u.mode > 2.5 && u.frostOnTop < 0.5 ? glass + body * frost * (1.0 - cover) : mix(glass, body, frost);
            keep *= 1.0 - frost;
        }

        // Inner shading: just inside the rim, a wide band on the left, a deep ring.
        float up = clamp(-dir.y, 0.0, 1.0), right = clamp(dir.x, 0.0, 1.0);
        float left = clamp(-dir.x, 0.0, 1.0), down = clamp(dir.y, 0.0, 1.0);
        float innerBand = smoothstep(u.bevel * -0.19, u.bevel * -0.024, dist);
        float shade = dim(1.0 - innerBand * (up + left * 0.6 + right * 0.3 + down * 0.15) * u.inner * 2.2);
        float deepBand = smoothstep(u.bevel * -0.73, u.bevel * -0.13, dist);
        shade *= dim(1.0 - deepBand * left * u.inner * 2.0);
        float hx = (dist + u.bevel * 0.45) / (u.bevel * 0.26);
        shade *= dim(1.0 - exp(-hx * hx) * (right * 0.9 + up * 0.5 + left * 0.4 + down * 0.3) * u.inner * 1.5);
        glass *= shade;
        keep *= shade;

        // Rim light + fresnel. The far side and the bottom are lit by what bounces back.
        float fres = pow(clamp(1.0 - normal.z, 0.0, 1.0), 6.0);
        float rimW = max(devicePx * 1.1, 1.0);
        float rimLine = 1.0 - smoothstep(0.0, rimW * 1.6, abs(dist + rimW * 1.8));
        // 高的面板上这道光按高度拉长，不然只剩右边中间一小截
        float reach = max(30.0, u.half_.y * 0.5);
        float fall = exp(-(local.y / reach) * (local.y / reach));
        float studio = right * right * fall * 0.9 + down * down * 0.2 + left * left * 0.55;
        float bounce = mix(1.0, 0.6, left * 0.85);
        if (u.ring > 0.0) {
            // 边框的四条边要一样：光从左上方来，迎着光的一侧亮，背着光的一侧淡
            glass += rimLine * (0.3 + 0.4 * clamp(dot(dir, float2(-0.6, -0.8)), 0.0, 1.0)) * u.rim;
        } else {
            glass += bounce * (rimLine * studio * u.rim + fres * right * u.fresnel * step(0.001, u.rim));
        }

        // Caustic: warm light gathering inside the bottom edge.
        glass += mix(float3(1.0, 0.92, 0.86), u.color.rgb, u.gather * 0.5) * smoothstep(0.72, 0.98, depth) * down * u.caustic;

        float4 inside = float4(clamp(glass, 0.0, 1.0), 1.0);
        if (u.mode > 1.5) {
            float dark = 1.0 - (keep.r + keep.g + keep.b) / 3.0;
            inside.a = clamp(cover + (1.0 - cover) * dark, max(max(inside.r, inside.g), inside.b), 1.0);
        }
        return mix(outsideCol, inside, mask) * u.opacity;
    }
    """
}
