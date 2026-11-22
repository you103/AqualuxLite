// Bloom: small blurred copies of the picture for final's glow, made with two tiny passes
// instead of Iris building a full mipmap chain of the screen every frame (several times
// cheaper). Each pixel is the average of a 4x4 block of the level above it:
//   composite8 (BLOOM_FIRST): 1/4 size from the picture  -> colortex1 (a 1/4-size buffer)
//   composite9:               1/16 size from the 1/4 copy -> colortex10 (a 1/16-size buffer;
//                             alpha: the open-sky mask again, smoother, for far god rays)
// The 1/4 copy's alpha is the open-sky mask averaged over 8x8 pixels (twice the block, so
// leaves and fences don't make the rays grainy): god rays march through it, so composite8
// also runs for god rays alone. composite9 also works out auto exposure and autofocus
// (colortex8), which saves the separate pass for them.
#define SCREEN_UV_PASS // (after TAA: full screen; the depth buffer is read at uv * RS)
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/buffers.glsl"
#if !defined BLOOM_FIRST && (defined AUTO_EXPOSURE || defined DEPTH_OF_FIELD)
  #define CAMERA_STATE
#include "/lib/common.glsl"
#endif

varying vec2 texcoord;

#ifdef VSH
void main() {
    texcoord = gl_MultiTexCoord0.xy;
    gl_Position = ftransform();
}
#endif

#ifdef FSH
#ifdef BLOOM_FIRST
uniform sampler2D colortex0;
  #define BLOOM_SOURCE colortex0
  #define SOURCE_SIZE vec2(viewWidth, viewHeight)
#else
uniform sampler2D colortex1;
  #define BLOOM_SOURCE colortex1
  #define SOURCE_SIZE quarterSize()
#endif
#ifdef CAMERA_STATE
#include "/lib/camerastate.glsl"
#endif

void main() {
    vec2 res = SOURCE_SIZE;
    // 4 bilinear reads, each right between 4 pixels of the source = the 4x4 block's average
    vec2 p = floor(gl_FragCoord.xy) * 4.0;
    vec4 sum = texture2D(BLOOM_SOURCE, (p + vec2(1.0, 1.0)) / res, -15.0)
             + texture2D(BLOOM_SOURCE, (p + vec2(3.0, 1.0)) / res, -15.0)
             + texture2D(BLOOM_SOURCE, (p + vec2(1.0, 3.0)) / res, -15.0)
             + texture2D(BLOOM_SOURCE, (p + vec2(3.0, 3.0)) / res, -15.0);
#ifdef BLOOM_FIRST
    // Open-sky mask: 16 bilinear reads covering the 8x8 pixels centred on this block
    float sky = 0.0;
    for (int y = 0; y < 4; y++) {
        for (int x = 0; x < 4; x++) {
            sky += clamp(texture2D(BLOOM_SOURCE, (p + vec2(float(x), float(y)) * 2.0 - 1.0) / res, -15.0).a - 2.0, 0.0, 1.0); // (sky: 2 + mask)
        }
    }
    /* DRAWBUFFERS:1 */
    gl_FragData[0] = vec4(sum.rgb * 0.25, sky / 16.0);
#elif defined CAMERA_STATE
    /* RENDERTARGETS: 10,8 */
    gl_FragData[0] = sum * 0.25; // (alpha: the open-sky mask, for far god rays)
    gl_FragData[1] = vec4(cameraState(), 0.0, 0.0, 1.0);
#else
    /* RENDERTARGETS: 10 */
    gl_FragData[0] = sum * 0.25; // (alpha: the open-sky mask, for far god rays)
#endif
}
#endif
