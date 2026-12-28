// What Fortress looks like: its own Metal shaders (Shaders.swift), translated. BBCGameKit/Web/page/render.js has the rest.
export const bloom = { threshold: 1.15, knee: 0.35, gain: 1, levels: 4, widest: true };
export const onTop = true;            // the lettering goes on the finished picture, clear of the glow
export const plain = true;            // artwork is smoothed only from the full-size picture, as on the Mac
export const numbers = 24;            // this game's BackdropUniforms
export const room = 0;                // it makes its own echo
export const rate = 44100;            // samples a second
export const volume = 0.38;

// Walls and gates are slanted panels, given by two of their edges, and the lettering on them leans to match.
export const place = `
vec2 place(vec2 corner) {
  vec2 at = corner - 0.5;
  if (extra.w > 0.5) return posSize.xy + at.x * posSize.zw + at.y * extra.xy;
  at *= posSize.zw;
  at.y += at.x * extra.y;
  float c = cos(extra.x), s = sin(extra.x);
  return vec2(at.x * c - at.y * s, at.x * s + at.y * c) + posSize.xy;
}`;

export const prefilter = `
uniform sampler2D src;
uniform vec4 p;
void main() {
  vec3 c = drawn(src, uv).rgb;
  float l = max(c.r, max(c.g, c.b)), soft = clamp((l - p.x + p.y) / 0.7, 0.0, 1.0);
  colour = vec4(max(c * max(soft * soft * 0.35, l - p.x) / max(l, 1e-4), vec3(0.0)), 1.0);
}`;

export const down = `
uniform sampler2D src;
uniform vec4 p;
void main() {
  vec2 t = p.zw;
  vec3 c = drawn(src, uv + t * vec2(-1, -1)).rgb + drawn(src, uv + t * vec2(1, -1)).rgb
         + drawn(src, uv + t * vec2(-1, 1)).rgb + drawn(src, uv + t * vec2(1, 1)).rgb;
  colour = vec4(c * 0.1875 + drawn(src, uv).rgb * 0.25, 1.0);
}`;

export const backdrop = `
#undef params
#undef skyTop
#undef lightPos
#undef lightCol
#define params u[0]
#define res u[1]
#define isoA u[2]
#define isoB u[3]
#define deckBase u[4]
#define deckTrim u[5]
#define skyTop u[6]
#define skyBot u[7]
#define lightPos(i) u[8 + (i)]
#define lightCol(i) u[16 + (i)]
float fbm4(vec2 p) {
  float v = 0.0, a = 0.5;
  for (int i = 0; i < 4; i++) { v += a * vnoise(p); p = p * 2.04 + vec2(13.1, 7.3); a *= 0.5; }
  return v;
}
float stars(vec2 p, float density, float t) {
  vec2 cell = floor(p);
  float h = hash21(cell);
  if (h > density) return 0.0;
  vec2 c = vec2(hash21(cell + 7.1), hash21(cell + 3.3)) * 0.8 + 0.1;
  float twinkle = 0.65 + 0.35 * sin(t * (1.2 + h * 4.5) + h * 42.0);
  return mstep(0.11, 0.0, length(fract(p) - c)) * twinkle * (0.6 + 1.5 * h / density);
}
void main() {
  vec2 sp = vec2(uv.x * res.x, (1.0 - uv.y) * res.y);
  float t = params.x, scrollZ = params.y;
  int sector = int(params.z + 0.5);

  // Deep space backdrop (rich midnight contrast so HDR lasers, thrusters & steel pop like a 2027 AAA title)
  float skyGrad = clamp(sp.y / res.y, 0.0, 1.0);
  vec3 sky = mix(skyBot.rgb, skyTop.rgb, pow(skyGrad, 0.78));

  // Layered cosmic nebula clouds drifting diagonally with the flight path
  vec2 nebUV1 = vec2(sp.x - t * 14.0, sp.y - t * 8.5) / 340.0;
  vec2 nebUV2 = vec2(sp.x - t * 24.0 + 71.0, sp.y - t * 14.5 + 37.0) / 210.0;
  float neb1 = fbm4(nebUV1);
  float neb2 = fbm4(nebUV2);
  vec3 nebColA = (sector == 2) ? vec3(0.32, 0.05, 0.03) : vec3(0.025, 0.095, 0.28);
  vec3 nebColB = (sector == 2) ? vec3(0.18, 0.03, 0.08) : vec3(0.08, 0.035, 0.20);
  sky += nebColA * pow(neb1, 2.2) * 1.15;
  sky += nebColB * pow(neb2, 2.6) * 0.75;

  // Multi-layer twinkling starfield (crisper pinpoints)
  vec2 drift = vec2(t * 14.0, t * 8.5);
  sky += vec3(0.86, 0.94, 1.0) * stars((sp + drift * 0.35) / 36.0, 0.068, t) * 0.95;
  sky += vec3(0.75, 0.90, 1.0) * stars((sp + drift * 0.95) / 20.0, 0.036, t) * 1.35;

  // Warp-speed streaks & ringed gas giant in Space Sector
  if (sector == 1) {
    vec2 d = vec2(0.84, 0.54);
    vec2 perp = vec2(-d.y, d.x);
    float across = dot(sp, perp);
    float along = dot(sp, d) + t * 720.0;
    float lane = floor(across / 15.0);
    float h = hash21(vec2(lane, 9.7));
    if (h > 0.85) {
      float seg = fract(along / (190.0 + h * 150.0) + h);
      float dist = abs(fract(across / 15.0) - 0.5);
      float streak = mstep(0.14, 0.0, dist) * mstep(0.22, 0.0, seg);
      sky += vec3(0.45, 0.88, 1.45) * streak * 0.65;
    }
    // Distant sunlit ringed gas giant (subtle natural atmosphere, no thick flat halo)
    vec2 pc = vec2(175.0, 565.0);
    float pr = 88.0;
    vec2 rel = sp - pc;
    float pd = length(rel);
    // Tilted ring coordinates
    float ca = cos(-0.34), sa = sin(-0.34);
    vec2 rq = vec2(rel.x * ca - rel.y * sa, (rel.x * sa + rel.y * ca) * 3.4);
    float rd = length(rq);
    float ringBand = mstep(pr * 1.24, pr * 1.32, rd) * (1.0 - mstep(pr * 1.88, pr * 1.98, rd));
    float ringDetail = 0.55 + 0.45 * sin(rd * 0.42) * sin(rd * 0.17 + 1.0);
    float ringGap = 1.0 - 0.72 * mstep(pr * 1.62, pr * 1.65, rd) * (1.0 - mstep(pr * 1.69, pr * 1.72, rd));
    float shadow = mstep(-0.55, 0.15, rel.x / pr + rel.y * 0.28 / pr);
    vec3 ringCol = vec3(0.38, 0.54, 0.82) * ringDetail * ringGap * (0.20 + 0.80 * shadow);
    // Back half of ring (behind planet)
    if (rq.y > 0.0 && ringBand > 0.001) {
      sky = mix(sky, ringCol, ringBand * 0.62);
    }
    // Planet disc with crisp atmospheric limb terminator
    float planetMask = mstep(pr + 1.5, pr - 1.5, pd);
    if (planetMask > 0.001) {
      vec2 q = rel / pr;
      vec3 n = vec3(q, sqrt(max(0.0, 1.0 - dot(q, q))));
      vec3 lightDir = normalize(vec3(0.68, 0.36, 0.48));
      float diff = mstep(-0.08, 0.92, dot(n, lightDir));
      float band = 0.74 + 0.26 * sin(q.y * 16.0 + fbm4(q * 3.5) * 2.2);
      float fresnel = pow(1.0 - clamp(n.z, 0.0, 1.0), 3.4);
      vec3 pcol = mix(vec3(0.06, 0.13, 0.32), vec3(0.24, 0.46, 0.86), band) * (0.04 + diff * 1.05);
      pcol += vec3(0.22, 0.58, 1.15) * fresnel * (0.25 + diff * 0.85);
      sky = mix(sky, pcol, planetMask);
    }
    // Delicate thin atmospheric glow along outer edge
    float limbGlow = exp(-max(pd - pr, 0.0) / 14.0) * (1.0 - planetMask);
    sky += vec3(0.18, 0.48, 1.0) * limbGlow * 0.22;
    // Front half of ring (in front of planet)
    if (rq.y <= 0.0 && ringBand > 0.001) {
      sky = mix(sky, ringCol, ringBand * 0.72);
    }
    colour = vec4(sky, 1.0);
    return;
  }

  // Exact inverse isometric projection onto the fortress deck plane (alt = 0):
  //   sp.x = ox + u * xsx + z * zsx
  //   sp.y = oy + u * xsy + z * zsy
  vec2 q = sp - isoA.xy;
  float xsx = isoA.z, xsy = isoA.w;
  float zsx = isoB.x, zsy = isoB.y;
  float det = xsx * zsy - xsy * zsx;
  float coordU = (q.x * zsy - q.y * zsx) / det;
  float coordZ = (xsx * q.y - xsy * q.x) / det;
  float corridorW = isoB.w - isoB.z;

  // Slight outer flange/walkway border outside the playable corridor
  float outerMargin = 6.5;
  if (coordU < -outerMargin || coordU > corridorW + outerMargin || coordZ < -12.0 || coordZ > 56.0) {
    colour = vec4(sky, 1.0);
    return;
  }

  float zScrolled = coordZ + scrollZ;
  vec3 col;

  // Outer steel side apron
  if (coordU < 0.0 || coordU > corridorW) {
    float bevel = mstep(outerMargin, 0.0, max(-coordU, coordU - corridorW));
    float rib = mstep(0.08, 0.0, abs(fract(zScrolled * 0.125) - 0.5));
    col = deckBase.rgb * (0.42 + 0.25 * bevel) - rib * 0.03;
  } else {
    // Riveted metallic deck plates (8x8 world grid tiles matching AppIcon_artwork.png!)
    vec2 tileUV = vec2(coordU / 12.0, zScrolled / 8.0);
    vec2 tf = fract(tileUV);
    vec2 tid = floor(tileUV);
    float tileVar = 0.90 + 0.18 * hash21(tid);

    // Recessed panel seams
    float seam = max(mstep(0.045, 0.0, min(tf.x, 1.0 - tf.x)),
             mstep(0.055, 0.0, min(tf.y, 1.0 - tf.y)));
    // Micro rivets in plate corners
    vec2 rc = min(tf, 1.0 - tf);
    float rivet = mstep(0.075, 0.035, length(rc - vec2(0.11, 0.13)));
    // Subtle brushed-steel noise
    float grain = (vnoise(vec2(coordU * 1.4, zScrolled * 3.8)) - 0.5) * 0.035;

    col = (deckBase.rgb * tileVar + grain) * (1.0 - seam * 0.45);
    col += vec3(0.08, 0.10, 0.12) * rivet;

    // Recessed dark cooling grates on alternating plates
    float gratePick = hash21(tid + vec2(3.1, 7.7));
    if (gratePick > 0.78 && tf.x > 0.18 && tf.x < 0.82 && tf.y > 0.22 && tf.y < 0.78) {
      float slats = mstep(0.22, 0.05, abs(fract(tf.y * 10.0) - 0.5));
      col = mix(col * 0.35, deckBase.rgb * 0.65, slats);
    }

    // Yellow / black industrial hazard stripes lining left & right corridor edges
    float edgeDist = min(coordU, corridorW - coordU);
    if (edgeDist < 2.2) {
      float diag = fract((coordU + zScrolled) * 0.28);
      float stripe = step(0.5, diag);
      vec3 hazYellow = (sector == 2) ? vec3(1.0, 0.52, 0.06) : vec3(0.95, 0.68, 0.04);
      col = mix(vec3(0.025, 0.025, 0.03), hazYellow, stripe);
    } else if (edgeDist < 2.75) {
      col = deckTrim.rgb * 0.65;
    }

    // Crisp subtle diagonal centreline runway ticks
    if (abs(coordU - corridorW * 0.5) < 0.55) {
      float dash = step(0.55, fract(zScrolled * 0.16));
      col = mix(col, deckTrim.rgb * 0.85, dash * 0.65);
    }
  }

  // Distance atmospheric fade toward deep indigo far horizon
  float distFade = mstep(38.0, 56.0, coordZ);
  col = mix(col, sky, distFade * 0.72);

  // Subtle directional rim highlight across the deck matching AppIcon_artwork.png
  vec3 totalLight = vec3(0.55, 0.60, 0.70) * (sector == 2 ? vec3(1.15, 0.78, 0.72) : vec3(0.92, 0.98, 1.15));
  // 8 real-time dynamic HDR point lights (thrusters, lasers, force-fields, explosions, mech core!)
  for (int i = 0; i < 8; i++) {
    float w = lightPos(i).w;
    if (w <= 0.001) { continue; }
    vec2 d = sp - lightPos(i).xy;
    float r = max(1.0, lightPos(i).z);
    float att = exp(-dot(d, d) / (r * r));
    totalLight += lightCol(i).rgb * att * w;
  }

  col *= totalLight;
  colour = vec4(col, 1.0);
}`;

export const composite = `void main() {
  if (int(a.x + 0.5) == 2) {          // BBC Micro, and pages with no backdrop: straight from the sprites
    colour = vec4(drawn(scene, uv).rgb, 1.0);
    return;
  }
  vec2 at = clamp(uv + twist.xy, vec2(0.0), vec2(1.0)), d = (uv * 2.0 - 1.0) * vec2(0.45, 0.42);
  vec3 c = aces((drawn(scene, at).rgb + drawn(bloom, at).rgb * twist.z + flash.rgb * flash.w) * 1.12);
  colour = vec4(c * clamp(1.0 - dot(d, d) * twist.w, 0.72, 1.0), 1.0);
}`;
