// Mist pass (composite, 1/4 size, overworld with Light Beams): sunbeams in the valley mist.
// Walks each view ray through the mist near you and checks the shadow map (and the cloud
// shadows) along the way, so trees, hills and buildings cast shafts of shadow through it. The
// mist is soft, so a quarter of the pixels is plenty; the fog pass after it adds the mist to
// the picture (and works out the mist further away itself).
// Output colortex12 (1/4 size, its own buffer so the fog's work can wait until final):
//   r = sunlit mist, g = mist lit by the sky, b = how much of what's behind shows through,
//   a = how far it walked (blocks), so the fog pass can match it to each full-size pixel.
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/atmosphere.glsl"
#include "/lib/buffers.glsl"
#include "/lib/mist.glsl"
#if defined VOLUMETRIC_CLOUDS && defined CLOUD_SHADOWS
#include "/lib/clouds.glsl"
#endif

varying vec2 texcoord;
varying float mistAmt;

// How far the beams are traced: the shadow map only reaches about this far
#define MIST_NEAR_RANGE (shadowDistance * 0.9)
#define MIST_STEPS 12

#ifdef VSH
void main() {
    texcoord = gl_MultiTexCoord0.xy * RS; // (Render Scale: the drawn part of the screen)
    mistAmt = mistAmount();
    gl_Position = ftransform();
}
#endif

#ifdef FSH
uniform sampler2D depthtex0;
uniform sampler2DShadow shadowtex1;
#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
#endif

// How much sunlight reaches this point in the air (player position): 1 = full sun
float sunReaching(vec3 playerPos) {
    vec3 sc = (shadowProjection * (shadowModelView * vec4(playerPos, 1.0))).xyz;
    float vis = 1.0;
    if (max(abs(sc.x), abs(sc.y)) < 0.98) {
        vec3 p = distortShadow(sc) * 0.5 + 0.5;
        vis = shadow2D(shadowtex1, vec3(p.xy, p.z - 0.04 * abs(shadowProjection[2][2]))).x; // (a third of a block off)
    }
#if defined VOLUMETRIC_CLOUDS && defined CLOUD_SHADOWS
    vis *= cloudShadow(playerPos + cameraPosition);
#endif
    return vis;
}

void main() {
    vec2 small = quarterSize();
    vec2 uv = (floor(gl_FragCoord.xy) + 0.5) / small;
    float depth = texture2D(depthtex0, uv).r;
    vec3 vpos = screenToView(uv, depth);
    bool isSky = depth >= 1.0;
#ifdef DISTANT_HORIZONS
    if (isSky) {
        float dhDepth = texture2D(dhDepthTex0, uv).r;
        if (dhDepth < 1.0) { vpos = screenToViewP(uv, dhDepth, dhProjectionInverse); isSky = false; }
    }
#endif
    float range = isSky ? MIST_NEAR_RANGE : min(length(vpos), MIST_NEAR_RANGE);
    vec4 result = vec4(0.0, 0.0, 1.0, range);
    if (mistAmt > 0.001 && isEyeInWater == 0) {
        vec3 dirW = mat3(gbufferModelViewInverse) * normalize(vpos);
        float dither = ign(gl_FragCoord.xy);
        // (Patches are ~50 blocks across: one look-up a third of the way along will do)
        float amt = mistAmt * mistPatch(cameraPosition.xz + dirW.xz * range * 0.35);
        float T = 1.0, sunlit = 0.0, skylit = 0.0;
        for (int i = 0; i < MIST_STEPS; i++) {
            // Steps closer together near you, where beams are big on screen: step i covers
            // range * (i/N)^2 .. range * ((i+1)/N)^2, sampled at a dithered point inside it
            float x = (float(i) + dither) / float(MIST_STEPS);
            float t = range * x * x;
            float dt = range * (2.0 * float(i) + 1.0) / float(MIST_STEPS * MIST_STEPS);
            vec3 p = dirW * t;
            float rho = mistDensity(p.y + cameraPosition.y, amt);
            if (rho * dt < 1e-5) continue;
            float vis = sunReaching(p);
            float a = T * (1.0 - exp(-rho * dt)); // the share of the light along the ray this step adds
            sunlit += a * vis;
            skylit += a * (0.35 + 0.65 * vis);    // (also darker under trees and in shadow)
            T *= exp(-rho * dt);
        }
        result = vec4(sunlit, skylit, T, range);
    }
    /* RENDERTARGETS: 12 */
    gl_FragData[0] = result;
}
#endif
