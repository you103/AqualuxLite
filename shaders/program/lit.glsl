// Opaque geometry with sun shadows: terrain, entities, block entities, hand.
#include "/lib/settings.glsl"
#include "/lib/uniforms.glsl"
#include "/lib/common.glsl"
#include "/lib/atmosphere.glsl"
#include "/lib/waving.glsl"

varying vec2 texcoord;
varying vec2 lmcoord;
varying vec4 glcolor;
varying vec3 lightCol;
varying vec3 ambientCol;
varying vec3 worldPos;
varying vec3 shadowPos;
varying float NdotL;
varying float emissive;  // 1 = glowing block, 2/3 = ore, 4 = only its bright parts glow
varying float material;  // 1 = leaves, 2 = plants (sunlight shines through), 3 = sparkly (snow, sand, ice),
                         // 4/5 = glossy / metal, -1 = absorbent floor (wood, wool: no puddles)
varying float vertSunShadow; // grass/leaves: sun visibility looked up at the corners (< 0 = per pixel)
varying vec4 spriteBox;      // terrain: this face's texture area in the atlas (centre xy, half size zw)
varying float flicker;       // firelight flicker here (1 = steady); negative = a flame that flickers itself
varying vec3 viewNormalV;
#ifdef DH_PROGRAM
varying vec3 dhNormal;
#endif

#ifdef VSH
#if defined USE_SHADOW_MAP && FOLIAGE_SHADOWS == 0
uniform sampler2DShadow shadowtex1;
uniform sampler2DShadow shadowtex0;
#endif
#ifdef TERRAIN
attribute vec4 mc_Entity;
attribute vec4 mc_midTexCoord;
attribute vec4 at_midBlock; // xyz: offset from this vertex to the center of its block, x64
#endif

void main() {
    texcoord = (gl_TextureMatrix[0] * gl_MultiTexCoord0).xy;
    lmcoord  = normalizeLightmap((gl_TextureMatrix[1] * gl_MultiTexCoord1).xy);
    glcolor  = gl_Color;
    getLightColors(lightCol, ambientCol);

    vec4 viewPos = gl_ModelViewMatrix * gl_Vertex;
#if defined TERRAIN && defined DISTANT_HORIZONS
    // Hand-off to Distant Horizons near the edge of the render distance: whole blocks
    // vanish one by one (in a fixed random order), uncovering the LOD terrain drawn
    // underneath. Doing it per block here keeps "discard" out of the solid-block
    // shader, which Apple GPUs run several times faster.
    vec3 vertPlayer = (gbufferModelViewInverse * viewPos).xyz;
    vec3 blockCenter = vertPlayer + at_midBlock.xyz / 64.0;
    // Only for vertices that really sit on their block (some mods' quads carry a bogus
    // at_midBlock; collapsing those onto a far-off "center" smeared them into long streaks),
    // and only near the edge by the vertex's own distance, never right around the player
    bool dhHandoff = dot(at_midBlock.xyz, at_midBlock.xyz) < 64.0 * 64.0 * 2.25
                  && vanillaFade(vertPlayer) > 0.0
                  && hash13(floor(blockCenter + cameraPosition) + 0.5) < vanillaFade(blockCenter);
#endif
#if defined TERRAIN && (defined WAVING_PLANTS || defined WAVING_LEAVES)
    {
        // (Only swaying vertices go back through the matrices: everything else keeps its exact
        // position, so faces drawn on top of each other stay exactly on top of each other)
        vec3 pp = (gbufferModelViewInverse * viewPos).xyz;
        vec3 wave = getWaving(mc_Entity.x, pp + cameraPosition, at_midBlock.xyz);
        if (dot(wave, wave) > 0.0) viewPos = gbufferModelView * vec4(pp + wave, 1.0);
    }
#endif
#ifdef DH_PROGRAM
    gl_Position  = dhProjection * viewPos;
#else
    gl_Position  = gl_ProjectionMatrix * viewPos;
#endif
#if defined TERRAIN && !defined SOLID_PASS && !defined DH_PROGRAM
    // Overlays drawn over a block face (the grass on a grass block's sides, connected-texture
    // overlays from resource packs) are cutout quads lying exactly on the solid face below.
    // The two are drawn by different programs, and the tiniest rounding difference makes them
    // fight pixel by pixel (a grainy "wood grain" pattern up close). A nudge of a few depth
    // steps toward the camera lets the overlay always win, as it does in vanilla.
    gl_Position.z -= 1e-6 * gl_Position.w;
#endif

    vec3 normal    = normalize(gl_NormalMatrix * gl_Normal);
    viewNormalV    = normal;
    vec3 playerPos = (gbufferModelViewInverse * viewPos).xyz;
    worldPos = playerPos + cameraPosition;

#ifdef END
    vec3 lightDir = endStarDirView(); // the End's star
#else
    vec3 lightDir = normalize(shadowLightPosition);
#endif
    NdotL    = dot(normal, lightDir);
    emissive = 0.0;
    material = 0.0;
#ifdef TERRAIN
    spriteBox = vec4(mc_midTexCoord.xy, abs(texcoord - mc_midTexCoord.xy));
#else
    spriteBox = vec4(0.0);
#endif
    bool foliage = false;
    bool flame = false;
#ifdef TERRAIN
    float id = mc_Entity.x;
    if (isPlantId(id))                { NdotL = 0.65; foliage = true; material = 2.0; }               // plants
    else if (abs(id - 10004.0) < 0.5) { NdotL = NdotL * 0.45 + 0.55; foliage = true; material = 1.0; } // leaves
    else if (abs(id - 10003.0) < 0.5) { emissive = 1.0; }
    else if (abs(id - 10020.0) < 0.5) { emissive = 1.0; flame = true; } // torches, lanterns, fire, campfires
    else if (abs(id - 10014.0) < 0.5) { material = 3.0; }
    else if (abs(id - 10017.0) < 0.5) { material = 4.0; } // glossy
    else if (abs(id - 10018.0) < 0.5) { material = 5.0; } // metal / gem
    else if (abs(id - 10019.0) < 0.5) { material = -1.0; } // wood, wool, carpet: no puddles
  #ifdef GLOWING_ORES
    else if (abs(id - 10012.0) < 0.5) { emissive = 2.0; } // ore on stone/deepslate
    else if (abs(id - 10013.0) < 0.5) { emissive = 3.0; } // ore on netherrack
  #endif
  #ifdef EXTRA_GLOWING_BLOCKS
    if (abs(id - 10015.0) < 0.5 || abs(id - 10016.0) < 0.5) emissive = 4.0; // glow berries, amethyst, sculk...
    if (abs(id - 10021.0) < 0.5) { emissive = 4.0; flame = true; }            // candles, lit furnaces
  #endif
#endif
#ifdef DH_PROGRAM
    dhNormal = mat3(gbufferModelViewInverse) * normal;
    if (dhMaterialId == DH_BLOCK_LEAVES) NdotL = NdotL * 0.45 + 0.55;
    else if (dhMaterialId == DH_BLOCK_ILLUMINATED || dhMaterialId == DH_BLOCK_LAVA) emissive = 1.0;
#endif

    // (Only where torch light reaches, or while holding a light: most vertices skip it)
    flicker = 1.0;
#ifndef DH_PROGRAM
    if (lmcoord.x > 0.02 || flame || max(heldBlockLightValue, heldBlockLightValue2) > 0)
        flicker = fireFlicker(worldPos) * (flame ? -1.0 : 1.0);
#endif

    shadowPos = vec3(0.0);
#ifdef USE_SHADOW_MAP
    // Normal-offset bias scaled by the local shadow texel size
    vec3 wNormal = mat3(gbufferModelViewInverse) * normal;
    vec3 wLight  = mat3(gbufferModelViewInverse) * lightDir;
    vec3 sc = (shadowProjection * (shadowModelView * vec4(playerPos, 1.0))).xyz;
    float f = distortFactor(sc.xy);
    float texelWorld = 2.0 * shadowDistance / float(shadowMapResolution);
    float offs = texelWorld * f * f / (1.0 - SHADOW_DISTORT) * 1.25 + 0.01;
    // Push further off the surface when light grazes it: the shadow map's texels stretch
    // across such surfaces, which otherwise causes self-shadow speckles ("shadow acne")
    float nl = clamp(dot(normal, lightDir), 0.0, 1.0);
    offs *= 1.0 + SHADOW_GRAZE_OFFSET * sqrt(1.0 - nl * nl);
    playerPos += (foliage ? wLight : wNormal) * offs;
    // Grass, flowers and crops are crossed flat pictures: a point on one half, nudged only a
    // little toward the sun, often lands in the shadow of the other half, and as the plant
    // sways that flips on and off (black flicker, worst with Fast foliage shadows, where one
    // corner flipping darkens the whole plant). Look past the plant's own block instead.
    // Shadows of trees, walls and other plants still fall on it.
    if (material > 1.5 && material < 2.5) playerPos += wLight * 0.6;
    shadowPos = (shadowProjection * (shadowModelView * vec4(playerPos, 1.0))).xyz;
#endif
    vertSunShadow = -1.0;
#if defined USE_SHADOW_MAP && FOLIAGE_SHADOWS == 0
    if (foliage) {
        // Grass and leaves: look the shadow up once per corner instead of once per pixel.
        // Their pixels are expensive (they can be cut out), and the faces are small.
        float edge = max(abs(shadowPos.x), abs(shadowPos.y));
        float fallback = smoothstep(0.80, 0.95, lmcoord.y);
        vertSunShadow = fallback;
        if (edge < 1.0) {
            vec3 sp = distortShadow(shadowPos) * 0.5 + 0.5;
            float depthPerBlock = 0.125 * abs(shadowProjection[2][2]);
            sp.z -= 0.08 * depthPerBlock;
            float s = shadow2DLod(shadowtex1, sp, 0.0).x;
            // Light reaching it through water or glass: leave it to the detailed per-pixel path.
            // (Not checked for leaves, which are hardly ever under water or glass: it would
            // be a second look-up for every corner of every leaf.)
  #ifdef TRANSLUCENT_SHADOWS
            if (s > 0.0 && material > 1.5 && shadow2DLod(shadowtex0, vec3(sp.xy, sp.z - 0.5 * depthPerBlock), 0.0).x < 0.5) vertSunShadow = -1.0;
            else
  #endif
            vertSunShadow = mix(s, fallback, smoothstep(0.85, 1.0, edge));
        }
    }
#endif
#if defined TERRAIN && defined DISTANT_HORIZONS
    // Every vertex of a handed-off block collapses onto the block's center, so its faces
    // have zero area and aren't drawn. (Done at the end: an early "return" here breaks
    // the shader on Apple's compiler.)
    if (dhHandoff) gl_Position = gl_ProjectionMatrix * (gbufferModelView * vec4(blockCenter, 1.0));
#endif
#ifdef TAA
    taaJitter(gl_Position);
#endif
}
#endif

#ifdef FSH
uniform sampler2D gtexture;
#ifdef USE_SHADOW_MAP
uniform sampler2DShadow shadowtex1;
uniform sampler2DShadow shadowtex0;
uniform sampler2D shadowcolor0;
#include "/lib/shadows.glsl"
#endif
#include "/lib/water.glsl"
#include "/lib/lighting.glsl"
#if defined WET_SURFACES && defined OVERWORLD
#include "/lib/rain.glsl"
#endif
#ifdef BUMPY_BLOCKS
uniform ivec2 atlasSize;
#endif
#if defined SHINY_BLOCKS && defined TERRAIN && !defined DH_PROGRAM
  #ifdef SHINY_REFLECTIONS
    #define SHINY_SSR
  #endif
#include "/lib/shiny.glsl"
#endif
// Resource packs with PBR material maps (labPBR 1.3). Where a block's texture has no map, Iris
// fills in a flat bump map and an all-zero material map, which change nothing here.
#if PBR_MAPS > 0 && !defined DH_PROGRAM
  #define PBR_ON
uniform sampler2D normals;  // bump map: red/green = tilt, blue = ambient occlusion, alpha = height
  #if PBR_MAPS > 1
    #define PBR_SPECULAR
uniform sampler2D specular; // material map: red = smoothness, green = reflectance or metal type,
                            // blue = porosity / subsurface scattering, alpha = glow
    #if !(defined SHINY_BLOCKS && defined TERRAIN)
#include "/lib/shiny.glsl"
    #endif
// labPBR's predefined metals (green 230-237: iron, gold, aluminium, chrome, copper, lead,
// platinum, silver), their reflectance tinted a little by the texture so its detail shows;
// 238-255: a metal the colour of its texture
vec3 labMetalF0(float g, vec3 alb) {
    vec3 f0 = alb;
    if (g < 237.5) {
        f0 = g < 230.5 ? vec3(0.56, 0.57, 0.58) : g < 231.5 ? vec3(1.00, 0.71, 0.29)
           : g < 232.5 ? vec3(0.91, 0.92, 0.92) : g < 233.5 ? vec3(0.55, 0.56, 0.55)
           : g < 234.5 ? vec3(0.95, 0.64, 0.54) : g < 235.5 ? vec3(0.63, 0.63, 0.66)
           : g < 236.5 ? vec3(0.67, 0.64, 0.58) : vec3(0.95, 0.93, 0.88);
        f0 *= 0.65 + 0.35 * smoothstep(0.0, 0.5, luma(alb));
    }
    return f0;
}
  #endif
#endif

// Surface directions from screen-space derivatives (no tangent attribute needed):
// columns = direction of increasing texture u, of increasing v, and the normal
mat3 cotangentFrame(vec3 N, vec3 p, vec2 uv) {
    vec3 dp1 = dFdx(p), dp2 = dFdy(p);
    vec2 duv1 = dFdx(uv), duv2 = dFdy(uv);
    vec3 dp2perp = cross(dp2, N), dp1perp = cross(N, dp1);
    vec3 T = dp2perp * duv1.x + dp1perp * duv2.x;
    vec3 B = dp2perp * duv1.y + dp1perp * duv2.y;
    float invmax = inversesqrt(max(max(dot(T, T), dot(B, B)), 1e-20));
    return mat3(T * invmax, B * invmax, N);
}

// Direction of the main light in view space (sun/moon, or the End's star)
vec3 mainLightDir() {
#ifdef END
    return endStarDirView();
#else
    return normalize(shadowLightPosition);
#endif
}

#if defined PARALLAX && defined PBR_ON && defined TERRAIN
  #define POM_ON
// Parallax: the pack's height map (bump map alpha: 1 = top, 0 = deepest) is treated as real
// relief PARALLAX_DEPTH blocks deep. The view ray is marched down into it to find which
// texture pixel it really hits, so stones stand out and gaps sink in as you move around.
// All reads use the face's own texture gradients (the shifted coordinate jumps where it
// wraps, which would otherwise pick a tiny mipmap there: a seam).
vec2 pomWrap(vec2 uv) { // stay inside this face's texture; it tiles
    vec2 lo = spriteBox.xy - spriteBox.zw, size = 2.0 * spriteBox.zw;
    return lo + fract((uv - lo) / size) * size;
}
float pomHeight(vec2 uv, vec2 dx, vec2 dy) {
    return texture2DGradARB(normals, pomWrap(uv), dx, dy).a;
}
// Returns the shifted texture coordinate; hitDepth = how far below the top it hit (0..1)
vec2 parallaxMap(vec2 uv, vec3 Vt, float strength, vec2 dx, vec2 dy, out float hitDepth) {
    hitDepth = 0.0;
    // Texture units per block of sideways travel (one face texture spans one block)
    vec2 perBlock = 2.0 * spriteBox.zw;
    vec2 maxShift = Vt.xy / max(-Vt.z, 0.12) * PARALLAX_DEPTH * strength * perBlock;
    // More steps when looking along the surface, where the ray crosses more texture
    float steps = floor(mix(float(PARALLAX_QUALITY) * 0.35, float(PARALLAX_QUALITY), 1.0 - abs(Vt.z)));
    float dl = 1.0 / steps;
    vec2 duv = maxShift * dl;
    float layer = 1.0;
    float h = pomHeight(uv, dx, dy);
    vec2 prevUv = uv;
    float prevLayer = layer, prevH = h;
    for (int i = 0; i < PARALLAX_QUALITY; i++) {
        if (h >= layer) break;
        prevUv = uv; prevLayer = layer; prevH = h;
        uv += duv; layer -= dl;
        h = pomHeight(uv, dx, dy);
    }
    // Between the last step above the surface and the first one below it: where they cross
    float above = prevLayer - prevH, below = h - layer;
    float t = above + below > 1e-5 ? above / (above + below) : 0.0;
    uv = mix(prevUv, uv, t);
    hitDepth = 1.0 - mix(prevLayer, layer, t);
    return uv;
}
// Sunlight left at a parallax hit: march up toward the light; any higher texture pixel in
// the way shades it (softly, by how far it sticks out above the ray)
float parallaxShadow(vec2 uv, float hitDepth, vec3 Lt, float strength, vec2 dx, vec2 dy) {
    if (Lt.z <= 0.02 || hitDepth < 0.004) return 1.0;
    vec2 perBlock = 2.0 * spriteBox.zw;
    const int STEPS = 16;
    float dl = max(hitDepth, 0.05) / float(STEPS);
    vec2 duv = Lt.xy / Lt.z * PARALLAX_DEPTH * strength * perBlock * dl;
    float layer = 1.0 - hitDepth, blocked = 0.0;
    for (int i = 1; i <= STEPS; i++) {
        uv += duv; layer += dl;
        if (layer > 1.0) break;
        blocked = max(blocked, (pomHeight(uv, dx, dy) - layer) * 12.0);
    }
    return 1.0 - clamp(blocked, 0.0, 1.0);
}
#endif

void main() {
    vec2 tc = texcoord; // (where the textures are read: parallax shifts it)
#ifdef POM_ON
    vec2 tdx = dFdx(texcoord), tdy = dFdy(texcoord);
    vec3 pomVp = (gbufferModelView * vec4(worldPos - cameraPosition, 1.0)).xyz;
    mat3 pomTbn = cotangentFrame(normalize(viewNormalV), pomVp, texcoord);
    vec3 pomT = normalize(pomTbn[0]), pomB = normalize(pomTbn[1]), pomN = pomTbn[2];
    // Fades out with distance; not on leaves and plants (material 1/2): thin cutouts with
    // nothing to sink into
    float pomFade =(1.0 - smoothstep(float(PARALLAX_DISTANCE) * 0.7, float(PARALLAX_DISTANCE), length(pomVp)))
            * (material > 0.5 && material < 2.5 ? 0.0 : 1.0);
    float pomDepth = 0.0;
    if (pomFade > 0.0) {
        vec3 Vv = normalize(pomVp);
        vec3 Vt = vec3(dot(Vv, pomT), dot(Vv, pomB), dot(Vv, pomN));
        if (Vt.z < -0.01) tc = pomWrap(parallaxMap(texcoord, Vt, pomFade, tdx, tdy, pomDepth));
    }
  #ifdef PARALLAX_SHADOWS
    if (pomDepth > 0.004) {
        vec3 Lv = mainLightDir();
        gPomShadow = parallaxShadow(tc, pomDepth, vec3(dot(Lv, pomT), dot(Lv, pomB), dot(Lv, pomN)), pomFade, tdx, tdy);
    }
  #endif
  #define SAMPLE_TC(s) texture2DGradARB(s, tc, tdx, tdy)
#else
  #define SAMPLE_TC(s) texture2D(s, tc)
#endif
#ifdef DH_PROGRAM
    if (insideVanillaRange(worldPos - cameraPosition)) discard;
    // LODs have no textures: add quarter-block value noise so they don't look flat
    vec3 cell = mod(floor((worldPos - dhNormal * 0.02) * 4.0), 256.0);
    float n = fract(sin(dot(cell, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
    vec4 albedo = vec4(glcolor.rgb * (0.94 + n * 0.12), 1.0);
#else
    vec4 albedo = SAMPLE_TC(gtexture) * glcolor;
  #ifndef SOLID_PASS
    // Cutout blocks (leaves, grass, flowers...). Solid blocks skip this: a shader that can
    // discard pixels stops the GPU from skipping hidden surfaces.
    if (albedo.a < 0.1) discard;
  #endif
#endif
#ifdef ENTITY
    albedo.rgb = mix(albedo.rgb, entityColor.rgb, entityColor.a);
#endif
    vec3 alb = toLinear(albedo.rgb);
#ifdef PBR_ON
    vec4 nrmTex = SAMPLE_TC(normals);
    vec2 nxy = nrmTex.rg * 2.0 - 1.0;
    // (not Iris's flat stand-in, and a real tilt: a blank read gives an impossible one)
    bool hasNormalMap = maxOf(abs(nrmTex.rgb - vec3(127.0 / 255.0, 127.0 / 255.0, 1.0))) + (1.0 - nrmTex.a) > 0.6 / 255.0
                     && dot(nxy, nxy) < 1.1;
#endif
#ifdef PBR_SPECULAR
    vec4 spcTex = SAMPLE_TC(specular);
    bool hasSpec = dot(spcTex, vec4(1.0)) > 0.5 / 255.0;
    float pbrSmooth = spcTex.r;
    float f0i = spcTex.g * 255.0, bChan = spcTex.b * 255.0;
    bool pbrMetal = f0i > 229.5;
    float porosity = bChan < 64.5 ? bChan / 64.0 : 0.0;
    float pbrSSS = bChan > 64.5 ? (bChan - 65.0) / 190.0 : 0.0;
    float pbrEm = spcTex.a * 255.0 < 254.5 ? spcTex.a * (255.0 / 254.0) : 0.0; // (255 = no glow)
    bool pbrGlow = hasSpec && pbrEm > 0.1 && emissive < 0.5; // (glowing spots for Glow Light)
#endif
    float m  = maxOf(albedo.rgb);
    float em = emissive * (0.3 + 2.4 * m * m);
#ifdef GLOWING_ORES
    if (emissive > 1.5 && emissive < 3.5) {
        // Ores: only the gem/metal spots glow, not the rock around them. Spots are the
        // colourful pixels on grey stone, or the bright ones on dark red netherrack.
        float spot = emissive < 2.5
            ? smoothstep(0.22, 0.45, (m - minOf(albedo.rgb)) / max(m, 0.01)) * smoothstep(0.12, 0.3, m)
            : smoothstep(0.42, 0.62, luma(albedo.rgb));
        // A slow shimmer drifting across the ore's pixels
        float shimmer = 0.7 + 0.3 * sin(frameTimeCounter * 2.2 + dot(floor(worldPos * 16.0), vec3(1.7, 2.3, 3.1)));
        em = spot * shimmer * ORE_GLOW_STRENGTH * 0.5;
    }
#endif
#ifdef EXTRA_GLOWING_BLOCKS
    // Only the bright parts glow: crystals, flames, lit redstone, berries, sculk tendrils
    if (emissive > 3.5) em = smoothstep(0.55, 0.85, m) * 1.6;
#endif
#ifdef PBR_SPECULAR
    if (hasSpec) em = max(em, pbrEm * 2.0 * PBR_EMISSION); // the pack's own glow map
#endif
    em *= EMISSIVE_STRENGTH;
    gFlicker = abs(flicker);
    if (flicker < 0.0) em *= gFlicker; // flames flicker along with the light they give

    vec3 N = normalize(viewNormalV); // may get bumpy below
#if defined PBR_ON || (defined BUMPY_BLOCKS && defined TERRAIN && !defined DH_PROGRAM)
    vec3 vp = (gbufferModelView * vec4(worldPos - cameraPosition, 1.0)).xyz;
    mat3 tbn = cotangentFrame(N, vp, texcoord);
#endif
#ifdef PBR_ON
    if (hasNormalMap) {
        // The pack's bump map (labPBR: green points to the top of the texture)
        vec3 nT = vec3(nxy * PBR_NORMAL_STRENGTH, sqrt(max(1.0 - dot(nxy, nxy), 0.0)));
        N = normalize(tbn * vec3(nT.x, -nT.y, nT.z));
        if (material < 0.5 || material > 2.5) gLightingNdotL = dot(N, mainLightDir()); // (grass and leaves keep their soft lighting)
        gAO = max(mix(1.0, nrmTex.b, PBR_AO_STRENGTH), 0.0);
    }
#endif
#if defined BUMPY_BLOCKS && defined TERRAIN && !defined DH_PROGRAM
    {
        // Fake relief from the block's own texture: brighter texture pixels count as raised.
        // Each pixel compares its texture brightness with the texture 1/16 block right and down
        // (one pixel in a normal 16x pack; HD packs are compared at the same spacing, using
        // their averaged smaller copies), staying inside this block's texture. Only up close,
        // where texture pixels are bigger than screen pixels, so it stays stable.
        float texPerBlock = length(dFdx(texcoord) * vec2(atlasSize)) / max(length(dFdx(vp)), 1e-5);
        float stepT = max(floor(texPerBlock / 16.0 + 0.5), 1.0);
        float bump = (1.0 - smoothstep(14.0, 20.0, length(vp))) * BUMP_STRENGTH * step(material, 0.5) * step(emissive, 0.5);
  #ifdef PBR_ON
        if (hasNormalMap) bump = 0.0; // (the pack's own bump map is used instead)
  #endif
        if (bump > 0.0) {
            vec2 texel = 1.0 / vec2(atlasSize), cellT = texel * stepT;
            vec2 c  = (floor(texcoord / cellT) + 0.5) * cellT;
            vec2 lo = spriteBox.xy - spriteBox.zw + 0.5 * texel, hi = spriteBox.xy + spriteBox.zw - 0.5 * texel;
            float h  = luma(albedo.rgb), hx, hy;
            if (stepT < 1.5) {
                hx = luma(texture2D(gtexture, clamp(c + vec2(cellT.x, 0.0), lo, hi)).rgb * glcolor.rgb);
                hy = luma(texture2D(gtexture, clamp(c + vec2(0.0, cellT.y), lo, hi)).rgb * glcolor.rgb);
            } else {
                float lod = log2(stepT);
                h  = luma(texture2DLod(gtexture, clamp(c, lo, hi), lod).rgb * glcolor.rgb);
                hx = luma(texture2DLod(gtexture, clamp(c + vec2(cellT.x, 0.0), lo, hi), lod).rgb * glcolor.rgb);
                hy = luma(texture2DLod(gtexture, clamp(c + vec2(0.0, cellT.y), lo, hi), lod).rgb * glcolor.rgb);
            }
            N = normalize(tbn * vec3((h - hx) * 2.5 * bump, (h - hy) * 2.5 * bump, 1.0));
            gLightingNdotL = dot(N, mainLightDir());
            alb *= 1.0 - (1.0 - smoothstep(0.1, 0.6, h)) * 0.12 * bump; // crevices a touch darker
        }
    }
#endif
#if defined SNOW_ACCUMULATION && defined TERRAIN && defined OVERWORLD && !defined DH_PROGRAM
    {
        // Snowfall in cold biomes slowly whitens the tops of blocks under open sky (patchy
        // at first, then complete), and it melts away again after the snow stops
        float amt = inSnowy * smoothstep(0.1, 0.6, wetness) * smoothstep(0.88, 0.97, lmcoord.y);
        if (amt > 0.001 && emissive < 0.5 && (material < 1.5 || material > 2.5)) {
            float up = smoothstep(0.5, 0.95, (mat3(gbufferModelViewInverse) * normalize(viewNormalV)).y);
            float n = vnoise(worldPos.xz * 2.3) * 0.5 + vnoise(worldPos.xz * 7.1 + 3.0) * 0.5;
            float snow = smoothstep(0.55, 0.75, n + amt * 0.9 - 0.45) * up * smoothstep(0.0, 0.3, amt);
            alb = mix(alb, vec3(0.80, 0.84, 0.90), snow);
        }
    }
#endif

#if defined WET_SURFACES && defined OVERWORLD
    // ---- Rain (lib/rain.glsl): soaked, darker surfaces + puddles in the low spots ----
    vec3 wNrm = mat3(gbufferModelViewInverse) * normalize(viewNormalV);
    float wet = surfaceWetness(lmcoord.y, wNrm);
    float puddle = 0.0, damp = 0.0;
    if (wet > 0.001) {
  #ifdef TERRAIN
        float up = smoothstep(0.8, 0.98, wNrm.y);
        if (up > 0.0 && material > -0.5) { // (wood, wool and carpet soak it up instead)
            // This texel's brightness against its block's average (the 1x1 mipmap of its texture;
            // the explicit level matters: the face-wide coordinate gives the GPU nothing to pick by)
            float rel = luma(albedo.rgb) - luma(texture2DLod(gtexture, spriteBox.xy, 4.0).rgb * glcolor.rgb);
            vec2 pc = puddleCover(worldPos.xz, rel);
            puddle = pc.x * up;
            damp   = pc.y * up;
        }
  #endif
        // Soaked materials turn darker and richer (polished stone and metal hardly at all), the
        // ground around a puddle the most, and the ground under it darker still
        float soak = clamp(wet + damp * 0.4, 0.0, 1.0) * (material > 3.5 ? 0.3 : 1.0);
  #ifdef PBR_SPECULAR
        if (hasSpec) soak *= pbrMetal ? 0.3 : (bChan < 64.5 ? 0.35 + 0.65 * porosity : 1.0); // (porous blocks darken most)
  #endif
        alb = mix(alb, pow(alb, vec3(1.45)) * 0.8, soak);
        alb *= 1.0 - puddle * 0.2;
    }
#endif
#if defined USE_SHADOW_MAP && FOLIAGE_SHADOWS == 0
    gPrecomputedSunShadow = vertSunShadow;
#endif
#ifdef PBR_SPECULAR
    vec3 irr = shadeSurface(vec3(1.0), lmcoord, NdotL, shadowPos, worldPos, lightCol, ambientCol, em); // light arriving (and glow)
    vec3 col = alb * irr;
#else
    vec3 col = shadeSurface(alb, lmcoord, NdotL, shadowPos, worldPos, lightCol, ambientCol, em);
#endif
    float puddleMirror = 0.0; // left for the sky pass, which reflects the surroundings in it
#if defined WET_SURFACES && defined OVERWORLD
    if (wet > 0.001) {
        vec3 vPos = (gbufferModelView * vec4(worldPos - cameraPosition, 1.0)).xyz;
        vec3 V = normalize(vPos);
        vec3 upV = gbufferModelView[1].xyz;
        vec3 Nr = normalize(mix(N, upV, puddle)); // puddles are flat, still water
  #ifdef RAIN_RIPPLES
        // Raindrops make rings on the puddles
        vec2 rp = rainRipple(worldPos.xz, frameTimeCounter) * 0.3 * rainStrength * (1.0 - inSnowy) * puddle;
        Nr = normalize(Nr + mat3(gbufferModelView) * vec3(rp.x, 0.0, rp.y));
  #endif
  #if defined SPLASH_RIPPLES && defined TERRAIN
        if (puddle > 0.001) { vec2 fr = wakeRipple(worldPos, 0.0).xy * puddle; Nr = normalize(Nr + mat3(gbufferModelView) * vec3(fr.x, 0.0, fr.y)); }
  #endif
        vec3 R = reflect(V, Nr);
        float below = dot(R, upV);
        if (below < 0.0) R -= 2.0 * below * upV;
        // A thin water film is rough (a soft, dim sheen that only shows at low angles); a
        // puddle is a smooth mirror. Rough surfaces reflect less even at low angles.
        float rough = mix(0.5, 0.04, puddle);
        float F = 0.02 + (max(1.0 - rough, 0.02) - 0.02) * pow(1.0 - clamp(dot(Nr, -V), 0.0, 1.0), 5.0);
        vec3 sky = getSky(R) * smoothstep(0.9, 1.0, lmcoord.y); // (walls and roofs nearby hide the sky)
        col = mix(col, sky, F * wet * 0.35 * (1.0 - puddle));
  #ifdef PUDDLE_REFLECTIONS
        puddleMirror = puddle;
  #else
        col = mix(col, sky, F * puddle);
  #endif
        // The sun or moon glinting off the wet surface: broad on damp ground, sharp on puddles
        float spec = ggx(max(dot(Nr, normalize(mainLightDir() - V)), 0.0), rough);
        col += lightCol * (min(spec, 30.0) * F * gSunVisibility * max(wet, puddle) * 0.6);
    }
#endif
#if defined OVERWORLD && !defined DH_PROGRAM
    vec3 Lw = mat3(gbufferModelViewInverse) * normalize(shadowLightPosition);
    if (LEAF_TRANSLUCENCY > 0.0 && material > 0.5 && material < 2.5) {
        // Sunlight shining through leaves and grass toward the camera (only where the sun
        // actually reaches them)
        float back = pow(max(dot(normalize(worldPos - cameraPosition), Lw), 0.0), 5.0);
        col += alb * lightCol * (back * 1.6 + 0.12) * gSunVisibility * LEAF_TRANSLUCENCY * (material < 1.5 ? 1.0 : 0.6);
    }
    if (SNOW_SPARKLE > 0.0 && material > 2.5 && material < 3.5) {
        // Glints on single texture pixels that switch on and off as the viewing angle
        // changes, so snow and sand twinkle while you move
        vec3 nW = mat3(gbufferModelViewInverse) * normalize(viewNormalV);
        vec3 texel = floor((worldPos - nW * 0.01) * 16.0);
        vec3 vd = normalize((texel + 0.5) / 16.0 - cameraPosition);
        float glint = smoothstep(0.988, 0.998, hash13(texel * 0.731 + floor(vd * 30.0) * 13.37));
        col += lightCol * glint * gSunVisibility * max(dot(nW, Lw), 0.0) * SNOW_SPARKLE * 4.0;
    }
#endif
#ifdef PBR_SPECULAR
    if (hasSpec) {
  #if defined OVERWORLD
        if (pbrSSS > 0.0 && (material < 0.5 || material > 2.5)) {
            // Light glowing through thin or translucent material (the pack marks which)
            float back = pow(max(dot(normalize(worldPos - cameraPosition), mat3(gbufferModelViewInverse) * mainLightDir()), 0.0), 5.0);
            col += alb * lightCol * (back * 0.8 + 0.06) * gSunVisibility * pbrSSS * PBR_SUBSURFACE;
        }
  #endif
        // Reflections from the pack's material map: smooth surfaces mirror the sky and ground,
        // rough ones a blur that is about the light arriving here; metals only reflect
        vec3 V = normalize(vp);
        float NdotV = clamp(dot(N, -V), 0.0, 1.0);
        float rough = 1.0 - pbrSmooth; // (perceptual roughness)
        vec3 F0 = pbrMetal ? labMetalF0(f0i, alb) : vec3(spcTex.g);
        vec3 F = clamp((F0 + (max(vec3(1.0 - rough), F0) - F0) * pow(1.0 - NdotV, 5.0)) * REFLECTION_STRENGTH, 0.0, 1.0);
        vec3 env = irr;
        if (pbrSmooth > 0.45 || pbrMetal) {
            vec3 R = reflect(V, N);
            vec3 sharp = shinyEnvironment(R, getSky(R), smoothstep(0.6, 1.0, lmcoord.y), lightCol, ambientCol);
            env = mix(sharp, irr, smoothstep(0.1, 0.6, rough));
        }
        col = pbrMetal ? env * F : mix(col, env, F);
        // The sun's (or moon's, or End star's) highlight
  #if defined OVERWORLD || defined END
        vec3 Ld = mainLightDir();
        float D = ggx(max(dot(N, normalize(Ld - V)), 0.0), max(rough, 0.03));
        col += lightCol * F * (min(D * 0.8, 25.0) * max(dot(N, Ld), 0.0) * gSunVisibility);
  #endif
    }
#endif
#if defined SHINY_BLOCKS && defined TERRAIN && !defined DH_PROGRAM
    float shinyCode = 0.0; // (Shiny Reflections: tells the sky pass to add this block's reflection)
  #ifdef PBR_SPECULAR
    if (material > 3.5 && !hasSpec) { // (a pack's material map takes over)
  #else
    if (material > 3.5) {
  #endif
        // Glossy blocks: a Fresnel reflection of the sky plus a sharp highlight from the
        // sun, moon or End star. Metals and gems tint both with their own colour.
        bool metal = material > 4.5;
        vec3 V = normalize((gbufferModelView * vec4(worldPos - cameraPosition, 1.0)).xyz);
        float k = shinyReflectance(dot(N, -V), metal);
        float skyVis = smoothstep(0.6, 1.0, lmcoord.y);
        vec3 tint = metal ? alb * 1.6 + 0.05 : vec3(1.0);
        vec3 spec = vec3(0.0);
  #if defined OVERWORLD || defined END
        spec = lightCol * tint * min(ggx(max(dot(N, normalize(mainLightDir() - V)), 0.0), metal ? 0.32 : 0.22) * 0.02, 8.0)
             * gSunVisibility * REFLECTION_STRENGTH;
  #endif
  #ifdef SHINY_SSR
        if (puddleMirror <= 0.001) {
            // The sky pass mixes the reflection in (it can see what's around the block), so
            // leave it the block's average colour and sky light; the highlight is scaled up
            // to come out the same once the reflection is mixed over it
            vec3 avg = toLinear(texture2DLod(gtexture, spriteBox.xy, 4.0).rgb * glcolor.rgb);
            shinyCode = encodeShiny(metal, skyVis, avg, ign(gl_FragCoord.xy));
            col += spec / (1.0 - k);
        } else
  #endif
        {
            vec3 R = reflect(V, N);
            vec3 refl = shinyEnvironment(R, getSky(R), skyVis, lightCol, ambientCol);
            col = mix(col, refl * tint, k) + spec;
        }
    }
#endif

#if defined HAND && defined WATER_SCREEN_EFFECTS
    // Clear the water mask under the hand so composite's water doesn't paint over it
    /* DRAWBUFFERS:06 */
    gl_FragData[0] = vec4(col, albedo.a);
    gl_FragData[1] = vec4(0.0);
#else
    /* DRAWBUFFERS:0 */
    // (Puddles: alpha 2..3 tells the sky pass how much of it is a mirror. Solid and cutout
    // blocks aren't blended, and the sky pass overwrites alpha, so nothing else sees it.)
    // Shiny blocks: alpha < 0 or > 3.5 (lib/shiny.glsl)
    float outA = albedo.a;
  #if defined GLOW_LIGHT_PASS && defined TERRAIN && !defined DH_PROGRAM
    // Glow light: glowing spots are marked 1.5 (not flames: they light things in vanilla
    // already); everything else passes on how light its colour is, as 0.6..1 (solid and
    // cutout blocks aren't blended, and the sky pass hands it on). It must stay above 0.5:
    // Iris throws away pixels of cutout blocks (leaves, lanterns, grass...) whose alpha is
    // below that, and pixels that should go keep their own alpha so they still do.
    bool glowSpot = emissive > 1.5;
    #ifdef PBR_SPECULAR
    glowSpot = glowSpot || pbrGlow;
    #endif
    if (albedo.a >= 0.5) outA = glowSpot && em > 0.05 && flicker >= 0.0 ? 1.5 : 0.6 + 0.4 * clamp(luma(alb), 0.0, 1.0);
  #endif
    if (puddleMirror > 0.001) outA = 2.0 + puddleMirror;
  #ifdef SHINY_SSR
    if (shinyCode != 0.0) outA = shinyCode;
  #endif
    gl_FragData[0] = vec4(col, outA);
#endif
}
#endif
