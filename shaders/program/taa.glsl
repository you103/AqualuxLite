// Temporal anti-aliasing (composite7, after the fog pass and depth of field, before bloom).
// The scene is drawn shifted by a different sub-pixel amount every frame (lib/common.glsl,
// taaJitter). This pass finds where each pixel was last frame, reads the blended history there
// and mixes in a little of the new frame, so edges and fine texture detail (64x+ packs, grass,
// gravel) settle into a smooth, stable picture instead of shimmering. To keep moving things
// from leaving trails, the history is first pulled into the range of colours around the pixel
// in the new frame.
#define SCREEN_UV_PASS // (texcoord: the full screen; this frame is read at texcoord * RS)
#define TAA_PASS
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"

varying vec2 texcoord;

#ifdef VSH
void main() {
    gl_Position = ftransform();
    texcoord = gl_MultiTexCoord0.xy;
}
#endif

#ifdef FSH
uniform sampler2D colortex0;  // this frame (alpha: marks for later passes, passed on as is)
uniform sampler2D colortex13; // the anti-aliased picture so far (full size, kept between frames;
                              // the passes after this one read the picture from it)
uniform sampler2D depthtex0;
uniform mat4 gbufferPreviousModelView;
uniform mat4 gbufferPreviousProjection;
uniform vec3 previousCameraPosition;
#ifdef DISTANT_HORIZONS
uniform sampler2D dhDepthTex0;
uniform mat4 dhPreviousProjection;
#endif

// Colours are compared and blended squashed (c / (1 + brightness)): a single very bright
// pixel (the sun glinting off water) then can't dominate its neighbours or the history
vec3 squash(vec3 c)   { return c / (1.0 + luma(c)); }
vec3 unsquash(vec3 c) { return c / max(1.0 - luma(c), 1e-3); }
// YCoCg: brightness and two colour axes, where a box around the neighbours fits snugly
vec3 toYCoCg(vec3 c)   { return vec3(dot(c, vec3(0.25, 0.5, 0.25)), dot(c, vec3(0.5, 0.0, -0.5)), dot(c, vec3(-0.25, 0.5, -0.25))); }
vec3 fromYCoCg(vec3 c) { return vec3(c.x + c.y - c.z, c.x + c.z, c.x - c.y - c.z); }

// (-15 LOD bias: colortex0 has mipmaps, and the GPU must not pick a small one)
vec3 tap(vec2 uv) { return toYCoCg(squash(max(texture2D(colortex0, uv, -15.0).rgb, 0.0))); }

// Where this pixel was on screen last frame
vec2 previousUV(vec2 uv, float depth) {
    if (depth < 0.56) return uv; // the hand moves with the camera
    vec3 vp;
#ifdef DISTANT_HORIZONS
    bool lod = false;
    if (depth >= 1.0) {
        float dd = texture2D(dhDepthTex0, uv * RS).r;
        if (dd < 1.0) { vp = screenToViewP(uv, dd, dhProjectionInverse); lod = true; }
    }
    if (depth >= 1.0 && !lod) {
#else
    if (depth >= 1.0) {
#endif
        // Sky: only the camera's turning moves it
        vec3 v = screenToView(uv, 1.0);
        vec4 pc = gbufferPreviousProjection * vec4(mat3(gbufferPreviousModelView) * (mat3(gbufferModelViewInverse) * v), 1.0);
        return pc.xy / pc.w * 0.5 + 0.5;
    }
#ifndef DISTANT_HORIZONS
    vp = screenToView(uv, depth);
#else
    if (!lod) vp = screenToView(uv, depth);
#endif
    vec3 world = (gbufferModelViewInverse * vec4(vp, 1.0)).xyz + cameraPosition - previousCameraPosition;
    vec4 pc = gbufferPreviousProjection * (gbufferPreviousModelView * vec4(world, 1.0));
#ifdef DISTANT_HORIZONS
    if (lod) pc = dhPreviousProjection * (gbufferPreviousModelView * vec4(world, 1.0));
#endif
    return pc.xy / pc.w * 0.5 + 0.5;
}

// Sharp (Catmull-Rom) read of the history: plain bilinear reads would blur it a bit more
// every frame. 5 bilinear taps, the 4 tiny corner weights dropped.
vec3 historyAt(vec2 uv) {
    vec2 res = vec2(viewWidth, viewHeight);
    vec2 p = uv * res - 0.5, f = fract(p), c = floor(p) + 0.5;
    vec2 w0 = f * (-0.5 + f * (1.0 - 0.5 * f));
    vec2 w1 = 1.0 + f * f * (-2.5 + 1.5 * f);
    vec2 w2 = f * (0.5 + f * (2.0 - 1.5 * f));
    vec2 w3 = f * f * (-0.5 + 0.5 * f);
    vec2 w12 = w1 + w2;
    vec2 t0 = (c - 1.0) / res, t3 = (c + 2.0) / res, t12 = (c + w2 / w12) / res;
    vec3 col = texture2D(colortex13, vec2(t12.x, t0.y)).rgb * (w12.x * w0.y)
             + texture2D(colortex13, vec2(t0.x, t12.y)).rgb * (w0.x * w12.y)
             + texture2D(colortex13, t12).rgb * (w12.x * w12.y)
             + texture2D(colortex13, vec2(t3.x, t12.y)).rgb * (w3.x * w12.y)
             + texture2D(colortex13, vec2(t12.x, t3.y)).rgb * (w12.x * w3.y);
    float wsum = w12.x * w0.y + w0.x * w12.y + w12.x * w12.y + w3.x * w12.y + w12.x * w3.y;
    return max(col / wsum, 0.0);
}

void main() {
    vec2 px = 1.0 / vec2(viewWidth, viewHeight);
    // Where this pixel is in this frame's picture: with Render Scale, a spot of the smaller
    // drawn picture, moved by this frame's jitter so the point read is the same every frame
    // (the blending of the jittered frames then brings back the detail between its pixels)
    vec2 suv = texcoord * RS;
#ifdef RENDER_SCALED
    suv += taaOffset() * px;
    // The passes before this one cover the drawn part's whole pixels only (its last, partial
    // row and column hold nothing new): stay half a pixel inside them
    vec2 drawnMax = (floor(vec2(viewWidth, viewHeight) * RS) - 0.5) * px;
    suv = min(suv, drawnMax);
#else
    vec2 drawnMax = vec2(1.0);
#endif
    vec4 cur = texture2D(colortex0, suv, -15.0);
    vec3 c0 = toYCoCg(squash(max(cur.rgb, 0.0)));

    // Colour range of the pixel and its 4 direct neighbours: a box (min/max) tightened by the
    // spread. (The 4 diagonal ones were read too: they changed the box very little, and each
    // read of the full-size picture costs ~0.06 ms at 1440p.)
    vec3 mn = c0, mx = c0, m1 = c0, m2 = c0 * c0;
    for (int k = 0; k < 4; k++) {
        vec2 o = k < 2 ? vec2(float(k) * 2.0 - 1.0, 0.0) : vec2(0.0, float(k) * 2.0 - 5.0);
        vec3 s = tap(min(suv + o * px, drawnMax));
        mn = min(mn, s); mx = max(mx, s);
        m1 += s; m2 += s * s;
    }
    m1 /= 5.0;
    vec3 sd = sqrt(max(m2 / 5.0 - m1 * m1, 0.0));
    mn = max(mn, m1 - 1.25 * sd);
    mx = min(mx, m1 + 1.25 * sd);

    float depth = texture2D(depthtex0, suv).r;
    vec2 prev = previousUV(texcoord, depth);
    vec3 result = c0;
    if (all(greaterThan(prev, vec2(0.0))) && all(lessThan(prev, vec2(1.0)))) {
        vec3 h = toYCoCg(squash(historyAt(prev)));
        // Pull the history toward the box centre until it fits (clipping keeps its colour
        // more true than clamping each axis)
        vec3 centre = 0.5 * (mn + mx), ext = max(0.5 * (mx - mn), 1e-4);
        vec3 d = h - centre;
        vec3 r = abs(d / ext);
        float k = max(r.x, max(r.y, r.z));
        if (k > 1.0) h = centre + d / k;
        // New frame's share: small when still (smoothest), larger when moving fast (sharper,
        // less smearing)
        float speed = length((texcoord - prev) * vec2(viewWidth, viewHeight));
        float a = mix(0.08, 0.2, smoothstep(0.5, 12.0, speed));
#ifdef RENDER_SCALED
        a *= 0.5 + 0.5 * RS; // (fewer real pixels per screen pixel: each frame adds less, more are averaged)
#endif
        result = mix(h, c0, a);
    }
    vec3 outCol = unsquash(fromYCoCg(result));
    outCol = clamp(outCol, 0.0, 65000.0); // (never pass on NaN or infinity: the history keeps them)

    /* RENDERTARGETS: 13 */
    gl_FragData[0] = vec4(outCol, cur.a);
}
#endif
