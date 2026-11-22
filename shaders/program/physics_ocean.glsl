// Physics Mod ocean surface. The mod uses this program (physics_ocean.vsh/fsh) instead of
// injecting code into gbuffers_water. Its ocean mesh has no block texture or block id, and
// the scene-copy buffers aren't guaranteed to be bound here, so this program reads no pack
// textures: depth tint comes from alpha blending over the scene behind.
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/atmosphere.glsl"
#include "/lib/water.glsl"
#include "/lib/physics_ocean.glsl"
#if defined OVERWORLD && defined VOLUMETRIC_CLOUDS
#include "/lib/clouds.glsl"
#endif

varying vec2 lmcoord;
varying vec4 glcolor;
varying vec3 lightCol;
varying vec3 ambientCol;
varying vec3 viewPos;
varying vec3 worldPos;
varying vec3 localPos;
varying float waviness;
varying float sunVis;   // sky exposure x cloud shadow (smooth, so per-vertex is enough)

#ifdef VSH
attribute float physics_waviness;

void main() {
    // (Physics Mod 3.2+ marks water that should stay calm with a negative waviness)
    waviness = physics_waviness;
    vec4 pos = gl_Vertex;
    pos.y += physicsWave(pos.xz, PHYSICS_ITERATIONS_OFFSET, max(waviness, 0.0), physics_gameTime).x;
    localPos = pos.xyz;

    vec4 vp  = gl_ModelViewMatrix * pos;
    viewPos  = vp.xyz;
    worldPos = (gbufferModelViewInverse * vp).xyz + cameraPosition;
    gl_Position = gl_ProjectionMatrix * vp;

    lmcoord = normalizeLightmap((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy);
    glcolor = gl_Color;
    getLightColors(lightCol, ambientCol);

    sunVis = smoothstep(0.80, 0.95, max(lmcoord.y, float(eyeBrightnessSmooth.y) / 240.0)); // (see skyLM below)
#if defined OVERWORLD && defined VOLUMETRIC_CLOUDS && defined CLOUD_SHADOWS
    sunVis *= cloudShadow(worldPos);
#endif
#ifdef TAA
    taaJitter(gl_Position);
#endif
}
#endif

#ifdef FSH
uniform sampler2D physics_ripples;

void main() {
    float dist = length(viewPos);
    vec3 V = viewPos / dist;
    float factor = clamp(waviness, 0.0, 1.0);

    // ---- Normal: the mod's waves + its interaction ripples + our fine detail ----
    // Level of detail: high-frequency wave layers are sub-pixel far away, so drop them
    // (the finest layers are replaced by the much cheaper ripple detail below)
    // (capped by Wave Detail too: the ocean can fill the screen, and every layer costs)
    int iters = int(mix(float(min(physics_iterationsNormal, min(WATER_WAVE_DETAIL + 4, 12))), 5.0, clamp(dist / 64.0, 0.0, 1.0)));
    vec3 w  = physicsWave(localPos.xz, iters, factor, physics_gameTime);
    vec3 nW = normalize(vec3(-w.y, 1.0, -w.z));

    if (dist < physics_rippleRange && waviness >= 0.0) { // (no splash ripples on calm-marked water)
        vec2 rf = (localPos.xz + physics_modelOffset.xz + vec2(physics_rippleRange)) / (physics_rippleRange * 2.0);
        const float rt = 1.0 / 256.0;
        float rl = texture2D(physics_ripples, rf - vec2(rt, 0.0)).r, rr = texture2D(physics_ripples, rf + vec2(rt, 0.0)).r;
        float ru = texture2D(physics_ripples, rf - vec2(0.0, rt)).r, rd = texture2D(physics_ripples, rf + vec2(0.0, rt)).r;
        nW = normalize(mix(nW, normalize(vec3(rl - rr, 1.0, ru - rd)), sqrt(clamp(rl + rr + ru + rd, 0.0, 1.0))));
    }
    if (dist < 48.0) {
        vec3 d = waterWavesN(worldPos.xz, frameTimeCounter * WATER_WAVE_SPEED, 5);
        nW = normalize(nW + vec3(-d.y, 0.0, -d.z) * (0.3 * WATER_WAVE_STRENGTH * (1.0 - dist / 48.0)));
    }
    if (!gl_FrontFacing) nW = -nW;
    vec3 N = normalize(mat3(gbufferModelView) * nW);

    // ---- Color & light ----
    // Use the biome tint if the mesh carries one, otherwise our default ocean tint
    vec3 tint = maxOf(glcolor.rgb) - min(glcolor.r, min(glcolor.g, glcolor.b)) > 0.05 ? waterTint(glcolor.rgb) : WATER_DEFAULT_TINT;
    // (the mod's ocean mesh may carry no sky light: the open sea is almost always under the sky)
    float skyLM = max(lmcoord.y, float(eyeBrightnessSmooth.y) / 240.0);
    vec3 scatter = waterScatter(tint, lightCol, ambientCol, skyLM);
    vec3 L = normalize(shadowLightPosition);

    vec4 outCol;
    if (isEyeInWater == 1) {
        // From below: Snell's window lets the sky through, total internal reflection elsewhere
        float window = smoothstep(0.45, 0.9, clamp(dot(N, -V), 0.0, 1.0)) * SNELL_WINDOW;
        outCol = vec4(scatter, mix(0.92, 0.15, window));
    } else {
        vec3 R      = reflect(V, N);
        float NdotV = clamp(dot(N, -V), 0.0, 1.0);
        float fres  = 0.02 + 0.98 * pow(1.0 - NdotV, 5.0);
        float skyVis = smoothstep(0.3, 0.95, skyLM);
        vec3 refl = getSky(R);
#if defined OVERWORLD && defined VOLUMETRIC_CLOUDS
        // Cloud reflections only where the surface is reflective enough to show them
        if (fres > 0.06) refl = flatCloudsOnSky(mat3(gbufferModelViewInverse) * R, refl, lightCol, ambientCol);
#endif
        refl = refl * skyVis + scatter * 0.5 * (1.0 - skyVis);

        vec3 H = normalize(L - V);
        float spec = min(ggx(max(dot(N, H), 0.0), 0.12) * 0.005, 50.0) * step(0.0, nW.y);
        vec3 glint = lightCol * sunVis * spec;

        // Water body: shallow near the shore (low waviness), deep in open water
        // (only a thin layer here: the fog pass adds the real depth, as for vanilla water,
        // since this ocean marks itself as water below. Refraction & Reflections can't redraw
        // the mod's ocean, so there it guesses the depth from how open the water is.)
  #ifdef WATER_SCREEN_EFFECTS
        vec3 T = exp(-waterExtinction(tint) * mix(1.5, 24.0, factor));
  #else
        vec3 T = exp(-waterExtinction(tint) * WATER_BLEND_DEPTH);
  #endif
        float tAvg = (T.r + T.g + T.b) / 3.0;
        // Blended result = behind * tAvg * (1 - F) + body * (1 - F) + reflection * F + glint
        float a = 1.0 - tAvg * (1.0 - fres);
        vec3 rgb = (scatter * (1.0 - T) * (1.0 - fres) + refl * fres + glint) / max(a, 0.02);

        // Foam on the crests of big waves
        float crest = w.x / max(physics_oceanHeight * factor, 0.01) + 0.5;
        float foam = smoothstep(0.72, 0.95, crest) * factor * WATER_FOAM * 0.6;
        vec3 foamCol = vec3(0.85) * (ambientCol * skyLM + lightCol * max(dot(N, L), 0.0) * sunVis);
        outCol = vec4(mix(min(rgb, vec3(64.0)), foamCol, foam), mix(a, 1.0, foam));
    }

    // Marked as water (colortex6, as vanilla water does) so the fog pass adds the water's real
    // depth and shoreline foam (the layout is in program/water.glsl; never a flat top that
    // Refraction & Reflections redraws)
    /* DRAWBUFFERS:0673 */
    gl_FragData[0] = outCol;
    gl_FragData[1] = vec4(1.0, skyLM, clamp(sunVis, 0.0, 1.0), 1.0);
    gl_FragData[2] = vec4(lmcoord.x, min(length(viewPos) / 2048.0, 1.0), 0.0, 1.0);
    gl_FragData[3] = vec4(tint, 1.0);
}
#endif
