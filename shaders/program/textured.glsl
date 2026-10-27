// Cheap unshadowed programs: particles, clouds, rain, emissives, block-breaking overlay.
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/atmosphere.glsl"

varying vec2 texcoord;
varying vec2 lmcoord;
varying vec4 glcolor;
varying vec3 lightCol;
varying vec3 ambientCol;
#ifdef CLOUDS
varying vec3 viewPos;
#endif
#if defined CLOUDS && defined OVERWORLD
#include "/lib/fog.glsl"
#endif

#ifdef VSH
void main() {
#ifdef CLOUDS
    viewPos = (gl_ModelViewMatrix * gl_Vertex).xyz;
#endif
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord  = normalizeLightmap((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy);
    glcolor  = gl_Color;
    getLightColors(lightCol, ambientCol);
    gl_Position = ftransform();
#ifdef TAA
    taaJitter(gl_Position);
#endif
}
#endif

#ifdef FSH
uniform sampler2D gtexture;
#if defined CLOUDS && defined DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
#endif

void main() {
#if defined CLOUDS && defined DISTANT_HORIZONS
    // Vanilla clouds don't know about Distant Horizons terrain (it has its own depth buffer),
    // so they'd draw over faraway buildings and mountains: hide them where it's nearer
    {
        vec2 suv = gl_FragCoord.xy / vec2(viewWidth, viewHeight);
        float dh = texture2D(dhDepthTex0, suv).r;
        if (dh < 1.0 && length(screenToViewP(suv, dh, dhProjectionInverse)) < length(viewPos)) discard;
    }
#endif
    vec4 albedo = texture2D(gtexture, texcoord) * glcolor;
#if defined DAMAGE
    // Multiplicative crack overlay: pass through untouched
    vec4 outCol = albedo;
#else
    if (albedo.a < 0.01) discard;
    vec3 alb = toLinear(albedo.rgb);
#if defined EMISSIVE
    vec4 outCol = vec4(alb * 2.0, albedo.a);
#elif defined CLOUDS
    vec4 outCol = vec4(alb * (lightCol * 0.45 + ambientCol * 1.4), albedo.a);
  #ifdef OVERWORLD
    // Faraway clouds fade into the haze here rather than in the fog pass (they keep the open
    // sky's mark in alpha, see shaders.properties, so the fog pass leaves them alone): fading
    // them before anti-aliasing keeps thin dark outlines off their edges
    {
        float dist = length(viewPos);
    #ifdef DISTANT_HORIZONS
        float fogEnd = max(float(dhRenderDistance), far), hazeK = 0.001;
    #else
        float fogEnd = far, hazeK = 0.0022;
    #endif
        outCol.rgb = atmosphericDepth(outCol.rgb, viewPos / dist, mat3(gbufferModelViewInverse) * viewPos, dist,
                                      float(eyeBrightnessSmooth.y) / 240.0, hazeK, fogEnd);
    }
  #endif
#elif defined WEATHER
    // Rain: thin, faint streaks of water, lit by the sky and by nearby torches and lamps (rain
    // glows around lights at night). Snow is solid white flakes, so it stays more opaque.
    vec3 light = ambientCol * (0.5 + 1.3 * ambientReach(lmcoord.y)) + lightCol * 0.25 * lmcoord.y
               + vec3(1.0, 0.62, 0.32) * BLOCK_LIGHT_BRIGHTNESS * (pow(lmcoord.x, 3.0) * 2.2);
    vec3 drop = mix(vec3(luma(alb)), alb, mix(0.4, 1.0, inSnowy)); // rain: nearly colourless
    vec4 outCol = vec4(drop * light * 1.15, albedo.a * mix(0.38, 0.85, inSnowy));
#else
    vec3 light = ambientCol * ambientReach(lmcoord.y) + lightCol * 0.5 * pow(lmcoord.y, 4.0)
               + vec3(1.0, 0.62, 0.32) * BLOCK_LIGHT_BRIGHTNESS * (pow(lmcoord.x, 4.0) * 1.8 + lmcoord.x * 0.08)
               + vec3(0.006 * MIN_LIGHT + nightVision * 0.4);
    vec4 outCol = vec4(alb * light, albedo.a);
#endif
#endif
#if defined WATER_SCREEN_EFFECTS && !defined DAMAGE
    // Rain, particles, etc. drawn over water fade out its mask (blended by alpha, see
    // shaders.properties), so composite's water doesn't paint over them
    /* DRAWBUFFERS:06 */
    gl_FragData[0] = outCol;
    gl_FragData[1] = vec4(0.0, 0.0, 0.0, outCol.a);
#else
    /* DRAWBUFFERS:0 */
    gl_FragData[0] = outCol;
#endif
}
#endif
