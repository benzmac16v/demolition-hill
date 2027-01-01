// SPDX-License-Identifier: GPL-3.0-or-later
// What people who work at the track wear over their own clothes: a hi-vis vest
// or an overall. PhotorealCrew puts this into a copy of person.gdshader, whose
// names it uses.

// 0 an orange vest, 1 a yellow one, 2 an overall.
uniform int outfit = 0;

// 1 on the vest. `p` is in metres, before the bones.
float vest_at(vec3 p) {
	vec3 at = p - neck;
	float side = abs(at.x);
	// Cut out round the neck in a V, deeper in front, and at the arms.
	float deep = at.z < 0.0 ? 0.2 : 0.05;
	float opening = smoothstep(0.0, 0.006, side - 0.085 * clamp(1.0 + (at.y + 0.02) / deep, 0.0, 1.0) - (at.y > -0.02 ? 0.045 : 0.0));
	float arms = 1.0 - smoothstep(0.0, 0.006, side - mix(0.165, 0.24, smoothstep(-0.1, -0.24, at.y)));
	return opening * arms * smoothstep(-0.56, -0.553, at.y) * (1.0 - smoothstep(0.02, 0.03, at.y));
}

// 1 where an overall covers them: all but hands, head and boots.
float overall_at(vec3 p) {
	float up = p.y - neck.y;
	return (1.0 - smoothstep(-0.045, -0.035, up)) * smoothstep(-1.36, -1.35, up);
}

// How much thicker it makes them.
float padding(vec3 p) {
	return outfit == 2 ? 0.011 * overall_at(p) : 0.012 * vest_at(p);
}

// Shifts their weight from foot to foot, and breathes; the feet stay.
vec3 shifted(vec3 p, float seed, float time) {
	float up = clamp(p.y + 0.85, 0.0, 1.8);
	float slow = sin(time * mix(0.35, 0.6, fract(seed * 7.0)) + seed * 40.0);
	p.x += up * up * 0.012 * smoothstep(-0.8, 0.8, slow) * (fract(seed * 13.0) < 0.5 ? 1.0 : -1.0);
	p.z += up * up * 0.005 * sin(time * 0.43 + seed * 23.0);
	return p;
}

void dress(inout vec3 albedo, inout float cloth_share, vec3 p, float seed, bool skip, float folds) {
	vec3 at = p - neck;
	float dirt = smoothstep(0.45, 0.75, folds) * 0.55 + 0.25 * smoothstep(-0.2, -1.3, at.y);
	if (outfit == 2) {
		cloth_share = skip ? 0.0 : overall_at(p);
		vec3 cotton = pick(seed, 71.0) < 0.4 ? vec3(0.035, 0.05, 0.1) : (pick(seed, 71.0) < 0.75 ? vec3(0.12, 0.125, 0.13) : vec3(0.3, 0.07, 0.025));
		// A zip down the front, a belt, pockets on the chest and grease.
		float line = at.z < 0.0 ? 1.0 - smoothstep(0.003, 0.006, abs(at.x)) : 0.0;
		float belt = smoothstep(0.022, 0.018, abs(at.y + 0.5));
		vec2 pocket = abs(vec2(abs(at.x) - 0.085, at.y + 0.2)) - vec2(0.045, 0.055);
		float stitched = at.z < 0.0 ? 1.0 - smoothstep(0.002, 0.005, abs(max(pocket.x, pocket.y))) : 0.0;
		cotton *= 1.0 - 0.45 * max(max(line, belt * 0.6), stitched * 0.45);
		cotton = mix(cotton * mix(0.75, 1.3, folds), vec3(0.05, 0.036, 0.025), dirt * 0.7);
		albedo = mix(albedo, cotton, cloth_share);
		return;
	}
	cloth_share = skip ? 0.0 : vest_at(p);
	vec3 bright = outfit == 0 ? vec3(0.78, 0.17, 0.02) : vec3(0.5, 0.62, 0.03);
	float band = max(smoothstep(0.027, 0.024, abs(at.y + 0.47)), smoothstep(0.027, 0.024, abs(at.y + 0.35)));
	band = max(band, smoothstep(0.024, 0.021, abs(abs(at.x) - 0.115)) * step(-0.35, at.y));
	vec3 tone = mix(bright * mix(0.7, 1.1, folds), vec3(0.42, 0.43, 0.43), band);
	albedo = mix(albedo, mix(tone, vec3(0.16, 0.11, 0.07), dirt * 0.6), cloth_share);
}
