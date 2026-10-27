// Physics Mod ocean in the shadow map: same wave displacement, flagged as water so
// sunlight reaching the sea floor gets absorption + caustics (see shadow.glsl).
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/physics_ocean.glsl"

#ifdef VSH
attribute float physics_waviness;

void main() {
    vec4 pos = gl_Vertex;
    pos.y += physicsWave(pos.xz, PHYSICS_ITERATIONS_OFFSET, max(physics_waviness, 0.0), physics_gameTime).x;
    pos = gl_ProjectionMatrix * (gl_ModelViewMatrix * pos);
    pos.xyz = distortShadow(pos.xyz);
    gl_Position = pos;
}
#endif

#ifdef FSH
void main() {
    float d = gl_FragCoord.z * 255.0;
    gl_FragData[0] = vec4(floor(d) / 255.0, fract(d), 0.0, 0.0);
}
#endif
