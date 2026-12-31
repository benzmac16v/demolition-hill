// SPDX-License-Identifier: GPL-3.0-or-later
// The concrete barrier for the photoreal trial: precast panels with chipped
// arrises, stained, scuffed and caked in clay. See wall_common.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/photoreal/wall_common.gdshaderinc"

uniform float top = 1.1;
uniform float footing = 0.35;

varying vec3 world_pos;
varying vec3 world_normal;
varying float above;
// Along the panel, -1 to 1 from end to end. (Its only corners are at the
// ends, so distances from them have to be taken per pixel.)
varying float along;
varying flat float shade;

void vertex() {
	above = VERTEX.y + (top + footing) * 0.5 - footing;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	along = VERTEX.z * 2.0;
	shade = fract(sin(float(INSTANCE_ID) * 12.9898 + 4.1) * 43758.5453);
}

void fragment() {
	vec3 facing = normalize(world_normal);
	bool flat_top = facing.y > 0.7;
	vec3 tangent = flat_top ? vec3(1.0, 0.0, 0.0) : normalize(vec3(facing.z, 0.0, -facing.x) + vec3(1e-5, 0.0, 0.0));
	vec3 upward = flat_top ? vec3(0.0, 0.0, -1.0) : vec3(0.0, 1.0, 0.0);
	vec2 at = vec2(dot(world_pos, tangent), flat_top ? -world_pos.z : above);
	Wall w = bare_wall(at, shade);
	float reach = max(1.0 - abs(along), 0.0) * 1.5;  // metres to the joint, near enough
	if (flat_top) {
		// Dust settles there, and lichen.
		float lie = wall_noise(at * 0.35);
		w.albedo = mix(w.albedo, vec3(0.3, 0.2, 0.13), 0.45 * smoothstep(0.35, 0.65, lie));
		w.albedo *= mix(1.0, 0.72, smoothstep(0.5, 0.7, wall_noise(at * 1.9)));
		w.albedo *= mix(1.0, 0.5, dh_wet);
		w.roughness = mix(0.92, 0.35, dh_wet);
	} else {
		dirty_wall(w, at, shade, top);
	}
	// Corners knocked off, down to the pebbles.
	float edge = min(reach, max(top - above, 0.0) + (flat_top ? 1.0 : 0.0));
	float knocked = smoothstep(0.075, 0.03, edge + (wall_noise(at * 2.3) - 0.36) * 0.22);
	float pebbles = wall_noise(at * 9.0);
	w.albedo = mix(w.albedo, vec3(0.42, 0.39, 0.35) * mix(0.55, 1.15, pebbles), knocked * 0.75 * (1.0 - smoothstep(0.3, 0.0, above)));
	// Dirt packed in the joint.
	w.albedo *= mix(0.35, 1.0, smoothstep(0.004, 0.03, reach));
	w.ao *= mix(0.4, 1.0, smoothstep(0.0, 0.035, reach));
	ALBEDO = w.albedo;
	ROUGHNESS = w.roughness;
	SPECULAR = w.specular;
	AO = w.ao;
	AO_LIGHT_AFFECT = 0.2;
	NORMAL = normalize((VIEW_MATRIX * vec4(facing + tangent * w.bump.x + upward * w.bump.y, 0.0)).xyz);
}
