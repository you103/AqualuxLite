// Translucents. Water gets waves, depth tint, sky reflections, sun glints and Snell's
// window from below, alpha-blended over the scene. It never reads screen textures here
// (those reads return garbage on the user's Lunar + Iris setup); instead vanilla water
// marks itself in colortex6 (and colortex7) so composite can add shoreline foam and,
// optionally, refraction + terrain reflections.
#define SPILL_CULL // (block faces: see taaJitter)
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/atmosphere.glsl"

varying vec2 texcoord;
varying vec2 lmcoord;
varying vec4 glcolor;
varying vec3 lightCol;
varying vec3 ambientCol;
varying vec3 worldPos;
varying vec3 shadowPos;
varying vec3 viewPos;
varying vec3 viewNormal;
varying float NdotL;
varying float blockType; // 0 = glass/ice/etc, 1 = water, 2 = emissive (portal)
varying float flicker;   // firelight flicker here (1 = steady)

#ifdef DH_PROGRAM
  #define OPAQUE_DEPTH dhDepthTex1
  #define PROJ_INV dhProjectionInverse
#else
  #define OPAQUE_DEPTH depthtex1
  #define PROJ_INV gbufferProjectionInverse
#endif

#ifdef VSH
#ifndef DH_PROGRAM
attribute vec4 mc_Entity;
#endif

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord  = normalizeLightmap((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy);
    glcolor  = gl_Color;
    getLightColors(lightCol, ambientCol);

    vec4 vp  = gl_ModelViewMatrix * gl_Vertex;
#ifdef DH_PROGRAM
    // LOD water is a full block; drop it to vanilla water height
    if (dhMaterialId == DH_BLOCK_WATER) vp = gbufferModelView * (gbufferModelViewInverse * vp - vec4(0.0, 0.125, 0.0, 0.0));
    gl_Position = dhProjection * vp;
#else
    gl_Position = gl_ProjectionMatrix * vp;
#endif
    viewPos = vp.xyz;

    viewNormal = normalize(gl_NormalMatrix * gl_Normal);
    vec3 playerPos = (gbufferModelViewInverse * vp).xyz;
    worldPos = playerPos + cameraPosition;
    NdotL = dot(viewNormal, normalize(shadowLightPosition));
    flicker = 1.0;
#ifndef DH_PROGRAM
    if (lmcoord.x > 0.02 || max(heldBlockLightValue, heldBlockLightValue2) > 0) flicker = fireFlicker(worldPos);
#endif

#ifdef DH_PROGRAM
    blockType = dhMaterialId == DH_BLOCK_WATER ? 1.0 : (dhMaterialId == DH_BLOCK_ILLUMINATED ? 2.0 : 0.0);
#else
    float id = mc_Entity.x;
    blockType = abs(id - 10001.0) < 0.5 ? 1.0 : (abs(id - 10003.0) < 0.5 ? 2.0 : 0.0);
#endif

    shadowPos = vec3(0.0);
#ifdef USE_SHADOW_MAP
    vec3 wNormal = mat3(gbufferModelViewInverse) * viewNormal;
    vec3 sc = (shadowProjection * (shadowModelView * vec4(playerPos, 1.0))).xyz;
    float f = distortFactor(sc.xy);
    float texelWorld = 2.0 * shadowDistance / float(shadowMapResolution);
    float nl = clamp(dot(viewNormal, normalize(shadowLightPosition)), 0.0, 1.0);
    playerPos += wNormal * ((texelWorld * f * f / (1.0 - SHADOW_DISTORT) * 1.25 + 0.01) * (1.0 + SHADOW_GRAZE_OFFSET * sqrt(1.0 - nl * nl)));
    shadowPos = (shadowProjection * (shadowModelView * vec4(playerPos, 1.0))).xyz;
#endif
#ifdef TAA
    taaJitter(gl_Position);
#endif
}
#endif

#ifdef FSH
uniform sampler2D gtexture;
#ifdef WATER_DEBUG
uniform sampler2D colortex3; // opaque scene copy (debug view only)
#endif
#ifdef DH_PROGRAM
uniform sampler2D depthtex0;   // vanilla depth: vanilla geometry always wins
uniform sampler2D dhDepthTex1; // opaque LOD depth
#else
uniform sampler2D depthtex1; // opaque depth
#endif
#ifdef USE_SHADOW_MAP
uniform sampler2DShadow shadowtex1;
uniform sampler2DShadow shadowtex0;
uniform sampler2D shadowcolor0;
#include "/lib/shadows.glsl"
#endif
#include "/lib/water.glsl"
#include "/lib/lighting.glsl"

// Water data for composite.
// colortex6 (cleared every frame): r = how much of the water shows (1; less where glass, rain or
//            particles are in front of it), g = sky light, b = sunlight reaching the surface
//            (g and b multiplied by r)
// colortex7: r = block light, g = distance to the water surface / 2048, b = 1 on a flat top
//            surface (Refraction & Reflections redraws those)
// colortex3: water tint (the biome's water colour, for the deep water composite adds)
// Glass is drawn in this pass too, often after the water behind it. Water writes alpha 1,
// replacing what's there; glass writes rgb 0 with its opacity to colortex6, fading the water
// behind it, and alpha 0 to the others, leaving them alone (blend modes: shaders.properties).
// Glass used to overwrite all of it with zeros, so the water behind glass vanished.
#ifdef DH_PROGRAM
  /* DRAWBUFFERS:0 */
  #define WRITE_WATER_MASK(m)
  #define WRITE_WATER_DATA(d)
  #define WRITE_WATER_TINT(t)
#elif !defined WATER_DEBUG
  /* DRAWBUFFERS:0673 */
  #define WRITE_WATER_MASK(m) gl_FragData[1] = (m)
  #define WRITE_WATER_DATA(d) gl_FragData[2] = (d)
  #define WRITE_WATER_TINT(t) gl_FragData[3] = (t)
#else
  /* DRAWBUFFERS:067 */
  #define WRITE_WATER_MASK(m) gl_FragData[1] = (m)
  #define WRITE_WATER_DATA(d) gl_FragData[2] = (d)
  #define WRITE_WATER_TINT(t)
#endif

void main() {
    float visible = 1.0;
#ifdef DH_PROGRAM
    // Where vanilla blocks or water are drawn (nearby, or in front), this LOD water stays
    // invisible: drawn fully transparent and skipped early rather than discarded, since a
    // shader that can discard pixels runs several times slower on Apple GPUs (a whole ocean
    // of LOD water can fill the screen)
    vec2 suv = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
    if (insideVanillaRange(worldPos - cameraPosition) || texture2D(depthtex0, suv).r < 1.0) {
        gl_FragData[0] = vec4(0.0);
        return;
    }
    vec4 tex = vec4(1.0); // LODs carry their color in glcolor only
#else
    // Pixels that should vanish are mostly drawn fully transparent rather than discarded
    // (visible = 0). The one discard below, for see-through texels, costs nothing here: the
    // 4.5x penalty Apple GPUs charge for discard is for opaque passes, and this pass is blended
    // (measured: same speed with or without).
  #ifdef DISTANT_HORIZONS
    visible = step(vanillaFade(worldPos - cameraPosition), ign(gl_FragCoord.xy)); // dissolve into DH water
  #endif
    vec4 tex = texture2D(gtexture, texcoord);
#endif

    if (blockType < 0.5 || blockType > 1.5) {
        // Stained glass, ice, slime, honey, portals... (and anything else drawn in this pass,
        // like sugar cane in some modpacks)
        vec4 albedo = tex * glcolor;
        // Its fully see-through texels must not be drawn at all: drawn transparent they still
        // mark the depth buffer, and water behind them drawn afterwards was then hidden there
        // (gaps in the water inside sugar cane and the clear middle of glass blocks)
        if (albedo.a * visible < 0.004) discard;
        gFlicker = flicker;
        vec3 col = shadeSurface(toLinear(albedo.rgb), lmcoord, NdotL, shadowPos, worldPos,
                                lightCol, ambientCol, blockType > 1.5 ? 1.5 : 0.0);
        gl_FragData[0] = vec4(col, albedo.a * visible);
        WRITE_WATER_MASK(vec4(0.0, 0.0, 0.0, albedo.a * visible)); // (fades the water behind)
        WRITE_WATER_DATA(vec4(0.0));
        WRITE_WATER_TINT(vec4(0.0));
        return;
    }

    vec2 screenUV = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
    float dist  = length(viewPos);
    vec3 V      = viewPos / dist;
    vec3 flatN  = normalize(viewNormal);
    vec3 wNormal = mat3(gbufferModelViewInverse) * flatN;
    vec3 tint   = waterTint(glcolor.rgb);

    // With Refraction & Reflections on, composite redraws flat water tops completely, so
    // this pass skips their waves and cloud reflections (it only leaves a simple fallback)
    bool redrawnLater = false;
#if defined WATER_SCREEN_EFFECTS && !defined DH_PROGRAM
    redrawnLater = isEyeInWater == 0 && wNormal.y > 0.5;
#endif

    // ---- Wave normal ----
    vec3 waves = vec3(0.5, 0.0, 0.0);
    vec3 wake = vec3(0.0); // Splash Ripples: ripples around you, a boat's wake (z = foam)
    vec3 nW = wNormal;
    if (abs(wNormal.y) > 0.5 && !redrawnLater) {
        // Level of detail: fine ripple layers are sub-pixel in the distance (and LOD water is
        // always far away, so two layers are plenty there)
#ifdef DH_PROGRAM
        int octaves = 2;
#else
        int octaves = int(mix(float(WATER_WAVE_DETAIL), 4.0, clamp(dist / 64.0, 0.0, 1.0)));
#endif
        waves = waterWavesN(worldPos.xz, frameTimeCounter * WATER_WAVE_SPEED, octaves);
        float str = 0.35 * WATER_WAVE_STRENGTH / (1.0 + dist * 0.025);
        nW = normalize(vec3(-waves.y * str, 1.0, -waves.z * str));
  #ifdef RAIN_RIPPLES
        float rainHere = rainStrength * (1.0 - inSnowy) * smoothstep(0.8, 0.95, lmcoord.y);
        if (rainHere > 0.01 && wNormal.y > 0.0) {
            vec2 rp = rainRipple(worldPos.xz, frameTimeCounter) * 0.35 * rainHere;
            nW = normalize(nW + vec3(rp.x, 0.0, rp.y));
        }
  #endif
  #if defined SPLASH_RIPPLES && !defined DH_PROGRAM
        if (wNormal.y > 0.0) { wake = wakeRipple(worldPos, 1.0); nW = normalize(nW + vec3(wake.x, 0.0, wake.y)); }
  #endif
        if (wNormal.y < 0.0) nW.y = -nW.y;
    }
#ifndef DH_PROGRAM
    else if (abs(wNormal.y) < 0.3 && !redrawnLater && isEyeInWater == 0) {
        // Side of a block: falling water (waterfalls, water pouring off an edge)
        vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), wNormal));
        vec3 fall = fallingWater(worldPos, side, frameTimeCounter * WATER_WAVE_SPEED);
        nW = normalize(wNormal + side * fall.x + vec3(0.0, fall.y, 0.0));
        wake.z = fall.z * WATER_FOAM;
    }
#endif
    vec3 N = normalize(mat3(gbufferModelView) * nW);
    vec2 perturb = (N - flatN).xy;

    vec3 scatter    = waterScatterL(tint, lightCol, ambientCol, lmcoord.y, lmcoord.x);
    vec3 L          = normalize(shadowLightPosition);

    vec3 sunSh = vec3(0.0);
#ifdef OVERWORLD
#ifndef USE_SHADOW_MAP
    sunSh = vec3(smoothstep(0.80, 0.95, lmcoord.y));
#else
    sunSh = getSunShadow(shadowPos, worldPos, lmcoord.y, max(NdotL, 0.1)) * smoothstep(0.0, 0.1, lmcoord.y);
#endif
  #if defined VOLUMETRIC_CLOUDS && defined CLOUD_SHADOWS
    sunSh *= cloudShadow(worldPos);
  #endif
#endif

    // ---- Shared: Fresnel and sun/moon glints ----
    float NdotV = clamp(dot(N, -V), 0.0, 1.0);
    float fres  = 0.02 + 0.98 * pow(1.0 - NdotV, 5.0);
    vec3 H = normalize(L - V);
    float spec = ggx(max(dot(N, H), 0.0), 0.12) * 0.005 * step(0.0, dot(flatN, L));
    vec3 glint = lightCol * sunSh * min(spec, 50.0);
    // Torchlight glittering on the ripples (the light's direction isn't known: taken as coming
    // from above, which lights the wave slopes that face you)
    vec3 torch = waterBlockLight(lmcoord.x) - waterBlockLight(0.0);
    if (lmcoord.x > 0.3) glint += torch * min(ggx(max(dot(N, normalize(flatN - V)), 0.0), 0.22) * 0.004, 2.0);

#if defined WATER_DEBUG && !defined DH_PROGRAM
    // Split view for troubleshooting: left = raw scene copy (colortex3),
    // middle = opaque depth (bands every 8 blocks), right = normal water
    WRITE_WATER_MASK(vec4(0.0, 0.0, 0.0, 1.0));
    WRITE_WATER_DATA(vec4(0.0, 0.0, 0.0, 1.0));
    if (screenUV.x < 0.3333) { gl_FragData[0] = vec4(texture2D(colortex3, screenUV).rgb, 1.0); return; }
    if (screenUV.x < 0.6667) {
        float ld = linearizeDepth(texture2D(OPAQUE_DEPTH, screenUV).r);
        gl_FragData[0] = vec4(vec3(1.0, 0.6, 0.2) * fract(ld / 8.0), 1.0);
        return;
    }
#endif

    vec4 outCol;
    if (isEyeInWater == 1) {
        // ---- Looking up at the surface from underwater ----
        // Snell's window (sky visible overhead, mirror-like outside), softened and toned down
        float window = smoothstep(0.45, 0.9, NdotV) * SNELL_WINDOW;
        outCol = vec4(scatter, mix(0.92, 0.15, window));
    } else {
        // ---- Reflection ----
        vec3 R = reflect(V, N);
        float below = dot(R, flatN); // waves can tilt it down into the water: mirror it back up
        if (below < 0.0) R -= 2.0 * below * flatN;
        float skyVis = smoothstep(0.3, 0.95, lmcoord.y);
        vec3 skyR = getSky(R);
  #if defined OVERWORLD && defined VOLUMETRIC_CLOUDS
        if (fres > 0.06 && !redrawnLater) skyR = flatCloudsOnSky(mat3(gbufferModelViewInverse) * R, skyR, lightCol, ambientCol);
  #endif
        // Where the sky can't be seen (caves, indoors) the water mirrors its dim surroundings, lit
        // by the torches around, and less strongly: it stays clear, showing the bed under it,
        // instead of turning into a black mirror at low angles
        vec3 cave = waterBlockLight(lmcoord.x) * 0.3 + scatter * 0.5;
        vec3 refl = skyR * skyVis + cave * (1.0 - skyVis);
        fres *= mix(0.45, 1.0, skyVis);

        // ---- Blend over the real scene: no screen-texture reads at all ----
        // Alpha blending can only dim what's behind evenly, so weight the transmittance
        // toward red/green (what water absorbs first) and let the water body supply the blue.
        // Blended result = behind * t * (1 - F) + scatter * (1 - t) * (1 - F) + reflection * F + glint
        // (as if WATER_BLEND_DEPTH deep: the fog pass absorbs the rest of the real depth; LOD
        // water and Refraction & Reflections don't get that, so they keep 4 blocks)
        float blendDepth = 4.0;
  #if !defined DH_PROGRAM && !defined WATER_SCREEN_EFFECTS
        blendDepth = WATER_BLEND_DEPTH;
  #endif
        vec3 T = exp(-waterExtinction(tint) * blendDepth);
        float t = dot(T, vec3(0.5, 0.35, 0.15));
        float a = 1.0 - t * (1.0 - fres);
        // (Minecraft's own water texture isn't shown: its painted wavy lines clash with the real waves)
        vec3 body = scatter * (1.0 - t);
        vec3 rgb = (body * (1.0 - fres) + refl * fres + glint) / max(a, 0.02);
        outCol = vec4(min(rgb, vec3(64.0)), a);
        if (wake.z > 0.0) {
            // Foam churned up by a boat: blended over what the water shows (alpha made to fit)
            float fm = wake.z * 0.7;
            vec3 foam = vec3(0.8) * (ambientCol * ambientReach(lmcoord.y) + lightCol * max(dot(flatN, L), 0.0) * sunSh
                      + vec3(1.0, 0.62, 0.32) * BLOCK_LIGHT_BRIGHTNESS * (pow(lmcoord.x, 4.0) * 1.8 + lmcoord.x * 0.08));
            float a2 = mix(a, 1.0, fm);
            outCol = vec4(min((outCol.rgb * a * (1.0 - fm) + foam * fm) / a2, vec3(64.0)), a2);
        }
    }

    // Flat tops that the fog pass redraws (Refraction & Reflections) leave the picture under
    // them as it is (alpha 0): that pass then sees the lake bed right there, so no copy of the
    // scene has to be stored before water is drawn (that copy cost ~1.3 ms per frame).
    // (Almost 0, not 0: newer Iris versions throw away translucent pixels with alpha 0, and the
    // water data written below with them, so the water vanished. 0.002 can't be seen.)
    gl_FragData[0] = vec4(outCol.rgb, redrawnLater ? 0.002 : outCol.a * visible);
    WRITE_WATER_MASK(vec4(1.0, lmcoord.y, clamp(luma(sunSh), 0.0, 1.0), 1.0) * visible);
    WRITE_WATER_DATA(vec4(lmcoord.x, min(dist / 2048.0, 1.0), wNormal.y > 0.5 ? 1.0 : 0.0, 1.0) * visible);
    WRITE_WATER_TINT(vec4(tint, 1.0) * visible);
}
#endif
