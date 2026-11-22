// Glow pass (composite10, 1/4 size): bloom, god rays and the lens flare, all soft and smooth,
// worked out here for a quarter of the pixels instead of in final for every pixel (~1 ms
// cheaper at 1440p). final adds the result with a single read. Output: colortex1 (a 1/4-size
// buffer), rgb = light to add to the picture (before exposure).
// Reads composite8's 1/4 copy (colortex1: rgb = picture, a = smoothed open-sky mask) and
// composite9's 1/16 copy (colortex10), from before this pass writes colortex1.
#define SCREEN_UV_PASS // (after TAA: full screen; the depth buffer is read at uv * RS)
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/atmosphere.glsl"
#include "/lib/buffers.glsl"

varying vec2 texcoord;
varying vec3 lightCol;

#ifdef VSH
void main() {
    texcoord = gl_MultiTexCoord0.xy;
    vec3 ambientCol;
    getLightColors(lightCol, ambientCol);
    gl_Position = ftransform();
}
#endif

#ifdef FSH
uniform sampler2D colortex1;

// Screen position (0..1) of the middle of this pass's pixel
vec2 glowUV(vec2 small) { return (floor(gl_FragCoord.xy) + 0.5) / small; }

#ifdef BLOOM
uniform sampler2D colortex10;

// One bilinear read of a small copy at a position in its own pixels (kept inside it)
vec3 bloomRead4(vec2 p, vec2 size)  { return texture2D(colortex1, clamp(p, vec2(0.5), size - 0.5) / size).rgb; }
vec3 bloomRead16(vec2 p, vec2 size) { return texture2D(colortex10, clamp(p, vec2(0.5), size - 0.5) / size).rgb; }

// Three blur sizes: 4 reads of the 1/4 copy, 4 of the 1/16 copy, and a wide 3x3 spread of
// the 1/16 copy for the softest, widest glow
vec3 bloom(vec2 uv) {
    vec2 s4 = quarterSize(), s16 = sixteenthSize();
    vec2 p4 = uv * s4, p16 = uv * s16;
    vec3 near = (bloomRead4(p4 + vec2(-0.5, -0.5), s4) + bloomRead4(p4 + vec2(0.5, -0.5), s4)
               + bloomRead4(p4 + vec2(-0.5,  0.5), s4) + bloomRead4(p4 + vec2(0.5,  0.5), s4)) * 0.25;
    vec3 mid  = (bloomRead16(p16 + vec2(-0.5, -0.5), s16) + bloomRead16(p16 + vec2(0.5, -0.5), s16)
               + bloomRead16(p16 + vec2(-0.5,  0.5), s16) + bloomRead16(p16 + vec2(0.5,  0.5), s16)) * 0.25;
    vec3 wide = vec3(0.0);
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            float w = (2.0 - abs(float(x))) * (2.0 - abs(float(y))); // tent: 4 centre, 2 sides, 1 corners
            wide += bloomRead16(p16 + vec2(float(x), float(y)) * 2.0, s16) * w;
        }
    }
    return near * 0.3 + mid * 0.35 + wide / 16.0 * 0.35;
}
#endif

#if defined GODRAYS && (defined OVERWORLD || defined END)
// Light shafts: march toward the sun/moon on screen through the smoothed open-sky mask
// (alpha of the 1/4 copy, averaged over 8x8 pixels so fences and leaves don't make grain)
vec3 godRays(vec2 uv) {
  #ifdef END
    vec3 Lv = endStarDirView() * 100.0; // rays stream from the End's star
  #else
    vec3 Lv = shadowLightPosition;
  #endif
    if (Lv.z > 0.0 || isEyeInWater != 0) return vec3(0.0);
    vec2 sunUV = viewToScreen(Lv).xy;
    vec2 delta = sunUV - uv;
    float falloff = exp(-length(delta * vec2(viewWidth / viewHeight, 1.0)) * 4.0);
    if (falloff < 0.01) return vec3(0.0);
    vec2 small = quarterSize();
    vec2 lo = 0.5 / small, hi = 1.0 - lo; // stay inside the small copy
    // Each pixel starts its steps at a different point (dither). With every pixel stepping
    // alike, a small patch of sky (a far cave mouth, gaps in leaves or between clouds) was
    // caught by the same step all along its line to the sun, and by no step in between:
    // instead of a ray it left a row of dots, one per step.
    float dither = ign(gl_FragCoord.xy);
    float sum = 0.0;
  #ifdef BLOOM
    // Far from the sun the steps are far apart: there they read the 1/16 copy of the mask
    // (composite9: each of its pixels is 16x16 screen pixels), so the sky patches are wide
    // enough for the steps to catch them evenly, and the rays stay smooth instead of grainy
    vec2 tiny = sixteenthSize();
    float wide = smoothstep(2.0, 8.0, length(delta * small) / float(GODRAYS_SAMPLES)); // (step length, in 1/4-size pixels)
  #endif
    for (int i = 0; i < GODRAYS_SAMPLES; i++) {
        vec2 q = clamp(uv + delta * ((float(i) + dither) / float(GODRAYS_SAMPLES)), 0.0, 1.0);
        vec2 p = q * small;
        float m = 0.0;
  #ifdef BLOOM
        if (wide < 1.0)
  #endif
        // two reads a little apart, for the same smoothness the old 1/8-size mask had
        m = 0.5 * (texture2D(colortex1, clamp((p + 0.75) / small, lo, hi)).a
                 + texture2D(colortex1, clamp((p - 0.75) / small, lo, hi)).a);
  #ifdef BLOOM
        if (wide > 0.0) m = mix(m, texture2D(colortex10, clamp(q, 0.5 / tiny, 1.0 - 0.5 / tiny)).a, wide);
  #endif
        sum += m;
    }
    sum /= float(GODRAYS_SAMPLES);
  #ifdef END
    float eyeSky = 1.0, lowSun = 0.6; // no sky light or day cycle in the End
  #else
    float eyeSky = float(eyeBrightnessSmooth.y) / 240.0;
    float lowSun = 1.0 - smoothstep(0.0, 0.5, abs(sunHeight()));
  #endif
    float k = GODRAYS_STRENGTH * 0.05 * (0.35 + 0.65 * lowSun) * (1.0 - rainStrength) * eyeSky * eyeSky;
  #ifdef OVERWORLD
    if (sunHeight() < 0.0) { float mp = float(moonPhase); k *= 1.0 - min(mp, 8.0 - mp) / 4.0; } // moon rays follow its phase
  #endif
    return lightCol * (sum * falloff * k);
}
#endif

#if defined LENS_FLARE && defined OVERWORLD
uniform sampler2D colortex0;
uniform sampler2D depthtex0;

// A few soft ghosts along the line from the sun through the screen centre
vec3 lensFlare(vec2 uv) {
    vec3 Sv = sunPosition;
    float sunH = sunHeight();
    if (Sv.z > 0.0 || sunH < -0.05 || isEyeInWater != 0) return vec3(0.0);
    vec2 sunUV = viewToScreen(Sv).xy;
    if (any(lessThan(sunUV, vec2(-0.1))) || any(greaterThan(sunUV, vec2(1.1)))) return vec3(0.0);

    // How much of the sun is actually visible (not behind terrain, trees or clouds)
    float vis = 0.0;
    for (int i = 0; i < 5; i++) {
        vec2 o = i == 0 ? vec2(0.0) : vec2(cos(float(i) * 1.5708), sin(float(i) * 1.5708)) * 0.006;
        vec2 p = clamp(sunUV + o, 0.001, 0.999);
        vis += step(1.0, texture2D(depthtex0, (p) * RS).r) * clamp(texture2D(colortex0, p).a - 2.0, 0.0, 1.0); // (sky: 2 + mask)
    }
    vis /= 5.0;
    if (vis <= 0.0) return vec3(0.0);

    float aspect = viewWidth / viewHeight;
    vec2 axis = vec2(0.5) - sunUV;
    vec3 f = vec3(0.0);
    f += vec3(1.0, 0.6, 0.3) * smoothstep(0.03, 0.012, length((uv - (sunUV + axis * 0.55)) * vec2(aspect, 1.0)));
    f += vec3(0.4, 0.8, 1.0) * smoothstep(0.045, 0.028, length((uv - (sunUV + axis * 1.1)) * vec2(aspect, 1.0))) * 0.7;
    f += vec3(0.6, 1.0, 0.6) * smoothstep(0.02, 0.008, length((uv - (sunUV + axis * 1.45)) * vec2(aspect, 1.0)));
    f += vec3(1.0, 0.5, 0.8) * smoothstep(0.07, 0.05, length((uv - (sunUV + axis * 1.8)) * vec2(aspect, 1.0))) * 0.4;
    f += vec3(1.0, 0.85, 0.6) * exp(-length((uv - sunUV) * vec2(aspect, 1.0)) * 12.0) * 0.5;   // glare
    return f * vis * (1.0 - rainStrength) * smoothstep(-0.05, 0.1, sunH) * LENS_FLARE_STRENGTH * 0.05;
}
#endif

void main() {
    vec2 uv = glowUV(quarterSize());
    vec3 glow = vec3(0.0);
#ifdef BLOOM
    // Only light brighter than the sky glows (sun, torches, lava, glints), so bloom adds
    // halos around light sources instead of a haze over the whole picture
    glow += max(bloom(uv) - vec3(1.0), 0.0) * 0.25 * BLOOM_STRENGTH;
#endif
#if defined GODRAYS && (defined OVERWORLD || defined END)
    glow += godRays(uv);
#endif
#if defined LENS_FLARE && defined OVERWORLD
    glow += lensFlare(uv);
#endif
    /* DRAWBUFFERS:1 */
    gl_FragData[0] = vec4(glow, 1.0);
}
#endif
