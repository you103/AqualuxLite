// Volumetric clouds in three styles (CLOUD_STYLE):
//  0 Realistic: one slab of fbm-shaped cumulus between CLOUD_HEIGHT and
//    CLOUD_HEIGHT + CLOUD_THICKNESS. Cloud tops rise where the 2D noise is strongest,
//    giving 3D-looking puffs for the cost of 2D noise.
//  1 Blocky: Minecraft-style cloud blocks on a grid, traced cell by cell and shaded
//    per face (lit tops, softer sides, darker undersides, self-shadowing).
//  2 Stylized: the realistic shapes with crisper edges and two-tone cartoon shading.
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

// ---------------- Layers ----------------
// A layer is vec4(base height, thickness, coverage change, pattern seed).
// The upper layer is thinner, a bit sparser, has its own pattern and moves faster.
#define CLOUD_STEPS_UPPER (CLOUD_STEPS / 2 < 4 ? 4 : CLOUD_STEPS / 2)
vec4 cloudLayer1() { return vec4(CLOUD_HEIGHT, CLOUD_STYLE == 1 ? BLOCKY_CLOUD_THICKNESS : CLOUD_THICKNESS, 0.0, 0.0); }
vec4 cloudLayer2() { return vec4(CLOUD_HEIGHT + CLOUD_LAYER2_HEIGHT, CLOUD_STYLE == 1 ? BLOCKY_CLOUD_THICKNESS * 0.75 : 26.0, -0.07, 1.0); }
// Height band the cloud layers fill (world y): nothing above or below it can be cloud
vec2 cloudHeightBand() {
#if CLOUD_LAYERS >= 2
    vec4 L2 = cloudLayer2();
    return vec2(cloudLayer1().x, max(cloudLayer1().x + cloudLayer1().y, L2.x + L2.y));
#else
    return vec2(cloudLayer1().x, cloudLayer1().x + cloudLayer1().y);
#endif
}
vec2 layerWind(vec4 L) { return cloudWind() * (1.0 + 0.35 * L.w); }
vec2 layerSeed(vec4 L) { return L.w * vec2(37.3, -19.1); }

// > 0 inside a cloud column; larger = taller/denser
float cloudShape(vec2 xz, bool detail, vec4 L) {
    vec2 uv = xz * 0.0045 + layerWind(L) + layerSeed(L);
    float n = cNoise(uv) * 0.5 + cNoise(uv * 2.03 + 17.1) * 0.25;
    float w = 0.75;
    if (detail) { n += cNoise(uv * 4.07 + 41.3) * 0.125; w = 0.875; }
    return n / w - (1.0 - (CLOUD_COVERAGE + L.z + rainStrength * 0.2));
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
    vec2 uv = p.xz * 0.0045 + layerWind(L) + layerSeed(L);
    float c = 1.0 - (CLOUD_COVERAGE + L.z + rainStrength * 0.2);
    float n = cNoise(uv) * 0.5;
    if (!detail) {
        if (((n + 0.25) / 0.75 - c) * 5.0 - h <= 0.0) return 0.0;
        if (((n / 0.75 - c) * 5.0 - h) * CLOUD_EDGE >= 1.0) return base;
        n += cNoise(uv * 2.03 + 17.1) * 0.25;
        return clamp(((n / 0.75 - c) * 5.0 - h) * CLOUD_EDGE, 0.0, 1.0) * base;
    }
    float erodeMax = 0.09 + 0.06 * h;
    if (((n + 0.375) / 0.875 - c) * 5.0 - h <= 0.0) return 0.0;                          // can't reach 0
    if (((n / 0.875 - c - erodeMax) * 5.0 - h) * CLOUD_EDGE >= 1.0) return base;          // can't drop below 1
    n += cNoise(uv * 2.03 + 17.1) * 0.25;
    if (((n + 0.125) / 0.875 - c) * 5.0 - h <= 0.0) return 0.0;
    if (((n / 0.875 - c - erodeMax) * 5.0 - h) * CLOUD_EDGE >= 1.0) return base;
    float s = (n + cNoise(uv * 4.07 + 41.3) * 0.125) / 0.875 - c;
    // Height-skewed detail noise erodes the edges into puffs
    vec2 q = p.xz * 0.04 + vec2(h * 3.1, -h * 2.3) + layerWind(L) * 9.0 + layerSeed(L);
    s -= cNoise(q) * (0.06 + 0.06 * h) + cNoise(q * 2.7 + 5.3) * 0.03;
    return clamp((s * 5.0 - h) * CLOUD_EDGE, 0.0, 1.0) * base;
}

vec3 cloudLightDir() { return normalize(mat3(gbufferModelViewInverse) * shadowLightPosition); }

// dirW: normalized world-space view direction. Returns scattered light (rgb)
// and transmittance (a): result = background * a + rgb.
vec4 renderSoftLayer(vec3 dirW, float sceneDist, float dither, vec3 lightCol, vec3 ambientCol, vec3 fogCol, vec4 L, int steps) {
    vec3 ro = cameraPosition;
    float dy = abs(dirW.y) < 0.0001 ? 0.0001 : dirW.y;
    float t0 = (L.x - ro.y) / dy;
    float t1 = (L.x + L.y - ro.y) / dy;
    float tMin = max(min(t0, t1), 0.0);
    float tMax = min(max(t0, t1), min(sceneDist, CLOUD_MAX_DIST));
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
    float fade = exp(-tMin * 0.00035);
    S = S * fade + fogCol * (1.0 - T) * (1.0 - fade);
    return vec4(S, T);
}

// ---------------- Blocky clouds ----------------
// The grid drifts with the wind as a whole, so blocks slide across the sky instead of
// popping in and out. Coordinates below are in that drifting frame.
vec2 blockyWind(vec4 L) { return layerWind(L) / 0.0045; }

// Is this grid cell (integer coordinates) a cloud block?
float blockyFilled(vec2 cell, vec4 L) {
    vec2 uv = (cell + 0.5) * BLOCKY_CLOUD_SIZE * 0.0045 + layerSeed(L);
    float n = cNoise(uv) * 0.5 + cNoise(uv * 2.03 + 17.1) * 0.25;
    n = n / 0.75 + (cHash(cell + L.w * 101.0) - 0.5) * 0.12; // per-block randomness for ragged edges
    return step(1.0 - (CLOUD_COVERAGE + L.z + rainStrength * 0.2), n);
}

vec4 renderBlockyLayer(vec3 dirW, float sceneDist, vec3 lightCol, vec3 ambientCol, vec3 fogCol, vec4 L) {
    float base = L.x, top = L.x + L.y;
    vec2 wind = blockyWind(L);
    vec3 ro = cameraPosition + vec3(wind.x, 0.0, wind.y);
    float dy = abs(dirW.y) < 0.0001 ? 0.0001 : dirW.y;
    float t0 = (base - ro.y) / dy, t1 = (top - ro.y) / dy;
    float tMin = max(min(t0, t1), 0.0);
    float tMax = min(max(t0, t1), min(sceneDist, CLOUD_MAX_DIST));
    if (tMax <= tMin) return vec4(0.0, 0.0, 0.0, 1.0);

    // 2D grid walk (DDA) through the cells the ray crosses inside the layer
    float cs = BLOCKY_CLOUD_SIZE;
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
    float fade  = exp(-t * 0.00035);
    float alpha = 1.0 - smoothstep(CLOUD_MAX_DIST * 0.6, CLOUD_MAX_DIST, t);
    return vec4(mix(fogCol, lum, fade) * alpha, 1.0 - alpha);
}

#ifdef HIGH_CIRRUS
// Very high, thin, wispy cirrus streaks painted on a plane far above everything (no
// tracing, so nearly free). Thin ice clouds stay bright and pick up sunset colours.
vec4 renderCirrus(vec3 dirW, vec3 lightCol, vec3 ambientCol) {
    if (dirW.y < 0.01) return vec4(0.0, 0.0, 0.0, 1.0);
    float t = (1400.0 - cameraPosition.y) / dirW.y;
    vec2 uv = (cameraPosition.xz + dirW.xz * t) * 0.0011 + cloudWind() * 2.2;
    vec2 q  = vec2(uv.x * 0.6 + uv.y * 0.8, (uv.y * 0.6 - uv.x * 0.8) * 3.0); // streaks along the wind
    float n = cNoise(q) * 0.55 + cNoise(q * 2.3 + 7.7) * 0.3 + cNoise(q * 5.1 + 3.1) * 0.15;
    float patches = smoothstep(0.5, 0.8, cNoise(uv * 0.3 + 3.7)); // cirrus comes in patches
    float c = smoothstep(0.86 - CLOUD_COVERAGE * 0.45, 0.98, n) * 0.42 * patches
            * smoothstep(0.01, 0.15, dirW.y) * exp(-t * 0.00012);
    return vec4((lightCol * 0.55 + ambientCol * 1.3) * c, 1.0 - c);
}
#endif

vec4 renderLayer(vec3 dirW, float sceneDist, float dither, vec3 lightCol, vec3 ambientCol, vec3 fogCol, vec4 L, int steps) {
#if CLOUD_STYLE == 1
    return renderBlockyLayer(dirW, sceneDist, lightCol, ambientCol, fogCol, L);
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
#if CLOUD_LAYERS >= 2
    // Whichever layer is closer to the camera goes in front. Behind cloud that's already
    // (nearly) opaque nothing shows, so the layer behind isn't worked out there at all (the
    // same 3% cut-off each layer's own march uses).
    vec4 L1 = cloudLayer1(), L2 = cloudLayer2();
    bool upperInFront = cameraPosition.y > L2.x;
    addBehind(acc, renderLayer(dirW, sceneDist, dither, lightCol, ambientCol, fogCol, upperInFront ? L2 : L1, upperInFront ? CLOUD_STEPS_UPPER : CLOUD_STEPS));
    if (acc.a > 0.03)
        addBehind(acc, renderLayer(dirW, sceneDist, dither, lightCol, ambientCol, fogCol, upperInFront ? L1 : L2, upperInFront ? CLOUD_STEPS : CLOUD_STEPS_UPPER));
#else
    addBehind(acc, renderLayer(dirW, sceneDist, dither, lightCol, ambientCol, fogCol, cloudLayer1(), CLOUD_STEPS));
#endif
#ifdef HIGH_CIRRUS
    if (sceneDist > 1e6 && acc.a > 0.03) addBehind(acc, renderCirrus(dirW, lightCol, ambientCol)); // only over open sky
#endif
    return acc;
}

// How much cloud covers a point of a layer (xz), 0..1, matching the cloud style
float cloudCoverAt(vec2 xz, vec4 L) {
#if CLOUD_STYLE == 1
    return blockyFilled(floor((xz + blockyWind(L)) / BLOCKY_CLOUD_SIZE), L);
#else
    // = clamp(cloudShape(xz, false, L) * 6.0, 0.0, 1.0), skipping the second octave where it
    // can't change the result (it adds at most 0.25)
    vec2 uv = xz * 0.0045 + layerWind(L) + layerSeed(L);
    float c = 1.0 - (CLOUD_COVERAGE + L.z + rainStrength * 0.2);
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
#if CLOUD_STYLE == 1
    return cloudCoverAt(xz, L);
#else
    vec2 uv = xz * 0.0045 + layerWind(L) + layerSeed(L);
    float c = 1.0 - (CLOUD_COVERAGE + L.z + rainStrength * 0.2);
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
#if CLOUD_STYLE == 1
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
float layerShadowHeight(vec4 L) { return L.x + L.y * (CLOUD_STYLE == 1 ? 0.5 : 0.35); }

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
