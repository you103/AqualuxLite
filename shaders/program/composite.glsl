// Fog pass (composite1 in the overworld, composite in the Nether and End): optional refraction
// & reflections on water, shoreline foam, underwater absorption/scattering + distortion,
// Nether heat haze, atmospheric and border fog, valley mist.
// Usually final does all of this itself instead (FOG_IN_FINAL, lib/settings.glsl): it includes
// this file with SCENE_LIB defined and calls sceneVSH() and sceneEffects().
#ifndef SCENE_LIB
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/atmosphere.glsl"
#endif
#include "/lib/water.glsl"
#if defined VALLEY_MIST && defined OVERWORLD
  #define MIST
#include "/lib/mist.glsl"
#endif
#ifndef SCENE_LIB
#include "/lib/buffers.glsl"

varying vec2 texcoord;
#endif
varying vec3 lightCol;
varying vec3 ambientCol;
#ifdef MIST
varying float mistAmt;
varying vec3 mistLight; // the sun- or moonlight the mist scatters toward you
#endif

#ifdef VSH
void sceneVSH() {
    getLightColors(lightCol, ambientCol);
#ifdef MIST
    mistAmt = mistAmount();
    mistLight = lightCol * 0.4;
    if (sunHeight() < 0.0) {
        // Moonlight Beams: by night the mist glows silvery around the moon and its beams stand
        // out, as brightly as the moon is full (none at new moon)
        float mp = float(moonPhase);
        float full = 1.0 - min(mp, 8.0 - mp) / 4.0;
        mistLight = mix(mistLight, vec3(luma(mistLight)) * vec3(0.85, 0.93, 1.1), 0.5) * (MOON_BEAMS * 2.0 * full);
    }
#endif
}

#ifndef SCENE_LIB
void main() {
    texcoord = gl_MultiTexCoord0.xy * RS; // (Render Scale: the drawn part of the screen)
    sceneVSH();
    gl_Position = ftransform();
}
#endif
#endif

#ifdef FSH
uniform sampler2D colortex0;
uniform sampler2D depthtex0;
uniform sampler2D depthtex1;  // depth without water and glass
uniform sampler2D colortex6;  // water data from gbuffers_water (layout: program/water.glsl)
uniform sampler2D colortex7;

// The water behind this pixel, from the water pass: returns how much of it shows (0 = none;
// less where glass, rain or particles are in front of it), its sky, sun and block light, and
// moves vpos onto the water surface (further away than the depth buffer says when there's glass
// in front of it: the water's own effects then start at the water, not at the window)
float waterAt(vec2 uv, inout vec3 vpos, out vec3 light, out float flatTop) {
    vec4 wm = texture2D(colortex6, uv);
    light = vec3(0.0); flatTop = 0.0;
    if (wm.r < 0.01) return 0.0;
    vec4 wd = texture2D(colortex7, uv);
    light = vec3(min(wm.gb / wm.r, 1.0), wd.r);
    flatTop = wd.b;
    float d = length(vpos), wDist = wd.g * 2048.0;
    if (wDist > d + 0.1) vpos *= wDist / d;
    return wm.r;
}

uniform sampler2D colortex3;  // water tint from gbuffers_water (the water debug view: a scene copy)
vec3 waterTintAt(vec2 uv) {
#ifdef WATER_DEBUG
    return WATER_DEFAULT_TINT;
#else
    return texture2D(colortex3, uv).rgb;
#endif
}

#ifdef WATER_SCREEN_EFFECTS
  #if defined OVERWORLD && defined VOLUMETRIC_CLOUDS
#include "/lib/clouds.glsl"
  #endif
  #ifdef WATER_SSR
#include "/lib/ssr.glsl"
  #endif

// Refraction & Reflections. Done here rather than in the water pass because full-screen
// passes read the scene copy reliably on this setup, while the water pass gets garbage.
// Replaces the blended water with: bent view of what's underneath (absorbed by the real
// water depth), sky + terrain reflections, and sun glints.
// amt: how much of the water shows (glass, rain, particles and outlines in front of it keep
// showing); wl: its sky, sun and block light (waterAt)
vec3 screenSpaceWater(vec3 col, vec2 uv, vec3 vpos, float amt, vec3 wl) {
    float depth = viewToScreen(vpos).z;
    vec3 tint  = waterTintAt(uv);
    float dist = length(vpos);
    vec3 V     = vpos / dist;
    vec3 flatN = gbufferModelView[1].xyz;
    vec3 worldPos = (gbufferModelViewInverse * vec4(vpos, 1.0)).xyz + cameraPosition;

    // Same waves as the water pass
    int octaves = int(mix(float(WATER_WAVE_DETAIL), 4.0, clamp(dist / 64.0, 0.0, 1.0)));
    vec3 waves = waterWavesN(worldPos.xz, frameTimeCounter * WATER_WAVE_SPEED, octaves);
    float str  = 0.35 * WATER_WAVE_STRENGTH / (1.0 + dist * 0.025);
    vec3 nW = normalize(vec3(-waves.y * str, 1.0, -waves.z * str));
  #ifdef RAIN_RIPPLES
    float rainHere = rainStrength * (1.0 - inSnowy) * smoothstep(0.8, 0.95, wl.x);
    if (rainHere > 0.01) { vec2 rp = rainRipple(worldPos.xz, frameTimeCounter) * 0.35 * rainHere; nW = normalize(nW + vec3(rp.x, 0.0, rp.y)); }
  #endif
    vec3 wake = vec3(0.0); // Splash Ripples: ripples around you, a boat's wake
  #ifdef SPLASH_RIPPLES
    wake = wakeRipple(worldPos, 1.0);
    nW = normalize(nW + vec3(wake.x, 0.0, wake.y));
  #endif
    vec3 N = normalize(mat3(gbufferModelView) * nW);
    vec2 perturb = (N - flatN).xy;

    vec3 scatter = waterScatterL(tint, lightCol, ambientCol, wl.x, wl.z);
    vec3 L = normalize(shadowLightPosition);
    float NdotV = clamp(dot(N, -V), 0.0, 1.0);
    float fres  = 0.02 + 0.98 * pow(1.0 - NdotV, 5.0);
    float spec  = ggx(max(dot(N, normalize(L - V)), 0.0), 0.12) * 0.005 * step(0.0, dot(flatN, L));
    vec3 glint  = lightCol * wl.y * min(spec, 50.0);

    // Reflection: sky (+ cloud layer), then nearby terrain. Strong waves can tilt it down into
    // the water (it would then "reflect" the lake bed): mirror it back above the surface.
    vec3 R = reflect(V, N);
    float below = dot(R, flatN);
    if (below < 0.0) R -= 2.0 * below * flatN;
    float skyVis = smoothstep(0.3, 0.95, wl.x);
    vec3 skyR = getSky(R);
  #if defined OVERWORLD && defined VOLUMETRIC_CLOUDS
    if (fres > 0.06) skyR = flatCloudsOnSky(mat3(gbufferModelViewInverse) * R, skyR, lightCol, ambientCol);
  #endif
    vec3 refl = skyR * skyVis + scatter * 0.5 * (1.0 - skyVis);
  #ifdef WATER_SSR
    if (fres > 0.06) {
        vec4 ssr = traceSSR(vpos, R, ign(gl_FragCoord.xy));
        refl = mix(refl, ssr.rgb, ssr.a * smoothstep(0.06, 0.12, fres));
    }
  #endif

    // Refraction: the scene behind, bent by the waves and tinted by the real water depth
    float opaqueDepth = texture2D(depthtex1, uv).r;
    float thick0 = opaqueDepth >= 1.0 ? 256.0 : distance(screenToView(uv, opaqueDepth), vpos);
    vec2 refrUV = clamp(uv + perturb * 0.05 * WATER_REFRACTION * clamp(thick0 * 0.3, 0.0, 1.0), 0.001, UV_SCALE - 0.001);
    float refrDepth = texture2D(depthtex1, refrUV).r;
    if (refrDepth < depth) { refrUV = uv; refrDepth = opaqueDepth; } // don't pull in things above the water
    float thick = refrDepth >= 1.0 ? 256.0 : distance(screenToView(refrUV, refrDepth), vpos);
    vec3 trans = exp(-waterExtinction(tint) * thick);
    // (The water pass left the scene under flat water tops untouched, so the picture itself
    // shows what's below the surface)
    vec3 refr  = texture2D(colortex0, refrUV).rgb * trans + scatter * (1.0 - trans);

    vec3 water = mix(refr, refl, fres) + glint;
    if (wake.z > 0.0) {
        // Foam churned up by a boat: a rough white surface, lit like the shoreline foam
        vec3 foamLight = ambientCol * ambientReach(wl.x) + lightCol * max(dot(flatN, L), 0.0) * wl.y
                       + vec3(1.0, 0.62, 0.32) * BLOCK_LIGHT_BRIGHTNESS * (pow(wl.z, 4.0) * 1.8 + wl.z * 0.08) + vec3(0.006 * MIN_LIGHT);
        water = mix(water, vec3(0.8) * foamLight, wake.z * 0.7);
    }
    return mix(col, water, amt);
}
#endif

#ifndef WATER_SCREEN_EFFECTS
// Deep water. The water pass blends water over what's behind it as if it were only
// WATER_BLEND_DEPTH deep; here, where the real depth can be read, the rest of the water
// between the surface and the bottom hides the bottom and adds the water's own deep blue
// (not over the reflection on the surface).
// amt, wl: as for screenSpaceWater
vec3 waterDepthTint(vec3 col, vec2 uv, vec3 vpos, float amt, vec3 wl) {
    float d1 = texture2D(depthtex1, uv).r;
    float thick = d1 >= 1.0 ? 64.0 : min(distance(screenToView(uv, d1), vpos), 64.0);
    float extra = thick - WATER_BLEND_DEPTH;
    if (extra <= 0.0) return col;
    float NdotV = abs(dot(normalize(vpos), gbufferModelView[1].xyz));
    float fres = 0.02 + 0.98 * pow(1.0 - NdotV, 5.0);
    // (in the biome's own water colour: swamps stay murky green all the way down)
    vec3 tint = waterTintAt(uv);
    vec3 k = (1.0 - exp(-waterExtinction(tint) * extra)) * ((1.0 - fres) * amt);
    return col * (1.0 - k) + waterScatterL(tint, lightCol, ambientCol, wl.x, wl.z) * k;
}
#endif

// White foam where water is shallow: along beaches and around blocks, boats and
// waterfalls. Thickness = distance from the water surface to whatever is below it.
// amt, wl: as for screenSpaceWater
vec3 shoreFoam(vec3 col, vec2 uv, vec3 vpos, float amt, vec3 wl) {
    float dist = length(vpos);
    if (dist > 64.0) return col;
    float d1 = texture2D(depthtex1, uv).r;
    vec3 upV = gbufferModelView[1].xyz;
    vec3 V = vpos / dist;
    float thick = d1 >= 1.0 ? 64.0 : distance(screenToView(uv, d1), vpos);
    float shallow = thick * max(abs(dot(V, upV)), 0.2);   // roughly the depth straight down
    if (shallow > 1.2) return col;

    vec2 wp = (mat3(gbufferModelViewInverse) * vpos).xz + cameraPosition.xz;
    float t = frameTimeCounter * WATER_WAVE_SPEED;
    float n = vnoise(wp * 1.7 + vec2(t * 0.35, -t * 0.2)) * 0.6 + vnoise(wp * 4.3 - vec2(t * 0.3, t * 0.45)) * 0.4;
    // Patches of foam along the shore, plus thin ripples that wash in and fade. (It used to be a
    // solid band along every block edge, which read as a bright white outline: now the band is
    // narrower and the noise breaks it into patches with gaps between.)
    float edge = 1.0 - smoothstep(0.0, 0.2 + 0.35 * n, shallow);
    float lap  = smoothstep(0.6, 1.0, sin(shallow * 8.0 - t * 1.8 + n * 4.0))
               * (1.0 - smoothstep(0.2, 1.0, shallow)) * smoothstep(0.4, 0.75, n);
    float foam = clamp(edge * smoothstep(0.42, 0.78, n + edge * 0.1) + lap * 0.35, 0.0, 1.0)
               * WATER_FOAM * (1.0 - smoothstep(32.0, 64.0, dist));

    // Lit like a rough white surface: sky light, sun (shadowed, from the water pass), torches
    float sky = wl.x, blk = wl.z;
    vec3 light = ambientCol * ambientReach(sky)
               + lightCol * max(dot(upV, normalize(shadowLightPosition)), 0.0) * wl.y
               + vec3(1.0, 0.62, 0.32) * BLOCK_LIGHT_BRIGHTNESS * (pow(blk, 4.0) * 1.8 + blk * 0.08)
               + vec3(0.006 * MIN_LIGHT);
    return mix(col, vec3(0.65) * light, clamp(foam * 0.55, 0.0, 0.8) * amt);
}

#if defined NETHER && defined NETHER_ATMOSPHERE
// Nether fog colour: the biome's fog, glowing orange low down near the lava ocean (y = 31)
vec3 netherFogColor(vec3 viewDir, float dist) {
    vec3 fogC = getSky(viewDir);
    float y = cameraPosition.y + (mat3(gbufferModelViewInverse) * viewDir).y * min(dist, far) * 0.5;
    float glow = exp(-max(y - 31.0, 0.0) * 0.05);
    return mix(fogC, vec3(1.0, 0.33, 0.07) * (luma(fogC) * 2.0 + 0.12), glow * 0.6);
}
#endif

#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
#endif

#ifdef OVERWORLD
#include "/lib/fog.glsl"
#endif

#ifdef MIST
  #ifdef MIST_BEAMS
uniform sampler2D colortex12; // the mist near you with its sunbeams, 1/4 size (mist pass)

// The mist pass's result for this pixel: r = sunlit mist, g = sky-lit mist, b = how much
// shows through, a = how far that reaches (blocks). Usually one smooth read of it. Where
// the pixels around reached very different distances (the edge of something nearby), its 4
// nearest pixels are blended instead, the ones that reached about as far as this pixel
// counting most, so the mist doesn't bleed across the edge. Either way the result is then
// stretched or shrunk to this pixel's own distance (as if the mist were even along the ray).
vec4 nearMist(vec2 uv, float range) {
    vec2 small = quarterSize();
    vec4 m = texture2D(colortex12, clamp(uv * small, vec2(0.5), small * UV_SCALE - 0.5) / small);
    if (abs(m.a - range) > range * 0.05) {
        vec2 p = uv * small - 0.5;
        vec2 i = floor(p), f = p - i;
        vec4 sum = vec4(0.0);
        float wsum = 0.0;
        for (int k = 0; k < 4; k++) {
            vec2 o = vec2(float(k - (k / 2) * 2), float(k / 2));
            vec4 s = texture2D(colortex12, (clamp(i + o, vec2(0.0), small * UV_SCALE - 1.0) + 0.5) / small);
            vec2 b = mix(vec2(1.0) - f, f, o);
            float w = b.x * b.y / (0.02 + abs(s.a - range) / max(range, 1.0));
            sum  += s * w;
            wsum += w;
        }
        m = sum / max(wsum, 1e-6);
    }
    float r = range / max(m.a, 0.01);
    float T = pow(max(m.b, 1e-6), r);
    float stretch = m.b > 0.9999 ? r : (1.0 - T) / (1.0 - m.b);
    return vec4(m.rg * stretch, T, range);
}
  #endif

// Valley mist along this view ray (lib/mist.glsl): the far part worked out in one go, and the
// part near you from the mist pass with its sunbeams (or also in one go, without Light Beams)
vec3 valleyMist(vec3 col, vec2 uv, vec3 dirW, float dist, bool isSky) {
    if (mistAmt <= 0.001) return col;
    vec3 Lw = mat3(gbufferModelViewInverse) * normalize(shadowLightPosition);
    vec3 sunC = mistLight * mistPhase(dot(dirW, Lw));
    vec3 skyC = ambientCol;
    float len = isSky ? 4000.0 : dist; // (the sky: until the ray is far out of the mist)
    vec4 near = vec4(0.0, 0.0, 1.0, 0.0);
  #ifdef MIST_BEAMS
    near = nearMist(uv, min(len, shadowDistance * 0.9));
  #endif
    // Beyond the beams: lit by the whole sky and the sun (nothing there to shade it)
    vec3 a = dirW * near.a, b = dirW * len;
    float tau = mistOpticalDepth(cameraPosition.y + a.y, cameraPosition.y + b.y, len - near.a, mistAmt,
                                 mistPatch(cameraPosition.xz + (a.xz + b.xz) * 0.5));
    float Tf = exp(-tau);
    col = col * Tf + (sunC + skyC) * (1.0 - Tf);
    return col * near.b + sunC * near.r + skyC * near.g;
}
#endif

#ifdef GLOW_LIGHT_PASS
uniform sampler2D colortex11; // light from glowing blocks nearby, 1/16 size (program/glowlight.glsl)

// Usually 4 smooth reads a little apart (softening it); where the 1/16 pixels around reached
// very different distances (the edge of something nearer), the 4 nearest are blended
// instead, those about as far away as this pixel counting most, so the light stays on the
// right side of the edge
vec3 glowLightAt(vec2 uv, float dist) {
    vec2 small = sixteenthSize();
    vec2 p0 = uv * small;
    vec4 m = texture2D(colortex11, clamp(p0, vec2(0.5), small * UV_SCALE - 0.5) / small);
    if (maxOf(m.rgb) < 1e-4) return vec3(0.0); // (nothing glowing nearby: most places)
    if (abs(m.a - dist) <= dist * 0.1 + 0.3) {
        m = (m + texture2D(colortex11, clamp(p0 + vec2( 0.7,  0.35), vec2(0.5), small * UV_SCALE - 0.5) / small)
               + texture2D(colortex11, clamp(p0 + vec2(-0.35, 0.7), vec2(0.5), small * UV_SCALE - 0.5) / small)
               + texture2D(colortex11, clamp(p0 + vec2(-0.7, -0.35), vec2(0.5), small * UV_SCALE - 0.5) / small)
               + texture2D(colortex11, clamp(p0 + vec2( 0.35, -0.7), vec2(0.5), small * UV_SCALE - 0.5) / small)) * 0.2;
    } else {
        vec2 p = uv * small - 0.5;
        vec2 i = floor(p), f = p - i;
        vec3 sum = vec3(0.0);
        float wsum = 0.0;
        for (int k = 0; k < 4; k++) {
            vec2 o = vec2(float(k - (k / 2) * 2), float(k / 2));
            vec4 s = texture2D(colortex11, (clamp(i + o, vec2(0.0), small * UV_SCALE - 1.0) + 0.5) / small);
            vec2 b = mix(vec2(1.0) - f, f, o);
            float w = b.x * b.y / (0.02 + abs(s.a - dist) / max(dist, 1.0));
            sum  += s.rgb * w;
            wsum += w;
        }
        m.rgb = sum / max(wsum, 1e-6);
    }
    return m.rgb;
}
#endif

#if defined FIREFLIES && defined OVERWORLD
// Fireflies on warm nights. The view ray walks a 3D grid of 3-block cells near the player
// (so fireflies stay fixed in the world); a few cells hold a firefly that drifts around its
// cell and blinks. Only cells in front of the terrain count, so blocks hide them properly.
vec3 fireflies(vec3 dirW, float sceneDist) {
    float night = 1.0 - smoothstep(-0.12, 0.05, sunHeight());
    float amount = night * (1.0 - rainStrength) * (1.0 - inSnowy) * (1.0 - inDry * 0.8) * (1.0 + inSwamp * 1.5) * FIREFLY_AMOUNT;
    if (amount < 0.01) return vec3(0.0);
    const float CS = 3.0;
    vec3 ro = cameraPosition;
    vec3 cell = floor(ro / CS);
    vec3 stp = vec3(dirW.x >= 0.0 ? 1.0 : -1.0, dirW.y >= 0.0 ? 1.0 : -1.0, dirW.z >= 0.0 ? 1.0 : -1.0);
    vec3 invD = 1.0 / max(abs(dirW), vec3(1e-5));
    vec3 tNext = ((cell + max(stp, 0.0)) * CS - ro) * stp * invD;
    vec3 tDelta = CS * invD;
    float maxT = min(sceneDist, 32.0), t = 0.0, time = frameTimeCounter;
    vec3 col = vec3(0.0);
    for (int i = 0; i < 24; i++) {
        if (t > maxT) break;
        // Fireflies hover low: only cells from a few blocks below to a few above the player
        if (abs(cell.y * CS + 1.5 - ro.y) < 6.0) {
            float h = hash13(cell);
            if (h < 0.16 * amount) {
                float seed = h * 97.0;
                vec3 pos = (cell + 0.5) * CS + vec3(sin(time * 0.6 + seed), sin(time * 0.45 + seed * 1.7) * 0.6, cos(time * 0.5 + seed * 2.3)) * (CS * 0.2);
                float tp = dot(pos - ro, dirW);
                if (tp > 0.2 && tp < sceneDist) {
                    float d = length(ro + dirW * tp - pos);
                    float blink = smoothstep(0.25, 0.9, sin(time * (0.8 + h * 30.0) + seed * 5.0) * 0.5 + 0.5);
                    float size = 0.03 + tp * 0.002; // never smaller than about a pixel
                    col += vec3(0.75, 1.0, 0.3) * blink * (exp(-d * d / (size * size)) * 3.0 + exp(-d / (size * 5.0)) * 0.12) * exp(-tp * 0.05);
                }
            }
        }
        if (tNext.x < tNext.y && tNext.x < tNext.z) { t = tNext.x; tNext.x += tDelta.x; cell.x += stp.x; }
        else if (tNext.y < tNext.z)                  { t = tNext.y; tNext.y += tDelta.y; cell.y += stp.y; }
        else                                         { t = tNext.z; tNext.z += tDelta.z; cell.z += stp.z; }
    }
    return col;
}
#endif

// Where this pixel is: view position, open sky or not, distance, and the fog's range
void scenePos(vec2 uv, float depth, out vec3 vpos, out bool isSky, out float dist, out float fogEnd, out float hazeK) {
    vpos  = screenToView(uv, depth);
    isSky = depth >= 1.0;
#ifdef DISTANT_HORIZONS
    fogEnd = max(float(dhRenderDistance), far);
    hazeK  = 0.001;
    if (isSky) {
        float dhDepth = texture2D(dhDepthTex0, uv).r;
        if (dhDepth < 1.0) { vpos = screenToViewP(uv, dhDepth, dhProjectionInverse); isSky = false; }
    }
#else
    fogEnd = far;
    hazeK  = 0.0022;
#endif
    dist = isSky ? fogEnd * 4.0 : length(vpos);
}

// The air between you and this pixel (when you're not inside water, lava or powder snow):
// the world's fog and haze, and the valley mist
vec3 airFog(vec3 col, vec2 uv, vec3 vpos, float dist, bool isSky, float eyeSky, float hazeK, float fogEnd) {
    if (!isSky) {
        vec3 dir = vpos / max(length(vpos), 0.0001);
#if defined OVERWORLD
        col = atmosphericDepth(col, dir, mat3(gbufferModelViewInverse) * vpos, dist, eyeSky, hazeK, fogEnd);
#elif defined NETHER
  #ifdef NETHER_ATMOSPHERE
        // Thicker fog that also hides the edge of the render distance
        float nAmt = clamp(1.0 - exp(-dist * 0.016 * FOG_DENSITY), 0.0, 1.0) * 0.9;
    #ifdef BORDER_FOG
        nAmt = max(nAmt, smoothstep(fogEnd * 0.65, fogEnd, length((mat3(gbufferModelViewInverse) * vpos).xz)));
    #endif
        col = mix(col, netherFogColor(dir, dist), nAmt);
  #else
        col = mix(col, getSky(dir), clamp(1.0 - exp(-dist * 0.012 * FOG_DENSITY), 0.0, 1.0) * 0.85);
  #endif
#else
        // The End: purple haze in the distance, and glowing mist rising from the void
        // below the islands
        vec3 endFog = getSky(dir);
        float y = cameraPosition.y + (mat3(gbufferModelViewInverse) * vpos).y * 0.5; // middle of the view ray
        float mist = exp(-max(y - 30.0, 0.0) * 0.045);
        endFog += vec3(0.22, 0.08, 0.32) * mist;
        col = mix(col, endFog, clamp(1.0 - exp(-dist * (0.004 + 0.01 * mist) * FOG_DENSITY), 0.0, 1.0));
#endif
    }
#if defined NETHER && defined NETHER_ATMOSPHERE
    else {
        // Beyond the render distance: the same glowing fog, so far terrain melts into it
        col = netherFogColor(vpos / max(length(vpos), 0.0001), dist);
    }
#endif

#ifdef MIST
    col = valleyMist(col, uv, mat3(gbufferModelViewInverse) * normalize(vpos), dist, isSky);
#endif

    return col;
}

// Everything this pass does to one pixel. colIn: the picture here when the caller already
// read (and anti-aliased) it, used if useColIn and the view isn't distorted at this pixel.
// Returns the colour, and in alpha the open-sky mask (2 + mask over the sky, 0 elsewhere).
vec4 sceneEffects(vec2 texcoord, vec3 colIn, bool useColIn) {
    vec2 uv = texcoord;
    bool distorted = false;
#ifdef UNDERWATER_DISTORTION
    if (isEyeInWater == 1) {
        float t = frameTimeCounter;
        uv += vec2(sin(uv.y * 24.0 + t * 2.0), cos(uv.x * 19.0 + t * 1.7)) * 0.0016;
        uv = clamp(uv, 0.001, UV_SCALE - 0.001);
        distorted = true;
    }
#endif
#if defined NETHER && defined NETHER_ATMOSPHERE
    {
        // Heat haze: hot air shimmers and slowly rises, more strongly further away
        float viewZ = linearizeDepth(texture2D(depthtex0, uv).r);
        float k = smoothstep(4.0, 40.0, viewZ) * HEAT_HAZE_STRENGTH;
        vec2 q = vec2(uv.x * viewWidth / viewHeight, uv.y) * 24.0 - vec2(0.0, frameTimeCounter * 1.2);
        if (k > 0.0) {
            uv = clamp(uv + (vec2(vnoise(q), vnoise(q + 17.3)) - 0.5) * 0.005 * k, 0.001, UV_SCALE - 0.001);
            distorted = true;
        }
    }
#endif
    vec4 scene  = texture2D(colortex0, uv);
    vec3 col    = useColIn && !distorted ? colIn : scene.rgb;
    float depth = texture2D(depthtex0, uv).r;
    vec3 vpos; bool isSky; float dist, fogEnd, hazeK;
    scenePos(uv, depth, vpos, isSky, dist, fogEnd, hazeK);
    float eyeSky = float(eyeBrightnessSmooth.y) / 240.0;
#ifdef GLOW_LIGHT_PASS
    // Glow light: from glowing blocks nearby, times how light this block's colour is (the
    // terrain pass passed that on in alpha as 0.6..1; mobs and the hand leave 1, and get a
    // typical 0.35). Not on the glowing spots themselves, nor on water.
    if (!isSky && dist < 64.0 && scene.a < 1.4 && texture2D(colortex6, uv).r < 0.5)
        col += glowLightAt(uv, dist) * (scene.a > 0.999 ? 0.35 : clamp((scene.a - 0.6) / 0.4, 0.0, 1.0));
#endif
    if (isEyeInWater == 0 && depth < 1.0) {
        vec3 wpos = vpos, wl; float flatTop;
        float wAmt = waterAt(uv, wpos, wl, flatTop);
        if (wAmt > 0.0) {
#ifdef WATER_SCREEN_EFFECTS
            if (flatTop > 0.5) col = screenSpaceWater(col, uv, wpos, wAmt, wl);
#else
            col = waterDepthTint(col, uv, wpos, wAmt, wl);
#endif
            if (WATER_FOAM > 0.0) col = shoreFoam(col, uv, wpos, wAmt, wl);
        }
    }
#if defined FIREFLIES && defined OVERWORLD
    if (isEyeInWater == 0) col += fireflies(mat3(gbufferModelViewInverse) * normalize(vpos), isSky ? 1e6 : dist);
#endif

    if (isEyeInWater == 1) {
        vec3 ext   = (waterExtinction(WATER_DEFAULT_TINT) + 0.01) * UNDERWATER_FOG;
        vec3 trans = exp(-ext * dist);
        vec3 scatter = waterScatter(WATER_DEFAULT_TINT, lightCol, ambientCol, max(eyeSky, 0.15));
        col = col * trans + scatter * (1.0 - trans);
  #if defined UNDERWATER_SHAFTS && defined OVERWORLD
        // Light shafts: march the view ray and sample a moving caustic pattern projected
        // along the sun direction, which forms beams that line up with the light
        vec3 Lw = mat3(gbufferModelViewInverse) * normalize(shadowLightPosition);
        if (Lw.y > 0.05) {
            vec3 dirW = mat3(gbufferModelViewInverse) * (vpos / max(length(vpos), 0.0001));
            float maxD = min(dist, 28.0), dither = ign(gl_FragCoord.xy), acc = 0.0;
            for (int i = 0; i < 8; i++) {
                float t = (float(i) + dither) / 8.0 * maxD;
                vec3 pw = cameraPosition + dirW * t;
                vec2 cp = pw.xz - Lw.xz / Lw.y * pw.y;
                acc += waterCaustics(cp * 0.12, frameTimeCounter * 0.5 * WATER_WAVE_SPEED) * exp(-t * 0.07);
            }
            // Shafts are brightest looking toward the light and fade with depth below the surface
            float toward = 0.4 + 0.6 * max(dot(dirW, Lw), 0.0);
            col += lightCol * WATER_DEFAULT_TINT * (acc / 8.0 * maxD / 28.0 * 0.9 * toward * eyeSky * eyeSky * (1.0 - rainStrength));
        }
  #endif
    } else if (isEyeInWater == 2) {
        col = mix(col, vec3(1.0, 0.25, 0.02) * 1.5, 1.0 - exp(-dist * 0.8));
    } else if (isEyeInWater == 3) {
        col = mix(col, vec3(0.6, 0.7, 0.8) * (ambientCol + 0.2), 1.0 - exp(-dist * 0.6));
    } else {
        // Vanilla clouds fog themselves (program/textured.glsl) and leave the open sky's mark
        // (alpha 2 + mask) where they cover it: count those pixels as sky here
        bool cloudOverSky = !isSky && depth < 1.0 && scene.a > 1.9;
        col = airFog(col, uv, vpos, dist, isSky || cloudOverSky, eyeSky, hazeK, fogEnd);
    }

    float dark = max(blindness, darknessFactor);
    col *= 1.0 - dark * smoothstep(2.0, 12.0, dist);

    // Alpha = open-sky mask (2 + sky x cloud transmittance, 0 for anything solid or water);
    // god rays march through a small copy of it (composite8) and the lens flare checks it
    return vec4(col, isSky ? scene.a : 0.0);
}

#ifndef SCENE_LIB
void main() {
    /* DRAWBUFFERS:0 */
    gl_FragData[0] = sceneEffects(texcoord, vec3(0.0), false);
}
#endif
#endif
