/*
const int colortex0Format = RGBA16F;
const int colortex1Format = RGBA16F;
const int colortex2Format = RGBA16F;
const int colortex3Format = R11F_G11F_B10F;
const int colortex4Format = R8;
const int colortex5Format = RGBA16F;
const int colortex8Format = R16F;
const int colortex9Format = R16F;
const int colortex10Format = RGBA16F;
const int colortex11Format = RGBA16F;
const int colortex12Format = RGBA16F;
const int colortex13Format = RGBA16F;
const int colortex6Format = RGBA8;
const int colortex7Format = RGBA16;
const int colortex14Format = RGBA8;
const int colortex15Format = R8;
const int shadowcolor1Format = RG8;
*/
const bool colortex4Clear = false;
const bool colortex3Clear = false;
const bool colortex5Clear = false;
const bool colortex7Clear = false;
const bool colortex8Clear = false;
const bool colortex9Clear = false;
const bool colortex1Clear = false;
const bool colortex2Clear = false;
const bool colortex10Clear = false;
const bool colortex11Clear = false;
const bool colortex12Clear = false;
const bool colortex13Clear = false; // TAA history (program/taa.glsl)
const bool colortex14Clear = false; // fluffy cloud block map (program/cloudgrid.glsl), redrawn every frame
const bool colortex15Clear = false; // (its 5th layer)
const bool shadowcolor1Clear = false;
const vec4 colortex0ClearColor = vec4(0.0, 0.0, 0.0, 1.0);
const vec4 colortex6ClearColor = vec4(0.0, 0.0, 0.0, 0.0);

// The small buffers are made only as big as the passes that use them (size.buffer in
// shaders.properties). Besides less memory traffic, this matters because Iris copies every
// buffer a composite pass wrote, at full size, at the end of each frame (~0.65 ms each for a
// full-size RGBA16F buffer on Apple GPUs):
//   colortex1   1/4  the mist with its sunbeams (composite), then bloom's 1/4 copy and
//                    the glow (composite8, composite10)
//   colortex2   1/2  clouds over the open sky (deferred), then depth of field's blur (composite5)
//   colortex5   1/2  ambient occlusion (cloud pass -> sky pass), then depth of field's half-size copy (composite3)
//   colortex8   1/16 camera state: pixel (0,0) exposure, (1,0) focus distance
//   colortex9   1/16 depth of field's tiles (composite4)
//   colortex10  1/16 where glowing spots are (glow light, deferred), then bloom's 1/16 copy
//                    (composite9)
//   colortex11  1/16 glow light spread onto the blocks around (deferred)
//   colortex14  512x512 the fluffy cloud blocks around you, layers 1-4 (prepare), read by the cloud pass
//   colortex15  512x512 the same for layer 5
//   colortex12  1/4  the mist near you with its sunbeams (mist pass, composite), read by the fog work in final
// Sizes in pixels, rounded down like Iris does. Read them with uv = position / size.
vec2 halfSize()      { return floor(vec2(viewWidth, viewHeight) * 0.5); }
vec2 quarterSize()   { return floor(vec2(viewWidth, viewHeight) * 0.25); }
vec2 sixteenthSize() { return floor(vec2(viewWidth, viewHeight) * 0.0625); }
