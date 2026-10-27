// Depth of field helpers shared by its passes:
//   composite8  autofocus (lib/camerastate.glsl; composite2 with Bloom off)
//   composite3  half-size copy of the picture with 1/distance in alpha (dofdown)
//   composite4  1/16-size tiles: biggest blur of anything in front of the focus (doftiles)
//   composite5  the blur itself, at half size (dof)
//   composite6  back to full size, putting sharp detail back where things are in focus (dofmerge)
// Distances are handled as 1/distance: the blur radius is a straight line in it.

uniform sampler2D colortex8; // pixel (1,0): the distance the camera is focused at, in blocks

#define DOF_HAND_INVZ 1000.0 // "1/distance" used for the hand: nearer than anything, never blurred

float dofFocus() {
    return max(texture2D(colortex8, vec2(1.5, 0.5) / sixteenthSize()).r, 0.1); // (a 1/16-size buffer)
}

// 1/distance of a depth-buffer value (exact: it's a straight line in the depth value)
float dofInvDist(float depth) {
    return depth < 0.56 ? DOF_HAND_INVZ : 1.0 / near - depth * (far - near) / (near * far);
}

// How many (full-size) pixels something is blurred by. 0 for the hand, which stays sharp.
float dofRadius(float invz, float focus) {
    return min(abs(1.0 / focus - invz) * viewHeight * 0.058 * DOF_STRENGTH, viewHeight * 0.0101)
         * step(invz, DOF_HAND_INVZ * 0.5);
}
