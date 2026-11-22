// Depth of field, back to full size: upscales the half-size blur from composite5, only mixing
// in half-size pixels at about the same distance as this one (so blur never bleeds across the
// edge of a sharp object or your hand), and puts the full-size detail back wherever things are
// in focus.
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
uniform sampler2D colortex5; // half-size picture, alpha = 1/distance (composite3)
uniform sampler2D colortex2; // half-size blur, alpha = how much is blur from things in front (composite5)
#include "/lib/dof.glsl"

void main() {
    vec2 hs = halfSize();
    vec4 sharp = texture2D(colortex0, texcoord, -15.0); // (-15: colortex0 may have stale bloom mipmaps)
    float invz = dofInvDist(texture2D(depthtex0, texcoord).r);
    float blurry = smoothstep(0.5, 1.5, dofRadius(invz, dofFocus())); // 0 = in focus

    // The 4 nearest half-size pixels
    vec2 q = gl_FragCoord.xy * 0.5 - 0.5;
    vec2 base = floor(q), f = q - base;
    vec2 maxTexel = hs - 1.0;
    vec3 blurAll = vec3(0.0);                          // plain bilinear upscale
    vec3 blurSame = vec3(0.0), smallSame = vec3(0.0);  // only from pixels at about this distance
    float coverSame = 0.0, wSame = 0.0;
    for (int i = 0; i < 4; i++) {
        vec2 o = vec2(mod(float(i), 2.0), floor(float(i) * 0.5));
        vec2 uv = (clamp(base + o, vec2(0.0), maxTexel) + 0.5) / hs;
        vec4 small = texture2D(colortex5, uv);
        vec4 blur = texture2D(colortex2, uv);
        vec2 b = mix(1.0 - f, f, o);
        float w = b.x * b.y;
        float same = w * clamp(1.0 - abs(small.a - invz) / (invz * 0.1), 0.0, 1.0); // within ~10%
        blurAll += blur.rgb * w;
        blurSame += blur.rgb * same;
        smallSame += small.rgb * same;
        coverSame += blur.a * same;
        wSame += same;
    }
    // Where this pixel is in focus, the blur pass left its colour alone (apart from blurry
    // things in front covering it), so add back the detail the half-size copy lost
    vec3 col = blurSame / max(wSame, 1e-5)
             + (sharp.rgb - smallSame / max(wSame, 1e-5)) * (1.0 - coverSame / max(wSame, 1e-5)) * (1.0 - blurry);
    // No half-size pixel at this distance (thin things): plain upscale, or sharp if in focus
    col = mix(mix(sharp.rgb, blurAll, blurry), col, smoothstep(0.0, 0.3, wSame));

    /* DRAWBUFFERS:0 */
    gl_FragData[0] = vec4(col, sharp.a); // alpha (open-sky mask) is kept for the lens flare
}
#endif
