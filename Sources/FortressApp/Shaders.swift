import Foundation

let shaderSource = """
#include <metal_stdlib>
using namespace metal;

struct SpriteInstance {
    float4 posSize;  // centre x, centre y, width, height
    float4 uv;       // u0, v0, u1, v1
    float4 color;    // premultiplied RGBA (alpha 0 = additive)
    float4 extra;    // rotation radians in x
};

struct SpriteOut {
    float4 position [[position]];
    float2 uv;
    float4 color;
};

vertex SpriteOut sprite_vert(uint vid [[vertex_id]],
                             uint iid [[instance_id]],
                             constant SpriteInstance *inst [[buffer(0)]],
                             constant float4 &xform [[buffer(1)]]) {
    const float2 corners[6] = {
        float2(-0.5, -0.5), float2( 0.5, -0.5), float2( 0.5,  0.5),
        float2(-0.5, -0.5), float2( 0.5,  0.5), float2(-0.5,  0.5)
    };
    SpriteInstance s = inst[iid];
    float2 local = corners[vid] * s.posSize.zw;
    float rot = s.extra.x;
    if (rot != 0.0) {
        float cs = cos(rot), sn = sin(rot);
        local = float2(local.x * cs - local.y * sn, local.x * sn + local.y * cs);
    }
    float2 p = s.posSize.xy + local;
    float2 ndc = (p - xform.xy) * xform.zw * 2.0 - 1.0;

    SpriteOut out;
    out.position = float4(ndc, 0.0, 1.0);
    float2 t = corners[vid] + 0.5;
    out.uv = mix(s.uv.xy, s.uv.zw, float2(t.x, 1.0 - t.y));
    out.color = s.color;
    return out;
}

fragment float4 sprite_frag(SpriteOut in [[stage_in]],
                            texture2d<float> tex [[texture(0)]],
                            sampler samp [[sampler(0)]]) {
    float4 sample = tex.sample(samp, in.uv);
    return sample * in.color;
}
"""
