// Atmospheric depth (the overworld's distance fog), shared by the fog pass (program/composite.glsl,
// or final with FOG_IN_FINAL) and the vanilla clouds (program/textured.glsl), which fog
// themselves. Needs lib/atmosphere.glsl and a lightCol in scope (the sun's or moon's light).

// Average air density along a view ray from height y0 to y1: air thins exponentially with
// height (scale H), so a ray climbing to a mountain top crosses less of it than one along
// the valley floor. Below sea level counts as sea level.
float airDensity(float y0, float y1, float H) {
    float a = max(y0 - 63.0, 0.0), b = max(y1 - 63.0, 0.0);
    float ea = exp(-a / H), eb = exp(-b / H);
    return abs(b - a) < 0.5 ? ea : H * (ea - eb) / (b - a);
}

// Atmospheric depth: the light between you and faraway land. Air scatters blue light most
// (Rayleigh), so distant land turns soft blue and loses contrast; haze near the ground
// (Mie) is whiter and glows warm on the side facing the sun (or orange toward a sunset).
// Faraway land fades into the colour of the sky at the horizon behind it.
vec3 atmosphericDepth(vec3 col, vec3 dir, vec3 playerPos, float dist, float eyeSky, float hazeK, float fogEnd) {
    vec3 upV = gbufferModelView[1].xyz;
    float dy = dot(dir, upV);
    vec3 horizonDir = dy < 0.0 ? normalize(dir - upV * dy) : dir; // looking down: the horizon's colour
    vec3 sky = getSky(horizonDir) * mix(0.08, 1.0, eyeSky);
    vec3 haze = mix(sky, vec3(luma(sky)) * 1.05, 0.5); // haze is whiter than the sky
    float densMul = 1.0;
  #ifdef BIOME_ATMOSPHERE
    // Deserts/badlands/savannas: warm dusty haze; swamps: thick green-grey mist;
    // snowy biomes: crisp, slightly clearer, cooler air. Factors fade in over ~15 s.
    float dry = inDry * (1.0 - rainStrength);
    densMul += dry * 1.6 + inSwamp * 3.0 - inSnowy * 0.3;
    haze = mix(haze, haze * vec3(1.18, 0.98, 0.78), dry * 0.7);
    haze = mix(haze, vec3(luma(haze)) * vec3(0.85, 0.95, 0.75), inSwamp * 0.8);
    haze = mix(haze, haze * vec3(0.92, 0.98, 1.12), inSnowy * 0.6);
    sky  = mix(sky, sky * vec3(0.92, 0.98, 1.12), inSnowy * 0.6);
  #endif
    float y0 = cameraPosition.y, y1 = y0 + playerPos.y;
    // How much air of each kind the ray crosses (rain thickens the haze and greys the air)
    vec3 rayleigh = vec3(0.35, 0.65, 1.2) * 1e-3 * ATMOSPHERIC_DEPTH * (1.0 - rainStrength * 0.7)
                  * airDensity(y0, y1, 120.0) * dist * FOG_DENSITY;
    float mie = hazeK * 0.6 * densMul * (1.0 + rainStrength * 9.0) * airDensity(y0, y1, 45.0) * dist * FOG_DENSITY;
    vec3 trans = exp(-(rayleigh + mie));
    // Sunlight scattered forward by the haze toward you (Henyey-Greenstein, g = 0.7)
    float mu = dot(dir, normalize(shadowLightPosition));
    float hg = 0.51 / (12.566 * pow(1.49 - 1.4 * mu, 1.5));
    vec3 glow = lightCol * hg * 0.12 * ATMOSPHERIC_DEPTH * eyeSky * eyeSky * (1.0 - rainStrength);
    vec3 airlight = mix(haze + glow, sky, rayleigh / max(rayleigh + mie, 1e-6));
    col = col * trans + airlight * (1.0 - trans);
  #ifdef BORDER_FOG
    col = mix(col, sky, smoothstep(fogEnd * 0.65, fogEnd, length(playerPos.xz)));
  #endif
    return col;
}
