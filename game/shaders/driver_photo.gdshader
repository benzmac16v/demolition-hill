// SPDX-License-Identifier: GPL-3.0-or-later
// A driver of the photoreal trial's car (PhotorealDriver): photographed skin and
// cloth, moved like the ones in driver.gdshader. COLOR.r is how open a spot is
// to the light, .g how far it goes along with the wheel (0 shoulder, 1 hand; on
// a cap 1 for its front), .b how far along with the head. COLOR.a says what it
// is: 1 skin, 0.85 shirt, 0.7 trousers, 0.55 eye, 0.4 hair, 0.25 belt, 0.1 cap,
// 0 metal.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

uniform sampler2D sheet : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D bumps : filter_linear_mipmap_anisotropic;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform float dyed = 0.0;       // how much of the shirt's colour is the person's own choice
uniform float cloth_light = 0.6;  // how light the shirt is in its picture
instance uniform vec3 wheel_pivot = vec3(0.0);
instance uniform vec3 head_pivot = vec3(0.0);
instance uniform float steer = 0.0;
instance uniform vec2 sway = vec2(0.0);
instance uniform vec3 cloth = vec3(0.3);
instance uniform vec3 hair = vec3(0.05);
instance uniform vec3 strap = vec3(0.05);
instance uniform vec3 cap_color = vec3(0.1);
instance uniform vec3 cap_front = vec3(0.5);

const vec3 COLUMN = vec3(0.0, 0.42, 0.9075);  // as in car_interior.gdshader

varying float code;

vec3 turn(vec3 v, float angle) {
	return v * cos(angle) + cross(COLUMN, v) * sin(angle) + COLUMN * dot(COLUMN, v) * (1.0 - cos(angle));
}

void vertex() {
	code = COLOR.a;
	float head = COLOR.b;
	if (COLOR.a > 0.6) {
		// The hands ride the rim part of the way, then shuffle.
		vec3 hand = VERTEX - wheel_pivot;
		VERTEX += (turn(hand, clamp(steer * 0.45, -0.75, 0.75)) - hand) * COLOR.g * COLOR.g;
	}
	// Eyes on where the car is going, and never quite still.
	float yaw = (clamp(steer * 0.16, -0.5, 0.5) + 0.05 * sin(TIME * 0.9 + head_pivot.z * 40.0)) * head;
	mat2 turned = mat2(vec2(cos(yaw), -sin(yaw)), vec2(sin(yaw), cos(yaw)));
	VERTEX.xz = turned * (VERTEX.xz - head_pivot.xz) + head_pivot.xz;
	NORMAL.xz = turned * NORMAL.xz;
	// The hips are belted in; the chest gives a little and the head the most.
	// Hands stay on the wheel.
	float loose = mix(0.45 * smoothstep(0.05, 0.55, VERTEX.y - head_pivot.y + 0.706), 1.0, head);
	loose *= COLOR.a > 0.6 ? 1.0 - smoothstep(0.3, 1.0, COLOR.g) : 1.0;
	VERTEX += vec3(sway.x, -abs(sway.x) * 0.25, sway.y) * loose;
}

void fragment() {
	vec4 picture = texture(sheet, UV);
	vec3 bump = texture(bumps, UV).xyz * 2.0 - 1.0;
	bump.z = sqrt(max(1.0 - dot(bump.xy, bump.xy), 0.0));
	vec3 color = picture.rgb;
	float light = dot(color, vec3(0.3, 0.59, 0.11));
	float depth = 1.0;
	ROUGHNESS = 0.9;
	SPECULAR = 0.3;
	AO = COLOR.r;
	AO_LIGHT_AFFECT = 0.35;
	if (code > 0.92) {
		// Skin: light gets into it and comes out red, and it's greasy on a hot
		// night in a car, nose and brow most.
		float shine = texture(macro_noise, UV * 23.0).r;
		ROUGHNESS = mix(0.42, 0.62, shine);
		SPECULAR = 0.42;
		SSS_STRENGTH = 0.22;
		color = mix(color, color * vec3(1.08, 0.9, 0.84), 0.6);
		// Muck off the wheel and the car.
		float muck = smoothstep(0.5, 0.75, texture(macro_noise, UV * 7.0).r) * 0.35;
		color = mix(color, color * vec3(0.5, 0.42, 0.35), muck * (0.25 + 0.75 * step(0.8, COLOR.g)));
	} else if (code > 0.78) {
		color = mix(color, cloth * light / cloth_light, dyed);
		float dust = smoothstep(0.45, 0.8, texture(macro_noise, UV * 9.0).r);
		color = mix(color, vec3(0.2, 0.145, 0.095) * (0.4 + light), dust * 0.3);
		depth = 1.2;
	} else if (code > 0.62) {
		float dust = smoothstep(0.4, 0.8, texture(macro_noise, UV * 9.0).r);
		color = mix(color * 0.8, vec3(0.2, 0.145, 0.095) * (0.4 + light), dust * 0.35);
		depth = 1.2;
	} else if (code > 0.48) {
		ROUGHNESS = 0.06;
		SPECULAR = 0.5;
		color *= 0.72;  // in the shade of the lids
	} else if (code > 0.32) {
		if (picture.a < 0.35) {
			discard;
		}
		ROUGHNESS = 0.5;
		SPECULAR = 0.35;
		// The picture's strands in the person's own colour, never quite black.
		color = mix(color, hair * clamp(light / 0.035, 0.3, 2.5), 0.7) + 0.004;
	} else if (code > 0.17) {
		float worn = texture(macro_noise, UV * 11.0).r;
		color = mix(strap, vec3(0.16, 0.12, 0.085), worn * 0.45) * light * 1.3;
		ROUGHNESS = 0.7;
	} else if (code > 0.05) {
		color = mix(cap_color, cap_front * 0.6, step(0.5, COLOR.g)) * light * 1.3;
		float sweat = texture(macro_noise, UV * 6.0).r;
		color *= mix(0.6, 1.1, sweat);
		ROUGHNESS = 0.95;
	} else {
		color = vec3(0.55) * light * 1.6;
		METALLIC = 1.0;
		ROUGHNESS = 0.38;
	}
	// The sheet's own axes, for its bumps.
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec2 ux = dFdx(UV);
	vec2 uy = dFdy(UV);
	vec3 n = normalize(NORMAL);
	vec3 across = cross(dy, n) * ux.x + cross(n, dx) * uy.x;
	vec3 down = cross(dy, n) * ux.y + cross(n, dx) * uy.y;
	float size = inversesqrt(max(max(dot(across, across), dot(down, down)), 1e-20));
	NORMAL = normalize(n * bump.z + (across * bump.x - down * bump.y) * size * depth);
	ALBEDO = color;
}
