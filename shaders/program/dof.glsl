// Depth of field, the blur itself. Runs at half size (into colortex2, a half-size buffer) on
// the half-size copy from composite3, which is 4x cheaper and looks the same for something this blurry; composite6
// then brings it back to full size. All of it runs before final, so motion blur (in final)
// smears the already focus-blurred picture instead of the sharp one.
//
// Each pixel gathers taps on a spiral, and a tap only counts where its blur really reaches:
//  - sharp things (the block you look at, your hand) never smear into the blurry background
//    around them, so no glowing outlines;
//  - blurry things in front spread softly over sharp things behind (found via the composite4
//    tiles) instead of ending in a hard edge.
// Output: the blurred colour, and in alpha how much of it is blur from things in front.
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
uniform sampler2D colortex9; // 1/16-size tiles: biggest blur of anything in front of the focus
#include "/lib/dof.glsl"

#if DOF_QUALITY == 1
  #define DOF_TAPS 12        // taps over this pixel's own blur disc
  #define DOF_SPILL_TAPS 8   // taps over the ring beyond it (blur spreading in from further out)
#elif DOF_QUALITY == 2
  #define DOF_TAPS 20
  #define DOF_SPILL_TAPS 10
#else
  #define DOF_TAPS 32
  #define DOF_SPILL_TAPS 14
#endif

// Biggest blur of anything in front within reach of a (full-size) position: its tile and the 8 around it
float nearbyForegroundBlur(vec2 pos) {
    vec2 tiles = sixteenthSize();
    vec2 t = floor(pos / 16.0);
    float m = 0.0;
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 tile = clamp(t + vec2(float(x), float(y)), vec2(0.0), tiles - 1.0);
            m = max(m, texture2D(colortex9, (tile + 0.5) / tiles).r);
        }
    }
    return m;
}

// One tap at half-size position q (r, edge, radii in full-size pixels). Things in front count
// only where their own blur reaches this pixel (a blurry point spreads its light over its whole
// blur disc, hence the 1/radius^2 and the area this tap stands for). Things at the same
// distance or behind make up this pixel's own blur. No branches: it runs dozens of times.
void dofTap(vec2 q, vec2 lo, vec2 hi, float r, float edge, float area, float ownW, float frontLimit, float focus,
            inout vec3 back, inout float backW, inout vec3 front, inout float frontW, inout float cover) {
    vec4 s = texture2D(colortex5, clamp(q, lo, hi) / halfSize());
    float tapRadius = dofRadius(s.a, focus);
    float inFront = step(frontLimit, s.a);
    float wf = inFront * smoothstep(r - edge, r + edge, tapRadius) * smoothstep(0.25, 1.0, tapRadius)
             / max(tapRadius * tapRadius, 1.0);
    float wb = (1.0 - inFront) * ownW;
    front += s.rgb * wf;
    frontW += wf;
    cover += wf * area;
    back += s.rgb * wb;
    backW += wb;
}

void main() {
    vec2 hs = halfSize();
    vec2 lo = vec2(0.5), hi = hs - 0.5;               // stay inside the half-size picture
    vec2 h = floor(gl_FragCoord.xy) + 0.5;            // this pixel, in half-size pixels
    vec4 center = texture2D(colortex5, h / hs);
    float focus = dofFocus();
    float radius = dofRadius(center.a, focus);                    // this pixel's own blur
    float reach = max(radius, nearbyForegroundBlur(h * 2.0));     // how far blurry things in front may reach
    vec3 col = center.rgb;
    float cover = 0.0;                                            // how much of it they cover

    if (reach >= 0.5) {
        float frontLimit = center.a / 0.95;           // "in front" = more than 5% nearer
        vec3 back = center.rgb;  float backW = 1.0;   // this pixel's own blur
        vec3 front = vec3(0.0);  float frontW = 0.0;  // blurry things in front spreading over it
        vec2 dir = vec2(1.0, 0.0);
        const mat2 golden = mat2(-0.737369, 0.675490, -0.675490, -0.737369); // golden-angle spiral
        if (radius > 0.25) {
            float spacing = radius * sqrt(3.14159 / float(DOF_TAPS));
            float edge = max(spacing * 0.5, 0.5);
            float area = radius * radius / float(DOF_TAPS);
            float ownW = smoothstep(0.25, 1.0, radius);
            for (int i = 0; i < DOF_TAPS; i++) {
                dir = golden * dir;
                float r = radius * sqrt((float(i) + 0.5) / float(DOF_TAPS));
                dofTap(h + dir * r * 0.5, lo, hi, r, edge, area, ownW, frontLimit, focus, back, backW, front, frontW, cover);
            }
        }
        // The ring beyond it, where only clearly blurrier things in front can reach in from.
        // Skipped on smooth surfaces like the ground, where the own disc already covers it.
        float spill = smoothstep(0.0, 2.0, reach - radius * 1.25 - 1.0);
        if (spill > 0.0) {
            float ring = reach * reach - radius * radius;
            float spacing = sqrt(3.14159 * ring / float(DOF_SPILL_TAPS));
            float edge = max(spacing * 0.5, 0.5);
            float area = ring / float(DOF_SPILL_TAPS) * spill;
            for (int i = 0; i < DOF_SPILL_TAPS; i++) {
                dir = golden * dir;
                float r = sqrt(radius * radius + ring * (float(i) + 0.5) / float(DOF_SPILL_TAPS));
                dofTap(h + dir * r * 0.5, lo, hi, r, edge, area, 0.0, frontLimit, focus, back, backW, front, frontW, cover);
            }
        }
        cover = clamp(cover, 0.0, 1.0);
        col = mix(back / backW, front / max(frontW, 1e-6), cover);
    }

    /* DRAWBUFFERS:2 */
    gl_FragData[0] = vec4(col, cover);
}
#endif
