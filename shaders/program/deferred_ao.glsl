// Applies ambient occlusion with an edge-aware blur (removes the grain from the few
// AO samples without smearing shadow across object edges). Only runs with AO on. (With the
// water debug view on, it also stores the scene copy, colortex3, that view shows.)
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
uniform sampler2D colortex0;
uniform sampler2D colortex4;
uniform sampler2D depthtex0;

void main() {
    vec4 scene = texture2D(colortex0, texcoord);
#ifdef AMBIENT_OCCLUSION
    float depth = texture2D(depthtex0, texcoord).r;
    if (depth < 1.0) {
        float dC = linearizeDepth(depth);
        vec2 px = 2.0 / vec2(viewWidth, viewHeight);
        float sum = 0.0, wsum = 0.0;
        for (int y = -1; y <= 1; y++) {
            for (int x = -1; x <= 1; x++) {
                vec2 uv = texcoord + vec2(float(x), float(y)) * px;
                float d = linearizeDepth(texture2D(depthtex0, uv).r);
                float w = exp(-abs(d - dC) / max(dC * 0.03, 0.05));   // ignore samples across depth edges
                sum  += texture2D(colortex4, uv).r * w;
                wsum += w;
            }
        }
        scene.rgb *= mix(1.0, sum / wsum, AO_STRENGTH);
    }
#endif
#if defined WATER_DEBUG
    /* DRAWBUFFERS:03 */
    gl_FragData[0] = scene;
    gl_FragData[1] = vec4(scene.rgb, 1.0);
#else
    /* DRAWBUFFERS:0 */
    gl_FragData[0] = scene;
#endif
}
#endif
