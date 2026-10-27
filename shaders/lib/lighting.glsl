// Forward lighting shared by terrain, entities and translucents.
// Requires lib/water.glsl, and lib/shadows.glsl in the overworld.

#if defined OVERWORLD && defined VOLUMETRIC_CLOUDS
#include "/lib/clouds.glsl"
#endif

const vec3 BLOCK_LIGHT_COLOR = vec3(1.0, 0.62, 0.32);

// Firelight flicker at this spot (1 = steady): programs set it from fireFlicker(), worked out
// per vertex since it changes smoothly across a surface
float gFlicker = 1.0;

// Colour of torch and fire light. Close to the flame it is a yellowish white; further away,
// as it weakens, it deepens to orange, and it reddens a little whenever the flame dips.
// Overall brightness stays the same as the plain colour (0 warmth).
vec3 blockLightColor(float lm) {
    vec3 c = mix(vec3(1.0, 0.46, 0.2), vec3(1.0, 0.76, 0.48), smoothstep(0.35, 1.0, lm));
    c.gb *= clamp(1.0 + (gFlicker - 1.0) * vec2(0.6, 1.2), 0.5, 1.5);
    c = max(mix(BLOCK_LIGHT_COLOR, c, FIRELIGHT_WARMTH), 0.0);
    return c * (luma(BLOCK_LIGHT_COLOR) / max(luma(c), 0.01));
}

// Sunlight that reached the surface last shaded by shadeSurface (0..1, shadows and
// cloud shadows included), for effects applied after shading
float gSunVisibility = 0.0;

// Sun visibility already worked out (per vertex for grass and leaves); < 0 = look it up here
float gPrecomputedSunShadow = -1.0;

// Ambient occlusion from a resource pack's bump map (1 = none): darkens the sky and torch light
// in cracks and corners of the texture, not the direct sunlight
float gAO = 1.0;

// How directly the light hits a bumpy surface (bumpy blocks); < -1.5 = use the plain NdotL.
// Shadow lookups always use the plain NdotL so bumps can't cause shadow speckles.
float gLightingNdotL = -2.0;

// Sunlight left after the raised parts of a parallax surface shade this spot (1 = none)
float gPomShadow = 1.0;

#ifdef USE_SHADOW_MAP
vec3 getSunShadow(vec3 shadowClip, vec3 worldPos, float skyLM, float NdotL) {
    float edge     = max(abs(shadowClip.x), abs(shadowClip.y));
    float fade     = smoothstep(0.85, 1.0, edge);
    float fallback = smoothstep(0.80, 0.95, skyLM);
    if (fade >= 1.0) return vec3(fallback);

    float waterDepth;
    vec3 sh = sampleShadow(shadowClip, NdotL, waterDepth);

    if (waterDepth > 0.0) {
        // Sunlight travelling down through water: absorb + focus into caustics
        sh *= exp(-waterExtinction(WATER_DEFAULT_TINT) * waterDepth);
#ifdef WATER_CAUSTICS
        vec3 L  = mat3(gbufferModelViewInverse) * normalize(shadowLightPosition);
        vec2 cp = worldPos.xz - L.xz / max(L.y, 0.2) * worldPos.y;
        float c = waterCaustics(cp * 0.35, frameTimeCounter * WATER_WAVE_SPEED);
        float k = CAUSTICS_STRENGTH * smoothstep(0.0, 1.5, waterDepth);
        sh *= max(mix(1.0, 0.47 + c * 2.6, k), 0.0);
#endif
    }
    return mix(sh, vec3(fallback), fade);
}
#endif

vec3 shadeSurface(vec3 alb, vec2 lm, float NdotL, vec3 shadowClip, vec3 worldPos,
                  vec3 lightCol, vec3 ambientCol, float emissive) {
    vec3 light = ambientCol * ambientReach(lm.y);
    float blockF = pow(lm.x, 4.0) * 1.8 + lm.x * 0.08;
    light += blockLightColor(lm.x) * BLOCK_LIGHT_BRIGHTNESS * blockF * gFlicker;
    light *= gAO;
#ifdef HANDHELD_LIGHT
    // Held light source: vanilla-style falloff of one light level per block,
    // only adding what exceeds the existing block light so it never doubles up
    float handLevel = float(max(heldBlockLightValue, heldBlockLightValue2));
    if (handLevel > 0.0) {
        float handLm = clamp((handLevel - length(worldPos - cameraPosition)) / 15.0, 0.0, 1.0);
        float handF  = pow(handLm, 4.0) * 1.8 + handLm * 0.08;
        bool soul = heldItemId == 10101 || heldItemId2 == 10101;
        vec3 handCol = soul ? vec3(0.35, 0.85, 1.0) : blockLightColor(handLm);
        light += handCol * BLOCK_LIGHT_BRIGHTNESS * max(handF - blockF, 0.0) * gFlicker; // (the held flame flickers too)
    }
#endif
    light += vec3(0.006 * MIN_LIGHT + nightVision * 0.4);
#ifdef OVERWORLD
    if (NdotL > 0.0) {
#ifndef USE_SHADOW_MAP
        vec3 sh = vec3(smoothstep(0.80, 0.95, lm.y)); // no shadow map: sky-exposure estimate
#else
        vec3 sh;
        if (gPrecomputedSunShadow >= 0.0) sh = vec3(gPrecomputedSunShadow);
        else sh = getSunShadow(shadowClip, worldPos, lm.y, NdotL);
#endif
#if defined VOLUMETRIC_CLOUDS && defined CLOUD_SHADOWS
        sh *= cloudShadow(worldPos);
#endif
        sh *= gPomShadow;
        gSunVisibility = clamp(luma(sh), 0.0, 1.0) * smoothstep(0.0, 0.1, lm.y);
        float nl = gLightingNdotL > -1.5 ? max(gLightingNdotL, 0.0) : NdotL;
        light += lightCol * (nl * smoothstep(0.0, 0.1, lm.y)) * sh;
#if defined SHADOW_DEBUG && defined USE_SHADOW_MAP
        if (max(abs(shadowClip.x), abs(shadowClip.y)) >= 1.0) return vec3(0.0, 0.0, 1.0);
        return mix(vec3(1.0, 0.0, 0.0), vec3(0.0, 1.0, 0.0), luma(sh));
#endif
    }
#endif
#ifdef END
    // The End's star lights whatever faces it (there's no shadow map in the End)
    float nl = gLightingNdotL > -1.5 ? gLightingNdotL : NdotL;
    light += lightCol * (max(nl, 0.0) * 0.85 + 0.15);
    gSunVisibility = 1.0; // nothing casts shadows in the End
#endif
    return alb * (light + emissive);
}
