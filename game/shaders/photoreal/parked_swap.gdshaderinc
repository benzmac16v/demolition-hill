// SPDX-License-Identifier: GPL-3.0-or-later
// Which of a parked car's two versions is drawn: every car swaps at its own
// distance from the player's camera, so whole rows needn't change at once.
#ifdef FAR_VERSION
const bool FAR_OFF = true;
#else
const bool FAR_OFF = false;
#endif

// As PhotorealFairground.CAR_SWAP.
const float SWAP = 34.0;

bool hidden(mat4 place, vec3 eye) {
	return (distance(place[3].xyz, eye) > SWAP) != FAR_OFF;
}
