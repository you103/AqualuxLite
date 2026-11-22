// Camera state pass (auto exposure + autofocus, see lib/camerastate.glsl). Iris runs it on a
// tiny corner of the screen (scale.composite2), and only when Bloom is off: with Bloom on,
// Bloom's last pass does this work too.
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/buffers.glsl"

varying vec2 texcoord;

#ifdef VSH
void main() {
    texcoord = gl_MultiTexCoord0.xy * RS; // (Render Scale: the drawn part of the screen)
    gl_Position = ftransform();
}
#endif

#ifdef FSH
#include "/lib/camerastate.glsl"

void main() {
    /* DRAWBUFFERS:8 */
    gl_FragData[0] = vec4(cameraState(), 0.0, 0.0, 1.0);
}
#endif
