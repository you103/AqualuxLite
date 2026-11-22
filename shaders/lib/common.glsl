#define PI 3.14159265

vec3 toLinear(vec3 c) { return pow(c, vec3(2.2)); }
float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }
float maxOf(vec3 c) { return max(c.r, max(c.g, c.b)); }
float minOf(vec3 c) { return min(c.r, min(c.g, c.b)); }

// Interleaved gradient noise - cheap per-pixel dither
float ign(vec2 p) { return fract(52.9829189 * fract(dot(p, vec2(0.06711056, 0.00583715)))); }

// Cheap smooth 2D value noise (0..1)
float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}
float hash13(vec3 p3) {
    p3 = fract(p3 * 0.1031);
    p3 += dot(p3, p3.zyx + 31.32);
    return fract((p3.x + p3.y) * p3.z);
}
float vnoise3(vec3 p) {
    vec3 i = floor(p), f = fract(p);
    vec3 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(mix(hash13(i), hash13(i + vec3(1.0, 0.0, 0.0)), u.x),
                   mix(hash13(i + vec3(0.0, 1.0, 0.0)), hash13(i + vec3(1.0, 1.0, 0.0)), u.x), u.y),
               mix(mix(hash13(i + vec3(0.0, 0.0, 1.0)), hash13(i + vec3(1.0, 0.0, 1.0)), u.x),
                   mix(hash13(i + vec3(0.0, 1.0, 1.0)), hash13(i + vec3(1.0, 1.0, 1.0)), u.x), u.y), u.z);
}
float vnoise(vec2 p) {
    vec2 i = floor(p), f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
               mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

// Firelight flicker: how bright torch and fire light is at this spot right now (1 = steady).
// Flames waver irregularly: slow swells plus quick flutters a few times a second (waves at
// unrelated rates, so it never visibly repeats). Places a few blocks apart (lit by different
// flames) flicker out of step, blending smoothly between. Cheap: it runs for every vertex
// that torch light reaches.
float fireFlicker(vec3 worldPos) {
    if (FIRE_FLICKER <= 0.0) return 1.0;
    float ph = vnoise(vec2(worldPos.x + worldPos.y * 0.61, worldPos.z - worldPos.y * 0.43) / 7.0) * 6.2832;
    float t = frameTimeCounter;
    float n = 0.35 * sin(t * 1.7 + ph) + 0.3 * sin(t * 6.3 + ph * 2.0)
            + 0.2 * sin(t * 11.9 + ph * 3.0) + 0.15 * sin(t * 19.1 + ph * 5.0); // mostly -0.5..0.5
    return 1.0 + n * 0.16 * FIRE_FLICKER;
}

vec2 normalizeLightmap(vec2 lm) { return clamp((lm - 0.03125) * 1.06667, 0.0, 1.0); }

// Render Scale: the world is drawn smaller, into the lower-left RS x RS part of the screen
// (the world's vertices are moved there in taaJitter, and every pass up to TAA works only on
// that part: shaders.properties "scale."), and TAA (composite7) scales it back up to the full
// screen, its blending of jittered frames bringing back much of the detail. Needs TAA.
// In every dimension: the "scale." lines apply to the Nether's and End's passes of the same
// name too (they run the same program code), so an overworld-only Render Scale squeezed those
// worlds (and modded ones that use them, like Cobblemon's raid dens) into the corner.
#if defined TAA && RENDER_SCALE < 100
  #define RENDER_SCALED
  #define RS (float(RENDER_SCALE) / 100.0)
#else
  #define RS 1.0
#endif
// UV_SCALE: in this pass, where a point of the screen is in the world's buffers (texture uv)
// = its place on the screen (0..1) * UV_SCALE. TAA and everything after it work on the full
// screen (SCREEN_UV_PASS: their uvs are screen places); everything before, on the drawn part.
// The helpers below take and give texture uvs, so passes can read buffers with them directly.
#ifdef SCREEN_UV_PASS
  #define UV_SCALE 1.0
#else
  #define UV_SCALE RS
#endif
// TAA writes its result only to its history (colortex13), not a second full copy to colortex0
// (saves ~0.17 ms at 1440p): the passes after it read the picture there instead
#if defined TAA && defined SCREEN_UV_PASS && !defined TAA_PASS
  #define colortex0 colortex13
#endif

vec3 screenToViewP(vec2 uv, float depth, mat4 projInv) {
    vec4 v = projInv * vec4(vec3(uv / UV_SCALE, depth) * 2.0 - 1.0, 1.0);
    return v.xyz / v.w;
}

vec3 screenToView(vec2 uv, float depth) { return screenToViewP(uv, depth, gbufferProjectionInverse); }

vec3 viewToScreen(vec3 v) {
    vec4 c = gbufferProjection * vec4(v, 1.0);
    vec3 s = c.xyz / c.w * 0.5 + 0.5;
    return vec3(s.xy * UV_SCALE, s.z);
}

float linearizeDepth(float d) {
    return (2.0 * near * far) / (far + near - (2.0 * d - 1.0) * (far - near));
}

// Shadow map distortion: more resolution near the player
float distortFactor(vec2 p) { return length(p) * SHADOW_DISTORT + (1.0 - SHADOW_DISTORT); }
vec3 distortShadow(vec3 p) { return vec3(p.xy / distortFactor(p.xy), p.z * 0.25); }

// Seamless vanilla -> Distant Horizons transition:
//  - vanilla terrain dissolves block by block (water pixel by pixel) between 72% and 95%
//    of the render distance, so the jagged chunk edge is never visible
//  - DH LODs start at 68%, underneath that zone, and show through the gaps
//  - Sodium also skips vanilla chunks more than the render distance above or below you,
//    so DH fills in there too (otherwise: a round hole in the ground when flying high)
#ifdef DISTANT_HORIZONS
float vanillaFade(vec3 playerPos) {
    if (float(dhRenderDistance) < far * 1.2) return 0.0;   // DH not drawing further: keep vanilla
    return smoothstep(far * 0.72, far * 0.95, length(playerPos.xz));
}
#endif
#ifdef DH_PROGRAM
bool insideVanillaRange(vec3 playerPos) { return length(playerPos.xz) < far * 0.68 && abs(playerPos.y) < far - 16.0; }
#endif

#if defined TAA && (defined VSH || defined TAA_PASS || defined FRAME_COUNTER)
uniform int frameCounter;
// Temporal anti-aliasing: every frame the whole picture is shifted by a different fraction
// of a pixel (a Halton 2,3 pattern, 8 frames long), so blending frames together samples
// each pixel at many spots. Call at the very end of a gbuffers vertex shader.
float taaHalton(int i, int base) {
    float f = 1.0, r = 0.0;
    for (int k = 0; k < 4; k++) {
        if (i <= 0) break;
        f /= float(base);
        r += f * float(i - (i / base) * base);
        i /= base;
    }
    return r;
}
vec2 taaOffset() {
    int i = frameCounter - (frameCounter / 8) * 8 + 1;
    return vec2(taaHalton(i, 2), taaHalton(i, 3)) - 0.5;
}
void taaJitter(inout vec4 pos) {
  #ifdef RENDER_SCALED
    #if (defined TERRAIN || defined SPILL_CULL) && !defined DH_PROGRAM
    // Into the drawn corner. Whatever lies just past the right or top edge of the view would
    // land in the rest of the screen and be drawn for nothing (Sodium only skips whole
    // 16-block sections): block faces clearly past it (more than 2.5 blocks' width on screen, so
    // a face can never reach back into view) are sent off the screen entirely.
    if (pos.w > 0.0) {
        vec2 margin = 2.5 * vec2(gl_ProjectionMatrix[0][0], gl_ProjectionMatrix[1][1]) / pos.w;
        if (pos.x > (1.0 + margin.x) * pos.w || pos.y > (1.0 + margin.y) * pos.w) pos.xy = vec2(8.0 * pos.w);
    }
    #endif
    pos.xy = (pos.xy + pos.w) * RS - pos.w;
  #endif
    pos.xy += taaOffset() * 2.0 / vec2(viewWidth, viewHeight) * pos.w;
}
#endif
