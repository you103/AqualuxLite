// Slow-changing camera state, remembered from frame to frame in colortex8. Only two pixels
// matter:
//   pixel (0,0) - auto exposure: how bright the scene is, eased like eyes adjusting
//   pixel (1,0) - autofocus: the distance depth of field focuses at, eased like a lens
// Worked out by the tiny composite2 pass, or with Bloom on by Bloom's last pass (one
// full pass fewer per frame). Needs lib/common.glsl and lib/buffers.glsl.
uniform sampler2D colortex8;
uniform float frameTime;

#ifdef AUTO_EXPOSURE
uniform sampler2D colortex0;

// Log-average brightness of 64 samples, weighted toward the middle of the screen
float autoExposure(float prev) {
    float sumLog = 0.0, wsum = 0.0;
    for (int y = 0; y < 8; y++) {
        for (int x = 0; x < 8; x++) {
            vec2 uv = (vec2(float(x), float(y)) + 0.5) / 8.0;
            float w = 1.0 - 0.6 * length(uv - 0.5); // the middle of the screen matters most
            sumLog += log(max(luma(texture2D(colortex0, uv * UV_SCALE).rgb), 0.0001)) * w;
            wsum += w;
        }
    }
    float target = exp(sumLog / wsum);
    // Eyes adjust to brightness faster than to darkness
    float speed = target > prev ? 2.5 : 0.9;
    return prev <= 0.0 ? target : exp(mix(log(prev), log(target), 1.0 - exp(-frameTime * speed)));
}
#endif

#ifdef DEPTH_OF_FIELD
uniform sampler2D depthtex0;

// Looks at 17 points around the middle of the screen and focuses on the distance most of
// them agree on, so a grass blade, a fence post or a gap flicking past the crosshair
// doesn't yank the focus around. The hand is ignored. Then eases toward that distance.
float autoFocus(float prev) {
    float logDist[17];
    float weight[17];
    vec2 aspect = vec2(viewHeight / viewWidth, 1.0);
    for (int i = 0; i < 17; i++) {
        // the centre, a ring of 8 at 2.5% and a ring of 8 at 6% of the screen height
        float ring = i == 0 ? 0.0 : (i < 9 ? 0.025 : 0.06);
        float a = float(i) * 0.785398 + (i < 9 ? 0.0 : 0.392699);
        float d = texture2D(depthtex0, (0.5 + vec2(cos(a), sin(a)) * ring * aspect) * RS).r;
        logDist[i] = log(linearizeDepth(max(d, 0.56)));
        weight[i] = d < 0.56 ? 0.0 : (i == 0 ? 3.0 : (i < 9 ? 1.5 : 1.0));
    }
    // The distance with the most support (within about +-15%)
    float best = 0.0, bestScore = 0.0;
    for (int i = 0; i < 17; i++) {
        float score = 0.0;
        for (int j = 0; j < 17; j++) score += weight[j] * max(1.0 - abs(logDist[i] - logDist[j]) * 7.0, 0.0);
        score *= step(0.001, weight[i]);
        if (score > bestScore) { bestScore = score; best = logDist[i]; }
    }
    if (bestScore <= 0.0) return prev > 0.0 && prev < 60000.0 ? prev : far; // only the hand in view
    // Refine: average of the samples that agree with it
    float sum = 0.0, wsum = 0.0;
    for (int j = 0; j < 17; j++) {
        float k = weight[j] * max(1.0 - abs(best - logDist[j]) * 7.0, 0.0);
        sum += logDist[j] * k;
        wsum += k;
    }
    float target = sum / wsum;
    if (!(prev > 0.0 && prev < 60000.0)) return exp(target); // first frame / garbage
    return exp(mix(log(prev), target, 1.0 - exp(-frameTime * 5.0 * DOF_FOCUS_SPEED)));
}
#endif

// The value colortex8 should hold at this pixel
float cameraState() {
    float value = 0.0;
    if (gl_FragCoord.y < 1.0 && gl_FragCoord.x < 2.0) {
        float prev = texture2D(colortex8, gl_FragCoord.xy / sixteenthSize()).r; // (a 1/16-size buffer)
        if (gl_FragCoord.x < 1.0) {
#ifdef AUTO_EXPOSURE
            value = autoExposure(prev);
#endif
        } else {
#ifdef DEPTH_OF_FIELD
            value = autoFocus(prev);
#endif
        }
    }
    return value;
}
