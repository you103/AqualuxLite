// Water optics: waves, absorption, scattering and caustics.

const vec3 WATER_DEFAULT_TINT = vec3(0.094, 0.41, 1.0);

// How deep the water pass treats water when it blends it over what's behind (it can't read
// the real depth on this setup). The fog pass adds the rest of the depth (waterDepthTint).
#define WATER_BLEND_DEPTH 1.0

// Biome water color -> normalized, slightly turquoise tint
vec3 waterTint(vec3 biomeColor) {
    vec3 c = toLinear(biomeColor);
    c /= max(maxOf(c), 0.0001);
    return mix(c, vec3(0.15, 0.75, 1.0), 0.35);
}

// The biome's water, read from its tint: how murky it is (green swamp and mangrove water: 1)
// and how clear and tropical (teal warm-ocean water: 1). Ordinary blue water is 0 for both.
float waterMurk(vec3 tint) { return smoothstep(-0.05, 0.12, tint.g - tint.b); }
float waterTeal(vec3 tint) { return smoothstep(0.5, 0.75, tint.g) * (1.0 - waterMurk(tint)); }

// Per-meter extinction: red dies first, blue travels furthest. Murky water is about 3x
// thicker, warm oceans about a third clearer.
vec3 waterExtinction(vec3 tint) {
    float k = (1.0 + 2.2 * waterMurk(tint)) * (1.0 - 0.35 * waterTeal(tint));
    return ((1.0 - tint) * 0.28 + 0.03) * k / WATER_CLARITY;
}

// Color water "glows" with at full depth (in-scattered sky + sun). Murky water glows a
// brighter, muddy green from all the silt in it.
vec3 waterScatter(vec3 tint, vec3 lightCol, vec3 ambientCol, float skyLM) {
    float murk = waterMurk(tint);
    vec3 body = mix(tint, vec3(0.42, 0.55, 0.22), 0.55 * murk) * (1.0 + 0.6 * murk);
    return body * (ambientCol * 0.30 + lightCol * 0.035) * (skyLM * skyLM * 0.9 + 0.1);
}

// Torch and fire light at water lit by block light blockLM (the same strength as on blocks),
// plus the faint light every cave has (Minimum Light) and night vision
vec3 waterBlockLight(float blockLM) {
    float blockF = pow(blockLM, 4.0) * 1.8 + blockLM * 0.08;
    return vec3(1.0, 0.62, 0.32) * BLOCK_LIGHT_BRIGHTNESS * blockF + vec3(0.006 * MIN_LIGHT + nightVision * 0.4);
}

// waterScatter, plus the torch and fire light the water is lit by: without it, water anywhere
// the sky can't reach (caves, indoors) glowed with nothing and turned black
vec3 waterScatterL(vec3 tint, vec3 lightCol, vec3 ambientCol, float skyLM, float blockLM) {
    return waterScatter(tint, lightCol, ambientCol, skyLM) + mix(tint, vec3(1.0), 0.45) * waterBlockLight(blockLM) * 0.22;
}

// Water falling down the side of a block (waterfalls, water pouring off edges): streaks that
// rush downward. Returns xy = tilt along the face (sideways, up), z = white streaks (0..1).
// side: the face's horizontal direction across it.
vec3 fallingWater(vec3 worldPos, vec3 side, float t) {
    float across = dot(worldPos, side);
    vec2 q = vec2(across * 3.0, worldPos.y * 0.9 + t * 3.5);
    float n1 = vnoise(q), n2 = vnoise(q * vec2(1.7, 1.3) + 9.1);
    float streak = vnoise(vec2(across * 5.0, worldPos.y * 0.6 + t * 4.2) + 3.7);
    return vec3((n1 - 0.5) * 0.6, (n2 - 0.5) * 0.4, smoothstep(0.55, 0.85, streak) * 0.55);
}

// Sum of sharp-crested directional waves with domain drag.
// Returns vec3(height, dh/dx, dh/dz). octaves: fewer = cheaper (use for distant water).
vec3 waterWavesN(vec2 pos, float t, int octaves) {
    vec2 p = pos * 0.55;
    float h = 0.0;
    vec2 grad = vec2(0.0);
    float w = 1.0, freq = 1.0, speed = 1.6, total = 0.0;
    // Each wave turns 1232.4 radians from the last: rotating the direction is much cheaper
    // than working out its sine and cosine again (1232.4 rad = 0.8956 rad after full turns)
    vec2 dir = vec2(0.0, 1.0);
    const float ca = 0.6250172, sa = 0.7806110;
    for (int i = 0; i < 12; i++) {
        if (i >= octaves) break;
        float x    = dot(dir, p) * freq + t * speed;
        float wave = exp(sin(x) - 1.0);
        float dx   = wave * cos(x);
        h    += wave * w;
        grad += dir * (dx * freq * w);
        p    -= dir * (dx * w * 0.3);
        total += w;
        w *= 0.8; freq *= 1.22; speed *= 1.07;
        dir = vec2(dir.x * ca + dir.y * sa, dir.y * ca - dir.x * sa);
    }
    return vec3(h, grad * 0.55) / total;
}

vec3 waterWaves(vec2 pos, float t) { return waterWavesN(pos, t, WATER_WAVE_DETAIL); }

// Rings spreading from raindrops: returns a small tilt (xz) for the surface normal.
vec2 rainRipple(vec2 pos, float t) {
    // Three overlapping layers of drops, each landing at a random spot in its own cell
    // (~0.4 blocks) at its own moment: a small ring (up to ~15 cm) spreads out and fades
    vec2 total = vec2(0.0);
    for (int k = 0; k < 3; k++) {
        vec2 p = pos * 2.6 + float(k) * vec2(0.37, 0.71);
        vec2 cell = floor(p), f = fract(p) - 0.5;
        float rnd = hash12(cell + float(k) * 13.0);
        vec2 c = (vec2(hash12(cell + 7.1), hash12(cell + 3.3)) - 0.5) * 0.6;
        float ph = fract(t * 1.7 + rnd);
        vec2 d = f - c;
        float r = length(d), rr = ph * 0.42;
        float fade = (1.0 - ph) * (1.0 - ph);
        float ring = sin((r - rr) * 55.0) * smoothstep(0.07, 0.0, abs(r - rr)) * fade;
        total += d / max(r, 0.001) * ring;
    }
    return total;
}

// Splash Ripples: the ripples you leave in water. Rings spread out from your feet as you wade
// (inWater = 1) or walk through puddles (0), stronger the faster you go, and a faint ring
// while you stand in water. Behind a moving boat: a V-shaped wake (its arms open at about
// 19.5 degrees, as real wakes do), small waves across the inside of the V, and a churned,
// foamy trail down the middle. worldPos is a point on the surface.
// Returns xy = tilt for the surface normal, z = foam (0..1).
vec3 wakeRipple(vec3 worldPos, float inWater) {
#ifdef SPLASH_RIPPLES
    if (isEyeInWater != 0) return vec3(0.0);
    float speed = length(moveVel);
    float t = frameTimeCounter;
    vec3 result = vec3(0.0);

    // Rings around your feet
    vec2 d = worldPos.xz - eyePosition.xz;
    float r = length(d);
    float h = worldPos.y - (eyePosition.y - 1.62); // surface height above your feet
    float here = inWater > 0.5 ? (feetInWater ? smoothstep(-0.3, 0.0, h) * smoothstep(1.6, 1.2, h) : 0.0)
                               : smoothstep(0.35, 0.1, abs(h));
    float amp = (min(speed, 5.0) * 0.08 + 0.05 * inWater) * here;
    if (r < 4.0 && amp > 0.003) {
        float ring = sin(r * 10.0 - t * 12.0) * exp(-r * 1.2) * smoothstep(0.0, 0.25, r);
        result.xy += d / max(r, 0.001) * ring * amp;
    }

    // A boat's wake
    if (inWater > 0.5 && isRiding && vehicleInWater && speed > 0.4) {
        vec3 boat = cameraPosition + relativeVehiclePosition;
        vec2 f = moveVel / speed, side = vec2(-f.y, f.x);
        vec2 q = worldPos.xz - boat.xz;
        float s = -dot(q, f);                  // how far behind the boat
        float l = dot(q, side), al = abs(l);   // how far to the side
        float go = smoothstep(0.4, 3.0, speed) * smoothstep(1.5, 0.5, abs(worldPos.y - boat.y));
        float reach = 8.0 + speed * 2.5;       // faster boats leave longer wakes
        if (s > -1.5 && s < reach && al < 0.4 * s + 2.0 && go > 0.0) {
            float fade = exp(-max(s, 0.0) * 3.0 / reach);
            vec2 outward = side * sign(l);
            // The two arms of the V, with ripples running outward along them
            float armDist = al - (0.36 * max(s, 0.0) + 0.6);
            float width = 0.5 + 0.09 * max(s, 0.0);
            float arm = exp(-armDist * armDist / (width * width)) * smoothstep(-1.0, 0.5, s) * fade;
            float pa = armDist * 6.0 + s * 1.5 - t * 6.0;
            result.xy += (outward + f * 0.36) * (cos(pa) * arm * 0.55);
            // Waves across the inside of the V, moving along with the boat
            float inside = smoothstep(0.3, -0.5, armDist) * smoothstep(0.0, 1.5, s) * fade;
            result.xy += -f * (cos(s * 4.5) * inside * 0.18);
            // The churned trail right behind the boat: bumpy and white
            float trailW = 0.45 + 0.05 * max(s, 0.0);
            float trail = exp(-l * l / (trailW * trailW)) * smoothstep(-0.8, 0.3, s) * exp(-max(s, 0.0) * 5.0 / reach);
            if (trail > 0.01) {
                // Tumbling bumps (a few crossing waves at odd angles and speeds) and patchy foam
                vec2 p = worldPos.xz * 2.5;
                vec2 bump = vec2(sin(p.x * 1.1 + p.y * 0.5 + t * 3.1) + sin(-p.x * 0.8 + p.y * 1.3 - t * 2.3),
                                 cos(p.x * 1.2 - p.y * 0.9 + t * 2.7) + cos(p.x * 0.7 + p.y * 1.2 + t * 3.7));
                result.xy += bump * 0.2 * trail;
                vec2 np = worldPos.xz * 1.6 + f * t * 1.2;
                float n = vnoise(np) * 0.6 + vnoise(np * 2.3 + 5.1) * 0.4;
                result.z += trail * smoothstep(0.3, 0.75, n + trail * 0.3);
            }
            result.z += arm * smoothstep(0.6, 1.0, sin(pa)) * 0.35; // a little foam on the crests
            result *= go;
        }
    }
    result.z = clamp(result.z, 0.0, 1.0);
    return result;
#else
    return vec3(0.0);
#endif
}

// GGX highlight for sun/moon glints on the water
float ggx(float NdotH, float roughness) {
    float a2 = roughness * roughness * roughness * roughness;
    float d  = NdotH * NdotH * (a2 - 1.0) + 1.0;
    return a2 / (PI * d * d);
}

float causticLayer(vec2 p, float t) {
    vec2 q = p + 0.45 * vec2(sin(p.y * 1.3 + t * 0.8), sin(p.x * 1.5 - t * 0.7));
    float a = sin(q.x * 2.0 + t) + sin(q.y * 2.2 - t * 1.1)
            + sin((q.x + q.y) * 1.5 + t * 0.6) + sin((q.x - q.y) * 1.7 - t * 0.9);
    return pow(1.0 - clamp(abs(a) * 0.5, 0.0, 1.0), 5.0);
}

float waterCaustics(vec2 p, float t) {
    return causticLayer(p, t) * 0.65 + causticLayer(p * 1.7 + 3.1, t * 1.3) * 0.5;
}
