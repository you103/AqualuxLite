// Shiny blocks reflecting their surroundings (Shiny Reflections). The terrain pass shades the
// block and leaves a code in the picture's alpha; the sky pass then traces the reflection
// through the picture (buildings, trees, hills, with the sky beyond) and mixes it in.
// Alpha codes: glossy = -1 - sky light (0..63); metal/gem = 4 + sky light (0..7) + 8 x the
// block's colour (6 levels per channel), which tints a metal's reflection.

// How much a shiny block reflects at this viewing angle (Fresnel). Polished stone isn't a
// mirror: its sheen at grazing angles stays modest (up to ~25%), or seen edge-on a pillar's
// side turns into a white strip of sky. Metals and gems reflect much more.
float shinyReflectance(float NdotV, bool metal) {
    float F0 = metal ? 0.5 : 0.04;
    float edge = metal ? 1.0 : 0.6; // (a slightly rough polish dulls the grazing sheen)
    float F = (F0 + (edge - F0) * pow(1.0 - clamp(NdotV, 0.0, 1.0), 5.0)) * REFLECTION_STRENGTH;
    return clamp(F * (metal ? 0.75 : 0.42), 0.0, 0.95);
}

// What a shiny block reflects in direction R (view space), before anything nearby is traced
// in: the sky (its colour passed in) above the horizon. Below it, e.g. looking down at a
// block's side, the reflection points at the ground in front of the block, so it shows the
// ground lit by the sky and the sun rather than the sky's pale horizon (which gave dark
// blocks like obsidian a cold blue-white glaze).
vec3 shinyEnvironment(vec3 R, vec3 sky, float skyVis, vec3 lightCol, vec3 ambientCol) {
    vec3 upV = gbufferModelView[1].xyz;
    float h = dot(R, upV);
    vec3 env = sky * skyVis + ambientCol * 0.15;
    if (h >= 0.0) return env;
    float lightUp = max(dot(normalize(shadowLightPosition), upV), 0.0);
    vec3 ground = (ambientCol * (0.15 + 0.85 * skyVis) + lightCol * (lightUp * skyVis * 0.7)) * vec3(0.10, 0.11, 0.08);
    return mix(env, ground, smoothstep(0.0, -0.2, h));
}

// skyVis: how open to the sky the block is (0..1); avgColor: its texture's average colour (linear)
float encodeShiny(bool metal, float skyVis, vec3 avgColor, float dither) {
    if (!metal) return -1.0 - floor(skyVis * 63.0 + 0.5);
    vec3 q = floor(sqrt(clamp(avgColor, 0.0, 1.0)) * 5.0 + 0.5);
    return 4.0 + floor(skyVis * 7.0 + dither) + 8.0 * (q.r + 6.0 * q.g + 36.0 * q.b);
}

// False if this alpha isn't a shiny-block code. (Divisions are nudged by half a step so the
// GPU's approximate division can't land just below a whole number.)
bool decodeShiny(float a, out bool metal, out float skyVis, out vec3 tint) {
    metal = false; skyVis = 0.0; tint = vec3(1.0);
    if (a < -0.5) {
        skyVis = (-a - 1.0) / 63.0;
        return true;
    }
    if (a > 3.5) {
        float c = floor(a - 3.5);
        float q = floor((c + 0.5) / 8.0);
        skyVis = (c - q * 8.0) / 7.0;
        float g6 = floor((q + 0.5) / 6.0), b = floor((q + 0.5) / 36.0);
        vec3 rgb = vec3(q - g6 * 6.0, g6 - b * 6.0, b) / 5.0;
        metal = true;
        tint = rgb * rgb * 1.6 + 0.05;
        return true;
    }
    return false;
}
