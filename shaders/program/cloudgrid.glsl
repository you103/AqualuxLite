// Block map for the fluffy blocky clouds (Cloud Style: Blocky), worked out once per frame
// (prepare, before the world is drawn). Each pixel is one cloud block of the grid around you
// (CLOUD_GRID x CLOUD_GRID blocks): how much cloud each layer's block holds (blockyMass):
// colortex14 rgba = layers 1-4, colortex15 r = layer 5. The cloud pass then reads it with one texture lookup per step
// instead of working out the noise of the blocks around every step of every ray.
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/clouds.glsl"

#ifdef VSH
void main() {
    gl_Position = ftransform();
}
#endif

#ifdef FSH
void main() {
#if CLOUD_STYLE == 1
    vec2 texel = floor(gl_FragCoord.xy);
    float m[5];
    for (int i = 0; i < 5; i++) {
        m[i] = 0.0;
        if (i < CLOUD_LAYERS) { vec4 L = cloudLayerN(i); m[i] = blockyMass(cloudGridOrigin(L) + texel, L); }
    }
    /* RENDERTARGETS: 14,15 */
    gl_FragData[0] = vec4(m[0], m[1], m[2], m[3]);
    gl_FragData[1] = vec4(m[4], 0.0, 0.0, 1.0);
#else
    /* RENDERTARGETS: 14,15 */
    gl_FragData[0] = vec4(0.0);
    gl_FragData[1] = vec4(0.0);
#endif
}
#endif
