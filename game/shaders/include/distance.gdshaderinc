// SPDX-License-Identifier: GPL-3.0-or-later
// What the land beyond the fairground looks like from far off, for the hills
// and the trees on them in the photoreal ground trial.

// Broad shade and light over the land, as under a sky with clouds in it.
float cloud_shade(sampler2D noise, vec2 at) {
	return mix(0.66, 1.08, smoothstep(0.34, 0.58, textureLod(noise, at * 0.0009 + 0.63, 0.0).r));
}
