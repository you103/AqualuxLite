// Rain on surfaces (lit.glsl, overworld). Real wet ground mostly turns darker and richer and
// picks up a soft sheen and bright highlights; it doesn't mirror the sky. Water only pools in
// the low spots: first in the darker grooves of a block's texture (between cobbles, cracks in
// stone, the gaps in a path), then in whole hollows of the ground. As it dries the puddles
// shrink back the same way. Needs lib/common.glsl.

// How wet a surface gets (0..1): open to the sky, facing up or sideways (undersides stay dry)
float surfaceWetness(float skyLight, vec3 worldNormal) {
    float facing = worldNormal.y < -0.5 ? 0.0 : mix(0.6, 1.0, clamp(worldNormal.y, 0.0, 1.0));
    return wetness * smoothstep(0.85, 0.97, skyLight) * (1.0 - inSnowy) * facing; // (it snows instead in cold biomes)
}

// Puddles on an upward face: x = how much it's under water, y = the damp rim around puddles.
// relHeight: this texel's brightness minus its block's average (darker = lower)
vec2 puddleCover(vec2 xz, float relHeight) {
    float hollow = vnoise(xz * 0.11) * 0.65 + vnoise(xz * 0.37 + 7.3) * 0.35;
    // Deep grooves (the gaps between cobbles and bricks, cracks: much darker than the rest of
    // the block) sit lower: they fill first in the hollows, and hold a little water across
    // most of the ground once it has rained a while. Grass and dirt only vary a little in
    // brightness, so they don't get speckled with water.
    float groove = smoothstep(0.1, 0.22, -relHeight);
    float fill   = hollow + groove * 0.27;
    // The water level rises the longer it rains, and sinks again as it dries
    float level  = 0.76 - PUDDLE_AMOUNT * 0.22 - smoothstep(0.3, 1.0, wetness) * 0.06;
    float cover  = smoothstep(level, level + 0.02, fill) * smoothstep(0.3, 0.7, wetness);
    float joints = groove * smoothstep(0.5, 0.9, wetness) * smoothstep(0.2, 0.45, hollow + PUDDLE_AMOUNT * 0.3);
    float rim    = smoothstep(level - 0.09, level, fill) * smoothstep(0.2, 0.6, wetness);
    float on     = PUDDLE_AMOUNT > 0.0 ? 1.0 : 0.0; // 0 = no puddles at all
    return vec2(max(cover, joints), rim) * on;
}
