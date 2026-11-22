// Time-of-day light colors and the analytic sky.

float sunHeight() { return dot(normalize(sunPosition), normalize(upPosition)); }

#ifdef END
// The End's light: a distant violet-white star fixed in the sky. Blocks are shaded by how
// much they face it, and god rays stream from it.
vec3 endStarDir() { return normalize(vec3(0.42, 0.38, -0.82)); }            // world space
vec3 endStarDirView() { return mat3(gbufferModelView) * endStarDir(); }
#endif

// Thunderstorm lightning: a bright, flickering blue-white flash while a bolt exists,
// strongest near it
float lightningFlash() {
    if (lightningBoltPosition.w < 0.5) return 0.0;
    float flicker = 0.55 + 0.45 * sin(frameTimeCounter * 47.0) * sin(frameTimeCounter * 19.0);
    return flicker * (0.4 + 0.6 * exp(-length(lightningBoltPosition.xyz) * 0.005)) * LIGHTNING_FLASH;
}

void getLightColors(out vec3 lightCol, out vec3 ambientCol) {
#if defined OVERWORLD
    float sunH   = sunHeight();
    float day    = smoothstep(-0.12, 0.12, sunH);
    float lowSun = 1.0 - smoothstep(0.0, 0.45, abs(sunH));

    vec3 sunC  = mix(vec3(1.0, 0.94, 0.86), vec3(1.0, 0.46, 0.18), lowSun) * 2.8 * SUN_BRIGHTNESS;
    vec3 moonC = vec3(0.50, 0.65, 1.0) * 0.20 * NIGHT_BRIGHTNESS;
    // Fade out around the horizon so the sun->moon swap doesn't pop
    lightCol = (sunH > 0.0 ? sunC : moonC) * smoothstep(0.0, 0.08, abs(sunH));

    vec3 ambDay   = mix(vec3(0.36, 0.48, 0.72), vec3(0.52, 0.40, 0.44), lowSun * 0.7 * min(SUNSET_INTENSITY, 1.0));
    vec3 ambNight = vec3(0.045, 0.06, 0.11) * NIGHT_BRIGHTNESS;
    ambientCol = mix(ambNight, ambDay, day);

    lightCol  *= 1.0 - rainStrength * 0.85;
    ambientCol = mix(ambientCol, vec3(luma(ambientCol)) * 0.75, rainStrength);
    ambientCol += vec3(0.5, 0.55, 0.8) * lightningFlash() * 0.8;
    ambientCol *= AMBIENT_BRIGHTNESS;
#elif defined NETHER
    // Warm ambient light tinted by the biome's fog colour (red wastes, blue soul sand
    // valleys, teal warped forests...)
    lightCol   = vec3(0.0);
    vec3 fogLin = toLinear(fogColor);
    vec3 fogHue = fogLin / max(maxOf(fogLin), 0.0001);
    ambientCol = mix(vec3(0.40, 0.28, 0.20), fogHue * 0.45, 0.4) * NETHER_BRIGHTNESS * AMBIENT_BRIGHTNESS;
#else
    lightCol   = vec3(0.82, 0.64, 1.0) * 1.2 * END_BRIGHTNESS;    // the End star's violet light
    ambientCol = vec3(0.16, 0.13, 0.23) * END_BRIGHTNESS * AMBIENT_BRIGHTNESS;
#endif
}

// How much of the ambient (sky) light reaches a surface with this sky-light level.
// The Nether and End have no sky (sky light is always 0 there), so their ambient light
// reaches everywhere, like in vanilla.
float ambientReach(float skyLM) {
#if defined OVERWORLD
    return skyLM * skyLM * 0.85 + skyLM * 0.15;
#else
    return 1.0;
#endif
}

#if defined OVERWORLD
// Sunset/sunrise sky. hh = height above the horizon, toward = 1 facing the sun, 0 facing
// away, pink = how pink this evening is. Deep red at the horizon, then orange, a golden
// layer, pink higher up, fading into violet-blue overhead. The side away from the sun
// gets a pink glow above a cool blue-grey band (the "Belt of Venus").
// dusk: 0 while the sun is up, 1 once it is well below the horizon (the golden layer
// fades and a red afterglow lingers under a purple sky)
vec3 sunsetSky(float hh, float toward, float pink, float dusk) {
    vec3 s = mix(vec3(1.0, 0.16, 0.04), vec3(1.0, 0.40, 0.10), smoothstep(0.0, mix(0.07, 0.03, dusk), hh));
    s = mix(s, vec3(1.0, 0.62, 0.28), smoothstep(0.04, 0.15, hh) * 0.45 * (1.0 - dusk));
    s = mix(s, vec3(0.85, 0.30, 0.55), smoothstep(0.06, 0.28, hh) * mix(pink, 1.0, dusk * 0.6));
    vec3 a = mix(vec3(0.20, 0.22, 0.42), vec3(0.72, 0.38, 0.58), smoothstep(0.02, 0.12, hh) * (0.35 + 0.65 * pink));
    vec3 low = mix(a * 0.5, s * 0.95, toward * toward);
    vec3 top = mix(vec3(0.07, 0.085, 0.26), vec3(0.10, 0.06, 0.22), dusk);
    return mix(low, top, smoothstep(0.0, 0.45 + 0.3 * toward, hh));
}

// 0..1, how strong the sunset colours are right now (peaks as the sun touches the
// horizon and lingers a little after it sets)
float sunsetAmount(float sunH) {
    return clamp(smoothstep(0.34, 0.03, sunH) * smoothstep(-0.17, -0.02, sunH) * SUNSET_INTENSITY, 0.0, 1.0);
}

// Some evenings are pinker than others (changes every Minecraft day)
float sunsetPinkness() {
    return clamp(SUNSET_PINKNESS * 2.0 * hash12(vec2(float(worldDay), 7.31)), 0.0, 1.0);
}
#endif

// dir: normalized view-space direction
vec3 getSky(vec3 dir) {
#if defined OVERWORLD
    vec3 upV   = normalize(upPosition);
    vec3 sunV  = normalize(sunPosition);
    float sunH = dot(sunV, upV);
    float h    = dot(dir, upV);
    float sd   = dot(dir, sunV);

    float day    = smoothstep(-0.15, 0.15, sunH);
    float sunset = sunsetAmount(sunH);

    // Daytime: a soft, light blue that follows Minecraft's own sky colour, so it changes
    // per biome (paler deserts, greener swamps...), nearly the same shade from horizon to
    // overhead, just a little deeper up high (Solas-like; was a deep saturated blue fading
    // to near-white)
    float noon = sqrt(smoothstep(0.0, 0.6, sunH));
    vec3 hue = normalize(max(skyColor, vec3(0.0001))) * vec3(1.0, 0.85 + 0.15 * noon, 0.80 + 0.20 * noon);
    vec3 zenith  = mix(vec3(0.004, 0.007, 0.018), hue * 0.62, day);
    vec3 horizon = mix(vec3(0.012, 0.018, 0.035), hue * 1.15, day);
    vec3 sky = mix(horizon, zenith, pow(max(h, 0.0), 0.6));
    // Warm haze low in the sky, golden toward the sun: strong in the morning and evening,
    // a faint pale warmth along the horizon at midday
    float haze = pow(clamp(1.0 - h, 0.0, 1.0), 3.0 - max(sd, 0.0) * 1.5) * (0.5 - 0.3 * noon)
               * sqrt(clamp(1.0 + h, 0.0, 1.0)) * day;
    vec3 hazeC = vec3(1.0, 0.42 + 0.25 * noon, 0.10 * noon) * (1.0 + max(sd, 0.0) * max(sd, 0.0)) * 0.9;
    sky = mix(sky, hazeC, haze);
    vec3 sunsetC = vec3(1.0, 0.40, 0.13);
    if (sunset > 0.001) {
        // Compare horizontal directions so "toward the sun" works at any height
        vec3 fd = dir - upV * h, fs = sunV - upV * sunH;
        float toward = dot(fd, fs) * inversesqrt(max(dot(fd, fd) * dot(fs, fs), 1e-8)) * 0.5 + 0.5;
        float dim  = 0.2 + 0.8 * smoothstep(-0.17, 0.03, sunH); // dusk darkens after the sun is gone
        float dusk = smoothstep(0.02, -0.12, sunH);
        sky = mix(sky, sunsetSky(max(h, 0.0), toward, sunsetPinkness(), dusk) * dim, sunset);
        horizon = mix(horizon, sunsetC * dim, sunset);
    }
    sky = mix(sky, horizon * 0.45, 1.0 - smoothstep(-0.35, 0.0, h)); // below horizon

    // Sun halo (a tighter, deep orange glow at sunset) and a faint moon halo
    float sunUp = smoothstep(-0.08, 0.02, sunH);
    sky += vec3(1.0, 0.85, 0.65) * pow(max(sd, 0.0), 10.0) * 0.5 * day * (1.0 - sunset);
    sky += vec3(1.0, 0.38, 0.10) * (pow(max(sd, 0.0), 12.0) * 0.45 + pow(max(sd, 0.0), 60.0) * 0.6) * sunset * sunUp;
    sky += vec3(0.04, 0.06, 0.10) * pow(max(-sd, 0.0), 24.0) * (1.0 - day);

    sky = mix(sky, vec3(luma(sky)) * 0.55, rainStrength * 0.85);
    sky += vec3(0.35, 0.4, 0.6) * lightningFlash() * 0.5;
    return sky * SKY_BRIGHTNESS;
#elif defined NETHER
    return toLinear(fogColor);
#else
    // The End: dark violet space with glowing haze along the horizon and around the star
    vec3 w = mat3(gbufferModelViewInverse) * dir;
    float toStar = max(dot(w, endStarDir()), 0.0);
    vec3 sky = vec3(0.020, 0.012, 0.038)
             + vec3(0.13, 0.06, 0.20) * exp(-w.y * w.y * 18.0) * 0.55
             + vec3(0.55, 0.38, 0.85) * (pow(toStar, 6.0) * 0.18 + pow(toStar, 40.0) * 0.4);
    return sky * SKY_BRIGHTNESS;
#endif
}

#if defined OVERWORLD && defined ROUND_SUN_MOON
// Round sun and moon drawn by the shader (replaces the square vanilla textures).
// Angular distance from the disc's center, in radians.
float discAngle(vec3 viewDir, vec3 center) {
    vec3 d = viewDir - center;
    return 2.0 * asin(clamp(length(d) * 0.5, 0.0, 1.0));
}

// Returns light to add (rgb) and how much of what's behind it is covered (a):
// stars = stars * (1 - a) + rgb, then the sky colour is added on top (it's in front).
vec4 sunMoonDiscs(vec3 viewDir) {
    vec3 upV = normalize(upPosition);
    float h  = dot(viewDir, upV);
    float aboveHorizon = smoothstep(-0.02, 0.005, h); // they sink behind the horizon line
    vec3 col = vec3(0.0);
    float cover = 0.0;

    // ---- Sun: limb-darkened disc, white-gold by day, deep orange-red when low ----
    vec3 sunV  = normalize(sunPosition);
    float sunH = dot(sunV, upV);
    float aS   = discAngle(viewDir, sunV);
    float rS   = 0.028 * SUN_SIZE;
    float low  = 1.0 - smoothstep(0.0, 0.3, sunH);
    vec3 sunTint = mix(vec3(1.0, 0.93, 0.80), vec3(1.0, 0.34, 0.07), low * low);
    if (aS < rS * 1.2) {
        float r = aS / rS;
        float disc = 1.0 - smoothstep(0.93, 1.0, r);            // soft anti-aliased edge
        float limb = 1.0 - 0.55 * (1.0 - sqrt(max(1.0 - r * r, 0.0)));
        col += sunTint * disc * limb * mix(45.0, 4.0, low * low); // dimmer and redder near the horizon
    }
    // Soft corona around it
    col += sunTint * (exp(-aS / rS * 2.2) * mix(1.4, 0.5, low) + exp(-aS * 14.0) * 0.1) * smoothstep(-0.1, 0.05, sunH);

    // ---- Moon: sphere-shaded disc with phases, dark "seas" and a cool glow ----
    vec3 moonV = normalize(moonPosition);
    float aM   = discAngle(viewDir, moonV);
    float rM   = 0.024 * MOON_SIZE;
    // Phase: 0 = full, 4 = new; light comes from a direction that swings around the moon
    float ph = float(moonPhase) * 0.785398;
    float litFraction = 0.5 + 0.5 * cos(ph);
    if (aM < rM * 1.2) {
        // Local disc coordinates (x right, y up, z toward the viewer)
        vec3 right = normalize(cross(moonV, upV));
        vec3 up2   = cross(right, moonV);
        vec2 uv = vec2(dot(viewDir, right), dot(viewDir, up2)) / rM;
        float r = length(uv);
        float disc = 1.0 - smoothstep(0.92, 1.0, r);
        vec3 n = vec3(uv, sqrt(max(1.0 - r * r, 0.0)));
        vec3 L = vec3(sin(ph), 0.0, cos(ph));
        float lit = smoothstep(-0.06, 0.12, dot(n, L));
        float seas = smoothstep(0.42, 0.62, vnoise3(n * 2.3 + 3.1) * 0.65 + vnoise3(n * 6.0 + 9.7) * 0.35);
        float albedo = 0.9 - 0.32 * seas;
        vec3 moonCol = vec3(0.86, 0.9, 1.0) * albedo * (lit * 0.85 + 0.006); // faint earthshine on the dark side
        float moonUp = smoothstep(-0.1, 0.0, dot(moonV, upV));
        col += moonCol * disc * moonUp;
        cover = disc * moonUp;
    }
    col += vec3(0.30, 0.40, 0.60) * exp(-aM / rM * 1.8) * 0.12 * litFraction * smoothstep(-0.1, 0.05, dot(moonV, upV));

    float vis = aboveHorizon * (1.0 - rainStrength * 0.9);
    return vec4(col * vis, cover * vis);
}
#endif

#if (defined OVERWORLD && defined NIGHT_SKY) || (defined END && defined END_NEBULA)
// Stars: random points on a cube-mapped grid, each with its own twinkle.
// c: direction in the sky's own frame; density: fraction of grid cells with a star.
vec3 starField(vec3 c, float density) {
    vec3 a = abs(c);
    vec2 uv = a.x > a.y && a.x > a.z ? c.yz / a.x : (a.y > a.z ? c.xz / a.y : c.xy / a.z);
    float face = a.x > a.y && a.x > a.z ? sign(c.x) : (a.y > a.z ? 2.0 * sign(c.y) : 3.0 * sign(c.z));
    vec2 g = uv * 140.0;
    vec2 cell = floor(g);
    float h = hash13(vec3(cell, face));
    if (h >= density) return vec3(0.0);
    vec2 pos = vec2(hash13(vec3(cell, face + 11.0)), hash13(vec3(cell, face + 23.0))) * 0.36 + 0.32;
    float d = length(fract(g) - pos);
    float bright = pow(hash13(vec3(cell, face + 37.0)), 4.0) * 3.0 + 0.3;
    float twinkle = 0.65 + 0.35 * sin(frameTimeCounter * (1.5 + h * 300.0) + h * 900.0);
    vec3 tint = mix(vec3(0.75, 0.85, 1.0), vec3(1.0, 0.88, 0.7), hash13(vec3(cell, face + 51.0)));
    return tint * (smoothstep(0.3, 0.0, d) * bright * twinkle);
}
#endif

#if defined OVERWORLD && defined NIGHT_SKY
  #ifdef NIGHT_PLANETS
// A small planet in the night sky (much smaller than the End's): a lit ball seen from far away.
// w and P (where it is) in the stars' frame, rs: its radius in radians, L: where its light comes
// from, a/b: its two colours, bandsF: 0 = blotchy rocky surface, 1 = cloud bands along its
// equator Q, rings: 1 = rings around it in the plane of its equator.
// Returns colour (weighted by how much it covers) and coverage.
vec4 skyPlanet(vec3 w, vec3 P, float rs, vec3 L, vec3 a, vec3 b, float bandsF, vec3 Q, float rings) {
    vec3 col = vec3(0.0);
    float cover = 0.0;
    float d = dot(w, P);
    vec3 off = w - P * d;          // sideways from its centre (radians, near it)
    float x = length(off) / rs;    // in planet radii
    float tP = 1e9;
    if (d > 0.0 && x < 1.0 + 0.003 / rs) {
        vec3 n = normalize(off / rs - P * sqrt(max(1.0 - x * x, 0.0)));
        float lit = max(dot(n, L), 0.0);
        float pat;
        if (bandsF > 0.5) {
            float lat = dot(n, Q);
            pat = vnoise(vec2(lat * 8.0, 0.5)) * 0.6 + vnoise(vec2(lat * 23.0, dot(n, cross(Q, P)) * 5.0)) * 0.4;
        } else pat = vnoise3(n * 3.5) * 0.65 + vnoise3(n * 9.0 + 3.1) * 0.35;
        col = mix(a, b, smoothstep(0.25, 0.75, pat)) * (lit * 0.9 + 0.03);
        col += mix(a, b, 0.5) * pow(x, 4.0) * (0.1 + 0.5 * lit) * 0.6; // thin glow at its edge
        cover = clamp((1.0 - x) * rs / 0.0012 + 0.5, 0.0, 1.0);       // edge about a pixel soft
        col *= cover;
        tP = 1.0 - rs * sqrt(max(1.0 - x * x, 0.0));
    }
    if (rings > 0.5) {
        float denom = dot(w, Q);
        float tR = abs(denom) > 0.0001 ? dot(P, Q) / denom : -1.0;
        if (tR > 0.0) {
            float r = length(w * tR - P) / rs;
            if (r > 1.35 && r < 2.4) {
                float band = 0.5 + 0.5 * sin(r * 30.0) * sin(r * 8.0 + 1.3);
                float gap = smoothstep(1.8, 1.84, r) * (1.0 - smoothstep(1.9, 1.94, r));
                float ra = band * (1.0 - gap * 0.9) * smoothstep(1.35, 1.5, r) * (1.0 - smoothstep(2.2, 2.4, r)) * 0.75;
                vec3 ringCol = mix(a, vec3(0.9, 0.85, 0.75), 0.6) * 0.75;
                if (tR < tP) { col = mix(col, ringCol, ra); cover += ra * (1.0 - cover); }      // in front of it
                else         { col += ringCol * ra * (1.0 - cover); cover += ra * (1.0 - cover); } // behind it
            }
        }
    }
    return vec4(col, cover);
}

// Where planet i is tonight, in the stars' frame (x = toward the sun). Planets stay near the
// sun's path and opposite the sun, so they're up at night, and wander a little from one night
// to the next (like real planets drifting against the stars).
vec3 planetPos(float lon0, float rate, float lat, float i) {
    float lon = 3.14159 + lon0 + 0.35 * sin((float(worldDay) + float(worldTime) / 24000.0) * rate + i * 2.1);
    return normalize(vec3(cos(lon), sin(lon), lat));
}
  #endif

// Night sky: stars, Milky Way and shooting stars, in a frame that turns with the
// sun/moon so the stars wheel across the sky over the night like vanilla's.
vec3 nightSky(vec3 viewDir) {
    float night = (1.0 - smoothstep(-0.18, 0.04, sunHeight())) * (1.0 - rainStrength);
    if (night <= 0.001) return vec3(0.0);

    vec3 w = mat3(gbufferModelViewInverse) * viewDir;
    // Celestial frame: pole = axis the sun orbits around, s = sun direction
    float rr = sunPathRotation * 0.0174533;
    vec3 pole = vec3(0.0, sin(rr), cos(rr));
    vec3 s = mat3(gbufferModelViewInverse) * normalize(sunPosition);
    s = normalize(s - pole * dot(s, pole));
    vec3 q = cross(pole, s);
    vec3 c = vec3(dot(w, s), dot(w, q), dot(w, pole));

    vec3 stars = starField(c, 0.012 * STAR_AMOUNT);

    // Milky Way: a faint, cloudy band along a fixed great circle. The cloudiness is 3D
    // noise on the direction itself, so the pattern has no seam anywhere in the sky.
    vec3 mwN = normalize(vec3(0.35, 0.55, 0.76));
    float band = exp(-pow(dot(c, mwN), 2.0) * 22.0);
    vec3 milky = vec3(0.0);
    if (band > 0.01) {
        float clouds = vnoise3(c * 7.0) * 0.6 + vnoise3(c * 19.0 + 4.0) * 0.4;
        milky = vec3(0.55, 0.6, 1.0) * band * (0.25 + 0.75 * clouds * clouds) * 0.11;
    }

    vec3 col = stars * 0.6 + milky;
  #ifdef NIGHT_PLANETS
    // Three planets, lit from the sun's side, so nearly full: a ringed gas giant, a small rusty
    // red one and a pale teal ice world. They hide the stars behind them.
    {
        vec3 sunC = vec3(1.0, 0.0, 0.0);
        vec3 P1 = planetPos(-0.55, 0.11, 0.06, 1.0), P2 = planetPos(0.45, 0.23, -0.04, 2.0), P3 = planetPos(0.05, 0.07, 0.12, 3.0);
        vec4 p = skyPlanet(c, P1, 0.022 * PLANET_SIZE, normalize(sunC - P1 * 1.6), vec3(0.62, 0.45, 0.30), vec3(0.95, 0.85, 0.62),
                           1.0, normalize(vec3(0.15, 0.35, 0.92)), 1.0);
        col = col * (1.0 - p.a) + p.rgb * 0.55;
        p = skyPlanet(c, P2, 0.008 * PLANET_SIZE, normalize(sunC - P2 * 1.6), vec3(0.45, 0.13, 0.06), vec3(0.85, 0.38, 0.18),
                      0.0, vec3(0.0, 0.0, 1.0), 0.0);
        col = col * (1.0 - p.a) + p.rgb * 0.55;
        p = skyPlanet(c, P3, 0.011 * PLANET_SIZE, normalize(sunC - P3 * 1.6), vec3(0.35, 0.62, 0.70), vec3(0.75, 0.92, 0.95),
                      1.0, normalize(vec3(-0.2, 0.1, 0.97)), 0.0);
        col = col * (1.0 - p.a) + p.rgb * 0.55;
    }
  #endif
    col *= smoothstep(-0.05, 0.25, dot(viewDir, normalize(upPosition)));

#ifdef SHOOTING_STARS
    // One meteor at a random moment in each 15 s window, lasting ~0.8 s
    float slot = floor(frameTimeCounter / 15.0);
    float tIn = frameTimeCounter - slot * 15.0 - hash12(vec2(slot, 1.7)) * 13.0;
    if (tIn > 0.0 && tIn < 0.8) {
        vec3 m0 = normalize(vec3(hash12(vec2(slot, 2.3)) * 2.0 - 1.0, 0.45 + hash12(vec2(slot, 3.9)) * 0.5, hash12(vec2(slot, 5.1)) * 2.0 - 1.0));
        vec3 t = normalize(cross(m0, vec3(hash12(vec2(slot, 6.7)) - 0.5, 0.0, 0.8)));
        vec3 b = cross(m0, t);
        float x = dot(w - m0, t), y = dot(w - m0, b);
        float head = tIn * 0.45;
        float along = clamp((x - (head - 0.14)) / 0.14, 0.0, 1.0) * step(x, head);
        float fade = sin(tIn / 0.8 * 3.14159);
        col += vec3(0.9, 0.95, 1.0) * smoothstep(0.0025, 0.0, abs(y)) * along * along * fade * 2.0;
    }
#endif
    return col * night;
}
#endif

#if defined END && defined END_NEBULA
float fbm3(vec3 p) { return vnoise3(p) * 0.5 + vnoise3(p * 2.03 + 7.1) * 0.3 + vnoise3(p * 4.1 + 3.7) * 0.2; }

  #ifdef END_PLANET
// A huge ringed planet hanging in the End sky, lit by the End's star. w: world view
// direction. Returns colour (already weighted by coverage) and how much sky it covers.
vec4 endPlanet(vec3 w) {
    vec3 P   = normalize(vec3(-0.75, 0.35, -0.35)); // where it hangs (at distance 1), side-lit by the star
    float rs = 0.15;                               // its radius at that distance
    vec3 S   = endStarDir();
    vec3 Rn  = normalize(vec3(0.22, 0.92, -0.32)); // tilt of the rings (= its equator)
    float d = dot(w, P);
    float disc = d * d - (1.0 - rs * rs);
    float tP = (disc > 0.0 && d > 0.0) ? d - sqrt(disc) : 1e9; // only in front of us

    vec3 col = vec3(0.0);
    float cover = 0.0;
    if (tP < 1e8) {
        vec3 n = normalize(w * tP - P);
        float lit = max(dot(n, S), 0.0);
        // Cloud bands run along its latitude, with a little swirl
        float lat = dot(n, Rn);
        float bands = vnoise(vec2(lat * 9.0, 0.5)) * 0.6 + vnoise(vec2(lat * 26.0, dot(n, cross(Rn, P)) * 6.0)) * 0.4;
        vec3 base = mix(vec3(0.16, 0.09, 0.30), vec3(0.72, 0.48, 0.78), smoothstep(0.2, 0.8, bands));
        base = mix(base, vec3(0.12, 0.50, 0.60), smoothstep(0.6, 0.78, bands) * 0.6);
        col = base * (lit * 0.9 + 0.015);
        // Thin atmosphere glowing around the edge, brightest on the lit side
        col += vec3(0.6, 0.4, 1.0) * pow(1.0 - max(dot(n, -w), 0.0), 3.0) * (0.12 + 0.6 * lit);
        cover = smoothstep(0.0, 0.0015, disc); // soft edge
        col *= cover;
    }

    // Rings: where the view ray crosses the ring plane through the planet's centre
    float denom = dot(w, Rn);
    float tR = abs(denom) > 0.0001 ? dot(P, Rn) / denom : -1.0;
    if (tR > 0.0) {
        vec3 rp = w * tR;
        float r = length(rp - P) / rs; // in planet radii
        if (r > 1.3 && r < 2.7) {
            float bandsR = 0.5 + 0.5 * sin(r * 34.0) * sin(r * 9.0 + 1.3);
            float gap = smoothstep(1.86, 1.9, r) * (1.0 - smoothstep(1.98, 2.02, r));
            float a = bandsR * (1.0 - gap * 0.9) * smoothstep(1.3, 1.45, r) * (1.0 - smoothstep(2.45, 2.7, r)) * 0.85;
            // Parts of the rings in the planet's shadow are dark
            vec3 v = P - rp;
            float tc = dot(v, S);
            float lit = (tc > 0.0 && dot(v, v) - tc * tc < rs * rs) ? 0.12 : 1.0;
            vec3 ringCol = mix(vec3(0.78, 0.66, 0.92), vec3(0.95, 0.82, 0.70), smoothstep(1.5, 2.3, r)) * 0.6 * lit;
            if (tR < tP) { col = mix(col, ringCol, a); cover = cover + a * (1.0 - cover); } // in front of the planet
            else         { col += ringCol * a * (1.0 - cover); cover += a * (1.0 - cover); } // behind it
        }
    }
    return vec4(col, cover);
}
  #endif

// The End sky. Returns colour and how much of the vanilla End sky behind it is covered.
// Two-tone nebulae (magenta, violet-teal) with dark dust lanes and bright cores, a faint
// galactic band, many stars plus a few big coloured ones, the End's star, and a ringed planet.
vec4 endSky(vec3 viewDir) {
    vec3 w = mat3(gbufferModelViewInverse) * viewDir;
    float t = frameTimeCounter * 0.003;
    vec3 q = w * 2.2 + vec3(t, 0.0, -t);
    float n1 = fbm3(q), n2 = fbm3(q * 1.6 + 11.3), dust = fbm3(q * 3.2 + 5.0);
    float a = smoothstep(0.47, 0.88, n1), b = smoothstep(0.5, 0.9, n2); // leave dark space between clouds
    vec3 neb = vec3(0.85, 0.20, 0.72) * a * a * 0.30
             + mix(vec3(0.42, 0.20, 1.0), vec3(0.10, 0.62, 0.78), smoothstep(0.45, 0.7, n1)) * b * b * 0.28;
    neb *= 1.0 - smoothstep(0.55, 0.78, dust) * 0.8;      // dark dust lanes
    neb += vec3(1.0, 0.65, 0.95) * pow(a * b, 2.0) * 0.25;  // bright cores where clouds overlap
    float band = exp(-pow(dot(w, normalize(vec3(0.3, 0.85, 0.42))), 2.0) * 16.0);
    neb += vec3(0.5, 0.32, 0.9) * band * (0.03 + 0.09 * n2); // galactic band
    vec3 col = getSky(viewDir) + neb * NEBULA_BRIGHTNESS;

    col += (starField(w, 0.03) * 0.6 + starField(w.zxy, 0.006) * vec3(1.0, 0.75, 1.2) * 1.4) * (1.0 - a * 0.5);

    // The End's star
    float aS = 2.0 * asin(clamp(length(w - endStarDir()) * 0.5, 0.0, 1.0));
    col += vec3(0.9, 0.75, 1.0) * (smoothstep(0.016, 0.012, aS) * 12.0 + exp(-aS * 30.0) * 0.6 + exp(-aS * 7.0) * 0.12);

    float cover = 0.0;
  #ifdef END_PLANET
    vec4 pl = endPlanet(w);
    col = col * (1.0 - pl.a) + pl.rgb;
    cover = pl.a;
  #endif
    return vec4(col, cover);
}
#endif

#if defined OVERWORLD && AURORA > 0
// Northern lights: thin green curtains with purple tops that slowly ripple. A ridged
// noise pattern is drawn on several stacked sky planes, which stretches it into tall streaks.
vec3 aurora(vec3 viewDir) {
    float amount = (1.0 - smoothstep(-0.2, -0.05, sunHeight())) * (1.0 - rainStrength);
  #if AURORA == 1
    amount *= inSnowy; // only in snowy, cold biomes
  #endif
    vec3 w = mat3(gbufferModelViewInverse) * viewDir;
    if (amount < 0.01 || w.y < 0.04) return vec3(0.0);
    float t = frameTimeCounter * 0.03;
    vec2 p0 = w.xz / (w.y + 0.3) * 1.6; // a dome, not a flat plane: no extreme stretching near the horizon
    float region = smoothstep(0.35, 0.65, vnoise(p0 * 0.18 + 3.0 + t * 0.2)); // curtains come and go
    if (region <= 0.0) return vec3(0.0);
    vec3 col = vec3(0.0);
    for (int i = 0; i < 12; i++) {
        float fi = float(i) / 12.0;
        vec2 p = p0 * (1.0 + fi * 0.45);
        float n = vnoise(p * vec2(0.9, 2.2) + vec2(t, -t * 0.6) + vnoise(p * 0.35 + t * 0.4) * 1.5);
        float ridge = pow(1.0 - abs(n * 2.0 - 1.0), 10.0);
        col += mix(vec3(0.1, 1.0, 0.45), vec3(0.65, 0.25, 1.0), smoothstep(0.35, 1.0, fi)) * ridge * (1.0 - fi);
    }
        return col * region * amount * smoothstep(0.04, 0.25, w.y) * 0.035 * AURORA_BRIGHTNESS;
}
#endif

#if defined OVERWORLD && defined RAINBOWS
// x: 0 = red .. 1 = violet
vec3 rainbowSpectrum(float x) {
    return clamp(vec3(smoothstep(0.55, 0.0, x) + smoothstep(0.75, 1.0, x) * 0.35,
                      1.0 - abs(x - 0.42) * 3.2,
                      smoothstep(0.35, 0.85, x)), 0.0, 1.0);
}

// A rainbow opposite the sun for a few minutes after rain stops: the main bow ~42 degrees
// from the point opposite the sun (red outside), and a fainter, reversed second bow ~51 degrees
vec3 rainbow(vec3 viewDir) {
    float sunH = sunHeight();
    float amount = clamp(wetness * 1.5 - rainStrength * 4.0, 0.0, 1.0) * (1.0 - inSnowy)
                 * smoothstep(0.0, 0.1, sunH) * (1.0 - smoothstep(0.55, 0.7, sunH));
    if (amount < 0.01) return vec3(0.0);
    float a  = degrees(acos(clamp(dot(viewDir, -normalize(sunPosition)), -1.0, 1.0)));
    float x1 = (42.3 - a) / 2.0;
    float x2 = (a - 50.5) / 3.0;
    vec3 c = rainbowSpectrum(x1) * smoothstep(-0.15, 0.1, x1) * smoothstep(1.15, 0.9, x1)
           + rainbowSpectrum(x2) * smoothstep(-0.15, 0.1, x2) * smoothstep(1.15, 0.9, x2) * 0.35;
    return c * amount * smoothstep(-0.01, 0.06, dot(viewDir, normalize(upPosition))) * 0.45;
}
#endif
