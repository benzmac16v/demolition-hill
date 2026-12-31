// SPDX-License-Identifier: GPL-3.0-or-later
// The cab of the photoreal trial's car: the same mesh layout as
// car_interior.gdshader (vertex colour, gloss in its alpha, UV.x 1 on the
// steering wheel, UV2.y the Stuff), covered in scanned vinyl, cloth, rust and
// dried mud (scripts/photoreal/wear_maps.py).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/body_twist.gdshaderinc"

instance uniform vec2 body_twist = vec2(0.0);

uniform sampler2D vinyl : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D weave : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D flakes : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
instance uniform vec3 paint : source_color = vec3(0.4);
instance uniform vec3 wheel_pivot = vec3(0.0);
instance uniform float steer = 0.0;             // steering wheel angle, radians

const vec3 COLUMN = vec3(0.0, 0.42, 0.9075);  // as in car_interior.gdshader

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
	if (int(UV.x + 0.5) == 1) {
		VERTEX = wheel_pivot + turn(VERTEX - wheel_pivot, steer);
		NORMAL = turn(NORMAL, steer);
	}
	twist_body(VERTEX, NORMAL, body_twist);
}

void fragment() {
	vec3 n = normalize(local_normal);
	vec3 size = abs(n);
	// Laid on along the axis a surface faces most; `u` and `v` are where the
	// map's right and up point in the car.
	vec2 at;
	vec3 u;
	vec3 v;
	if (size.x > size.y && size.x > size.z) {
		at = local_pos.zy;
		u = vec3(0.0, 0.0, 1.0);
		v = vec3(0.0, 1.0, 0.0);
	} else if (size.y > size.z) {
		at = local_pos.xz;
		u = vec3(1.0, 0.0, 0.0);
		v = vec3(0.0, 0.0, 1.0);
	} else {
		at = local_pos.xy;
		u = vec3(1.0, 0.0, 0.0);
		v = vec3(0.0, 1.0, 0.0);
	}
	float broad = texture(macro_noise, at * 0.8 + local_pos.y * 0.7).r;
	float fine = texture(macro_noise, at * 5.0).r;
	int kind = int(stuff + 0.5);
	float up = smoothstep(0.35, 0.9, n.y);
	vec3 color = COLOR.rgb;
	float shade = max(COLOR.r, max(COLOR.g, COLOR.b));
	vec2 bump = vec2(0.0);
	float rough = mix(0.85, 0.12, COLOR.a);
	float dusty = up * smoothstep(0.2, 0.85, broad * 0.6 + fine * 0.4) * 0.5;
	float metal = 0.0;
	SPECULAR = mix(0.3, 0.5, COLOR.a);
	if (kind == 1 || kind == 5) {
		// The body's own metal: thin paint over primer on the walls, long gone
		// from the floor, and rust under both.
		vec4 flake = texture(flakes, at * 0.9 + 0.13);
		vec4 rust = texture(rust_map, at * 1.6);
		vec4 rust_way = texture(rust_normal, at * 1.6);
		vec3 coat = kind == 1 ? paint * 0.7 : vec3(0.075, 0.07, 0.066);
		coat = mix(coat, vec3(dot(paint, vec3(0.3, 0.59, 0.11)) * 0.3 + 0.07), smoothstep(0.5, 0.62, broad * 0.7 + fine * 0.3) * (kind == 1 ? 0.7 : 0.0));
		coat *= mix(1.0, 0.5, flake.a);
		float level = kind == 1 ? 0.66 : 0.42;
		float rusty = smoothstep(level - 0.02, level + 0.02, flake.b * 0.75 + broad * 0.35 - 0.05);
		float stain = smoothstep(level - 0.22, level, flake.b * 0.75 + broad * 0.35 - 0.05) * (1.0 - rusty);
		coat = mix(coat, coat * vec3(0.75, 0.5, 0.3), stain * 0.6);
		vec3 brown = mix(vec3(dot(rust.rgb, vec3(0.35, 0.55, 0.1))) * vec3(1.25, 0.95, 0.75), rust.rgb, 0.4) * 0.5;
		color = mix(coat, brown, rusty) * (kind == 1 ? shade : shade * 0.9);
		bump = mix((flake.rg * 2.0 - 1.0) * 0.5, rust_way.rg * 2.0 - 1.0, rusty);
		rough = mix(0.5 + flake.a * 0.25, 0.95, rusty);
		if (kind == 5) {
			// Clay off boots and through the holes, dried.
			vec4 mud = texture(mud_map, at * 1.8);
			vec4 mud_way = texture(mud_normal, at * 1.8);
			float clay = smoothstep(0.5, 0.62, broad * 0.6 + fine * 0.15 + mud.a * 0.3) * up;
			color = mix(color, mud.rgb * shade, clay);
			bump = mix(bump, mud_way.rg * 2.0 - 1.0, clay);
			rough = mix(rough, 0.95, clay);
		}
	} else if (kind == 2 || kind == 4) {
		// Vinyl, and moulded plastic with a finer grain: bleached on top, dark
		// and shiny where hands and backs rub it, cracked where the sun got it.
		vec4 hide = texture(vinyl, at * (kind == 2 ? 3.2 : 7.0));
		bump = (hide.rg * 2.0 - 1.0) * (kind == 2 ? 1.5 : 0.6);
		float grey = dot(color, vec3(0.3, 0.59, 0.11));
		color = mix(color, mix(color, vec3(grey), 0.35) * 1.3 + 0.01, up * smoothstep(0.15, 0.85, broad) * 0.8);
		color *= mix(1.0, hide.b * 2.0, 0.9);
		float greasy = smoothstep(0.25, 0.85, texture(macro_noise, at * 1.1 + 0.4).r * 0.75 + fine * 0.25);
		color *= mix(1.06, 0.74, greasy);
		rough = mix(0.62, 0.4, greasy) + (hide.a - 0.5) * 0.3;
		if (kind == 2) {
			float split = abs(texture(macro_noise, at * 1.3 + 0.17).r - 0.5);
			float frayed = fine * 0.006;
			float open = (1.0 - smoothstep(0.002 + frayed, 0.005 + frayed, split)) * up * smoothstep(0.5, 0.62, broad);
			color = mix(color, vec3(0.2, 0.13, 0.055) * shade * 4.0, open);  // foam, gone brown
			rough = mix(rough, 1.0, open);
		}
	} else if (kind == 3) {
		vec4 cloth = texture(weave, at * 2.6);
		bump = cloth.rg * 2.0 - 1.0;
		color *= cloth.b * 2.0;
		color = mix(color, color * vec3(0.55, 0.45, 0.36), smoothstep(0.5, 0.68, broad * 0.6 + fine * 0.4) * 0.8);
		rough = 0.95;
	} else if (kind == 6) {
		float ring = texture(macro_noise, vec2(local_pos.x * 0.5, local_pos.y * 9.0)).r;
		color *= mix(0.45, 1.6, ring);
	} else {
		// Trim, dials and knobs. The bright ones are plated.
		metal = step(0.55, COLOR.a) * step(0.25, COLOR.g);
		color = mix(color, vec3(0.6), metal * 0.6);
		rough = mix(rough, 0.22 + fine * 0.2, metal);
		dusty *= 1.0 - metal;
		color *= mix(0.75, 1.1, fine);
	}
	color = mix(color, vec3(0.19, 0.135, 0.085) * clamp(shade * 1.6, 0.35, 1.0), dusty);
	ALBEDO = color;
	METALLIC = metal;
	ROUGHNESS = clamp(mix(rough, 0.97, dusty), 0.05, 1.0);
	// Bumps are of the car, which may be bent; how it's bent hardly turns them.
	vec3 bumped = normalize(n + (u * bump.x + v * bump.y) * 0.9);
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(MODEL_NORMAL_MATRIX * (bumped - n), 0.0)).xyz);
	// Light only comes in at the windows.
	AO = 0.7;
	AO_LIGHT_AFFECT = 0.0;
}
