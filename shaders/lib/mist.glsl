// Valley mist (overworld): a low layer of mist lying on the water and the valley floors
// (sea level), thinning out within MIST_HEIGHT blocks above them, drifting in patches. It is
// thickest around sunrise, burns off through the morning, and comes back in the evening and
// after rain. With Light Beams the mist pass (composite, 1/4 size) traces sunbeams through it
// near you; the fog pass (composite1) adds it to the picture.

#define MIST_BASE 62.0    // sea level
#define MIST_PEAK 0.02    // mist per block on the valley floor at its thickest (MIST_DENSITY 1)

// How misty it is right now, 0..: the same everywhere, so worked out per vertex
float mistAmount() {
    float d = mod(float(worldTime) / 1000.0 + 3.0, 24.0);  // hours since 3 am (sunrise = 3, noon = 9)
    float m = mix(0.7, 1.0, smoothstep(0.0, 3.0, d));        // thickening toward dawn
    m = mix(m, MIDDAY_MIST, smoothstep(4.5, 7.5, d));        // the morning sun burns it off
    m = mix(m, 0.6, smoothstep(13.5, 15.5, d));              // back again after sunset
    m = mix(m, 0.7, smoothstep(15.5, 24.0, d));              // through the night
    m = max(m, wetness * (1.0 - rainStrength * 0.8) * 0.8);  // lingering after rain (the rain itself is hazy enough)
#ifdef BIOME_ATMOSPHERE
    m *= (1.0 - inDry * 0.85) * (1.0 + inSwamp);             // hardly any in deserts, thick in swamps
#endif
    m *= 1.0 - 0.5 * windDay * min(WIND, 1.0);                     // wind blows it thinner (it lies thickest on calm days)
    m *= smoothstep(0.15, 0.6, float(eyeBrightnessSmooth.y) / 240.0); // none down in caves
    return m * MIST_DENSITY;
}

// Slowly drifting patches of thicker and thinner mist (about 50 blocks across), faster on
// windy days
float mistPatch(vec2 xz) {
    return 0.45 + 1.1 * vnoise(xz * 0.018 + (frameTimeCounter + 1.5 * WIND * windTime) * vec2(0.012, 0.007));
}

// Mist per block at a height (before its patchiness)
float mistDensity(float y, float amt) {
    return amt * MIST_PEAK * exp(-max(y - MIST_BASE, 0.0) / MIST_HEIGHT);
}

// Total mist along a straight path from height y0 to y1, len blocks long (patch: its patchiness)
float mistOpticalDepth(float y0, float y1, float len, float amt, float patch) {
    float lo = min(y0, y1) - MIST_BASE, hi = max(y0, y1) - MIST_BASE;
    float avg;
    if (hi - lo < 0.05) avg = exp(-max(lo, 0.0) / MIST_HEIGHT);
    else if (hi <= 0.0) avg = 1.0;                                               // all below the base
    else if (lo >= 0.0) avg = MIST_HEIGHT * (exp(-lo / MIST_HEIGHT) - exp(-hi / MIST_HEIGHT)) / (hi - lo);
    else {
        float below = -lo / (hi - lo);                                           // part of the path below the base
        avg = below + (1.0 - below) * MIST_HEIGHT * (1.0 - exp(-hi / MIST_HEIGHT)) / hi;
    }
    return amt * MIST_PEAK * avg * patch * len;
}

// Sunlight scattered toward you by the mist: much stronger looking toward the sun (or moon),
// which makes the mist glow around it and the beams stand out (1 = the same in all directions)
float mistPhase(float mu) {
    const float g = 0.45;
    return 0.3 + 0.7 * (1.0 - g * g) / pow(1.0 + g * g - 2.0 * g * mu, 1.5);
}
