// =====================================================================
//  Aqualux Lite - settings
//  Defaults are tuned for an Apple M4 Mac mini at 1440p (MEDIUM profile).
// =====================================================================

#define INFO 0 // [0]

// ---------- Shadows ----------
const int   shadowMapResolution      = 1536;  // [1024 1536 2048 3072 4096]
const float shadowDistance           = 64.0;  // [48.0 64.0 80.0 96.0 128.0 160.0 192.0 256.0]
const float shadowDistanceRenderMul  = 1.0;
const float entityShadowDistanceMul  = 1.0;   // [0.25 0.5 0.75 1.0]
const float shadowIntervalSize       = 2.0;
const bool  shadowHardwareFiltering = true;
const float sunPathRotation          = -25.0; // [-45.0 -40.0 -35.0 -30.0 -25.0 -20.0 -15.0 -10.0 -5.0 0.0 5.0 10.0 15.0 20.0 25.0 30.0 35.0 40.0 45.0]
const float ambientOcclusionLevel    = 1.0;   // [0.0 0.25 0.5 0.75 1.0]

#define SUN_SHADOWS          // Off = no shadow pass at all (biggest FPS gain)
#define ENTITY_SHADOWS       // Mobs and players cast shadows (CPU cost in crowded areas)
//#define BLOCK_ENTITY_SHADOWS // Chests, signs, banners, beds cast shadows (CPU cost in big bases)
#define PLAYER_SHADOW        // You cast a shadow too
#define TRANSLUCENT_SHADOWS  // Water and stained glass are drawn into the shadow map (glass tints, underwater light patterns)
#define SHADOW_FILTER 1      // [0 1 2]
#define SHADOW_SOFTNESS 1.0  // [0.5 0.75 1.0 1.5 2.0 3.0]
#define COLORED_SHADOWS
#define FOLIAGE_SHADOWS 0    // [0 1]
#define SHADOW_DISTORT 0.85
// Extra shadow offset when light grazes a surface (prevents speckled self-shadowing)
#define SHADOW_GRAZE_OFFSET 3.0
//#define SHADOW_DEBUG        // Green = lit, red = shadowed, blue = outside shadow map

// ---------- Water surface ----------
#define WATER_WAVE_STRENGTH 1.0  // [0.0 0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0]
#define WATER_WAVE_SPEED 1.0     // [0.25 0.5 0.75 1.0 1.25 1.5 2.0]
#define WATER_WAVE_DETAIL 8      // [4 6 8 10 12]
#define WATER_CLARITY 1.0        // [0.25 0.5 0.75 1.0 1.5 2.0 3.0 4.0]
#define WATER_REFRACTION 1.0     // [0.0 0.5 1.0 1.5 2.0 3.0]
#define WATER_FOAM 1.0           // [0.0 0.5 1.0 1.5 2.0]
#define SPLASH_RIPPLES           // Ripples spread from your feet when you wade or walk through puddles
//#define WATER_SCREEN_EFFECTS  // Refraction + screen-space reflections (reads the scene copy)
#define WATER_SSR
//#define WATER_DEBUG          // Split view: scene copy | depth | water (troubleshooting)
#define SSR_STEPS 16             // [8 12 16 24 32]

// ---------- Underwater ----------
#define WATER_CAUSTICS
#define CAUSTICS_STRENGTH 1.0    // [0.25 0.5 0.75 1.0 1.5 2.0]
#define UNDERWATER_FOG 1.0       // [0.25 0.5 0.75 1.0 1.5 2.0]
#define UNDERWATER_DISTORTION
#define SNELL_WINDOW 0.6          // [0.0 0.2 0.4 0.6 0.8 1.0]

// ---------- Atmosphere & lighting ----------
#define FOG_DENSITY 1.0             // [0.0 0.5 1.0 1.5 2.0 3.0]
#define ATMOSPHERIC_DEPTH 1.0       // [0.0 0.5 1.0 1.5 2.0]
#define SKY_BRIGHTNESS 1.0          // [0.5 0.75 1.0 1.25 1.5]
#define SUN_BRIGHTNESS 1.0          // [0.5 0.75 1.0 1.25 1.5 2.0]
#define AMBIENT_BRIGHTNESS 1.0      // [0.5 0.75 1.0 1.25 1.5 2.0]
#define BLOCK_LIGHT_BRIGHTNESS 1.0  // [0.5 0.75 1.0 1.25 1.5 2.0]
#define MIN_LIGHT 1.0               // [0.0 0.5 1.0 2.0 3.0 5.0]
#define NIGHT_BRIGHTNESS 1.0        // [0.5 0.75 1.0 1.5 2.0 3.0]
#define BORDER_FOG                  // Fade out the edge of the render distance
#define VALLEY_MIST                 // Low mist in valleys, thickest in the morning
#define MOD_FOG_PARTICLES 0.6       // [0.0 0.2 0.4 0.6 0.8 1.0]
#define MIST_DENSITY 1.0            // [0.25 0.5 0.75 1.0 1.5 2.0 3.0]
#define MIST_HEIGHT 10.0            // [5.0 7.5 10.0 15.0 20.0 30.0]
#define MIDDAY_MIST 0.15            // [0.0 0.15 0.3 0.5 0.75 1.0]
#define LIGHT_BEAMS                 // Sunbeams through the mist (needs sun shadows)
#define MOON_BEAMS 1.0              // [0.0 0.5 1.0 1.5 2.0]
#define WIND 1.0                    // [0.0 0.5 1.0 1.5 2.0]

// ---------- Color ----------
#define EXPOSURE 1.0    // [0.6 0.8 1.0 1.2 1.4 1.6 2.0]
#define TONEMAP 1       // [0 1]
#define SATURATION 1.0  // [0.8 0.9 1.0 1.1 1.2 1.3 1.4]
#define VIGNETTE 0.25   // [0.0 0.15 0.25 0.35 0.5]
#define CONTRAST 1.0    // [0.8 0.9 1.0 1.1 1.2 1.3]
#define COLOR_TEMPERATURE 0.0  // [-2.0 -1.5 -1.0 -0.5 0.0 0.5 1.0 1.5 2.0]
#define SHARPENING 0.0  // [0.0 0.25 0.5 0.75 1.0]

// ---------- Waving foliage ----------
#define WAVING_PLANTS
#define WAVING_LEAVES
#define WAVING_STRENGTH 1.0  // [0.25 0.5 0.75 1.0 1.25 1.5 2.0 3.0]
#define WAVING_SPEED 1.0     // [0.5 0.75 1.0 1.25 1.5 2.0]

// ---------- Volumetric clouds ----------
#define VOLUMETRIC_CLOUDS
#define CLOUD_STYLE 1         // [0 1 2 3]
#define CLOUD_LAYERS 3        // [1 2 3 4 5]
#define CLOUD_LAYER2_HEIGHT 128.0   // [64.0 96.0 128.0 160.0 192.0 256.0]
#define HIGH_CIRRUS           // Thin wispy streaks very high in the sky
#define CLOUD_VARIETY         // Realistic clouds: the cloud type changes randomly over time
#define BLOCKY_CLOUD_SIZE 12.0       // [6.0 8.0 12.0 16.0 24.0]
#define BLOCKY_CLOUD_THICKNESS 10.0  // [4.0 6.0 8.0 10.0 12.0 16.0]
#define BLOCKY_SIZE_FALLOFF 0.08     // [0.0 0.04 0.08 0.12 0.16]
#define BLOCKY_CLOUD_RIM 1.0         // [0.0 0.5 1.0 1.5 2.0]
#define CLOUD_SUNSET_GLOW 1.0        // [0.0 0.5 1.0 1.5 2.0]
#define CLOUD_LAYER_HAZE 1.0         // [0.0 0.5 1.0 1.5 2.0]
#define BLOCKY_CLOUD_WISPS 1.0       // [0.0 0.5 1.0 1.5 2.0]
#define CLOUD_STEPS 12        // [6 8 12 16 24]
#define CLOUD_HEIGHT 192.0    // [128.0 160.0 192.0 224.0 256.0 320.0]
#define CLOUD_COVERAGE 0.42   // [0.3 0.36 0.42 0.48 0.55 0.65]
#define CLOUD_DENSITY 1.0     // [0.5 0.75 1.0 1.5 2.0]
#define CLOUD_SPEED 1.0       // [0.0 0.5 1.0 2.0 4.0]
#define CLOUD_SHADOWS
#define CLOUD_SHADOW_STRENGTH 0.8   // [0.0 0.2 0.4 0.6 0.7 0.8 0.9 1.0]
#define CLOUD_THICKNESS 48.0
#define CLOUD_MAX_DIST 3000.0

// ---------- Light & weather ----------
#define HANDHELD_LIGHT              // Held torches/lanterns/glowstone light up your surroundings
#define WET_SURFACES                // Rain darkens and glosses outdoor surfaces
#define PUDDLE_AMOUNT 0.5           // [0.0 0.25 0.5 0.75 1.0]
#define PUDDLE_REFLECTIONS          // Puddles mirror the buildings and trees around them
// How fast things get wet and dry off, in tenths of a second (Iris): soaked after about half
// a minute of rain, puddles last a couple of minutes after it stops, damp ground a bit longer
const float wetnessHalfLife = 150.0;
const float drynessHalfLife = 600.0;

// ---------- Post effects ----------
#define GODRAYS                     // Sun/moon light shafts
#define GODRAYS_STRENGTH 1.0        // [0.25 0.5 0.75 1.0 1.5 2.0 3.0]
#define GODRAYS_SAMPLES 8           // [6 8 10 12 16]
#define BLOOM                       // Soft glow around bright light sources
#define BLOOM_STRENGTH 1.0          // [0.25 0.5 0.75 1.0 1.5 2.0 3.0]

// ---------- Sun, moon & sunsets ----------
#define ROUND_SUN_MOON              // Round, glowing shader sun and moon (with moon phases)
#define SUN_SIZE 1.0                // [0.5 0.75 1.0 1.25 1.5 2.0]
#define MOON_SIZE 1.0               // [0.5 0.75 1.0 1.25 1.5 2.0]
#define SUNSET_INTENSITY 1.0        // [0.0 0.25 0.5 0.75 1.0 1.25 1.5]
#define SUNSET_PINKNESS 0.5         // [0.0 0.25 0.5 0.75 1.0]

// ---------- Sky & atmosphere extras ----------
#define NIGHT_SKY                   // Procedural stars, Milky Way, moon glow
#define STAR_AMOUNT 1.0             // [0.5 0.75 1.0 1.5 2.0]
#define NIGHT_PLANETS               // A few small planets among the stars at night
#define PLANET_SIZE 1.0             // [0.5 0.75 1.0 1.5 2.0]
#define SHOOTING_STARS              // An occasional shooting star on clear nights
#define BIOME_ATMOSPHERE            // Desert haze, swamp mist, crisp air in snowy biomes
#define GLOWING_ORES                // Gem and metal spots in ores glow softly
#define ORE_GLOW_STRENGTH 1.0       // [0.25 0.5 0.75 1.0 1.5 2.0 3.0]
#define GLOW_LIGHT                  // Glowing ores, amethyst, sculk... softly light the blocks around them
#define GLOW_LIGHT_STRENGTH 1.0     // [0.5 0.75 1.0 1.5 2.0 3.0]

// ---------- Nature & weather extras ----------
#define AURORA 1                    // [0 1 2]
#define AURORA_BRIGHTNESS 1.0       // [0.5 0.75 1.0 1.5 2.0]
#define RAINBOWS                    // Rainbow opposite the sun after rain
#define RAIN_RIPPLES                // Raindrop rings on water and puddles
#define LIGHTNING_FLASH 1.0         // [0.0 0.5 1.0 1.5 2.0]
#define LEAF_TRANSLUCENCY 1.0       // [0.0 0.5 1.0 1.5 2.0]
#define SNOW_SPARKLE 1.0            // [0.0 0.5 1.0 1.5 2.0]
#define EXTRA_GLOWING_BLOCKS        // Amethyst, sculk, candles, lit furnaces, redstone... glow
#define EMISSIVE_STRENGTH 1.0       // [0.5 0.75 1.0 1.25 1.5 2.0]
#define GLINT_STRENGTH 1.0          // [0.0 0.25 0.5 0.75 1.0 1.5 2.0] How strong the enchantment shimmer on items and armor is
//#define DEPTH_OF_FIELD             // Camera focus blur
#define DOF_STRENGTH 1.0            // [0.5 1.0 1.5 2.0 3.0]
#define DOF_FOCUS_SPEED 1.0         // [0.5 1.0 2.0 4.0]
#define DOF_QUALITY 2               // [1 2 3]
//#define MOTION_BLUR                // Blur when turning or moving quickly
#define MOTION_BLUR_STRENGTH 1.0    // [0.5 1.0 1.5 2.0]
#define AUTO_EXPOSURE               // The picture adapts to how bright the scene is
#define RAIN_ON_SCREEN              // Raindrops on the camera lens in the rain
#define COLOR_PRESET 0              // [0 1 2 3 4]
#define BUMPY_BLOCKS                // Fake relief from block textures
#define BUMP_STRENGTH 1.0           // [0.5 1.0 1.5 2.0 3.0]
// Resource packs: PBR material maps (labPBR, e.g. VibrantPBR, Patrix, Vanilla Normals Renewed)
#define RP_INFO 0                   // [0]
#define PBR_MAPS 2                  // [0 1 2]
#define PBR_NORMAL_STRENGTH 1.0     // [0.25 0.5 0.75 1.0 1.25 1.5 2.0]
#define PBR_AO_STRENGTH 1.0         // [0.0 0.5 1.0 1.5]
#define PBR_EMISSION 1.0            // [0.0 0.5 1.0 1.5 2.0 3.0]
#define PBR_SUBSURFACE 1.0          // [0.0 0.5 1.0 1.5 2.0]
#define PARALLAX                    // Real 3D depth from the pack's height maps (stones stick out, gaps sink in)
#define PARALLAX_DEPTH 0.2          // [0.1 0.15 0.2 0.25 0.3 0.4]
#define PARALLAX_QUALITY 32         // [16 32 64 128]
#define PARALLAX_DISTANCE 24        // [8 16 24 32 48]
#define PARALLAX_SHADOWS            // The raised parts cast tiny shadows into the gaps
#define SHINY_BLOCKS                // Glossy polished stone, quartz, ice, metal and gem blocks
#define REFLECTION_STRENGTH 1.0     // [0.5 0.75 1.0 1.5 2.0]
#define SHINY_REFLECTIONS           // Shiny blocks mirror the buildings and trees around them
#define FIRE_FLICKER 1.0            // [0.0 0.5 1.0 1.5 2.0]
#define FIRELIGHT_WARMTH 1.0        // [0.0 0.5 1.0 1.5 2.0]
#define SNOW_ACCUMULATION           // Snow builds up on blocks during snowfall
#define FIREFLIES                   // Fireflies on warm nights
#define FIREFLY_AMOUNT 1.0          // [0.5 1.0 1.5 2.0 3.0]

// ---------- Nether & End ----------
#define NETHER_ATMOSPHERE           // Heat haze and lava-lit fog in the Nether
#define HEAT_HAZE_STRENGTH 1.0      // [0.0 0.5 1.0 1.5 2.0 3.0]
#define NETHER_BRIGHTNESS 1.0       // [0.5 0.75 1.0 1.25 1.5 2.0]
#define END_BRIGHTNESS 1.0          // [0.5 0.75 1.0 1.25 1.5 2.0]
#define END_NEBULA                  // Starry nebula sky in the End
#define NEBULA_BRIGHTNESS 1.0       // [0.5 0.75 1.0 1.5 2.0]
#define END_PLANET                  // A giant ringed planet in the End sky

// ---------- Image quality ----------
#define FXAA                        // Smooths jagged edges
#define TAA                         // Temporal anti-aliasing: blends frames for a smooth, shimmer-free picture
#define RENDER_SCALE 100            // [50 60 67 75 85 100] % of the screen's resolution the overworld is drawn at (TAA scales it up)
#define LENS_FLARE                  // Subtle flare when looking toward the sun
#define LENS_FLARE_STRENGTH 1.0     // [0.25 0.5 1.0 1.5 2.0]
#define UNDERWATER_SHAFTS           // Sunbeams through the water while swimming
#define AMBIENT_OCCLUSION           // Soft contact shadows in corners and under ledges
#define BLOCK_EDGES                 // Thin dark lines on block edges, so blocks read as 3D cubes
#define BLOCK_EDGE_STRENGTH 0.15    // [0.05 0.1 0.15 0.2 0.3 0.4 0.5]
#define AO_STRENGTH 0.6             // [0.2 0.4 0.6 0.8 1.0]
#define AO_SAMPLES 6                // [4 6 8 12]

// ---------- Option registration ----------
// Iris/OptiFine only list an on/off option in the menu (and only pass it to
// shaders.properties) if some line checks it with a bare "#ifdef NAME".
// Every boolean option must appear here.
#ifdef SUN_SHADOWS
#endif
#ifdef ENTITY_SHADOWS
#endif
#ifdef BLOCK_ENTITY_SHADOWS
#endif
#ifdef COLORED_SHADOWS
#endif
#ifdef SHADOW_DEBUG
#endif
#ifdef WATER_SSR
#endif
#ifdef WATER_SCREEN_EFFECTS
#endif
#ifdef WATER_DEBUG
#endif
#ifdef WATER_CAUSTICS
#endif
#ifdef UNDERWATER_DISTORTION
#endif
#ifdef WAVING_PLANTS
#endif
#ifdef WAVING_LEAVES
#endif
#ifdef VOLUMETRIC_CLOUDS
#endif
#ifdef CLOUD_SHADOWS
#endif
#ifdef HANDHELD_LIGHT
#endif
#ifdef WET_SURFACES
#endif
#ifdef GODRAYS
#endif
#ifdef BLOOM
#endif
#ifdef NIGHT_SKY
#endif
#ifdef SHOOTING_STARS
#endif
#ifdef BIOME_ATMOSPHERE
#endif
#ifdef FXAA
#endif
#ifdef PARALLAX
#endif
#ifdef TAA
#endif
#ifdef PARALLAX_SHADOWS
#endif
#ifdef LENS_FLARE
#endif
#ifdef UNDERWATER_SHAFTS
#endif
#ifdef AMBIENT_OCCLUSION
#endif
#ifdef GLOWING_ORES
#endif
#ifdef ROUND_SUN_MOON
#endif
#ifdef BORDER_FOG
#endif
#ifdef HIGH_CIRRUS
#endif
#ifdef CLOUD_VARIETY
#endif
#ifdef BLOCK_EDGES
#endif
#ifdef RAINBOWS
#endif
#ifdef RAIN_RIPPLES
#endif
#ifdef EXTRA_GLOWING_BLOCKS
#endif
#ifdef DEPTH_OF_FIELD
#endif
#ifdef END_PLANET
#endif
#ifdef NIGHT_PLANETS
#endif
#ifdef MOTION_BLUR
#endif
#ifdef AUTO_EXPOSURE
#endif
#ifdef RAIN_ON_SCREEN
#endif
#ifdef BUMPY_BLOCKS
#endif
#ifdef SHINY_BLOCKS
#endif
#ifdef SNOW_ACCUMULATION
#endif
#ifdef FIREFLIES
#endif
#ifdef NETHER_ATMOSPHERE
#endif
#ifdef END_NEBULA
#endif
#ifdef PUDDLE_REFLECTIONS
#endif
#ifdef SHINY_REFLECTIONS
#endif
#ifdef VALLEY_MIST
#endif
#ifdef LIGHT_BEAMS
#endif
#ifdef SPLASH_RIPPLES
#endif
#ifdef GLOW_LIGHT
#endif
#ifdef PLAYER_SHADOW
#endif
#ifdef TRANSLUCENT_SHADOWS
#endif

// ---------- Derived (not options) ----------
#if defined OVERWORLD && defined SUN_SHADOWS && !defined DH_PROGRAM
#define USE_SHADOW_MAP
#endif
// The glow pass (composite10) runs when bloom or god rays are on in this world (and then also
// draws the lens flare). The lens flare on its own is drawn by final instead: a pass just for
// it costs ~0.3 ms at 1440p.
#if defined BLOOM || (defined GODRAYS && (defined OVERWORLD || defined END))
#define GLOW_PASS
#elif defined LENS_FLARE && defined OVERWORLD
#define FLARE_IN_FINAL
#endif
// The mist pass (composite, 1/4 size) traces sunbeams through the mist
#if defined OVERWORLD && defined VALLEY_MIST && defined LIGHT_BEAMS && defined SUN_SHADOWS
#define MIST_BEAMS
#endif
// Glow light: two small passes after the sky (overworld and Nether) spread the light of
// glowing spots onto the blocks around them
#if defined GLOW_LIGHT && (defined GLOWING_ORES || defined EXTRA_GLOWING_BLOCKS) && (defined OVERWORLD || defined NETHER)
#define GLOW_LIGHT_PASS
#endif
// The fog pass's work (fog, water reflections, foam, glow light...) is done in final, one
// full-size pass less (~1.3 ms at 1440p), unless a pass in between needs the finished
// picture: depth of field, motion blur, or temporal anti-aliasing (which has to see the
// finished picture so water edges and reflections get smoothed too)
#if !defined DEPTH_OF_FIELD && !defined MOTION_BLUR && !defined TAA
#define FOG_IN_FINAL
#endif
