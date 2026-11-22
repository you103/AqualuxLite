// Screen-space ambient occlusion (needs depthtex0). AO_SAMPLE_COUNT can be set before
// including this; it defaults to the AO Samples setting.
#ifndef AO_SAMPLE_COUNT
  #define AO_SAMPLE_COUNT AO_SAMPLES
#endif
// Hemisphere SSAO from the opaque depth buffer (only opaque geometry exists here)
float ambientOcclusion(vec3 vpos, vec3 n, float dither) {
    vec3 t = normalize(cross(n, abs(n.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0)));
    vec3 b = cross(n, t);
    float radius = 1.0, occ = 0.0;
    for (int i = 0; i < AO_SAMPLE_COUNT; i++) {
        float r   = (float(i) + 0.5) / float(AO_SAMPLE_COUNT);
        float ang = float(i) * 2.39996 + dither * 6.2831853;
        vec2 disk = vec2(cos(ang), sin(ang)) * sqrt(r);
        vec3 sp = vpos + (t * disk.x + b * disk.y + n * sqrt(1.0 - r)) * radius * (0.35 + 0.65 * r);
        vec3 ss = viewToScreen(sp);
        if (ss.x < 0.0 || ss.x > UV_SCALE || ss.y < 0.0 || ss.y > UV_SCALE) continue;
        float sceneZ = screenToView(ss.xy, texture2D(depthtex0, ss.xy).r).z;
        float diff = sceneZ - sp.z;                       // > 0: something is in front of the sample
        occ += step(0.03, diff) * (1.0 - smoothstep(0.0, radius * 1.5, diff));
    }
    float ao = 1.0 - occ / float(AO_SAMPLE_COUNT);
    return ao * ao; // deepen corners
}
