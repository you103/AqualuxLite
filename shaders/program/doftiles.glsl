// Depth of field, tiles: for every 16x16-pixel tile, the biggest blur of anything NEARER than
// the focus. The blur pass looks this up so out-of-focus things in front spread softly over
// the sharp things behind them, the way a real lens does, instead of ending in a hard edge.
// Reads the half-size copy from composite3. Output: colortex9 (a 1/16-size buffer).
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/buffers.glsl"

varying vec2 texcoord;

#ifdef VSH
void main() {
    texcoord = gl_MultiTexCoord0.xy * RS; // (Render Scale: the drawn part of the screen)
    gl_Position = ftransform();
}
#endif

#ifdef FSH
uniform sampler2D colortex5; // half-size picture, alpha = 1/distance (composite3)
#include "/lib/dof.glsl"

void main() {
    vec2 hs = halfSize();
    float focus = dofFocus();
    float nearest = 0.0;
    // 16 of the tile's 8x8 half-size pixels, staggered row to row so thin posts aren't skipped
    vec2 base = floor(gl_FragCoord.xy) * 8.0;
    for (int y = 0; y < 4; y++) {
        for (int x = 0; x < 4; x++) {
            vec2 p = base + vec2(float(x) * 2.0 + mod(float(y), 2.0), float(y) * 2.0) + 0.5;
            float invz = texture2D(colortex5, p / hs).a;
            if (invz > 1.0 / focus) nearest = max(nearest, dofRadius(invz, focus)); // (0 for the hand)
        }
    }
    /* DRAWBUFFERS:9 */
    gl_FragData[0] = vec4(nearest, 0.0, 0.0, 1.0);
}
#endif
