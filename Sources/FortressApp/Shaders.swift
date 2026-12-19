import Foundation

let shaderSource = #"""
#include <metal_stdlib>
using namespace metal;

struct FSOut {
    float4 position [[position]];
    float2 uv;
};

vertex FSOut fullscreenVertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    FSOut o;
    o.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    o.uv = float2(p.x, 1.0 - p.y);
    return o;
}

// ---------------------------------------------------------------- noise helpers

float hash21(float2 p) {
    p = fract(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float vnoise(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    float a = hash21(i);
    float b = hash21(i + float2(1, 0));
    float c = hash21(i + float2(0, 1));
    float d = hash21(i + float2(1, 1));
    float2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(float2 p) {
    float v = 0.0;
    float a = 0.5;
    for (int i = 0; i < 4; i++) {
        v += a * vnoise(p);
        p = p * 2.04 + float2(13.1, 7.3);
        a *= 0.5;
    }
    return v;
}

float stars(float2 p, float density, float t) {
    float2 cell = floor(p);
    float2 f = fract(p);
    float h = hash21(cell);
    if (h > density) { return 0.0; }
    float2 c = float2(hash21(cell + 7.1), hash21(cell + 3.3)) * 0.8 + 0.1;
    float d = length(f - c);
    float tw = 0.65 + 0.35 * sin(t * (1.2 + h * 4.5) + h * 42.0);
    return smoothstep(0.11, 0.0, d) * tw * (0.6 + 1.5 * h / density);
}

// ---------------------------------------------------------------- Hi-Res isometric steel fortress backdrop

struct BackdropU {
    float4 params;     // x: time, y: scrollZ, z: sectorKind (0=f1, 1=space, 2=f2), w: hardLoop (0/1)
    float4 res;        // x: picW (1024), y: picH (768), z: bottomBand (24), w: topBand (44)
    float4 isoA;       // x: originX, y: originY, z: xToSX, w: xToSY
    float4 isoB;       // x: zToSX, y: zToSY, z: playerMinX, w: playerMaxX
    float4 deckBase;   // rgb base metallic deck tint
    float4 deckTrim;   // rgb corridor accent tint
    float4 skyTop;     // rgb deep space top
    float4 skyBot;     // rgb horizon glow
    float4 lightPos[8];// xy: picture coords (y up), z: radius, w: active
    float4 lightCol[8];// rgb linear HDR light color
};

fragment float4 fortress_backdrop_frag(FSOut in [[stage_in]], constant BackdropU& u [[buffer(0)]]) {
    // Convert UV (top-left origin) to picture points (bottom-left origin, matching GameScene.project)
    float2 sp = float2(in.uv.x * u.res.x, (1.0 - in.uv.y) * u.res.y);
    float t = u.params.x;
    float scrollZ = u.params.y;
    int sector = int(u.params.z + 0.5);

    // Deep space backdrop (rich midnight contrast so HDR lasers, thrusters & steel pop like a 2027 AAA title)
    float skyGrad = clamp(sp.y / u.res.y, 0.0, 1.0);
    float3 sky = mix(u.skyBot.rgb, u.skyTop.rgb, pow(skyGrad, 0.78));

    // Layered cosmic nebula clouds drifting diagonally with the flight path
    float2 nebUV1 = float2(sp.x - t * 14.0, sp.y - t * 8.5) / 340.0;
    float2 nebUV2 = float2(sp.x - t * 24.0 + 71.0, sp.y - t * 14.5 + 37.0) / 210.0;
    float neb1 = fbm(nebUV1);
    float neb2 = fbm(nebUV2);
    float3 nebColA = (sector == 2) ? float3(0.32, 0.05, 0.03) : float3(0.025, 0.095, 0.28);
    float3 nebColB = (sector == 2) ? float3(0.18, 0.03, 0.08) : float3(0.08, 0.035, 0.20);
    sky += nebColA * pow(neb1, 2.2) * 1.15;
    sky += nebColB * pow(neb2, 2.6) * 0.75;

    // Multi-layer twinkling starfield (crisper pinpoints)
    float2 drift = float2(t * 14.0, t * 8.5);
    sky += float3(0.86, 0.94, 1.0) * stars((sp + drift * 0.35) / 36.0, 0.068, t) * 0.95;
    sky += float3(0.75, 0.90, 1.0) * stars((sp + drift * 0.95) / 20.0, 0.036, t) * 1.35;

    // Warp-speed streaks & ringed gas giant in Space Sector
    if (sector == 1) {
        float2 d = float2(0.84, 0.54);
        float2 perp = float2(-d.y, d.x);
        float across = dot(sp, perp);
        float along = dot(sp, d) + t * 720.0;
        float lane = floor(across / 15.0);
        float h = hash21(float2(lane, 9.7));
        if (h > 0.85) {
            float seg = fract(along / (190.0 + h * 150.0) + h);
            float dist = abs(fract(across / 15.0) - 0.5);
            float streak = smoothstep(0.14, 0.0, dist) * smoothstep(0.22, 0.0, seg);
            sky += float3(0.45, 0.88, 1.45) * streak * 0.65;
        }
        // Distant sunlit ringed gas giant (subtle natural atmosphere, no thick flat halo)
        float2 pc = float2(175.0, 565.0);
        float pr = 88.0;
        float2 rel = sp - pc;
        float pd = length(rel);
        // Tilted ring coordinates
        float ca = cos(-0.34), sa = sin(-0.34);
        float2 rq = float2(rel.x * ca - rel.y * sa, (rel.x * sa + rel.y * ca) * 3.4);
        float rd = length(rq);
        float ringBand = smoothstep(pr * 1.24, pr * 1.32, rd) * (1.0 - smoothstep(pr * 1.88, pr * 1.98, rd));
        float ringDetail = 0.55 + 0.45 * sin(rd * 0.42) * sin(rd * 0.17 + 1.0);
        float ringGap = 1.0 - 0.72 * smoothstep(pr * 1.62, pr * 1.65, rd) * (1.0 - smoothstep(pr * 1.69, pr * 1.72, rd));
        float shadow = smoothstep(-0.55, 0.15, rel.x / pr + rel.y * 0.28 / pr);
        float3 ringCol = float3(0.38, 0.54, 0.82) * ringDetail * ringGap * (0.20 + 0.80 * shadow);
        // Back half of ring (behind planet)
        if (rq.y > 0.0 && ringBand > 0.001) {
            sky = mix(sky, ringCol, ringBand * 0.62);
        }
        // Planet disc with crisp atmospheric limb terminator
        float planetMask = smoothstep(pr + 1.5, pr - 1.5, pd);
        if (planetMask > 0.001) {
            float2 q = rel / pr;
            float3 n = float3(q, sqrt(max(0.0, 1.0 - dot(q, q))));
            float3 lightDir = normalize(float3(0.68, 0.36, 0.48));
            float diff = smoothstep(-0.08, 0.92, dot(n, lightDir));
            float band = 0.74 + 0.26 * sin(q.y * 16.0 + fbm(q * 3.5) * 2.2);
            float fresnel = pow(1.0 - clamp(n.z, 0.0, 1.0), 3.4);
            float3 pcol = mix(float3(0.06, 0.13, 0.32), float3(0.24, 0.46, 0.86), band) * (0.04 + diff * 1.05);
            pcol += float3(0.22, 0.58, 1.15) * fresnel * (0.25 + diff * 0.85);
            sky = mix(sky, pcol, planetMask);
        }
        // Delicate thin atmospheric glow along outer edge
        float limbGlow = exp(-max(pd - pr, 0.0) / 14.0) * (1.0 - planetMask);
        sky += float3(0.18, 0.48, 1.0) * limbGlow * 0.22;
        // Front half of ring (in front of planet)
        if (rq.y <= 0.0 && ringBand > 0.001) {
            sky = mix(sky, ringCol, ringBand * 0.72);
        }
        return float4(sky, 1.0);
    }

    // Exact inverse isometric projection onto the fortress deck plane (alt = 0):
    //   sp.x = ox + u * xsx + z * zsx
    //   sp.y = oy + u * xsy + z * zsy
    float2 q = sp - u.isoA.xy;
    float xsx = u.isoA.z, xsy = u.isoA.w;
    float zsx = u.isoB.x, zsy = u.isoB.y;
    float det = xsx * zsy - xsy * zsx;
    float coordU = (q.x * zsy - q.y * zsx) / det;
    float coordZ = (xsx * q.y - xsy * q.x) / det;
    float corridorW = u.isoB.w - u.isoB.z;

    // Slight outer flange/walkway border outside the playable corridor
    float outerMargin = 6.5;
    if (coordU < -outerMargin || coordU > corridorW + outerMargin || coordZ < -12.0 || coordZ > 56.0) {
        return float4(sky, 1.0);
    }

    float zScrolled = coordZ + scrollZ;
    float3 col;

    // Outer steel side apron
    if (coordU < 0.0 || coordU > corridorW) {
        float bevel = smoothstep(outerMargin, 0.0, max(-coordU, coordU - corridorW));
        float rib = smoothstep(0.08, 0.0, abs(fract(zScrolled * 0.125) - 0.5));
        col = u.deckBase.rgb * (0.42 + 0.25 * bevel) - rib * 0.03;
    } else {
        // Riveted metallic deck plates (8x8 world grid tiles matching AppIcon_artwork.png!)
        float2 tileUV = float2(coordU / 12.0, zScrolled / 8.0);
        float2 tf = fract(tileUV);
        float2 tid = floor(tileUV);
        float tileVar = 0.90 + 0.18 * hash21(tid);

        // Recessed panel seams
        float seam = max(smoothstep(0.045, 0.0, min(tf.x, 1.0 - tf.x)),
                         smoothstep(0.055, 0.0, min(tf.y, 1.0 - tf.y)));
        // Micro rivets in plate corners
        float2 rc = min(tf, 1.0 - tf);
        float rivet = smoothstep(0.075, 0.035, length(rc - float2(0.11, 0.13)));
        // Subtle brushed-steel noise
        float grain = (vnoise(float2(coordU * 1.4, zScrolled * 3.8)) - 0.5) * 0.035;

        col = (u.deckBase.rgb * tileVar + grain) * (1.0 - seam * 0.45);
        col += float3(0.08, 0.10, 0.12) * rivet;

        // Recessed dark cooling grates on alternating plates
        float gratePick = hash21(tid + float2(3.1, 7.7));
        if (gratePick > 0.78 && tf.x > 0.18 && tf.x < 0.82 && tf.y > 0.22 && tf.y < 0.78) {
            float slats = smoothstep(0.22, 0.05, abs(fract(tf.y * 10.0) - 0.5));
            col = mix(col * 0.35, u.deckBase.rgb * 0.65, slats);
        }

        // Yellow / black industrial hazard stripes lining left & right corridor edges
        float edgeDist = min(coordU, corridorW - coordU);
        if (edgeDist < 2.2) {
            float diag = fract((coordU + zScrolled) * 0.28);
            float stripe = step(0.5, diag);
            float3 hazYellow = (sector == 2) ? float3(1.0, 0.52, 0.06) : float3(0.95, 0.68, 0.04);
            col = mix(float3(0.025, 0.025, 0.03), hazYellow, stripe);
        } else if (edgeDist < 2.75) {
            col = u.deckTrim.rgb * 0.65;
        }

        // Crisp subtle diagonal centreline runway ticks
        if (abs(coordU - corridorW * 0.5) < 0.55) {
            float dash = step(0.55, fract(zScrolled * 0.16));
            col = mix(col, u.deckTrim.rgb * 0.85, dash * 0.65);
        }
    }

    // Distance atmospheric fade toward deep indigo far horizon
    float distFade = smoothstep(38.0, 56.0, coordZ);
    col = mix(col, sky, distFade * 0.72);

    // Subtle directional rim highlight across the deck matching AppIcon_artwork.png
    float3 totalLight = float3(0.55, 0.60, 0.70) * (sector == 2 ? float3(1.15, 0.78, 0.72) : float3(0.92, 0.98, 1.15));
    // 8 real-time dynamic HDR point lights (thrusters, lasers, force-fields, explosions, mech core!)
    for (int i = 0; i < 8; i++) {
        float w = u.lightPos[i].w;
        if (w <= 0.001) { continue; }
        float2 d = sp - u.lightPos[i].xy;
        float r = max(1.0, u.lightPos[i].z);
        float att = exp(-dot(d, d) / (r * r));
        totalLight += u.lightCol[i].rgb * att * w;
    }

    col *= totalLight;
    return float4(col, 1.0);
}

// ---------------------------------------------------------------- Sprites (HDR premultiplied / additive)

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
    float2 p;
    if (s.extra.w > 0.5) {
        // Exact parallelogram mode for true 3D isometric walls, caps, and apertures:
        //   posSize.xy = center, posSize.zw = u edge vector, extra.xy = v edge vector
        p = s.posSize.xy + corners[vid].x * s.posSize.zw + corners[vid].y * s.extra.xy;
    } else {
        float2 local = corners[vid] * s.posSize.zw;
        if (s.extra.y != 0.0) {
            local.y += local.x * s.extra.y;
        }
        float rot = s.extra.x;
        if (rot != 0.0) {
            float cs = cos(rot), sn = sin(rot);
            local = float2(local.x * cs - local.y * sn, local.x * sn + local.y * cs);
        }
        p = s.posSize.xy + local;
    }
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
    return tex.sample(samp, in.uv) * in.color;
}

// ---------------------------------------------------------------- HDR Bloom & ACES Filmic Tone Mapping

fragment float4 bloom_prefilter_frag(FSOut in [[stage_in]],
                                     texture2d<float> src [[texture(0)]],
                                     sampler samp [[sampler(0)]]) {
    float3 c = src.sample(samp, in.uv).rgb;
    float lum = max(c.r, max(c.g, c.b));
    float threshold = 1.15;
    float soft = clamp((lum - threshold + 0.35) / 0.7, 0.0, 1.0);
    float contrib = max(soft * soft * 0.35, lum - threshold) / max(lum, 0.0001);
    return float4(max(c * contrib, float3(0.0)), 1.0);
}

fragment float4 bloom_down_frag(FSOut in [[stage_in]],
                                texture2d<float> src [[texture(0)]],
                                sampler samp [[sampler(0)]],
                                constant float2 &texel [[buffer(0)]]) {
    float3 c = src.sample(samp, in.uv).rgb * 0.25;
    c += src.sample(samp, in.uv + texel * float2(-1.0, -1.0)).rgb * 0.1875;
    c += src.sample(samp, in.uv + texel * float2( 1.0, -1.0)).rgb * 0.1875;
    c += src.sample(samp, in.uv + texel * float2(-1.0,  1.0)).rgb * 0.1875;
    c += src.sample(samp, in.uv + texel * float2( 1.0,  1.0)).rgb * 0.1875;
    return float4(c, 1.0);
}

fragment float4 bloom_up_frag(FSOut in [[stage_in]],
                              texture2d<float> src [[texture(0)]],
                              sampler samp [[sampler(0)]],
                              constant float2 &texel [[buffer(0)]]) {
    float3 c = src.sample(samp, in.uv).rgb * 0.25;
    c += src.sample(samp, in.uv + texel * float2(-1.0,  0.0)).rgb * 0.125;
    c += src.sample(samp, in.uv + texel * float2( 1.0,  0.0)).rgb * 0.125;
    c += src.sample(samp, in.uv + texel * float2( 0.0, -1.0)).rgb * 0.125;
    c += src.sample(samp, in.uv + texel * float2( 0.0,  1.0)).rgb * 0.125;
    c += src.sample(samp, in.uv + texel * float2(-1.0, -1.0)).rgb * 0.0625;
    c += src.sample(samp, in.uv + texel * float2( 1.0, -1.0)).rgb * 0.0625;
    c += src.sample(samp, in.uv + texel * float2(-1.0,  1.0)).rgb * 0.0625;
    c += src.sample(samp, in.uv + texel * float2( 1.0,  1.0)).rgb * 0.0625;
    return float4(c, 1.0);
}

float3 aces_tonemap(float3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

struct CompositeU {
    float4 flash;  // rgb flash color, w intensity
    float4 shake;  // xy uv offset, z bloom strength, w vignette strength
};

fragment float4 composite_frag(FSOut in [[stage_in]],
                               texture2d<float> scene [[texture(0)]],
                               texture2d<float> bloom [[texture(1)]],
                               sampler samp [[sampler(0)]],
                               constant CompositeU &u [[buffer(0)]]) {
    float2 uv = clamp(in.uv + u.shake.xy, float2(0.0), float2(1.0));
    float3 hdr = scene.sample(samp, uv).rgb + bloom.sample(samp, uv).rgb * u.shake.z;
    hdr += u.flash.rgb * u.flash.w;
    float3 col = aces_tonemap(hdr * 1.12);
    // Subtle cinematic vignette keeping the fortress centre radiant
    float2 vc = in.uv * 2.0 - 1.0;
    float vig = 1.0 - dot(vc * float2(0.45, 0.42), vc * float2(0.45, 0.42)) * u.shake.w;
    col *= clamp(vig, 0.72, 1.0);
    return float4(col, 1.0);
}
"""#
