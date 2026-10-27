// Requires: sampler2DShadow shadowtex1 + shadowtex0, sampler2D shadowcolor0

// shadowClip: undistorted shadow clip-space position (normal offset already applied).
// NdotL: how directly the light hits the surface (for slope-scaled bias).
// Returns light transmittance. waterDepth > 0 when the light passed through water.
vec3 sampleShadow(vec3 shadowClip, float NdotL, out float waterDepth) {
    waterDepth = -1.0;
    vec3 p = distortShadow(shadowClip) * 0.5 + 0.5;

    // Slope-scaled bias: when light grazes a surface, the filter taps around this pixel
    // land on parts of the same surface that are closer to the light. Without enough bias
    // that shows up as stripes/speckles ("shadow acne"). Scale by the shadow texel size here.
    float f = distortFactor(shadowClip.xy);
    float texelWorld = 2.0 * shadowDistance / float(shadowMapResolution) * f * f / (1.0 - SHADOW_DISTORT);
    float tanT = sqrt(max(1.0 - NdotL * NdotL, 0.0)) / max(NdotL, 0.08);
    float depthPerBlock = 0.125 * abs(shadowProjection[2][2]);
    float biasBlocks = 0.03 + texelWorld * (0.5 + 1.5 * SHADOW_SOFTNESS) * min(tanT, 6.0);
    p.z -= biasBlocks * depthPerBlock;

    float r = SHADOW_SOFTNESS / float(shadowMapResolution);
    float sh;
#if SHADOW_FILTER == 0
    sh = shadow2D(shadowtex1, p).x;
#elif SHADOW_FILTER == 1
    // 4-tap rotated grid + hardware bilinear PCF
    sh  = shadow2D(shadowtex1, vec3(p.xy + vec2(-0.5, -1.5) * r, p.z)).x;
    sh += shadow2D(shadowtex1, vec3(p.xy + vec2( 1.5, -0.5) * r, p.z)).x;
    sh += shadow2D(shadowtex1, vec3(p.xy + vec2( 0.5,  1.5) * r, p.z)).x;
    sh += shadow2D(shadowtex1, vec3(p.xy + vec2(-1.5,  0.5) * r, p.z)).x;
    sh *= 0.25;
#else
    // 8-tap golden-angle disk
    sh = 0.0;
    vec2 o = vec2(1.0, 0.0);
    for (int i = 0; i < 8; i++) {
        float rad = sqrt((float(i) + 0.5) / 8.0) * 2.2;
        sh += shadow2D(shadowtex1, vec3(p.xy + o * rad * r, p.z)).x;
        o = mat2(-0.737369, 0.675490, -0.675490, -0.737369) * o;
    }
    sh *= 0.125;
#endif

    // Lit by opaque geometry but blocked in the all-geometry map = translucent occluder.
    // Require a clear gap (half a block) so the surface itself never counts as one.
#ifdef TRANSLUCENT_SHADOWS
    if (sh > 0.0 && shadow2D(shadowtex0, vec3(p.xy, p.z - 0.5 * depthPerBlock)).x < 0.5) {
        vec4 sc = texture2D(shadowcolor0, p.xy);
        if (sc.a < 0.5) {
            // Water: shadow.fsh packed the water surface depth into rg
            float surfDepth = sc.r + sc.g / 255.0;
            waterDepth = max(p.z - surfDepth, 0.0) * 8.0 / abs(shadowProjection[2][2]);
        }
#ifdef COLORED_SHADOWS
        else {
            return sc.rgb * sh;
        }
#endif
    }
#endif
    return vec3(sh);
}
