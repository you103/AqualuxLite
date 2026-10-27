// Untextured geometry: block outline, leashes, lightning, etc.
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/atmosphere.glsl"

varying vec2 lmcoord;
varying vec4 glcolor;
varying vec3 ambientCol;

#ifdef VSH
void main() {
    lmcoord = normalizeLightmap((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy);
    glcolor = gl_Color;
    vec3 lightCol;
    getLightColors(lightCol, ambientCol);
    gl_Position = ftransform();
#ifdef TAA
    taaJitter(gl_Position);
#endif
}
#endif

#ifdef FSH
void main() {
    vec3 light = ambientCol * max(lmcoord.y, 0.3) * 2.0 + vec3(1.0, 0.62, 0.32) * lmcoord.x;
#ifdef WATER_SCREEN_EFFECTS
    // Block outlines etc. drawn over water fade out its mask (see textured.glsl)
    /* DRAWBUFFERS:06 */
    gl_FragData[0] = vec4(toLinear(glcolor.rgb) * light, glcolor.a);
    gl_FragData[1] = vec4(0.0, 0.0, 0.0, glcolor.a);
#else
    /* DRAWBUFFERS:0 */
    gl_FragData[0] = vec4(toLinear(glcolor.rgb) * light, glcolor.a);
#endif
}
#endif
