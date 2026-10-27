// Physics Mod ocean interface. Constants, uniforms and the wave shape follow the
// public-domain example.glsl shipped with Physics Mod; the shape must stay identical
// because the mod evaluates the same function on the CPU to float entities.

const int   PHYSICS_ITERATIONS_OFFSET = 13;
const float PHYSICS_DRAG_MULT         = 0.048;
const float PHYSICS_XZ_SCALE          = 0.035;
const float PHYSICS_TIME_MULTIPLICATOR = 0.45;
const float PHYSICS_FREQUENCY         = 6.0;
const float PHYSICS_SPEED             = 2.0;
const float PHYSICS_WEIGHT            = 0.8;
const float PHYSICS_FREQUENCY_MULT    = 1.18;
const float PHYSICS_SPEED_MULT        = 1.07;
const float PHYSICS_ITER_INC          = 12.0;

uniform int   physics_iterationsNormal;
uniform vec2  physics_waveOffset;
uniform float physics_gameTime;
uniform float physics_oceanHeight;
uniform float physics_oceanWaveHorizontalScale;
uniform vec3  physics_modelOffset;
uniform float physics_rippleRange;

// Height of the shared wave function plus its analytic slope: vec3(height, dh/dx, dh/dz).
// factor = the mod's per-vertex "waviness" (0 near the shore, 1 in open water; never negative here).
vec3 physicsWave(vec2 position, int iterations, float factor, float time) {
    float xzScale = PHYSICS_XZ_SCALE * physics_oceanWaveHorizontalScale;
    vec2 p = (position - physics_waveOffset) * xzScale;
    float drag = PHYSICS_DRAG_MULT * clamp(factor * 2.0, 0.1, 1.0);
    float iter = 0.0, frequency = PHYSICS_FREQUENCY, speed = PHYSICS_SPEED;
    float weight = 1.0, height = 0.0, waveSum = 0.0;
    float t = time * PHYSICS_TIME_MULTIPLICATOR;
    vec2 grad = vec2(0.0);
    for (int i = 0; i < 48; i++) {
        if (i >= iterations) break;
        vec2 dir   = vec2(sin(iter), cos(iter));
        float x    = dot(dir, p) * frequency + t * speed;
        float wave = exp(sin(x) - 1.0);
        float c    = wave * cos(x);
        grad   += dir * (c * frequency * weight);
        p      -= dir * (c * weight * drag);
        height += wave * weight;
        waveSum += weight;
        iter += PHYSICS_ITER_INC; weight *= PHYSICS_WEIGHT;
        frequency *= PHYSICS_FREQUENCY_MULT; speed *= PHYSICS_SPEED_MULT;
    }
    float amp = physics_oceanHeight * factor;
    return vec3(height / waveSum * amp - amp * 0.5, grad / waveSum * amp * xzScale);
}
