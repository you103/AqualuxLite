// Cloud shadow map (shadowcomp: runs right after the shadow pass, before the world is drawn).
// Works out, once per frame, how much cloud is above every spot within CLOUD_MAP_EXTENT blocks,
// so blocks, water and mobs look their cloud shadow up with a single texture read instead of
// each pixel evaluating the cloud noise itself. Laid out in the sun's view: every point on one
// ray of sunlight shares the same clouds. r = lower layer's cover, g = upper layer's.
// Only the lower-left CLOUD_MAP_RES pixels are used, whatever the shadow map's resolution
// (soft cloud shadows don't need more, and a bigger shadow map shouldn't make this slower).
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/atmosphere.glsl"
#include "/lib/clouds.glsl"

varying vec2 texcoord;

#ifdef VSH
void main() {
    texcoord = gl_MultiTexCoord0.xy;
    gl_Position = ftransform();
}
#endif

#ifdef FSH
void main() {
    vec2 cover = vec2(0.0);
    if (max(gl_FragCoord.x, gl_FragCoord.y) < CLOUD_MAP_RES) {
        vec2 sunView = (gl_FragCoord.xy / CLOUD_MAP_RES * 2.0 - 1.0) * CLOUD_MAP_EXTENT;      // blocks, in the sun's view
        vec3 onRay = (shadowModelViewInverse * vec4(sunView, 0.0, 1.0)).xyz + cameraPosition; // a point on that ray
        cover = cloudCoverOnRay(onRay, cloudLightDir());
    }
    /* DRAWBUFFERS:1 */
    gl_FragData[0] = vec4(cover, 0.0, 1.0);
}
#endif
