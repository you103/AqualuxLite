uniform float frameTimeCounter;
uniform float rainStrength;
uniform float viewWidth;
uniform float viewHeight;
uniform float near;
uniform float far;
uniform float blindness;
uniform float darknessFactor;
uniform float nightVision;
uniform float wetness;
uniform float sunAngle;
uniform float thunderStrength;
// Wind (custom uniforms in shaders.properties): today's wind 0 calm .. 1 blustery, and game
// time sped up by it (clouds and mist patches drift with it)
uniform float windDay;
uniform float windTime;
// The player and what they ride (Iris), for ripples and boat wakes
uniform vec3 eyePosition;             // your eyes, in the world (not the camera: that can be behind you)
uniform vec3 relativeVehiclePosition; // the boat (or other ride) relative to the camera
uniform bool isRiding;
uniform bool vehicleInWater;
uniform bool feetInWater;
uniform vec2 moveVel; // which way and how fast you (or your boat) move sideways, blocks/s (custom uniform)
// Smoothed biome factors (custom uniforms defined in shaders.properties)
uniform float inDry;
uniform float inSnowy;
uniform float inSwamp;
uniform int heldBlockLightValue;
uniform int heldBlockLightValue2;
uniform int heldItemId;
uniform int heldItemId2;
uniform int isEyeInWater;
uniform int moonPhase;
uniform int worldDay;
uniform int worldTime;
uniform int renderStage;
uniform ivec2 eyeBrightnessSmooth;
uniform vec3 cameraPosition;
uniform vec4 lightningBoltPosition; // xyz = bolt position relative to the camera, w = 1 while a bolt exists
uniform vec3 sunPosition;
uniform vec3 moonPosition;
uniform vec3 shadowLightPosition;
uniform vec3 upPosition;
uniform vec3 fogColor;
uniform vec3 skyColor;   // vanilla (biome) sky colour, used for the daytime sky hue
uniform vec4 entityColor;
uniform mat4 gbufferModelView;
uniform mat4 gbufferModelViewInverse;
uniform mat4 gbufferProjection;
uniform mat4 gbufferProjectionInverse;
uniform mat4 shadowModelView;
uniform mat4 shadowModelViewInverse;
uniform mat4 shadowProjection;

#if defined DISTANT_HORIZONS || defined DH_PROGRAM
uniform mat4 dhProjection;
uniform mat4 dhProjectionInverse;
uniform float dhNearPlane;
uniform float dhFarPlane;
uniform int dhRenderDistance;
#endif

// Distant Horizons LOD material ids (Iris normally defines these)
#ifndef DH_BLOCK_LEAVES
#define DH_BLOCK_LEAVES 1
#define DH_BLOCK_LAVA 6
#define DH_BLOCK_WATER 12
#define DH_BLOCK_GRASS 13
#define DH_BLOCK_ILLUMINATED 15
#endif
