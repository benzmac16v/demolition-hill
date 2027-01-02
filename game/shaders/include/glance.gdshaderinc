// SPDX-License-Identifier: GPL-3.0-or-later
// How a head that isn't following anything moves: a look somewhere and a while
// there, then another. Nobody's head swings to and fro like a fan, which is
// what a sine made of the crowd and the drivers. Glance (scripts/people/
// glance.gd) is this again, for the tests.

float glance_pick(float seed, float n) {
	return fract(sin(seed * 91.7 + n * 17.3) * 4375.85);
}

// Where someone looks next: -1 to 1, and oftener near the middle.
float glance_to(float seed, float turn, float what) {
	float far = glance_pick(seed + mod(turn, 977.0) * 0.00113, 18.0 + what) * 2.0 - 1.0;
	return far * abs(far);
}

// Radians, `most` either way. `what` tells one thing that's looked with from
// another (across, up and down). They stay 2.4 to 6.5 seconds, by who it is;
// a turn takes 0.35 s and 0.45 s more for every radian, which keeps the
// quickest of them under some 140 degrees a second. Heads are measured at 160
// on a full turn and take 0.2 to 0.8 s over one.
float glance(float time, float seed, float what, float most) {
	float pace = mix(2.4, 6.5, glance_pick(seed, 17.0 + what));
	float at = time / pace + glance_pick(seed, 19.0 + what) * 64.0;
	float from = glance_to(seed, floor(at), what) * most;
	float to = glance_to(seed, floor(at) + 1.0, what) * most;
	float f = clamp(fract(at) * pace / (0.35 + 0.45 * abs(to - from)), 0.0, 1.0);
	return mix(from, to, f * f * f * (f * (f * 6.0 - 15.0) + 10.0));
}
