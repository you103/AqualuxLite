// Wind animation for foliage (vertex stage only).
// Offsets are a pure function of world position and time, so blocks that touch
// (double plants, kelp, sugar cane, leaves) always stay connected.

// How hard the wind blows on plants (1 = the usual breeze): today's wind (Wind: some days are
// calm, some blustery), stronger in rain and more so in thunderstorms
float windStrength() {
    return 1.0 + WIND * (0.4 * (windDay - 0.5) + 0.5 * rainStrength + 0.4 * thunderStrength);
}

vec3 windOffset(vec3 wp, float speed) {
    float t = frameTimeCounter * WAVING_SPEED * speed;
    float gust = 0.65 + 0.35 * sin(t * 0.37 + wp.x * 0.045 + wp.z * 0.06);
    float x = sin(t * 1.9 + wp.x * 0.83 + wp.z * 0.41) + 0.35 * sin(t * 4.1 + wp.z * 1.7 + wp.y * 0.9);
    float z = sin(t * 1.5 + wp.z * 0.77 - wp.x * 0.29) + 0.35 * sin(t * 3.7 + wp.x * 1.6 + wp.y * 1.1);
    // In strong wind plants also flutter in quick gusts and bend over downwind (the way the
    // clouds drift)
    float strength = windStrength();
    float storm = clamp(strength - 1.15, 0.0, 0.75);
    if (storm > 0.0) { // (the same for every vertex, so skipped together in calm weather)
        x += storm * (0.45 * sin(t * 7.3 + wp.x * 2.1 + wp.z * 1.3) + 0.9 * gust);
        z += storm * (0.45 * sin(t * 6.1 + wp.z * 2.3 - wp.x * 1.1) + 0.35 * gust);
    }
    return vec3(x, 0.0, z) * gust * strength * WAVING_STRENGTH;
}

// id: block id from block.properties. wp: the vertex's world position. mid: at_midBlock.xyz
// (from the vertex to the centre of its block, x64).
// Ground plants bend by how high each corner sits above the ground, not by which end of the
// texture it shows, and the whole plant sways with one wind phase (that of its block). So
// plants reshaped by resource packs (3D crops, flat leaves, models taller than one block)
// sway as one piece instead of tearing apart.
vec3 getWaving(float id, vec3 wp, vec3 mid) {
    vec3 o = vec3(0.0);
#ifdef WAVING_PLANTS
    if (abs(id - 10002.0) < 0.5 || abs(id - 10006.5) < 0.6) { // grass, flowers, crops / double plants
        float h = max(0.5 - mid.y / 64.0, 0.0);             // height above the bottom of its block
        bool upper = id > 10006.5;
        if (h > 0.0 || upper) {                               // (the rooted base stays exactly in place)
            vec3 block = floor(wp + mid / 64.0);
            vec3 wind = windOffset(vec3(block.x + 0.5, 0.0, block.z + 0.5), 1.0); // (no height: both halves of a tall plant match)
            if (abs(id - 10002.0) < 0.5) o = wind * (0.10 * (min(h, 1.0) + 0.5 * max(h - 1.0, 0.0))); // (stiffer above one block)
            else o = wind * (0.07 * (h + (upper ? 1.0 : 0.0))); // lower half 0 -> 0.07, upper half 0.07 -> 0.14
        }
    }
    else if (abs(id - 10009.0) < 0.5 || abs(id - 10015.0) < 0.5) { o = windOffset(wp, 0.8) * 0.04; } // vines, hanging plants, sugar cane
    else if (abs(id - 10010.0) < 0.5) { o = windOffset(wp, 0.45) * 0.10; } // kelp: slow underwater sway
#endif
#ifdef WAVING_LEAVES
    if (abs(id - 10004.0) < 0.5) o = windOffset(wp, 0.9) * 0.035;
#endif
    return o;
}

bool isPlantId(float id) {
    return abs(id - 10002.0) < 0.5 || (id > 10005.5 && id < 10010.5) || abs(id - 10015.0) < 0.5;
}
