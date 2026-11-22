// Depth of field, half-size copy: each pixel is the average of a 2x2 block of the picture,
// with 1/distance in alpha, for the blur pass to read (one cheap read per tap, and already
// smoothed, so the blur doesn't shimmer). Where a block straddles an edge it keeps the FARTHER
// thing and only its colours, so sharp things in front (grass, fences, your hand) never leak
// into the blurry background behind them. Output: colortex5 (a half-size buffer).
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
uniform sampler2D depthtex0;
#include "/lib/dof.glsl"

void main() {
    vec2 res = vec2(viewWidth, viewHeight);
    vec2 p = floor(gl_FragCoord.xy) * 2.0 + 0.5; // the block's lower-left pixel centre
    vec2 o = vec2(1.0, 0.0);
    // (-15 LOD bias: colortex0 may have stale mipmaps from bloom; always read full size)
    vec3 c0 = texture2D(colortex0, p / res, -15.0).rgb,          c1 = texture2D(colortex0, (p + o.xy) / res, -15.0).rgb;
    vec3 c2 = texture2D(colortex0, (p + o.yx) / res, -15.0).rgb, c3 = texture2D(colortex0, (p + o.xx) / res, -15.0).rgb;
    float z0 = dofInvDist(texture2D(depthtex0, p / res).r),          z1 = dofInvDist(texture2D(depthtex0, (p + o.xy) / res).r);
    float z2 = dofInvDist(texture2D(depthtex0, (p + o.yx) / res).r), z3 = dofInvDist(texture2D(depthtex0, (p + o.xx) / res).r);
    float farthest = min(min(z0, z1), min(z2, z3));
    float limit = farthest * 1.05; // within 5% of the farthest pixel's distance
    vec4 w = step(vec4(z0, z1, z2, z3), vec4(limit));
    vec3 col = (c0 * w.x + c1 * w.y + c2 * w.z + c3 * w.w) / (w.x + w.y + w.z + w.w);
    /* DRAWBUFFERS:5 */
    gl_FragData[0] = vec4(col, farthest);
}
#endif
