// SPDX-License-Identifier: GPL-3.0-or-later
// What the fair's floodlights and the moon do beyond the reach of the lamps, in
// the photoreal ground trial. The light a floodlit track throws back into the
// air and over the fence is far too broad for the engine's own lamps.

// Middle of the fair (x, z), how far out it's lit by lamps, and how strongly:
// 0 by day. Set by PhotoGround.spill().
global uniform vec4 dh_spill;

// To be added to EMISSION. `up`, `out_there`: the surface's normal and place in
// the world; `soft`: how much light gets round it, 1 for leaves and grass.
vec3 spilled(vec3 albedo, vec3 normal, vec3 out_there, float soft) {
	if (dh_spill.w <= 0.0) {
		return vec3(0.0);
	}
	vec2 back = dh_spill.xy - out_there.xz;
	float away = length(back);
	vec3 toward = normalize(vec3(back.x, 14.0 + away * 0.12, back.y));
	float facing = mix(max(dot(normal, toward), 0.0), 0.5 + 0.5 * dot(normal, toward), soft * 0.7);
	float beyond = max(away - dh_spill.z, 0.0) / 85.0;
	vec3 lamps = vec3(1.0, 0.86, 0.66) * smoothstep(dh_spill.z * 0.7, dh_spill.z * 1.1, away) / (1.0 + beyond * beyond);
	vec3 moon = vec3(0.1, 0.13, 0.19) * (0.6 + 0.4 * normal.y);
	return albedo * (lamps * facing + moon) * dh_spill.w;
}
