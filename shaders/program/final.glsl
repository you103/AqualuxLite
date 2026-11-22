// Exposure, ACES tonemap, saturation, vignette, dither. Usually also the fog pass's work
// (FOG_IN_FINAL: fog, water reflections, foam, glow light..., program/composite.glsl), done
// here on the anti-aliased picture instead of in a full-size pass of its own.
#define SCREEN_UV_PASS // (after TAA: full screen; the depth buffer is read at uv * RS)
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/atmosphere.glsl"
#include "/lib/buffers.glsl"

varying vec2 texcoord;
varying float exposure;

#ifdef FOG_IN_FINAL
  #define SCENE_LIB
#include "/program/composite.glsl"
#endif

#ifdef AUTO_EXPOSURE
uniform sampler2D colortex8; // brightness the "eye" has adapted to (pixel 0,0, lib/camerastate.glsl)
#endif
#ifdef FLARE_IN_FINAL
varying vec3 flareSun; // lens flare: xy = the sun on screen, z = its strength (0 = no flare)
#endif

#ifdef VSH
#ifdef FLARE_IN_FINAL
uniform sampler2D colortex0;
uniform sampler2D depthtex0;
  #define flareSky colortex0
  #define flareDepth depthtex0
#endif
void main() {
    texcoord = gl_MultiTexCoord0.xy;
    float eyeSky = float(eyeBrightnessSmooth.y) / 240.0;
#if defined OVERWORLD
    float day = smoothstep(-0.12, 0.12, sunHeight());
    // (Calibrated darker, 2026-11-22: daylight about half a stop lower, caves and night
    // brightened at most 1.8x instead of 2.5x, for a balanced, less washed-out picture)
    exposure = EXPOSURE * 0.75 / (0.55 + 0.45 * eyeSky * mix(0.3, 1.0, day));
#else
    exposure = EXPOSURE * 1.3;
#endif
#ifdef AUTO_EXPOSURE
    // Adapt to how bright the scene actually is (partly, so night still looks like night).
    // Read here, once per corner of the screen, instead of once per pixel.
    float adapted = texture2DLod(colortex8, vec2(0.5) / sixteenthSize(), 0.0).r;
    // The scene's average is pulled toward 0.3 (was 0.6: everything looked too bright), and
    // dark scenes are brightened at most 1.6x (was 2.5x: shade and overcast got washed out)
    if (adapted > 0.0) exposure = EXPOSURE * clamp(sqrt(0.3 / adapted), 0.4, 1.6);
#endif
#ifdef FOG_IN_FINAL
    sceneVSH();
#endif
#ifdef FLARE_IN_FINAL
    // Lens flare: where the sun is and how much of it shows (not behind terrain, trees or
    // clouds), worked out once per corner of the screen
    flareSun = vec3(0.0);
    float sunH = sunHeight();
    if (sunPosition.z < 0.0 && sunH > -0.05 && isEyeInWater == 0) {
        vec2 sunUV = viewToScreen(sunPosition).xy;
        if (all(greaterThanEqual(sunUV, vec2(-0.1))) && all(lessThanEqual(sunUV, vec2(1.1)))) {
            float vis = 0.0;
            for (int i = 0; i < 5; i++) {
                vec2 o = i == 0 ? vec2(0.0) : vec2(cos(float(i) * 1.5708), sin(float(i) * 1.5708)) * 0.006;
                vec2 p = clamp(sunUV + o, 0.001, 0.999);
                vis += step(1.0, texture2DLod(flareDepth, (p) * RS, 0.0).r) * clamp(texture2DLod(flareSky, p, 0.0).a - 2.0, 0.0, 1.0);
            }
            flareSun = vec3(sunUV, vis / 5.0 * (1.0 - rainStrength) * smoothstep(-0.05, 0.1, sunH) * LENS_FLARE_STRENGTH * 0.05);
        }
    }
#endif
    gl_Position = ftransform();
}
#endif

#ifdef FSH
#ifndef FOG_IN_FINAL // (otherwise declared by program/composite.glsl)
uniform sampler2D colortex0;
uniform sampler2D depthtex0;
#endif

float aaLuma(vec3 c) { return luma(c / (1.0 + c)); } // edge detection on a tonemapped copy

#ifdef FXAA
// (If colortex0 ever has mipmaps, e.g. from another pass:) FXAA's offsets jump between neighbouring
// pixels, which makes the GPU pick a tiny blurred mip and return the frame's average
// colour (grey specks on texture edges). A large negative LOD bias pins it to full res.
vec4 fxaaTap(vec2 uv) { return texture2D(colortex0, uv, -15.0); }

// Fast approximate anti-aliasing: find the edge direction from the 4 diagonal neighbours
// and blend along it
vec3 fxaa(vec2 uv) {
    vec2 px = 1.0 / vec2(viewWidth, viewHeight);
    vec3 rgbM  = fxaaTap(uv).rgb;

    // Only smooth real geometry edges (where depth jumps). Minecraft's pixel-art textures
    // would otherwise get smeared, since FXAA can't tell texture detail from an edge.
    float dC = linearizeDepth(texture2D(depthtex0, (uv) * RS).r);
    float dMax = max(max(abs(linearizeDepth(texture2D(depthtex0, (uv + vec2(px.x, 0.0)) * RS).r) - dC),
                         abs(linearizeDepth(texture2D(depthtex0, (uv - vec2(px.x, 0.0)) * RS).r) - dC)),
                     max(abs(linearizeDepth(texture2D(depthtex0, (uv + vec2(0.0, px.y)) * RS).r) - dC),
                         abs(linearizeDepth(texture2D(depthtex0, (uv - vec2(0.0, px.y)) * RS).r) - dC)));
    if (dMax < dC * 0.03 + 0.05) return rgbM;
    vec3 rgbNW = fxaaTap(uv + vec2(-1.0, -1.0) * px).rgb;
    vec3 rgbNE = fxaaTap(uv + vec2( 1.0, -1.0) * px).rgb;
    vec3 rgbSW = fxaaTap(uv + vec2(-1.0,  1.0) * px).rgb;
    vec3 rgbSE = fxaaTap(uv + vec2( 1.0,  1.0) * px).rgb;
    float lM = aaLuma(rgbM), lNW = aaLuma(rgbNW), lNE = aaLuma(rgbNE), lSW = aaLuma(rgbSW), lSE = aaLuma(rgbSE);
    float lMin = min(lM, min(min(lNW, lNE), min(lSW, lSE)));
    float lMax = max(lM, max(max(lNW, lNE), max(lSW, lSE)));
    if (lMax - lMin < max(0.0312, lMax * 0.125)) return rgbM;

    vec2 dir = vec2(-((lNW + lNE) - (lSW + lSE)), (lNW + lSW) - (lNE + lSE));
    float reduce = max((lNW + lNE + lSW + lSE) * 0.03125, 1.0 / 128.0);
    dir = clamp(dir / (min(abs(dir.x), abs(dir.y)) + reduce), -8.0, 8.0) * px;
    vec3 rgbA = 0.5 * (fxaaTap(uv - dir / 6.0).rgb + fxaaTap(uv + dir / 6.0).rgb);
    vec3 rgbB = rgbA * 0.5 + 0.25 * (fxaaTap(uv - dir * 0.5).rgb + fxaaTap(uv + dir * 0.5).rgb);
    float lB = aaLuma(rgbB);
    return (lB < lMin || lB > lMax) ? rgbA : rgbB;
}
#endif

#ifdef GLOW_PASS
uniform sampler2D colortex1; // bloom + god rays + lens flare at 1/4 size (glow pass, composite10)

// One smooth (bilinear) read of the glow (a 1/4-size buffer)
vec3 glowAt(vec2 uv) {
    vec2 small = quarterSize();
    return texture2D(colortex1, clamp(uv * small, vec2(0.5), small - 0.5) / small).rgb;
}
#endif

// Contrast-limited sharpening: boosts the difference to the 4 neighbours, clamped to
// their range so bright edges never get halos. (-15 LOD bias: see fxaaTap.)
vec3 sharpen(vec3 col, vec2 uv) {
    vec2 px = 1.0 / vec2(viewWidth, viewHeight);
    vec3 n = texture2D(colortex0, uv + vec2(0.0, px.y), -15.0).rgb;
    vec3 s = texture2D(colortex0, uv - vec2(0.0, px.y), -15.0).rgb;
    vec3 e = texture2D(colortex0, uv + vec2(px.x, 0.0), -15.0).rgb;
    vec3 w = texture2D(colortex0, uv - vec2(px.x, 0.0), -15.0).rgb;
    vec3 mn = min(min(min(n, s), min(e, w)), col), mx = max(max(max(n, s), max(e, w)), col);
    return clamp(col + (col * 4.0 - (n + s + e + w)) * 0.25 * SHARPENING, mn, mx);
}

#ifdef MOTION_BLUR
uniform mat4 gbufferPreviousModelView;
uniform mat4 gbufferPreviousProjection;
uniform vec3 previousCameraPosition;

// Camera motion blur: find where this pixel was on screen last frame and blur along that
// path. Runs after depth of field (composites 3-6), so it smears the focus-blurred picture.
// The hand stays sharp and isn't smeared into its surroundings either.
vec3 motionBlur(vec3 col, vec2 uv) {
    float d = texture2D(depthtex0, (uv) * RS).r;
    if (d < 0.56) return col;
    vec3 vp = screenToView(uv, d);
    vec3 prevView;
    if (d >= 1.0) prevView = mat3(gbufferPreviousModelView) * (mat3(gbufferModelViewInverse) * vp); // sky: rotation only
    else prevView = (gbufferPreviousModelView * vec4((gbufferModelViewInverse * vec4(vp, 1.0)).xyz + cameraPosition - previousCameraPosition, 1.0)).xyz;
    vec4 pc = gbufferPreviousProjection * vec4(prevView, 1.0);
    if (pc.w <= 0.0001) return col; // no usable previous frame (e.g. the first one)
    vec2 res = vec2(viewWidth, viewHeight);
    vec2 vel = (uv - (pc.xy / pc.w * 0.5 + 0.5)) * res * 0.5 * MOTION_BLUR_STRENGTH; // in pixels
    float len = length(vel);
    float maxLen = viewHeight * 0.05;
    if (len > maxLen) vel *= maxLen / len;
    float amount = smoothstep(1.0, 2.5, len); // fades in, so tiny camera sway doesn't flicker
    if (amount <= 0.0) return col;
    // Enough taps that they're at most ~3 pixels apart (smooth streaks, no ghost copies)
    int taps = int(clamp(ceil(min(len, maxLen) / 3.0), 4.0, 16.0));
    vec3 sum = col;
    float dither = ign(gl_FragCoord.xy);
    for (int i = 0; i < 16; i++) {
        if (i >= taps) break;
        float t = (float(i) + dither) / float(taps) - 0.5;
        vec2 p = clamp(uv + vel * t / res, 0.5 / res, 1.0 - 0.5 / res);
        sum += texture2D(depthtex0, (p) * RS).r < 0.56 ? col : texture2D(colortex0, p, -15.0).rgb;
    }
    return mix(col, sum / float(taps + 1), amount);
}
#endif

#ifdef RAIN_ON_SCREEN
// Water drops on the camera lens while you stand in the rain: little lenses that bend
// the picture, appearing and evaporating, some sliding down. Returns a UV offset.
vec2 lensDrops(vec2 uv, float amount) {
    vec2 offset = vec2(0.0);
    float t = frameTimeCounter;
    for (int k = 0; k < 2; k++) {
        float scale = k == 0 ? 7.0 : 13.0;
        vec2 p = uv * vec2(viewWidth / viewHeight, 1.0) * scale + float(k) * 7.3;
        vec2 cell = floor(p), f = fract(p) - 0.5;
        float rnd = hash12(cell + float(k) * 31.7);
        if (rnd > amount * 0.55) continue;
        float life = fract(t * 0.2 + rnd * 7.0);           // each drop appears, then evaporates
        vec2 c = (vec2(hash12(cell + 3.1), hash12(cell + 9.7)) - 0.5) * 0.5;
        if (k == 0 && rnd < amount * 0.12) c.y += 0.4 - life * 0.8; // some slide down
        float r = (0.12 + 0.12 * hash12(cell + 5.5)) * (1.0 - life * 0.5);
        vec2 dv = (f - c) * vec2(1.0, 0.85);
        float l = length(dv) / r;
        if (l < 1.0) offset += dv / r * 0.025 * (1.0 - l * l) * smoothstep(1.0, 0.7, life) / scale * 7.0;
    }
    return offset;
}
#endif

#if COLOR_PRESET > 0
// One-click looks, applied on top of the individual colour settings (display colours)
vec3 colorPreset(vec3 c) {
    float l = luma(c);
  #if COLOR_PRESET == 1      // Vibrant: richer colours, a little punch
    c = mix(vec3(l), c, 1.3);
    c = (c - 0.5) * 1.08 + 0.5;
  #elif COLOR_PRESET == 2    // Cinematic: teal shadows, warm highlights, more contrast
    c = mix(c, c * vec3(0.85, 1.0, 1.12), (1.0 - smoothstep(0.0, 0.5, l)) * 0.5);
    c = mix(c, c * vec3(1.1, 1.0, 0.85), smoothstep(0.45, 1.0, l) * 0.5);
    c = mix(vec3(luma(c)), c, 0.9);
    c = (c - 0.5) * 1.12 + 0.5;
  #elif COLOR_PRESET == 3    // Warm & Cozy: golden, soft
    c *= vec3(1.08, 1.0, 0.86);
    c = pow(max(mix(vec3(luma(c)), c, 1.1), 0.0), vec3(0.95));
  #elif COLOR_PRESET == 4    // Cool & Moody: blue-grey, muted, darker
    c *= vec3(0.9, 0.98, 1.1);
    c = mix(vec3(luma(c)), c, 0.8);
    c = (c - 0.5) * 1.15 + 0.45;
  #endif
    return clamp(c, 0.0, 1.0);
}
#endif

#ifdef BLOCK_EDGES
// Thin dark lines where block faces meet at an angle (a cube's corners and edges) and where
// a block stands in front of something further away, so blocks read as solid 3D cubes.
// Flat floors and walls get no grid: only real creases and outlines count. Fades out with
// distance. Returns how much to darken (1 = not at all).
float blockEdges(vec2 uv) {
    vec2 px = 1.0 / vec2(viewWidth, viewHeight);
    float dC = texture2DLod(depthtex0, uv * RS, 0.0).r;
    if (dC < 0.56 || dC >= 1.0) return 1.0; // the hand, the sky
    vec3 pC = screenToView(uv, dC);
    float dist = length(pC);
    float fade = 1.0 - smoothstep(12.0, 40.0, dist);
    if (fade <= 0.0) return 1.0;
    vec2 uL = uv - vec2(px.x, 0.0), uR = uv + vec2(px.x, 0.0);
    vec2 uD = uv - vec2(0.0, px.y), uU = uv + vec2(0.0, px.y);
    float dL = texture2DLod(depthtex0, uL * RS, 0.0).r, dR = texture2DLod(depthtex0, uR * RS, 0.0).r;
    float dD = texture2DLod(depthtex0, uD * RS, 0.0).r, dU = texture2DLod(depthtex0, uU * RS, 0.0).r;
    float edge;
    if (max(max(dL, dR), max(dD, dU)) >= 1.0) {
        edge = 0.5; // the outline of a block against the sky (lighter than a crease)
    } else {
        vec3 pL = screenToView(uL, dL), pR = screenToView(uR, dR);
        vec3 pD = screenToView(uD, dD), pU = screenToView(uU, dU);
        // Outline: a neighbour much further away (the line goes on the nearer block)
        float farthest = max(max(length(pL), length(pR)), max(length(pD), length(pU)));
        // (soft, and lighter than a crease: shading, not an ink line)
        float outline = smoothstep(dist * 1.03 + 0.1, dist * 1.15 + 0.5, farthest) * 0.5;
        // Crease: the surface on one side faces another way than on the other side
        vec3 n1 = normalize(cross(pR - pC, pU - pC));
        vec3 n2 = normalize(cross(pC - pL, pC - pD));
        float crease = 1.0 - smoothstep(0.5, 0.95, dot(n1, n2));
        edge = max(outline, crease);
    }
    return 1.0 - edge * fade * BLOCK_EDGE_STRENGTH;
}
#endif

vec3 acesFilm(vec3 x) {
    return clamp((x * (2.51 * x + 0.03)) / (x * (2.43 * x + 0.59) + 0.14), 0.0, 1.0);
}

// Filmic (Hable/Uncharted 2) curve with a soft toe and shoulder, white at 10. Compared with
// ACES: shadows keep detail instead of going black, colours are calmer and highlights
// roll off gently, while mid-tones stay about as bright (the 1.5 scale matches ACES there).
vec3 hable(vec3 x) {
    const float A = 0.40, B = 0.20, C = 0.25, D = 0.15, E = 0.034, F = 0.35;
    return (x * (A * x + C * B) + D * E) / (x * (A * x + B) + D * F) - E / F;
}
vec3 filmicCurve(vec3 x) {
    return clamp(hable(x * 1.5) / hable(vec3(10.0)), 0.0, 1.0);
}

void main() {
#if defined FXAA && !defined TAA // (TAA already smoothed the edges)
    vec3 col = fxaa(texcoord);
#else
    vec3 col = texture2D(colortex0, texcoord).rgb;
#endif
    if (SHARPENING > 0.0) col = sharpen(col, texcoord);
#ifdef FOG_IN_FINAL
    // (Anti-aliasing and sharpening worked on the picture before fog: fog is smooth, so this
    // looks the same, and the neighbours they read needn't be fogged too)
    col = sceneEffects(texcoord, col, true).rgb;
#endif
#ifdef MOTION_BLUR
    col = motionBlur(col, texcoord);
#endif
#ifdef RAIN_ON_SCREEN
    float lensRain = rainStrength * (1.0 - inSnowy) * smoothstep(0.6, 0.95, float(eyeBrightnessSmooth.y) / 240.0)
                   * (isEyeInWater == 0 ? 1.0 : 0.0);
    if (lensRain > 0.01) {
        vec2 drop = lensDrops(texcoord, lensRain);
        if (dot(drop, drop) > 0.0) col = texture2D(colortex0, clamp(texcoord + drop, 0.001, 0.999), -15.0).rgb * 1.04;
    }
#endif
#ifdef GLOW_PASS
    col += glowAt(texcoord);
#endif
#ifdef FLARE_IN_FINAL
    if (flareSun.z > 0.0) {
        // A few soft ghosts along the line from the sun through the screen centre (as in
        // program/glow.glsl)
        vec2 sunUV = flareSun.xy, uv = texcoord;
        float aspect = viewWidth / viewHeight;
        vec2 axis = vec2(0.5) - sunUV;
        vec3 f = vec3(1.0, 0.6, 0.3) * smoothstep(0.03, 0.012, length((uv - (sunUV + axis * 0.55)) * vec2(aspect, 1.0)));
        f += vec3(0.4, 0.8, 1.0) * smoothstep(0.045, 0.028, length((uv - (sunUV + axis * 1.1)) * vec2(aspect, 1.0))) * 0.7;
        f += vec3(0.6, 1.0, 0.6) * smoothstep(0.02, 0.008, length((uv - (sunUV + axis * 1.45)) * vec2(aspect, 1.0)));
        f += vec3(1.0, 0.5, 0.8) * smoothstep(0.07, 0.05, length((uv - (sunUV + axis * 1.8)) * vec2(aspect, 1.0))) * 0.4;
        f += vec3(1.0, 0.85, 0.6) * exp(-length((uv - sunUV) * vec2(aspect, 1.0)) * 12.0) * 0.5;   // glare
        col += f * flareSun.z;
    }
#endif
#ifdef BLOCK_EDGES
    col *= blockEdges(texcoord);
#endif
    col *= exposure;
    // White balance: negative = cooler/bluer, positive = warmer/golden (brightness kept)
    vec3 wb = vec3(1.0 + 0.07 * COLOR_TEMPERATURE, 1.0 + 0.01 * COLOR_TEMPERATURE, 1.0 - 0.08 * COLOR_TEMPERATURE);
    col *= wb / luma(wb);
#if TONEMAP == 0
    col = acesFilm(col);
#else
    col = filmicCurve(col);
#endif
    col = max(mix(vec3(luma(col)), col, SATURATION), 0.0);
    col = pow(col, vec3(1.0 / 2.2));
    col = clamp((col - 0.5) * CONTRAST + 0.5, 0.0, 1.0);
#if COLOR_PRESET > 0
    col = colorPreset(col);
#endif

    vec2 c = texcoord - 0.5;
    float vig = VIGNETTE + (isEyeInWater == 1 ? 0.25 : 0.0);
    col *= 1.0 - dot(c, c) * vig * 1.6;

    col += (ign(gl_FragCoord.xy) - 0.5) / 255.0;
    gl_FragData[0] = vec4(col, 1.0);
}
#endif
