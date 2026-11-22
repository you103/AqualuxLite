// Screen-space reflections. Returns rgb + hit confidence in alpha. Traces against SSR_DEPTH
// and reads SSR_COLOR: by default the opaque depth and the picture that water (composite) uses
// (flat water tops leave the scene under them untouched);
// the sky pass uses the scene itself for puddles. The hand is never reflected.
#ifndef SSR_DEPTH
  #define SSR_DEPTH depthtex1
  #define SSR_COLOR colortex0
#endif
// The ray takes big steps, so when a step lands behind something, the exact crossing is
// found first and then checked: a real hit if the surface carries on smoothly there, a miss
// if it's the edge of something nearer that the ray only passes behind. (Checking how far
// behind the step itself landed missed most reflections: most of the water showed only sky.)

vec4 traceSSR(vec3 viewPos, vec3 dir, float dither) {
    float rayLen = far * 1.5;
    if (dir.z > 0.0) rayLen = min(rayLen, (-near * 1.01 - viewPos.z) / dir.z);

    vec3 s = viewToScreen(viewPos);
    vec3 e = viewToScreen(viewPos + dir * rayLen);
    vec3 d = e - s;

    // Clip the screen-space segment to the screen
    float t = 1.0;
    if (d.x > 0.0) t = min(t, (UV_SCALE - s.x) / d.x); else if (d.x < 0.0) t = min(t, -s.x / d.x);
    if (d.y > 0.0) t = min(t, (UV_SCALE - s.y) / d.y); else if (d.y < 0.0) t = min(t, -s.y / d.y);
    d *= max(t, 0.0);

    vec3 prev = s;
    bool wasBehind = false;
    for (int i = 0; i < SSR_STEPS; i++) {
        float f = (float(i) + dither) / float(SSR_STEPS);
        vec3 p = s + d * (f * f);
        float sd = texture2D(SSR_DEPTH, p.xy).r;
        // (Not right next to where the ray starts: there it would only find the surface it
        // leaves from, which happens with puddles, whose surface is in the depth it traces)
        bool behind = p.z > sd && sd < 1.0 && sd > 0.56 && length((p.xy - s.xy) * vec2(viewWidth, viewHeight)) > 1.5;
        if (behind && !wasBehind) {
            // The ray went behind something since the last step: find where it crossed
            vec3 a = prev, b = p;
            for (int j = 0; j < 4; j++) {
                vec3 m = (a + b) * 0.5;
                if (m.z > texture2D(SSR_DEPTH, m.xy).r) b = m; else a = m;
            }
            // A hit only if the surface carries on smoothly where the ray went behind it. At the
            // edge of something nearer (that the ray just passes behind) the depth jumps.
            float za = linearizeDepth(texture2D(SSR_DEPTH, a.xy).r), zb = linearizeDepth(texture2D(SSR_DEPTH, b.xy).r);
            if (abs(za - zb) < max(0.75, zb * 0.1)) {
                vec2 edge = smoothstep(vec2(0.0), vec2(0.08 * UV_SCALE), b.xy) * smoothstep(vec2(0.0), vec2(0.08 * UV_SCALE), UV_SCALE - b.xy);
                return vec4(texture2D(SSR_COLOR, b.xy).rgb, edge.x * edge.y);
            }
        }
        wasBehind = behind;
        prev = p;
    }
    return vec4(0.0);
}
