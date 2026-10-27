// Sky geometry. The actual sky gradient is computed per-pixel in deferred;
// here we only keep stars (skybasic) and the sun/moon/custom sky textures (skytextured).
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"

varying vec2 texcoord;
varying vec4 glcolor;

#ifdef VSH
void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    glcolor  = gl_Color;
    gl_Position = ftransform();
#ifdef TAA
    taaJitter(gl_Position);
#endif
}
#endif

#ifdef FSH
uniform sampler2D gtexture;

void main() {
#ifdef SKY_BASIC
    vec4 outCol = vec4(0.0, 0.0, 0.0, 1.0);
  #if defined MC_RENDER_STAGE_STARS && !(defined NIGHT_SKY && defined OVERWORLD)
    if (renderStage == MC_RENDER_STAGE_STARS) outCol = vec4(glcolor.rgb * glcolor.a * 1.2, glcolor.a);
  #endif
#else
  #if defined OVERWORLD && defined ROUND_SUN_MOON && defined MC_RENDER_STAGE_SUN
    // The shader draws its own round sun and moon (deferred.glsl)
    if (renderStage == MC_RENDER_STAGE_SUN || renderStage == MC_RENDER_STAGE_MOON) discard;
  #endif
    vec4 tex = texture2D(gtexture, texcoord) * glcolor;
  #if defined END
    vec4 outCol = vec4(toLinear(tex.rgb) * 0.5, tex.a);
  #else
    float boost = 1.5;
    #ifdef MC_RENDER_STAGE_SUN
    if (renderStage == MC_RENDER_STAGE_SUN) boost = 6.0;
    #endif
    vec4 outCol = vec4(toLinear(tex.rgb) * boost, tex.a);
  #endif
#endif
    /* DRAWBUFFERS:0 */
    gl_FragData[0] = outCol;
}
#endif
