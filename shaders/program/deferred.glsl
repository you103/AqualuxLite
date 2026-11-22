// Runs after opaque geometry: paints the sky and volumetric clouds (and gathers raw AO).
// In the overworld the clouds over open sky come from the half-size cloud pass before it.
// (Water's refraction no longer needs a copy of the scene stored here: flat water tops leave
// the picture under them untouched, and writing a second full-size buffer cost ~1.3 ms.)
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/atmosphere.glsl"
#include "/lib/buffers.glsl"
#if defined OVERWORLD && defined VOLUMETRIC_CLOUDS
#include "/lib/clouds.glsl"
#endif
#if defined OVERWORLD && defined WET_SURFACES && defined PUDDLE_REFLECTIONS
  #define PUDDLES
#endif
#if defined SHINY_BLOCKS && defined SHINY_REFLECTIONS
  #define SHINY_SSR
#include "/lib/shiny.glsl"
#endif

varying vec2 texcoord;
varying vec3 lightCol;
varying vec3 ambientCol;

#ifdef VSH
void main() {
    texcoord = gl_MultiTexCoord0.xy * RS; // (Render Scale: the drawn part of the screen)
    getLightColors(lightCol, ambientCol);
    gl_Position = ftransform();
}
#endif

#ifdef FSH
uniform sampler2D colortex0;
uniform sampler2D depthtex0;
#if defined HALF_RES_CLOUDS && defined VOLUMETRIC_CLOUDS
uniform sampler2D colortex2; // half-size clouds over the open sky (cloud pass)
#endif
#if defined HALF_RES_AO && defined AMBIENT_OCCLUSION
uniform sampler2D colortex5; // half-size ambient occlusion (cloud pass): r = AO, g = distance
#endif
#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
#endif

#if defined PUDDLES || defined SHINY_SSR
  #define SSR_DEPTH depthtex0
  #define SSR_COLOR colortex0
#include "/lib/ssr.glsl"
#endif

#ifdef SHINY_SSR
// The face of the block this pixel is on, from the depth of the pixels around it. On each axis
// it uses the side whose next two pixels line up with this one (on a flat face the depth
// changes evenly from pixel to pixel), so pixels where a block meets the floor don't take the
// floor's slope. Snapped to the nearest world axis, since blocks have flat, axis-aligned faces.
vec3 sideStep(vec2 uv, vec2 o, vec3 vpos, float d) {
    float a1 = texture2D(depthtex0, uv - o).r, a2 = texture2D(depthtex0, uv - 2.0 * o).r;
    float b1 = texture2D(depthtex0, uv + o).r, b2 = texture2D(depthtex0, uv + 2.0 * o).r;
    return abs(2.0 * a1 - a2 - d) < abs(2.0 * b1 - b2 - d)
         ? vpos - screenToView(uv - o, a1)
         : screenToView(uv + o, b1) - vpos;
}
vec3 blockFaceNormal(vec2 uv, vec3 vpos, float depth) {
    vec2 px = 1.0 / vec2(viewWidth, viewHeight);
    vec3 n = cross(sideStep(uv, vec2(px.x, 0.0), vpos, depth), sideStep(uv, vec2(0.0, px.y), vpos, depth));
    if (dot(n, vpos) > 0.0) n = -n; // (facing the camera)
    vec3 w = mat3(gbufferModelViewInverse) * n, a = abs(w);
    w = a.x > a.y && a.x > a.z ? vec3(sign(w.x), 0.0, 0.0) : (a.y > a.z ? vec3(0.0, sign(w.y), 0.0) : vec3(0.0, 0.0, sign(w.z)));
    return mat3(gbufferModelView) * w;
}

// Shiny blocks mirror what's around them: the same sky reflection the block had, with the
// buildings, trees and hills traced through the picture in front of it
vec3 shinyReflection(vec3 col, vec2 uv, float depth, vec3 vpos, bool metal, float skyVis, vec3 tint, vec3 lightCol, vec3 ambientCol) {
    vec3 N = blockFaceNormal(uv, vpos, depth);
    vec3 V = normalize(vpos);
    float k = shinyReflectance(dot(N, -V), metal);
    vec3 R = reflect(V, N);
    vec3 sky = getSky(R);
  #if defined OVERWORLD && defined VOLUMETRIC_CLOUDS
    if (skyVis * k > 0.03) sky = flatCloudsOnSky(mat3(gbufferModelViewInverse) * R, sky, lightCol, ambientCol);
  #endif
    vec3 refl = shinyEnvironment(R, sky, skyVis, lightCol, ambientCol);
    // Not where it hardly reflects anything (polished stone seen from above), and not for
    // reflections heading down (looking down at a block's side): those find the ground in
    // front of it, seen so flat that its texture would only show as speckles, so they keep
    // the plain reflection
    float upward = smoothstep(-0.05, 0.0, dot(R, gbufferModelView[1].xyz));
    if (k * maxOf(tint) > 0.025 && upward > 0.0) {
        vec4 hit = traceSSR(vpos, R, ign(gl_FragCoord.xy));
        refl = mix(refl, hit.rgb, hit.a * upward);
    }
    return mix(col, refl * tint, k);
}
#endif

#ifdef PUDDLES
#include "/lib/water.glsl"

// Puddles reflect what's around them like a mirror: buildings, trees, hills (traced through
// the picture), and the sky with its clouds beyond. The terrain pass marks puddles in alpha.
vec3 puddleReflection(vec3 col, vec3 vpos, float puddle, vec3 lightCol, vec3 ambientCol) {
    vec3 upV = gbufferModelView[1].xyz;
    vec3 N = upV;
  #ifdef RAIN_RIPPLES
    vec2 xz = (mat3(gbufferModelViewInverse) * vpos).xz + cameraPosition.xz;
    vec2 rp = rainRipple(xz, frameTimeCounter) * 0.3 * rainStrength * (1.0 - inSnowy);
    N = normalize(N + mat3(gbufferModelView) * vec3(rp.x, 0.0, rp.y));
  #endif
  #ifdef SPLASH_RIPPLES
    vec2 fr = wakeRipple((gbufferModelViewInverse * vec4(vpos, 1.0)).xyz + cameraPosition, 0.0).xy;
    N = normalize(N + mat3(gbufferModelView) * vec3(fr.x, 0.0, fr.y));
  #endif
    vec3 V = normalize(vpos);
    vec3 R = reflect(V, N);
    float below = dot(R, upV);
    if (below < 0.0) R -= 2.0 * below * upV;
    float F = 0.02 + 0.98 * pow(1.0 - clamp(dot(N, -V), 0.0, 1.0), 5.0);
    vec3 sky = getSky(R);
  #ifdef VOLUMETRIC_CLOUDS
    sky = flatCloudsOnSky(mat3(gbufferModelViewInverse) * R, sky, lightCol, ambientCol);
  #endif
    vec4 hit = traceSSR(vpos, R, ign(gl_FragCoord.xy));
    return mix(col, mix(sky, hit.rgb, hit.a), F * puddle);
}
#endif

#ifdef AMBIENT_OCCLUSION
#include "/lib/ao.glsl"
#endif

void main() {
    vec4 scene = texture2D(colortex0, texcoord);
    vec3 col = scene.rgb;
    float depth = texture2D(depthtex0, texcoord).r;
    vec3 vpos = screenToView(texcoord, min(depth, 1.0));
    bool isSky = depth >= 1.0;
#ifdef DISTANT_HORIZONS
    if (isSky) {
        float dhDepth = texture2D(dhDepthTex0, texcoord).r;
        if (dhDepth < 1.0) { vpos = screenToViewP(texcoord, dhDepth, dhProjectionInverse); isSky = false; }
    }
#endif
    vec3 viewDir = normalize(vpos);
#if defined HALF_RES_AO && defined AMBIENT_OCCLUSION
    if (depth < 1.0 && -vpos.z < 64.0) {
        // Ambient occlusion, worked out at half size by the cloud pass. One smoothly filtered
        // read where the surface is continuous; at the edges of things (its distance doesn't
        // match this pixel's) the 4 nearest values, weighted by closeness and by how near
        // their distance is, so shadow doesn't leak across the edge
        vec2 hs = halfSize();
        float z = -vpos.z, tol = max(z * 0.03, 0.05);
        vec2 c0 = texture2D(colortex5, clamp(texcoord * hs, vec2(0.5), hs - 0.5) / hs).rg;
        float ao = c0.r;
        if (abs(c0.g - z) > tol) {
            vec2 p = texcoord * hs - 0.5, i0 = floor(p), f = p - i0;
            float acc = 0.0, wsum = 0.0;
            for (int k = 0; k < 4; k++) {
                vec2 o = vec2(float(k - (k / 2) * 2), float(k / 2));
                vec2 c = texture2D(colortex5, (clamp(i0 + o, vec2(0.0), hs - 1.0) + 0.5) / hs).rg;
                float w = ((o.x > 0.5 ? f.x : 1.0 - f.x) * (o.y > 0.5 ? f.y : 1.0 - f.y) + 0.05) * (abs(c.g - z) < tol * 2.0 ? 1.0 : 0.01);
                acc += c.r * w; wsum += w;
            }
            ao = acc / wsum;
        }
        col *= mix(1.0, ao, AO_STRENGTH);
    }
#endif
#ifdef PUDDLES
    if (scene.a > 1.5 && scene.a < 3.5 && depth < 1.0) col = puddleReflection(col, vpos, scene.a - 2.0, lightCol, ambientCol);
#endif
#ifdef SHINY_SSR
    bool shinyMetal; float shinySky; vec3 shinyTint;
    if (depth < 1.0 && decodeShiny(scene.a, shinyMetal, shinySky, shinyTint))
        col = shinyReflection(col, texcoord, depth, vpos, shinyMetal, shinySky, shinyTint, lightCol, ambientCol);
#endif
    // Raw (noisy) AO goes to colortex4; the next deferred pass blurs it and applies it
    float aoRaw = 1.0;
#if defined AMBIENT_OCCLUSION && !defined HALF_RES_AO
    // Surface normal from screen-space derivatives, taken in uniform control flow
    vec3 aoN = normalize(cross(dFdx(vpos), dFdy(vpos)));
    if (depth < 1.0 && -vpos.z < 64.0) {
        aoRaw = mix(1.0, ambientOcclusion(vpos, aoN, ign(gl_FragCoord.xy)), 1.0 - smoothstep(32.0, 64.0, -vpos.z));
    }
#endif

    float skyMask = 0.0;
#if defined OVERWORLD
  #ifdef VOLUMETRIC_CLOUDS
    // Cloud can only hang in front of a block if the line of sight to it reaches the clouds'
    // height band: for almost every block on screen it doesn't, and both the sky colour (which
    // lights clouds in front of blocks) and the cloud march are skipped there
    bool cloudsHere = isSky;
    if (!isSky) {
        vec2 band = cloudHeightBand();
        float y0 = cameraPosition.y, y1 = y0 + (mat3(gbufferModelViewInverse) * vpos).y;
        cloudsHere = max(y0, y1) > band.x - 1.0 && min(y0, y1) < band.y + 1.0;
    }
  #ifdef HALF_RES_CLOUDS
    vec3 skyCol = isSky ? getSky(viewDir) : vec3(0.0); // (the cloud pass lights its clouds itself)
  #else
    vec3 skyCol = cloudsHere ? getSky(viewDir) : vec3(0.0);
  #endif
  #else
    vec3 skyCol = vec3(0.0);
  #endif
    if (isSky) {
  #ifndef VOLUMETRIC_CLOUDS
        skyCol = getSky(viewDir); // (only where the sky shows)
  #endif
        skyMask = 1.0;
  #ifdef NIGHT_SKY
        col += nightSky(viewDir);
  #endif
  #if AURORA > 0
        col += aurora(viewDir);
  #endif
  #ifdef ROUND_SUN_MOON
        // The moon hides the stars behind it; the sky's glow stays in front of it
        vec4 sm = sunMoonDiscs(viewDir);
        col = col * (1.0 - sm.a) + sm.rgb;
  #endif
        col += skyCol;
    }
  #ifdef VOLUMETRIC_CLOUDS
    vec4 clouds = vec4(0.0, 0.0, 0.0, 1.0);
    #ifdef HALF_RES_CLOUDS
    // (No cloud march in this pass at all: that code alone, even unused, makes this full-size
    // pass run far slower on Apple GPUs. The cloud pass did all of it at half size.)
    if (isSky) {
        // Upscale the half-size clouds with 4 slightly spread reads, which also smooths the
        // raymarch's dither grain (kept inside the half-size picture)
        vec2 hs = halfSize();
        vec2 p = texcoord * hs;
        clouds = (texture2D(colortex2, clamp(p + vec2(-0.4, -0.4), vec2(0.5), hs - 0.5) / hs)
                + texture2D(colortex2, clamp(p + vec2( 0.4, -0.4), vec2(0.5), hs - 0.5) / hs)
                + texture2D(colortex2, clamp(p + vec2(-0.4,  0.4), vec2(0.5), hs - 0.5) / hs)
                + texture2D(colortex2, clamp(p + vec2( 0.4,  0.4), vec2(0.5), hs - 0.5) / hs)) * 0.25;
    }
    if (cloudsHere && (!isSky || clouds.a > 1.5)) {
        // Next to terrain (a spot the cloud pass skipped is in the mix), and for clouds in
        // front of blocks: the 4 nearest half-size values, weighted by closeness, using only
        // those meant for this kind of pixel (open sky, or terrain marked + 4). A sky pixel's
        // own spot is always one of them.
        vec2 hs = halfSize();
        vec2 p = texcoord * hs - 0.5, i0 = floor(p), f = p - i0;
        vec4 acc = vec4(0.0);
        float wsum = 0.0;
        for (int k = 0; k < 4; k++) {
            vec2 o = vec2(float(k - (k / 2) * 2), float(k / 2));
            vec4 c = texture2D(colortex2, (clamp(i0 + o, vec2(0.0), hs - 1.0) + 0.5) / hs);
            float w = (o.x > 0.5 ? f.x : 1.0 - f.x) * (o.y > 0.5 ? f.y : 1.0 - f.y) + 1e-4;
            if (isSky ? c.a <= 1.5 : (c.a > 3.5 && c.a < 5.5)) { acc += vec4(c.rgb, c.a - (isSky ? 0.0 : 4.0)) * w; wsum += w; }
        }
        clouds = wsum > 0.0 ? acc / wsum : vec4(0.0, 0.0, 0.0, 1.0);
    }
    #else
    if (cloudsHere) clouds = renderClouds(mat3(gbufferModelViewInverse) * viewDir, isSky ? 1e7 : length(vpos),
                                          cHash(gl_FragCoord.xy), lightCol, ambientCol, skyCol);
    #endif
    col = col * clouds.a + clouds.rgb;
    skyMask *= clouds.a;
  #endif
  #ifdef RAINBOWS
    if (isSky) col += rainbow(viewDir); // the rain it forms in is in front of the clouds
  #endif
#elif defined NETHER
    if (isSky) col = getSky(viewDir);
#elif defined END
    if (isSky) {
        skyMask = 1.0;
  #ifdef END_NEBULA
        vec4 es = endSky(viewDir);
        col = col * 0.25 * (1.0 - es.a) + es.rgb; // keep a little of the vanilla End sky
        skyMask = 1.0 - es.a;                     // the planet blocks god rays
  #endif
    }
#endif

#ifdef GLOW_LIGHT_PASS
    // Not sky: hand on the glow light marks (glowing spot / how light the block's colour is)
    if (!isSky) skyMask = abs(scene.a - 1.5) < 0.05 ? 1.5 : (scene.a >= 0.0 && scene.a <= 1.0 ? scene.a : 0.8);
#endif
    // The open sky is stored as 2 + mask (0..1.5 is left for the glow light marks on blocks):
    // god rays (composite8) and the lens flare read it back with clamp(a - 2, 0, 1)
    if (isSky) skyMask += 2.0;

#if defined AMBIENT_OCCLUSION && !defined HALF_RES_AO
    /* DRAWBUFFERS:04 */
    gl_FragData[0] = vec4(col, skyMask);
    gl_FragData[1] = vec4(aoRaw, 0.0, 0.0, 1.0);
#elif defined WATER_DEBUG
    /* DRAWBUFFERS:03 */
    gl_FragData[0] = vec4(col, skyMask);
    gl_FragData[1] = vec4(col, 1.0);
#else
    /* DRAWBUFFERS:0 */
    gl_FragData[0] = vec4(col, skyMask);
#endif
}
#endif
