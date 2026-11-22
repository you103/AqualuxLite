// Half-size work for the sky pass (deferred1), which upscales it. Clouds and ambient occlusion
// are soft, so half size looks the same for about a quarter of the cost, and keeping the cloud
// code out of the full-size sky pass makes that pass far faster on Apple GPUs.
// colortex2 (half size): volumetric clouds. rgb = cloud light, a = how much of what's behind
//   shows through, for the open sky. Where terrain covers all 4 pixels underneath: the clouds in
//   front of it with a + 4.0 (only where the line of sight reaches the clouds' height band: far
//   mountains, flying); everywhere else the work is skipped and the spot marked (CLOUDS_SKIPPED).
// colortex5 (half size): ambient occlusion. r = AO, g = distance (for edge-aware upscaling).
#define FRAME_COUNTER // (the AO pattern turns every frame)
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/atmosphere.glsl"
#include "/lib/buffers.glsl"
#ifdef VOLUMETRIC_CLOUDS
  #ifdef FSH
    #define CLOUD_GRID_TEX // (fluffy blocky clouds: read the block map, program/cloudgrid.glsl)
  #endif
#include "/lib/clouds.glsl"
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
uniform sampler2D depthtex0;
#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
#endif
#ifdef AMBIENT_OCCLUSION
  #ifdef TAA
    // TAA blends many frames together, and the sample pattern turns every frame (aoDither),
    // so each frame needs only a few: AO Quality's count gives the same smoothness as twice
    // as many fixed samples. Each sample is a scattered depth read, ~0.06 ms at 1440p.
    #define AO_SAMPLE_COUNT AO_SAMPLES
  #else
    #define AO_SAMPLE_COUNT (AO_SAMPLES * 2) // (a quarter of the pixels: twice the samples)
  #endif
#include "/lib/ao.glsl"
#endif

float aoDither() {
#ifdef TAA
    return ign(gl_FragCoord.xy + 5.588238 * float(frameCounter - (frameCounter / 64) * 64));
#else
    return ign(gl_FragCoord.xy);
#endif
}

// 1 if this full-size pixel shows open sky (no blocks, no Distant Horizons terrain)
float openSky(vec2 pixel) {
    vec2 uv = pixel / vec2(viewWidth, viewHeight);
    float sky = step(1.0, texture2D(depthtex0, uv).r);
#ifdef DISTANT_HORIZONS
    sky *= step(1.0, texture2D(dhDepthTex0, uv).r);
#endif
    return sky;
}

void main() {
    vec2 base = floor(gl_FragCoord.xy) * 2.0 + 0.5; // the 4 full-size pixels under this one
#ifdef VOLUMETRIC_CLOUDS
    float sky = openSky(base) + openSky(base + vec2(1.0, 0.0)) + openSky(base + vec2(0.0, 1.0)) + openSky(base + 1.0);
    vec4 clouds = vec4(0.0, 0.0, 0.0, CLOUDS_SKIPPED);
    if (sky < 0.5) {
        // Covered by terrain: clouds in front of it, if the line of sight reaches them
        vec2 uv = base / vec2(viewWidth, viewHeight);
        float d = texture2D(depthtex0, uv).r;
        vec3 vpos = screenToView(uv, min(d, 1.0));
  #ifdef DISTANT_HORIZONS
        if (d >= 1.0) vpos = screenToViewP(uv, texture2D(dhDepthTex0, uv).r, dhProjectionInverse);
  #endif
        vec2 band = cloudHeightBand();
        vec3 dirW = mat3(gbufferModelViewInverse) * vpos;
        float y0 = cameraPosition.y, y1 = y0 + dirW.y;
        if (max(y0, y1) > band.x - 1.0 && min(y0, y1) < band.y + 1.0) {
            clouds = renderClouds(normalize(dirW), length(vpos), ign(gl_FragCoord.xy), lightCol, ambientCol, getSky(normalize(vpos)));
            clouds.a += 4.0;
        }
    } else {
        vec3 viewDir = normalize(screenToView(texcoord, 1.0));
        // (Interleaved-gradient dither: finer, more even grain than random noise once upscaled)
        clouds = renderClouds(mat3(gbufferModelViewInverse) * viewDir, 1e7, ign(gl_FragCoord.xy),
                              lightCol, ambientCol, getSky(viewDir));
    }
#endif
#ifdef AMBIENT_OCCLUSION
    vec4 ao = vec4(1.0, 1e4, 0.0, 1.0);
    {
        vec2 px = 1.0 / vec2(viewWidth, viewHeight);
        vec2 uv = base * px;
        float d = texture2D(depthtex0, uv).r;
        if (d < 1.0) {
            vec3 vpos = screenToView(uv, d);
            if (-vpos.z < 64.0) {
                // The surface's direction from this pixel's neighbours (on each side the one at
                // the closer depth, so the edge of a block doesn't bend it)
                vec2 ox = vec2(px.x, 0.0), oy = vec2(0.0, px.y);
                vec3 pr = screenToView(uv + ox, texture2D(depthtex0, uv + ox).r);
                vec3 pl = screenToView(uv - ox, texture2D(depthtex0, uv - ox).r);
                vec3 pu = screenToView(uv + oy, texture2D(depthtex0, uv + oy).r);
                vec3 pd = screenToView(uv - oy, texture2D(depthtex0, uv - oy).r);
                vec3 dx = abs(pr.z - vpos.z) < abs(vpos.z - pl.z) ? pr - vpos : vpos - pl;
                vec3 dy = abs(pu.z - vpos.z) < abs(vpos.z - pd.z) ? pu - vpos : vpos - pd;
                vec3 n = normalize(cross(dx, dy));
                if (dot(n, vpos) > 0.0) n = -n; // (facing the camera)
                ao.r = mix(1.0, ambientOcclusion(vpos, n, aoDither()), 1.0 - smoothstep(32.0, 64.0, -vpos.z));
            }
            ao.g = -vpos.z;
        }
    }
#endif
#if defined VOLUMETRIC_CLOUDS && defined AMBIENT_OCCLUSION
    /* DRAWBUFFERS:25 */
    gl_FragData[0] = clouds;
    gl_FragData[1] = ao;
#elif defined VOLUMETRIC_CLOUDS
    /* DRAWBUFFERS:2 */
    gl_FragData[0] = clouds;
#elif defined AMBIENT_OCCLUSION
    /* DRAWBUFFERS:5 */
    gl_FragData[0] = ao;
#endif
}
#endif
