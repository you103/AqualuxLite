// Shadow map. Water is flagged (alpha 0) in shadowcolor0 so lit surfaces can
// detect light that passed through water and add absorption + caustics.
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/waving.glsl"

varying vec2 texcoord;
varying vec4 glcolor;
varying float isWater;

#ifdef VSH
attribute vec4 mc_Entity;
attribute vec4 at_midBlock;

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    glcolor  = gl_Color;
    isWater  = abs(mc_Entity.x - 10001.0) < 0.5 ? 1.0 : 0.0;
#if defined WAVING_PLANTS || defined WAVING_LEAVES
    // Sway in the shadow map too, so shadows move with the foliage
    vec4 shadowView = gl_ModelViewMatrix * gl_Vertex;
    vec3 pp = (shadowModelViewInverse * shadowView).xyz;
    pp += getWaving(mc_Entity.x, pp + cameraPosition, at_midBlock.xyz);
    vec4 pos = gl_ProjectionMatrix * (shadowModelView * vec4(pp, 1.0));
#else
    vec4 pos = ftransform();
#endif
    pos.xyz  = distortShadow(pos.xyz);
    gl_Position = pos;
}
#endif

#ifdef FSH
uniform sampler2D gtexture;

/* DRAWBUFFERS:0 */ // (shadowcolor1 belongs to the cloud shadow map, shadowcomp)
void main() {
#ifdef SOLID_PASS
    // Solid blocks: no texture lookup and no discard, so the GPU can skip hidden surfaces
    gl_FragData[0] = vec4(1.0);
#else
    if (isWater > 0.5) {
        // Flag water (alpha 0) and pack its light-space depth into rg
        float d = gl_FragCoord.z * 255.0;
        gl_FragData[0] = vec4(floor(d) / 255.0, fract(d), 0.0, 0.0);
        return;
    }
    vec4 c = texture2D(gtexture, texcoord) * glcolor;
    if (c.a < 0.1) discard;
    // Only see-through blocks (stained glass, ice...) store a tint; solid blocks store
    // white so a misdetected "translucent occluder" can never stamp a texture on the light
    vec3 tint = c.a < 0.98 ? mix(vec3(1.0), toLinear(c.rgb), c.a) : vec3(1.0);
    gl_FragData[0] = vec4(tint, 1.0);
#endif
}
#endif
