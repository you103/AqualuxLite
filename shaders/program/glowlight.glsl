// Glow light: glowing ores, amethyst, sculk, lit redstone... softly light the blocks around
// them in their own colour (they give off little or no light in vanilla). Worked out on the
// picture itself, at 1/16 size, in two passes after the sky pass:
//  - SPOTS_PASS: where the glowing spots are. The terrain pass marks their pixels (alpha 1.5,
//    passed on by the sky pass); each 1/16 pixel averages the glow of the full-size pixels it
//    covers. Output colortex10: rgb = average glow, a = its distance (blocks) x its brightness.
//  - SPREAD_PASS: for each 1/16 pixel, the light reaching that spot of the world from the
//    glowing spots within a few blocks of it (by their real 3D distance, so it doesn't jump
//    onto things far in front or behind). Output colortex11: rgb = light, a = distance.
// The fog pass adds the light, times how light each block's colour is. Like everything worked
// out on the picture, glowing spots only light things while they're on screen.
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/buffers.glsl"

#define GLOW_LIGHT_RADIUS 4.0 // blocks

// Out in daylight under open sky the glow is lost in the sunlight: both passes skip their work
bool glowWorthIt() {
#ifdef OVERWORLD
    return eyeBrightnessSmooth.y < 200 || dot(normalize(sunPosition), normalize(upPosition)) < 0.15;
#else
    return true;
#endif
}

#ifdef VSH
void main() {
    gl_Position = ftransform();
}
#endif

#ifdef FSH
uniform sampler2D depthtex0;

#ifdef SPOTS_PASS
uniform sampler2D colortex0;

void main() {
    // 16 of the 16x16 full-size pixels under this one (every 4th, staggered row by row): a
    // glowing spot is at least that big up to ~15 blocks away
    vec2 base = floor(gl_FragCoord.xy) * 16.0;
    vec2 px = 1.0 / vec2(viewWidth, viewHeight);
    vec3 glow = vec3(0.0);
    float distSum = 0.0;
    if (glowWorthIt()) for (int y = 0; y < 4; y++) {
        float stagger = float(y - (y / 2) * 2) * 2.0;
        for (int x = 0; x < 4; x++) {
            vec2 uv = (base + vec2(float(x) * 4.0 + stagger, float(y) * 4.0) + 1.5) * px;
            vec4 c = texture2D(colortex0, uv);
            if (abs(c.a - 1.5) < 0.05) {
                glow += c.rgb;
                distSum += length(screenToView(uv, texture2D(depthtex0, uv).r)) * luma(c.rgb);
            }
        }
    }
    /* RENDERTARGETS: 10 */
    gl_FragData[0] = vec4(glow, distSum) / 16.0;
}
#endif

#ifdef SPREAD_PASS
uniform sampler2D colortex10;

void main() {
    vec2 small = sixteenthSize();
    vec2 cell = floor(gl_FragCoord.xy) + 0.5;
    vec2 uv = cell / small;
    float depth = texture2D(depthtex0, uv).r;
    vec4 result = vec4(0.0);
    if (depth < 1.0 && glowWorthIt()) {
        vec3 P = screenToView(uv, depth);
        float dist = length(P);
        if (dist < 64.0) {
            // Size of a 1/16 pixel per block of distance; look GLOW_LIGHT_RADIUS blocks around
            float cellSize = 32.0 / (viewHeight * gbufferProjection[1][1]);
            float R = clamp(GLOW_LIGHT_RADIUS / (cellSize * dist), 1.0, 24.0);
            float tapArea = 3.14159 * R * R / 16.0; // how many 1/16 pixels each look stands for
            vec3 light = vec3(0.0);
            for (int k = 0; k < 16; k++) { // (spread evenly over the disc: a "golden angle" spiral)
                float r = R * sqrt((float(k) + 0.5) / 16.0), a = float(k) * 2.39996;
                vec2 tp = clamp(cell + vec2(cos(a), sin(a)) * r, vec2(0.5), small * UV_SCALE - 0.5);
                vec4 e = texture2D(colortex10, tp / small);
                float b = luma(e.rgb);
                if (b > 1e-5) {
                    // The glowing patch there: its place in the world and its size
                    float ed = e.a / b;
                    vec3 Pe = normalize(screenToView(tp / small, 1.0)) * ed;
                    float side = cellSize * ed;
                    vec3 toE = Pe - P;
                    float d2 = dot(toE, toE);
                    float fade = max(1.0 - d2 / (GLOW_LIGHT_RADIUS * GLOW_LIGHT_RADIUS), 0.0); // (gently to 0 at the edge)
                    light += e.rgb * (side * side * tapArea / (d2 + 0.3) * fade * fade);
                }
            }
            result = vec4(light * 0.4 * GLOW_LIGHT_STRENGTH, dist);
        }
    }
    /* RENDERTARGETS: 11 */
    gl_FragData[0] = result;
}
#endif
#endif
