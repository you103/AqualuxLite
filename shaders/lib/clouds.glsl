// Volumetric clouds in three styles (CLOUD_STYLE):
//  0 Realistic: one slab of fbm-shaped cumulus between CLOUD_HEIGHT and
//    CLOUD_HEIGHT + CLOUD_THICKNESS. Cloud tops rise where the 2D noise is strongest,
//    giving 3D-looking puffs for the cost of 2D noise.
//  1 Blocky (fluffy): Minecraft-style cloud blocks on a grid, but soft and puffy, like
//    Complementary Reimagined's: the blocks melt into rounded, cotton-like lumps with puffy
//    surfaces, thicker in the middle of a cloud bank, marched and lit like the realistic
//    clouds (light shining through edges, soft self-shadow, darker bellies).
//  2 Stylized: the realistic shapes with crisper edges and two-tone cartoon shading.
//  3 Sharp Blocky: hard-edged cloud blocks, traced cell by cell and shaded per face.
// Up to two traced layers at different heights (CLOUD_LAYERS) plus very high, painted-on
// cirrus streaks (HIGH_CIRRUS). Only traced where a view ray actually crosses a layer.

// "Hash without sine" (Dave Hoskins, MIT): stable at large world coordinates
float cHash(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

float cNoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(cHash(i), cHash(i + vec2(1.0, 0.0)), u.x),
               mix(cHash(i + vec2(0.0, 1.0)), cHash(i + vec2(1.0, 1.0)), u.x), u.y);
}

// Drifts with the breeze, and faster on windy days (Wind: windTime runs faster then)
vec2 cloudWind() { return vec2(0.004, 0.0015) * CLOUD_SPEED * frameTimeCounter + vec2(0.004, 0.0015) * (CLOUD_SPEED * 1.5 * WIND) * windTime; }

// ---------------- Changing cloud types (Realistic style, Cloud Variety) ----------------
// Every half Minecraft day (10 minutes) the sky picks a random cloud type. When it changes,
// the old clouds dissolve over about a minute and the new ones build up (the pattern
// switches while the sky is clear, so nothing pops). Everything that reads the clouds
// (shadows, reflections, distant terrain) goes through these, so it all agrees.
//   A = (pattern scale, coverage change, tallness, thickness), B = (puffiness, cirrus amount)
#if CLOUD_STYLE == 0 && defined CLOUD_VARIETY
float cloudCycle() { return float(worldDay) * 2.0 + float(worldTime) / 12000.0; }
float cloudTypeOf(float k) { return floor(cHash(vec2(k, 91.7)) * 5.999); }
void cloudTypeParams(float t, out vec4 A, out vec2 B) {
    if      (t < 0.5) { A = vec4(1.0,  0.00, 5.0, 1.00); B = vec2(1.0, 1.0); } // fair-weather cumulus
    else if (t < 1.5) { A = vec4(2.2, -0.06, 4.0, 0.60); B = vec2(1.4, 0.8); } // scattered small puffs
    else if (t < 2.5) { A = vec4(0.7, -0.05, 9.0, 2.00); B = vec2(1.0, 0.4); } // big towering cumulus
    else if (t < 3.5) { A = vec4(1.4,  0.24, 2.5, 0.55); B = vec2(0.6, 0.0); } // overcast stratocumulus
    else if (t < 4.5) { A = vec4(1.3, -0.17, 4.0, 0.70); B = vec2(1.2, 2.5); } // mostly clear, lots of cirrus
    else              { A = vec4(3.0,  0.06, 2.0, 0.35); B = vec2(1.6, 1.2); } // altocumulus: a sheet of small puffs
}
float cloudTypeNow() { return cloudTypeOf(floor(cloudCycle())); }
// 1 normally, falling to 0 right at a change to (or from) a different type
float cloudTypeFade() {
    float cyc = cloudCycle(), k = floor(cyc), f = fract(cyc);
    float other = f < 0.5 ? cloudTypeOf(k - 1.0) : cloudTypeOf(k + 1.0);
    return other != cloudTypeOf(k) ? smoothstep(0.0, 0.06, min(f, 1.0 - f)) : 1.0;
}
vec4 cloudTypeA() {
    vec4 A; vec2 B;
    cloudTypeParams(cloudTypeNow(), A, B);
    A.y -= 1.0 - cloudTypeFade(); // the old clouds dissolve, the new ones build up
    return A;
}
vec2 cloudTypeB() {
    vec4 A; vec2 B;
    cloudTypeParams(cloudTypeNow(), A, B);
    B.y *= cloudTypeFade();
    return B;
}
vec2 cloudTypeSeed() { return cloudTypeNow() * vec2(23.1, -41.7); }
#else
vec4 cloudTypeA() { return vec4(1.0, 0.0, 5.0, 1.0); }
vec2 cloudTypeB() { return vec2(1.0); }
vec2 cloudTypeSeed() { return vec2(0.0); }
#endif

// ---------------- Layers ----------------
// A layer is vec4(base height, thickness, coverage change, pattern seed).
// The upper layer is thinner, a bit sparser, has its own pattern and moves faster.
#define BLOCKY_STYLE (CLOUD_STYLE == 1 || CLOUD_STYLE == 3)
#define CLOUD_STEPS_UPPER (CLOUD_STEPS / 2 < 4 ? 4 : CLOUD_STEPS / 2)
// Layer i (0 = the main one): each one higher up, Layer Spacing (CLOUD_LAYER2_HEIGHT) above
// the last, thinner, a bit sparser and with its own pattern
vec4 cloudLayerN(int i) {
    float k = float(i);
    float thick = cloudTypeA().w; // (cloud type: thicker or thinner clouds)
    if (i == 0) return vec4(CLOUD_HEIGHT, BLOCKY_STYLE ? BLOCKY_CLOUD_THICKNESS : CLOUD_THICKNESS * thick, 0.0, 0.0);
    return vec4(CLOUD_HEIGHT + CLOUD_LAYER2_HEIGHT * k,
                BLOCKY_STYLE ? BLOCKY_CLOUD_THICKNESS * max(0.85 - 0.1 * k, 0.45) : max(30.0 - 4.0 * k, 14.0) * thick,
                -0.04 - 0.03 * k, k);
}
vec4 cloudLayer1() { return cloudLayerN(0); }
vec4 cloudLayer2() { return cloudLayerN(1); }
// Height band the cloud layers fill (world y): nothing above or below it can be cloud
vec2 cloudHeightBand() {
    vec4 top = cloudLayerN(CLOUD_LAYERS - 1);
    return vec2(cloudLayer1().x, max(cloudLayer1().x + cloudLayer1().y, top.x + top.y));
}
vec2 layerWind(vec4 L) { return cloudWind() * (1.0 + 0.35 * L.w); }
vec2 layerSeed(vec4 L) { return L.w * vec2(37.3, -19.1); }
// Where a point of the realistic/stylized clouds is in their noise pattern (A: cloud type;
// the wind is scaled with the pattern so clouds drift at the same speed whatever their size)
vec2 cloudUV(vec2 xz, vec4 L, vec4 A) { return (xz * 0.0045 + layerWind(L)) * A.x + layerSeed(L) + cloudTypeSeed(); }
// 1 - how much of the sky this layer covers
float cloudCut(vec4 L, vec4 A) { return 1.0 - (CLOUD_COVERAGE + L.z + rainStrength * 0.2 + A.y); }

// > 0 inside a cloud column; larger = taller/denser
float cloudShape(vec2 xz, bool detail, vec4 L) {
    vec4 A = cloudTypeA();
    vec2 uv = cloudUV(xz, L, A);
    float n = cNoise(uv) * 0.5 + cNoise(uv * 2.03 + 17.1) * 0.25;
    float w = 0.75;
    if (detail) { n += cNoise(uv * 4.07 + 41.3) * 0.125; w = 0.875; }
    return n / w - cloudCut(L, A);
}

#if CLOUD_STYLE == 2
  #define CLOUD_EDGE 7.0 // crisp edges
  #define CLOUD_BASE 0.1
#else
  #define CLOUD_EDGE 2.5
  #define CLOUD_BASE 0.2
#endif

float cloudDensity(vec3 p, bool detail, vec4 L) {
    float h = (p.y - L.x) / L.y;
    if (h < 0.0 || h > 1.0) return 0.0;
    // Same result as building cloudShape() in full, but octave by octave, stopping as soon as
    // the rest can no longer change the answer: each noise layer can only add up to its
    // weight (2nd: 0.25, 3rd: 0.125), and the edge erosion only take away up to 0.09 + 0.06 h.
    // So clear sky between clouds and the solid middle of a cloud skip most of the noise
    // lookups (the bulk of the cost of clouds). Exact.
    float base = smoothstep(0.0, CLOUD_BASE, h);
    vec4 A = cloudTypeA();      // cloud type (x scale, y coverage, z tallness)
    float K = A.z;              // how fast tops rise with the noise: higher = taller towers
    float puff = cloudTypeB().x; // how strongly the edges break up into puffs
    vec2 uv = cloudUV(p.xz, L, A);
    float c = cloudCut(L, A);
    float n = cNoise(uv) * 0.5;
    if (!detail) {
        if (((n + 0.25) / 0.75 - c) * K - h <= 0.0) return 0.0;
        if (((n / 0.75 - c) * K - h) * CLOUD_EDGE >= 1.0) return base;
        n += cNoise(uv * 2.03 + 17.1) * 0.25;
        return clamp(((n / 0.75 - c) * K - h) * CLOUD_EDGE, 0.0, 1.0) * base;
    }
    float erodeMax = (0.09 + 0.06 * h) * puff;
    if (((n + 0.375) / 0.875 - c) * K - h <= 0.0) return 0.0;                          // can't reach 0
    if (((n / 0.875 - c - erodeMax) * K - h) * CLOUD_EDGE >= 1.0) return base;          // can't drop below 1
    n += cNoise(uv * 2.03 + 17.1) * 0.25;
    if (((n + 0.125) / 0.875 - c) * K - h <= 0.0) return 0.0;
    if (((n / 0.875 - c - erodeMax) * K - h) * CLOUD_EDGE >= 1.0) return base;
    float s = (n + cNoise(uv * 4.07 + 41.3) * 0.125) / 0.875 - c;
    // Height-skewed detail noise erodes the edges into puffs (smaller puffs for smaller clouds)
    vec2 q = (p.xz * 0.04 + layerWind(L) * 9.0) * sqrt(A.x) + vec2(h * 3.1, -h * 2.3) + layerSeed(L);
    s -= (cNoise(q) * (0.06 + 0.06 * h) + cNoise(q * 2.7 + 5.3) * 0.03) * puff;
    return clamp((s * K - h) * CLOUD_EDGE, 0.0, 1.0) * base;
}

// ---------------- Blocky cloud grid (styles 1 and 3) ----------------
// The grid drifts with the wind as a whole, so blocks slide across the sky instead of
// popping in and out. Coordinates below are in that drifting frame.

// Block width of layer L: each layer up has smaller blocks (Smaller Blocks Higher Up), so
// the higher ones look further away. The cloud banks themselves keep their size.
float layerBlockSize(vec4 L) { return BLOCKY_CLOUD_SIZE * max(1.0 - BLOCKY_SIZE_FALLOFF * L.w, 0.5); }
vec2 blockyWind(vec4 L) { return layerWind(L) / 0.0045; }

// Is this grid cell (integer coordinates) a cloud block?
float blockyFilled(vec2 cell, vec4 L) {
    vec2 uv = (cell + 0.5) * layerBlockSize(L) * 0.0045 + layerSeed(L);
    float n = cNoise(uv) * 0.5 + cNoise(uv * 2.03 + 17.1) * 0.25;
    n = n / 0.75 + (cHash(cell + L.w * 101.0) - 0.5) * 0.12; // per-block randomness for ragged edges
    return step(1.0 - (CLOUD_COVERAGE + L.z + rainStrength * 0.2), n);
}

#if CLOUD_STYLE == 1
// How much cloud a block holds: 0 = empty sky, 0.7 (edge of a cloud bank) to 1 (deep inside
// it, where the cloud swells taller)
float blockyMass(vec2 cell, vec4 L) {
    vec2 uv = (cell + 0.5) * layerBlockSize(L) * 0.0045 + layerSeed(L);
    float n = cNoise(uv) * 0.5 + cNoise(uv * 2.03 + 17.1) * 0.25;
    n = n / 0.75 + (cHash(cell + L.w * 101.0) - 0.5) * 0.12;
    float e = n - (1.0 - (CLOUD_COVERAGE + L.z + rainStrength * 0.2));
    return e < 0.0 ? 0.0 : 0.7 + 0.3 * min(e * 8.0, 1.0);
}

// cNoise at a point p, given the lattice hashes around i0 (rows r0..r2 = y 0..2, x 0..2 in
// each): p must lie within one lattice step of i0. Same result as cNoise(p).
float cNoiseShared(vec2 p, vec2 i0, vec3 r0, vec3 r1, vec3 r2) {
    vec2 i = floor(p), f = p - i;
    vec2 sel = i - i0; // 0 or 1 on each axis
    vec2 u = f * f * (3.0 - 2.0 * f);
    vec3 lo = mix(r0, r1, sel.y), hi = mix(r1, r2, sel.y);
    return mix(mix(mix(lo.x, lo.y, sel.x), mix(lo.y, lo.z, sel.x), u.x),
               mix(mix(hi.x, hi.y, sel.x), mix(hi.y, hi.z, sel.x), u.x), u.y);
}

// cNoise at the 4 corners of a square (p, p + d on x, on y, on both) for d < 1: they share
// lattice points, so 9 hashes instead of 16. Exactly the same as 4 cNoise calls.
vec4 cNoise4(vec2 p, vec2 px, vec2 py, vec2 pxy) {
    vec2 i0 = floor(p);
    vec3 r0 = vec3(cHash(i0), cHash(i0 + vec2(1.0, 0.0)), cHash(i0 + vec2(2.0, 0.0)));
    vec3 r1 = vec3(cHash(i0 + vec2(0.0, 1.0)), cHash(i0 + vec2(1.0, 1.0)), cHash(i0 + vec2(2.0, 1.0)));
    vec3 r2 = vec3(cHash(i0 + vec2(0.0, 2.0)), cHash(i0 + vec2(1.0, 2.0)), cHash(i0 + vec2(2.0, 2.0)));
    return vec4(cNoiseShared(p, i0, r0, r1, r2), cNoiseShared(px, i0, r0, r1, r2),
                cNoiseShared(py, i0, r0, r1, r2), cNoiseShared(pxy, i0, r0, r1, r2));
}

// blockyMass of the 2x2 group of blocks with lower corner c (x: c, c + x, c + y, c + both).
// Same results as 4 blockyMass calls, for about half the work.
vec4 blockyMass4(vec2 c, vec4 L) {
    vec2 uv  = (c + 0.5) * layerBlockSize(L) * 0.0045 + layerSeed(L);
    vec2 uvx = (c + vec2(1.5, 0.5)) * layerBlockSize(L) * 0.0045 + layerSeed(L);
    vec2 uvy = (c + vec2(0.5, 1.5)) * layerBlockSize(L) * 0.0045 + layerSeed(L);
    vec2 uvxy = (c + 1.5) * layerBlockSize(L) * 0.0045 + layerSeed(L);
    vec4 n = cNoise4(uv, uvx, uvy, uvxy) * 0.5
           + cNoise4(uv * 2.03 + 17.1, uvx * 2.03 + 17.1, uvy * 2.03 + 17.1, uvxy * 2.03 + 17.1) * 0.25;
    vec4 rnd = vec4(cHash(c + L.w * 101.0), cHash(c + vec2(1.0, 0.0) + L.w * 101.0),
                    cHash(c + vec2(0.0, 1.0) + L.w * 101.0), cHash(c + 1.0 + L.w * 101.0));
    vec4 e = n / 0.75 + (rnd - 0.5) * 0.12 - (1.0 - (CLOUD_COVERAGE + L.z + rainStrength * 0.2));
    return mix(vec4(0.0), 0.7 + 0.3 * min(e * 8.0, 1.0), step(0.0, e));
}

#define FLUFF_ROUND 0.3

// The block map (colortex14, program/cloudgrid.glsl): CLOUD_GRID blocks each way, centred on
// you, in the drifting grid of each layer. This is the block at its lower-left corner.
#define CLOUD_GRID 512.0
vec2 cloudGridOrigin(vec4 L) { return floor((cameraPosition.xz + blockyWind(L)) / layerBlockSize(L)) - CLOUD_GRID * 0.5; }

  #ifdef CLOUD_GRID_TEX
uniform sampler2D colortex14;
uniform sampler2D colortex15;
// fluffyField from the block map: the texture's own blending does the rounding, by reading
// it between two blocks' pixels only near their shared side. Fades out over the map's last 32
// blocks (only within the cloud distance with narrow blocks) and nothing beyond.
float fluffyFieldTex(vec2 q, vec2 origin, vec4 L) {
    vec2 g = q / layerBlockSize(L) - 0.5;
    vec2 i = floor(g);
    vec2 t = i - origin + 0.5 + smoothstep(0.5 - FLUFF_ROUND, 0.5 + FLUFF_ROUND, g - i);
    float edge = min(min(t.x, t.y), CLOUD_GRID - max(t.x, t.y));
    if (edge < 1.0) return 0.0;
    // (layers 1-4: the map's 4 channels; layer 5: the second map)
    float m;
    if (L.w < 3.5) {
        vec4 c = texture2D(colortex14, t / CLOUD_GRID);
        m = L.w < 0.5 ? c.r : (L.w < 1.5 ? c.g : (L.w < 2.5 ? c.b : c.a));
    } else m = texture2D(colortex15, t / CLOUD_GRID).r;
    return m * min(edge / 32.0, 1.0);
}
  #endif

// The blocks blended into each other only near their sides (inside a block it stays flat),
// so where blocks meet it's solid, lone corners round off and inside corners fill in
float fluffyField(vec2 q, vec4 L) {
    vec2 g = q / layerBlockSize(L) - 0.5;
    vec2 i = floor(g);
    vec2 f = smoothstep(0.5 - FLUFF_ROUND, 0.5 + FLUFF_ROUND, g - i);
    vec4 m = blockyMass4(i, L);
    return mix(mix(m.x, m.y, f.x), mix(m.z, m.w, f.x), f.y);
}

// Cloud density (0..1) at height h (0 = bottom of the layer, 1 = top) from the blended block
// value v. Rounded top and a flatter belly: the edge pulls in toward the top and bottom of the
// layer, further for thin (edge) blocks, so cloud banks dome up in the middle. detail: puffy
// cotton-ball lumps on the surface (in the drifting frame q, so they ride along), worked out only
// near the surface, where they can change the result.
// Wispy Edges (BLOCKY_CLOUD_WISPS): finer noise right at the surface frays the edges and lets
// small puffs break off just outside them.
float fluffyShape(float v, float h, vec2 q, bool detail) {
    float e = h * 2.0 - 1.0;
    float s = v - 0.36 - e * e * (e > 0.0 ? 0.5 : 0.32);
    if (detail && s > -0.115 - 0.09 * BLOCKY_CLOUD_WISPS && s < 0.24) {
        vec2 r = q * 0.11 + vec2(h * 1.7, -h * 1.3);
        s += (cNoise(r) - 0.5) * 0.16 + (cNoise(r * 2.6 + 7.3) - 0.5) * 0.07;
        float edge = 1.0 - smoothstep(-0.05, 0.2, s);
        if (BLOCKY_CLOUD_WISPS > 0.0 && edge > 0.0) s += (cNoise(r * 5.3 + vec2(2.9, h * 3.1)) - 0.45) * 0.18 * BLOCKY_CLOUD_WISPS * edge;
    }
    return clamp(s * 8.0, 0.0, 1.0);
}
#endif

vec3 cloudLightDir() { return normalize(mat3(gbufferModelViewInverse) * shadowLightPosition); }

// Cloud Distance (CLOUD_MAX_DIST) counts across the ground, not along the line of sight: flying
// far above the clouds, the ones below are thousands of blocks down but should all still show
float cloudReach(vec3 dirW) { return CLOUD_MAX_DIST / max(length(dirW.xz), 1e-3); }
// Clouds thin out over the last quarter of the reach (R blocks across the ground), so the edge of
// the cloud field is never a hard line (seen from high above, it would be a ring around you)
float cloudEdgeFade(float t, vec3 dirW, float R) { return 1.0 - smoothstep(R * 0.75, R, t * length(dirW.xz)); }
// How much air a distance t along dirW looks through, for the haze: mostly the distance across
// the ground, and the air thins out once you fly well above the clouds (seen from high above,
// the clouds below stay clear)
float cloudHazeDist(float t, vec3 dirW) {
    float thin = exp(-max(cameraPosition.y - CLOUD_HEIGHT - 400.0, 0.0) / 2400.0);
    return min(t, t * length(dirW.xz) + 400.0) * thin;
}

// dirW: normalized world-space view direction. Returns scattered light (rgb)
// and transmittance (a): result = background * a + rgb.
vec4 renderSoftLayer(vec3 dirW, float sceneDist, float dither, vec3 lightCol, vec3 ambientCol, vec3 fogCol, vec4 L, int steps) {
    vec3 ro = cameraPosition;
    float dy = abs(dirW.y) < 0.0001 ? 0.0001 : dirW.y;
    float t0 = (L.x - ro.y) / dy;
    float t1 = (L.x + L.y - ro.y) / dy;
    float tMin = max(min(t0, t1), 0.0);
    float tMax = min(max(t0, t1), min(sceneDist, cloudReach(dirW)));
    if (tMax <= tMin) return vec4(0.0, 0.0, 0.0, 1.0);

    float stepLen = (tMax - tMin) / float(steps);
    vec3 Lw  = cloudLightDir();
    float mu = dot(dirW, Lw);
    // Henyey-Greenstein forward lobe (g = 0.55) blended with isotropic: silver linings
    float hg = 0.6975 / pow(1.3025 - 1.1 * mu, 1.5);
    float phase = 0.5 + 0.5 * hg;
    float sigma = 0.12 * CLOUD_DENSITY;
    float probe = L.y / 48.0; // light probe distances scale with the layer's thickness

    float T = 1.0;
    vec3 S = vec3(0.0);
    vec3 p = ro + dirW * (tMin + stepLen * dither);
    for (int i = 0; i < CLOUD_STEPS; i++) {
        if (i >= steps) break;
        float d = cloudDensity(p, true, L);
        if (d > 0.01) {
            float h    = (p.y - L.x) / L.y;
            // Two light probes toward the sun; second term fakes multiple scattering
            float od   = cloudDensity(p + Lw * (8.0 * probe), false, L) + cloudDensity(p + Lw * (24.0 * probe), false, L);
            float sunT = exp(-od * sigma * 16.0) * 0.8 + exp(-od * sigma * 4.0) * 0.2;
#if CLOUD_STYLE == 2
            sunT = mix(0.22, 1.0, smoothstep(0.3, 0.42, sunT)); // two-tone: lit or shaded
#endif
            vec3 lum   = lightCol * (sunT * phase * 0.9) + ambientCol * (0.3 + 0.8 * h);
            float st   = exp(-d * sigma * stepLen);
            S += T * (1.0 - st) * lum;
            T *= st;
            if (T < 0.03) break;
        }
        p += dirW * stepLen;
    }
    // Aerial perspective: distant clouds melt into the sky
    float fade = exp(-cloudHazeDist(tMin, dirW) * 0.00035);
    S = S * fade + fogCol * (1.0 - T) * (1.0 - fade);
    float edge = cloudEdgeFade(tMin, dirW, CLOUD_MAX_DIST);
    return vec4(S * edge, mix(1.0, T, edge));
}

// ---------------- Sharp blocky clouds (style 3) ----------------
vec4 renderBlockyLayer(vec3 dirW, float sceneDist, vec3 lightCol, vec3 ambientCol, vec3 fogCol, vec4 L) {
    float base = L.x, top = L.x + L.y;
    vec2 wind = blockyWind(L);
    vec3 ro = cameraPosition + vec3(wind.x, 0.0, wind.y);
    float dy = abs(dirW.y) < 0.0001 ? 0.0001 : dirW.y;
    float t0 = (base - ro.y) / dy, t1 = (top - ro.y) / dy;
    float tMin = max(min(t0, t1), 0.0);
    float tMax = min(max(t0, t1), min(sceneDist, cloudReach(dirW)));
    if (tMax <= tMin) return vec4(0.0, 0.0, 0.0, 1.0);

    // 2D grid walk (DDA) through the cells the ray crosses inside the layer
    float cs = layerBlockSize(L);
    vec3 p = ro + dirW * tMin;
    vec2 cell = floor(p.xz / cs);
    vec2 stp  = vec2(dirW.x >= 0.0 ? 1.0 : -1.0, dirW.z >= 0.0 ? 1.0 : -1.0);
    vec2 invD = 1.0 / max(abs(dirW.xz), vec2(1e-5));
    vec2 tNext = tMin + ((cell + max(stp, 0.0)) * cs - p.xz) * stp * invD;
    vec2 tDelta = cs * invD;
    // Entering through the bottom or top of the layer, unless we start inside it
    vec3 n = tMin > 0.0 ? vec3(0.0, -sign(dy), 0.0) : -dirW;
    float t = tMin;
    bool hit = false;
    for (int i = 0; i < 64; i++) {
        if (blockyFilled(cell, L) > 0.5) { hit = true; break; }
        if (tNext.x < tNext.y) { t = tNext.x; tNext.x += tDelta.x; cell.x += stp.x; n = vec3(-stp.x, 0.0, 0.0); }
        else                   { t = tNext.y; tNext.y += tDelta.y; cell.y += stp.y; n = vec3(0.0, 0.0, -stp.y); }
        if (t > tMax) break;
    }
    if (!hit) return vec4(0.0, 0.0, 0.0, 1.0);

    // Face shading: sunlit faces bright, tops catch the sky, undersides darker
    vec3 hp = ro + dirW * t;
    vec3 Lw = cloudLightDir();
    float sun = max(dot(n, Lw), 0.0);
    // Self-shadow: is the next block toward the sun also cloud?
    vec3 sp = hp + Lw * (cs * 0.9);
    if (sp.y > base && sp.y < top && blockyFilled(floor(sp.xz / cs), L) > 0.5) sun *= 0.35;
    float hgt = clamp((hp.y - base) / L.y, 0.0, 1.0);
    float ao  = n.y > 0.5 ? 1.0 : (n.y < -0.5 ? 0.6 : mix(0.7, 1.0, hgt)); // darker toward the bottom
    float mu  = dot(dirW, Lw);
    float glow = pow(max(mu, 0.0), 8.0) * 0.35;                       // light shining through edges
    vec3 lum = lightCol * (sun * 0.75 + 0.12 + glow) + ambientCol * (0.95 + 0.45 * n.y) * ao;

    // Fade into the sky with distance, and out entirely near the far limit
    float fade  = exp(-cloudHazeDist(t, dirW) * 0.00035);
    float alpha = 1.0 - smoothstep(CLOUD_MAX_DIST * 0.6, CLOUD_MAX_DIST, t * length(dirW.xz));
    return vec4(mix(fogCol, lum, fade) * alpha, 1.0 - alpha);
}

#if CLOUD_STYLE == 1
// Mass of a block for the light probes, from the cached 2x2 group (c0 = its lower corner): the
// nearest block of the group. (Probes reach only a few blocks out, so that's nearly always the
// right one, and working out new blocks here would make the shader too big to run fast.)
float cachedMass(vec2 cell, vec2 c0, vec4 m) {
    vec2 r = clamp(cell - c0, 0.0, 1.0);
    return mix(mix(m.x, m.y, r.x), mix(m.z, m.w, r.x), r.y);
}

// Flying above a fluffy layer: past the block map, the rest of the layer as far as you can see,
// as a flat sheet of cloud tops in the same pattern (a few noise reads instead of a march).
// res: the layer so far (near part), reach: how far across the ground that part goes.
vec4 farCloudSheet(vec4 res, vec3 dirW, float dy, float phase, vec3 lightCol, vec3 ambientCol, vec3 fogCol, vec4 L, float reach) {
    vec3 ro = cameraPosition;
    float above = smoothstep(L.x + L.y, L.x + L.y + 300.0, ro.y);
    float tm = (L.x + L.y * 0.6 - ro.y) / dy;
    if (above <= 0.0 || tm <= 0.0 || res.a <= 0.03) return res;
    float hd = tm * length(dirW.xz);
    float w = above * (1.0 - cloudEdgeFade(tm, dirW, reach)) * (1.0 - smoothstep(9000.0, 12000.0, hd));
    if (w <= 0.0) return res;
    // In whole blocks (like the near clouds) until they get too small to see, then smooth
    vec2 q = ro.xz + dirW.xz * tm + blockyWind(L);
    float cs = layerBlockSize(L);
    q = mix((floor(q / cs) + 0.5) * cs, q, smoothstep(4000.0, 7000.0, hd));
    vec2 uv = q * 0.0045 + layerSeed(L);
    float n = (cNoise(uv) * 0.5 + cNoise(uv * 2.03 + 17.1) * 0.25) / 0.75;
    float cov = smoothstep(-0.02, 0.08, n - (1.0 - (CLOUD_COVERAGE + L.z + rainStrength * 0.2))) * w;
    vec3 lum = lightCol * (0.85 * phase * 0.9) + ambientCol * 1.3;
    float ff = exp(-cloudHazeDist(tm, dirW) * 0.00035 * (1.0 + 0.2 * CLOUD_LAYER_HAZE * L.w))
             * (1.0 - min(0.025 * CLOUD_LAYER_HAZE * L.w, 0.3));
    res.rgb += res.a * cov * mix(fogCol, lum, ff);
    res.a *= 1.0 - cov;
    return res;
}

// Like renderSoftLayer, for the fluffy blocks. Working out whether a block is cloud is the
// costly part, and a ray takes many steps through the same few blocks, so the 2x2 group of
// blocks the step blends between is kept and only worked out again when the ray moves on.
vec4 renderFluffyLayer(vec3 dirW, float sceneDist, float dither, vec3 lightCol, vec3 ambientCol, vec3 fogCol, vec4 L, int steps) {
    vec3 ro = cameraPosition;
    float dy = abs(dirW.y) < 0.0001 ? 0.0001 : dirW.y;
    float t0 = (L.x - ro.y) / dy;
    float t1 = (L.x + L.y - ro.y) / dy;
    float tMin = max(min(t0, t1), 0.0);
#ifdef CLOUD_GRID_TEX
    // (and no further than the block map reaches, inside its faded border)
    float reach = min(CLOUD_MAX_DIST, (CLOUD_GRID * 0.5 - 40.0) * layerBlockSize(L));
#else
    float reach = CLOUD_MAX_DIST;
#endif
    float tMax = min(max(t0, t1), min(sceneDist, reach / max(length(dirW.xz), 1e-3)));
    vec3 Lw  = cloudLightDir();
    float mu = dot(dirW, Lw);
    float hg = 0.6975 / pow(1.3025 - 1.1 * mu, 1.5);
    float phase = 0.5 + 0.5 * hg;
    if (tMax <= tMin) return sceneDist > 1e6 ? farCloudSheet(vec4(0.0, 0.0, 0.0, 1.0), dirW, dy, phase, lightCol, ambientCol, fogCol, L, reach)
                                             : vec4(0.0, 0.0, 0.0, 1.0);

    // The layer is thin: a short path through it (looking up) needs only a few steps of about
    // 2 blocks; the full count is kept for long, slanting paths
    steps = int(clamp(ceil((tMax - tMin) * 0.5), 3.0, float(steps)));
    float stepLen = (tMax - tMin) / float(steps);
    float sigma = 0.35 * CLOUD_DENSITY; // thin layer: denser, so the lumps read as solid
    vec2 wind = blockyWind(L);
    vec3 probe1 = Lw * (L.y * 0.17), probe2 = Lw * (L.y * 0.5);
    // Cloud Edge Glow: looking toward the sun, light shining through the thin edges of a cloud
    // makes them glow (silver linings); lit thin parts get a sharp extra forward lobe
    vec3 rimCol = lightCol * (pow(max(mu, 0.0), 10.0) * 3.0 * BLOCKY_CLOUD_RIM);
    // Sunset Cloud Colour: while the sun is near the horizon it lights the clouds from the
    // side and below, so undersides and the sides toward it glow orange and pink
    float sunH = dot(normalize(sunPosition), normalize(upPosition));
    float dusk = clamp(smoothstep(0.34, 0.03, sunH) * smoothstep(-0.17, -0.02, sunH), 0.0, 1.0) * CLOUD_SUNSET_GLOW;
    vec3 duskCol = vec3(1.0, 0.45, 0.32) * (luma(lightCol) + 0.08) * 1.4 * dusk * (0.35 + 0.65 * (0.5 + 0.5 * mu));

    float T = 1.0;
    vec3 S = vec3(0.0);
    vec3 p = ro + dirW * (tMin + stepLen * dither);
#ifdef CLOUD_GRID_TEX
    vec2 origin = cloudGridOrigin(L);
    for (int i = 0; i < CLOUD_STEPS; i++) {
        if (i >= steps) break;
        vec2 q = p.xz + wind;
        float v = fluffyFieldTex(q, origin, L);
        if (v > 0.05) {
            float h = clamp((p.y - L.x) / L.y, 0.0, 1.0);
            float d = fluffyShape(v, h, q, true);
            if (d > 0.01) {
                // Two light probes toward the sun
                vec3 a = p + probe1, b = p + probe2;
                float od = fluffyShape(fluffyFieldTex(a.xz + wind, origin, L), (a.y - L.x) / L.y, q, false)
                         + fluffyShape(fluffyFieldTex(b.xz + wind, origin, L), (b.y - L.x) / L.y, q, false);
                float sunT = exp(-od * 1.2) * 0.75 + exp(-od * 0.3) * 0.25;
                // Light bouncing around inside keeps even the shaded bellies soft and bright
                vec3 lum = lightCol * ((0.18 + 0.82 * sunT) * phase * 0.9) + ambientCol * (0.55 + 0.75 * h)
                         + rimCol * ((1.0 - d) * sunT) + duskCol * (1.0 - h);
                float st = exp(-d * sigma * stepLen);
                S += T * (1.0 - st) * lum;
                T *= st;
                if (T < 0.03) break;
            }
        }
        p += dirW * stepLen;
    }
#else
    vec2 c0 = vec2(-1e9);
    vec4 m = vec4(0.0);
    for (int i = 0; i < CLOUD_STEPS; i++) {
        if (i >= steps) break;
        vec2 q = p.xz + wind;
        vec2 g = q / layerBlockSize(L) - 0.5;
        vec2 gi = floor(g);
        if (gi != c0) {
            c0 = gi;
            m = blockyMass4(gi, L);
        }
        if (m != vec4(0.0)) {
            vec2 f = smoothstep(0.5 - FLUFF_ROUND, 0.5 + FLUFF_ROUND, g - gi);
            float v = mix(mix(m.x, m.y, f.x), mix(m.z, m.w, f.x), f.y);
            float h = clamp((p.y - L.x) / L.y, 0.0, 1.0);
            float d = fluffyShape(v, h, q, true);
            if (d > 0.01) {
                // Two light probes toward the sun, in whole blocks (cached where they can be)
                vec3 a = p + probe1, b = p + probe2;
                float od = fluffyShape(cachedMass(floor((a.xz + wind) / layerBlockSize(L)), c0, m), (a.y - L.x) / L.y, q, false)
                         + fluffyShape(cachedMass(floor((b.xz + wind) / layerBlockSize(L)), c0, m), (b.y - L.x) / L.y, q, false);
                float sunT = exp(-od * 1.2) * 0.75 + exp(-od * 0.3) * 0.25;
                // Light bouncing around inside keeps even the shaded bellies soft and bright
                vec3 lum = lightCol * ((0.18 + 0.82 * sunT) * phase * 0.9) + ambientCol * (0.55 + 0.75 * h)
                         + rimCol * ((1.0 - d) * sunT) + duskCol * (1.0 - h);
                float st = exp(-d * sigma * stepLen);
                S += T * (1.0 - st) * lum;
                T *= st;
                if (T < 0.03) break;
            }
        }
        p += dirW * stepLen;
    }
#endif
    // Distant Layer Haze: far clouds melt into the sky, and each layer up more so (it's seen
    // through more air), even overhead: the layers read as stacked one behind the other
    float fade = exp(-cloudHazeDist(tMin, dirW) * 0.00035 * (1.0 + 0.2 * CLOUD_LAYER_HAZE * L.w));
    fade *= 1.0 - min(0.025 * CLOUD_LAYER_HAZE * L.w, 0.3);
    S = S * fade + fogCol * (1.0 - T) * (1.0 - fade);
    float edge = cloudEdgeFade(tMin, dirW, reach);
    vec4 res = vec4(S * edge, mix(1.0, T, edge));

    if (sceneDist <= 1e6) return res; // (only over open sky: never in front of terrain)
    return farCloudSheet(res, dirW, dy, phase, lightCol, ambientCol, fogCol, L, reach);
}
#endif

#ifdef HIGH_CIRRUS
// Very high, thin, wispy cirrus streaks painted on a plane far above everything (no
// tracing, so nearly free). Thin ice clouds stay bright and pick up sunset colours.
#define CIRRUS_HEIGHT 1400.0
vec4 renderCirrus(vec3 dirW, vec3 lightCol, vec3 ambientCol) {
    // (Seen from above too, when flying higher: only rays that actually reach its height)
    float dh = CIRRUS_HEIGHT - cameraPosition.y;
    if (abs(dirW.y) < 0.01 || dirW.y * dh <= 0.0) return vec4(0.0, 0.0, 0.0, 1.0);
    float t = dh / dirW.y;
    vec2 uv = (cameraPosition.xz + dirW.xz * t) * 0.0011 + cloudWind() * 2.2;
    vec2 q  = vec2(uv.x * 0.6 + uv.y * 0.8, (uv.y * 0.6 - uv.x * 0.8) * 3.0); // streaks along the wind
    float n = cNoise(q) * 0.55 + cNoise(q * 2.3 + 7.7) * 0.3 + cNoise(q * 5.1 + 3.1) * 0.15;
    float patches = smoothstep(0.5, 0.8, cNoise(uv * 0.3 + 3.7)); // cirrus comes in patches
    float c = smoothstep(0.86 - CLOUD_COVERAGE * 0.45, 0.98, n) * 0.42 * min(patches * cloudTypeB().y, 1.0)
            * smoothstep(0.01, 0.15, abs(dirW.y)) * exp(-cloudHazeDist(t, dirW) * 0.00012);
    return vec4((lightCol * 0.55 + ambientCol * 1.3) * c, 1.0 - c);
}
#endif

vec4 renderLayer(vec3 dirW, float sceneDist, float dither, vec3 lightCol, vec3 ambientCol, vec3 fogCol, vec4 L, int steps) {
#if CLOUD_STYLE == 3
    return renderBlockyLayer(dirW, sceneDist, lightCol, ambientCol, fogCol, L);
#elif CLOUD_STYLE == 1
    return renderFluffyLayer(dirW, sceneDist, dither, lightCol, ambientCol, fogCol, L, steps);
#else
    return renderSoftLayer(dirW, sceneDist, dither, lightCol, ambientCol, fogCol, L, steps);
#endif
}

// Front to back: put a layer behind what has been gathered so far
void addBehind(inout vec4 acc, vec4 layer) { acc.rgb += acc.a * layer.rgb; acc.a *= layer.a; }

// The half-size cloud pass writes this alpha where terrain hides all the sky (nothing to do)
#define CLOUDS_SKIPPED 1000.0

// All cloud layers along a view ray: rgb = light, a = how much of the background shows
vec4 renderClouds(vec3 dirW, float sceneDist, float dither, vec3 lightCol, vec3 ambientCol, vec3 fogCol) {
    vec4 acc = vec4(0.0, 0.0, 0.0, 1.0);
    // Nearest layer first: looking up, from the lowest up; looking down, from the highest down
    // (a layer the ray doesn't cross gives nothing). Behind cloud that's already (nearly)
    // opaque nothing shows, so the layers behind aren't worked out there at all (the same 3%
    // cut-off each layer's own march uses).
    bool up = dirW.y > 0.0;
#ifdef HIGH_CIRRUS
    // Flying above the cirrus and looking down: it's in front of all the layers
    bool cirrusFirst = cameraPosition.y > CIRRUS_HEIGHT && sceneDist > 1e6;
    if (cirrusFirst) addBehind(acc, renderCirrus(dirW, lightCol, ambientCol));
#endif
    for (int k = 0; k < CLOUD_LAYERS; k++) {
        if (acc.a <= 0.03) break;
        int i = up ? k : CLOUD_LAYERS - 1 - k;
        addBehind(acc, renderLayer(dirW, sceneDist, dither, lightCol, ambientCol, fogCol, cloudLayerN(i), i == 0 ? CLOUD_STEPS : CLOUD_STEPS_UPPER));
    }
#ifdef HIGH_CIRRUS
    if (sceneDist > 1e6 && !cirrusFirst && acc.a > 0.03) addBehind(acc, renderCirrus(dirW, lightCol, ambientCol)); // only over open sky
#endif
    return acc;
}

// How much cloud covers a point of a layer (xz), 0..1, matching the cloud style
float cloudCoverAt(vec2 xz, vec4 L) {
#if CLOUD_STYLE == 1
    return clamp((fluffyField(xz + blockyWind(L), L) - 0.36) * 8.0, 0.0, 1.0); // (at mid-height)
#elif CLOUD_STYLE == 3
    return blockyFilled(floor((xz + blockyWind(L)) / layerBlockSize(L)), L);
#else
    // = clamp(cloudShape(xz, false, L) * 6.0, 0.0, 1.0), skipping the second octave where it
    // can't change the result (it adds at most 0.25)
    vec4 A = cloudTypeA();
    vec2 uv = cloudUV(xz, L, A);
    float c = cloudCut(L, A);
    float n = cNoise(uv) * 0.5;
    if ((n + 0.25) / 0.75 - c <= 0.0) return 0.0;
    if ((n / 0.75 - c) * 6.0 >= 1.0) return 1.0;
    n += cNoise(uv * 2.03 + 17.1) * 0.25;
    return clamp((n / 0.75 - c) * 6.0, 0.0, 1.0);
#endif
}

// Cloud cover from the coarse pattern only (its finer detail averaged in): for reflections in
// far-away water, where the detail would be lost anyway
float cloudCoverRough(vec2 xz, vec4 L) {
#if BLOCKY_STYLE
    return cloudCoverAt(xz, L);
#else
    vec4 A = cloudTypeA();
    vec2 uv = cloudUV(xz, L, A);
    float c = cloudCut(L, A);
    return clamp(((cNoise(uv) * 0.5 + 0.125) / 0.75 - c) * 6.0, 0.0, 1.0);
#endif
}

// One flat lookup for reflections (water): sky with the main cloud layer painted on it
vec3 flatCloudsOnSky(vec3 dirW, vec3 sky, vec3 lightCol, vec3 ambientCol) {
    if (dirW.y <= 0.02) return sky;
    vec4 L = cloudLayer1();
    float t = (L.x + L.y * 0.5 - cameraPosition.y) / dirW.y;
    if (t < 0.0) return sky;
#ifdef DH_PROGRAM
    float a = cloudCoverRough(cameraPosition.xz + dirW.xz * t, L) * exp(-t * 0.00035);
#else
    float a = cloudCoverAt(cameraPosition.xz + dirW.xz * t, L) * exp(-t * 0.00035);
#endif
    return mix(sky, lightCol * 0.6 + ambientCol * 0.9, a);
}

// ---------------- Cloud shadows ----------------
// With the shadow pass on, the cloud cover above every spot is worked out once per frame
// into a small map (shadowcomp, program/cloudmap.glsl) and each pixel just looks it up:
// working it out for every pixel of every block, leaf and mob was one of the most expensive
// parts of drawing the world. All points along one ray of sunlight share the same clouds,
// so the map is laid out in the sun's view (like the shadow map, but much wider).
#define CLOUD_MAP_EXTENT 512.0 // blocks each side of the player, in the sun's view
// Map size in pixels, in the corner of shadowcolor1: 2 blocks per pixel is plenty for soft
// clouds; blocky clouds keep 1 block per pixel so their shadows keep crisp edges
#if BLOCKY_STYLE
  #define CLOUD_MAP_RES 1024.0
#else
  #define CLOUD_MAP_RES 512.0
#endif
#if defined SUN_SHADOWS && defined OVERWORLD
  #define CLOUD_SHADOW_MAP
  #if defined FSH && !defined CLOUD_MAP_PASS
    #define CLOUD_MAP_LOOKUP // (Distant Horizons terrain too: beyond the map it works it out itself)
uniform sampler2D shadowcolor1; // r = lower layer's cover, g = upper layer's
  #endif
#endif

// Height at which a layer's shadow is measured: its middle (blocky) or dense lower part (soft)
float layerShadowHeight(vec4 L) { return L.x + L.y * (BLOCKY_STYLE ? 0.5 : 0.35); }

// Cloud cover where the sun's ray through this point crosses each layer (x lower, y upper)
vec2 cloudCoverOnRay(vec3 worldPos, vec3 Lw) {
    vec4 L1 = cloudLayer1();
    vec2 cover = vec2(cloudCoverAt(worldPos.xz + Lw.xz * ((layerShadowHeight(L1) - worldPos.y) / max(Lw.y, 0.05)), L1), 0.0);
#if CLOUD_LAYERS >= 2
    vec4 L2 = cloudLayer2();
    cover.y = cloudCoverAt(worldPos.xz + Lw.xz * ((layerShadowHeight(L2) - worldPos.y) / max(Lw.y, 0.05)), L2);
#endif
    return cover;
}

// Moving shadows of the cloud layers on the ground: 1 = full sun, lower = shaded.
// Only layers above the point count; the upper layer is thinner.
float cloudShadowFromCover(vec2 cover, float y) {
    cover *= step(vec2(y), vec2(layerShadowHeight(cloudLayer1()), layerShadowHeight(cloudLayer2())));
    float c = 1.0 - (1.0 - cover.x) * (1.0 - cover.y * 0.8);
    return 1.0 - c * CLOUD_SHADOW_STRENGTH;
}

float cloudShadow(vec3 worldPos) {
#ifdef CLOUD_MAP_LOOKUP
    vec2 m = (shadowModelView * vec4(worldPos - cameraPosition, 1.0)).xy * (0.5 / CLOUD_MAP_EXTENT) + 0.5;
    if (max(abs(m.x - 0.5), abs(m.y - 0.5)) < 0.499) return cloudShadowFromCover(texture2D(shadowcolor1, m * (CLOUD_MAP_RES / float(shadowMapResolution))).rg, worldPos.y);
#endif
    return cloudShadowFromCover(cloudCoverOnRay(worldPos, cloudLightDir()), worldPos.y); // beyond the map
}
