// SPDX-License-Identifier: GPL-3.0-or-later
// A car's cab and its driver, one mesh and one draw call. Vertex colour is
// the colour, its alpha the gloss. UV.x says what moves: 1 the steering
// wheel, 2 the arms (UV.y runs shoulder 0 to hand 1), 3 the head, 4 the chest. UV2.x is
// how far a part sways when the car throws its driver about, UV2.y what it is
// made of (Stuff in cab_interior.gd).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
instance uniform vec3 paint : source_color = vec3(0.4);
instance uniform vec3 wheel_pivot = vec3(0.0);
instance uniform vec3 head_pivot = vec3(0.0);
instance uniform float steer = 0.0;             // steering wheel angle, radians
instance uniform vec2 sway = vec2(0.0);         // sideways and fore-aft, metres

// The steering column leans back toward the driver.
const vec3 COLUMN = vec3(0.0, 0.42, 0.9075);

varying vec3 local_pos;
varying vec3 local_normal;
varying flat float stuff;

vec3 turn(vec3 v, float angle) {
	return v * cos(angle) + cross(COLUMN, v) * sin(angle) + COLUMN * dot(COLUMN, v) * (1.0 - cos(angle));
}

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
	stuff = UV2.y;
	int part = int(UV.x + 0.5);
	if (part == 1) {
		VERTEX = wheel_pivot + turn(VERTEX - wheel_pivot, steer);
		NORMAL = turn(NORMAL, steer);
	} else if (part == 2) {
		// The hands ride the rim part of the way, then shuffle.
		vec3 hand = VERTEX - wheel_pivot;
		VERTEX += (turn(hand, clamp(steer * 0.45, -0.75, 0.75)) - hand) * UV.y * UV.y;
	}
	if (part == 3) {
		// Eyes on where the car is going, and never quite still.
		float yaw = clamp(steer * 0.16, -0.5, 0.5) + 0.05 * sin(TIME * 0.9 + head_pivot.z * 40.0);
		mat2 look = mat2(vec2(cos(yaw), -sin(yaw)), vec2(sin(yaw), cos(yaw)));
		VERTEX.xz = look * (VERTEX.xz - head_pivot.xz) + head_pivot.xz;
		NORMAL.xz = look * NORMAL.xz;
	}
	VERTEX += vec3(sway.x, -abs(sway.x) * 0.25, sway.y) * UV2.x;
}

void fragment() {
	vec3 n = abs(local_normal);
	vec2 at = n.x > n.y && n.x > n.z ? local_pos.zy : (n.y > n.z ? local_pos.xz : local_pos.xy);
	float grime = texture(macro_noise, at * 0.9 + local_pos.y * 0.7).r;
	float weave = texture(macro_noise, at * 5.0).r;
	int kind = int(stuff + 0.5);
	vec3 color = COLOR.rgb;
	float rough = mix(0.9, 0.12, COLOR.a);
	float mottle = mix(0.65, 1.15, grime * 0.6 + weave * 0.4);
	// Fine detail fades out before it can shimmer.
	float close = clamp(1.5 - length(fwidth(local_pos)) * 160.0, 0.0, 1.0);
	float up = smoothstep(0.5, 0.9, local_normal.y);
	if (kind == 1) {
		// The body's own metal: its colour, thin over primer, with rust.
		color *= mix(paint * 0.62 + 0.02, vec3(dot(paint, vec3(0.3, 0.59, 0.11)) * 0.5 + 0.05), smoothstep(0.45, 0.75, grime * 0.8 + weave * 0.2) * 0.6);
		float rust = smoothstep(0.6, 0.78, weave * 0.35 + texture(macro_noise, at * 1.1 + 0.31).r * 0.65 + (1.0 - max(COLOR.r, 0.5)) * 0.14);
		color = mix(color, COLOR.rgb * vec3(0.17, 0.075, 0.035), rust * 0.85);
		rough = mix(0.6, 0.95, rust);
	} else if (kind == 2) {
		// Vinyl: grained, bleached on top, split where the sun got it.
		float grain = texture(macro_noise, at * 17.0).r;
		color = mix(color, color * 1.25 + 0.025, up * grime);
		float split = abs(texture(macro_noise, at * 1.3 + 0.17).r - 0.5);
		float crack = (1.0 - smoothstep(0.004, 0.012, split)) * up * smoothstep(0.45, 0.6, weave);
		color = mix(color, vec3(0.3, 0.22, 0.1) * COLOR.a * 5.0, crack * 0.7);
		color *= mix(1.0, mix(0.85, 1.12, grain), close);
	} else if (kind == 3) {
		float thread = 0.5 + 0.5 * sin(at.x * 1100.0) * sin(at.y * 1100.0);
		color *= mix(0.95, mix(0.75, 1.15, thread), close);
		rough = 0.95;
	} else if (kind == 5) {
		// Floor pan: pressed ribs, primer, rust and dried clay.
		float rib = 0.5 + 0.5 * cos(local_pos.x * 52.0);
		rib = mix(0.75, smoothstep(0.2, 0.75, rib), close * up);
		vec3 metal = mix(vec3(0.125, 0.12, 0.115), vec3(0.15, 0.07, 0.035), smoothstep(0.45, 0.7, grime) * 0.7);
		float clay = smoothstep(0.4, 0.62, weave * 0.45 + grime * 0.55) * (1.0 - 0.45 * rib);
		color *= mix(metal * mix(0.55, 1.1, rib), vec3(0.17, 0.1, 0.06), clay * up);
		rough = 0.92;
	} else if (kind == 6) {
		float ring = texture(macro_noise, vec2(local_pos.x * 0.5, local_pos.y * 9.0)).r;
		color *= mix(0.45, 1.6, ring);
	}
	// Dust on whatever faces up.
	float dust = up * smoothstep(0.3, 0.75, grime * 0.5 + weave * 0.5) * step(0.5, stuff) * 0.35;
	color = mix(color, vec3(0.16, 0.11, 0.075) * max(COLOR.r, max(COLOR.g, COLOR.b)) / max(max(COLOR.r, max(COLOR.g, COLOR.b)), 0.25), dust);
	ALBEDO = color * mix(mottle, 1.0, COLOR.a);
	ROUGHNESS = mix(rough, 0.95, dust);
	SPECULAR = mix(0.25, 0.5, COLOR.a);
}
