// SPDX-License-Identifier: GPL-3.0-or-later
// Wheels of the photoreal trial's car (PhotorealCar): modelled rims and scanned
// rust and mud, with the same per-car values as car_tire.gdshader. COLOR.a says
// what a surface is: 1 rubber (r = 1 on the tread, g across it 0-1, UV.x round
// it and UV.y in metres over it), 0.8 chrome, 0.6 painted steel, 0.4 dark.
// COLOR.b is how open a spot is to the light.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D flakes : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D marks : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
instance uniform vec3 rim_color : source_color = vec3(0.2);
// Mud and snow together, see caked_snow.gdshaderinc.
instance uniform float dirt_amount = 0.4;
instance uniform vec2 wheel_look = vec2(0.0);

#include "res://shaders/include/tire_tread.gdshaderinc"
#include "res://shaders/include/caked_snow.gdshaderinc"
#include "res://shaders/include/ground_light.gdshaderinc"

const float ROUND = 2.2;  // metres round the tyre

const float FLAT = 0.349;  // from the hub to the ground it stands on

varying float radius;

void vertex() {
	radius = length(VERTEX.yz);
	if (COLOR.a > 0.9) {
		// The car's weight: a flat patch on the ground, and the walls bulging
		// out beside it.
		vec3 down = normalize((inverse(MODEL_MATRIX) * vec4(0.0, -1.0, 0.0, 0.0)).xyz * vec3(0.0, 1.0, 1.0));
		float below = dot(VERTEX, down);
		VERTEX -= down * max(below - FLAT, 0.0);
		float bulge = smoothstep(0.24, 0.35, below) * (1.0 - COLOR.r) * smoothstep(0.205, 0.26, radius);
		VERTEX.x += sign(VERTEX.x) * bulge * 0.014;
	}
}

void fragment() {
	float mud_coat = mud_in(dirt_amount);
	float snow = snow_in(dirt_amount);
	float code = COLOR.a;
	float open = COLOR.b;
	float rubber = step(0.9, code);
	vec2 metres = rubber > 0.5 ? UV * vec2(ROUND, 1.0) : UV * 0.5 + rim_color.rg * 7.0;
	vec4 flake = texture(flakes, metres * 1.4 + 0.3);
	vec4 mark = texture(marks, metres * 1.1);
	float broad = texture(macro_noise, metres * 0.8).r;
	float fine = texture(macro_noise, metres * 6.0).r;
	vec4 mud_tex = texture(mud_map, metres * 2.0);
	vec4 mud_bump = texture(mud_normal, metres * 2.0);
	float clod = mud_tex.a;
	vec3 clay = mix(0.55, 1.25, smoothstep(0.02, 0.32, dot(mud_tex.rgb, vec3(0.3, 0.6, 0.1)))) * vec3(0.262, 0.158, 0.094);
	const vec3 DUST = vec3(0.235, 0.154, 0.097);
	vec2 bump = vec2(0.0);
	float mud;
	float film;
	float snowy;
	if (rubber > 0.5) {
		float a = COLOR.g * 2.0 - 1.0;
		float soft = clamp(fwidth(UV.x) * 34.0, 0.03, 0.5);
		float shown = 1.0 - smoothstep(0.2, 0.5, soft);
		float on_tread = COLOR.r;
		// The lugs run on down the shoulder.
		float shoulder = smoothstep(0.322, 0.350, radius);
		float block = tread(UV.x, a, soft);
		float height = mix(0.6, block, shown * shoulder);
		// Sidewall: fine cords, a raised rib, blocks of moulded lettering nobody can read.
		float ribs = (sin(radius * 2600.0) * 0.5 + 0.5) * smoothstep(0.300, 0.305, radius) * smoothstep(0.322, 0.316, radius);
		float word = step(0.5, fract(UV.x * 3.0)) * step(0.30, fract(UV.x * 57.0)) * step(0.282, radius) * step(radius, 0.297) * step(0.18, abs(fract(UV.x * 57.0 * 2.0 + floor(radius * 260.0) * 0.37) - 0.5));
		float side_detail = clamp(1.4 - fwidth(radius) * 500.0, 0.0, 1.0) * (1.0 - shoulder);
		vec3 black = mix(vec3(0.018), vec3(0.034, 0.032, 0.030), mark.a * 0.6 + broad * 0.4);
		black *= mix(1.0, 0.65 + 0.5 * height, shoulder);
		black += 0.012 * (ribs + word) * side_detail;
		// A band of white rubber, gone yellow and scuffed on kerbs.
		float edge = max(fwidth(radius), 0.0004);
		float band = smoothstep(0.250 - edge, 0.250 + edge, radius) * (1.0 - smoothstep(0.266 - edge, 0.266 + edge, radius));
		black = mix(black, vec3(0.46, 0.42, 0.33) * mix(0.55, 1.0, mark.a) * (1.0 - 0.6 * smoothstep(0.55, 0.7, flake.b)), band * wheel_look.y);
		ALBEDO = black;
		ROUGHNESS = mix(0.70, 0.86, mark.a);
		SPECULAR = 0.28;
		METALLIC = 0.0;
		film = clamp((0.25 + mud_coat) * mix(0.35, 0.95, broad * 0.5 + fine * 0.5) * mix(0.75, 1.0, shoulder), 0.0, 0.85);
		// Packed between the lugs, worn off the tops of them, splashed up the side.
		float packed = shoulder * (1.0 - height) * 1.3 + (1.0 - shoulder) * 0.32 + (broad - 0.5) * 1.1;
		// Snow stays in the grooves and dusts the sidewall.
		snowy = snow * clamp((1.3 - height * 1.1) * shoulder + smoothstep(0.35, 0.7, fine) * 0.45 * (1.0 - shoulder), 0.0, 1.0);
		mud = smoothstep(0.0, 0.2, mud_coat * (0.35 + packed) - 0.42 + (clod - 0.5) * 0.5);
		if (shown > 0.0) {
			const float STEP = 0.0016;
			vec2 slope = vec2(tread(UV.x + STEP, a, soft) - block, tread(UV.x, a + STEP * 9.0, soft) - block);
			bump = vec2(-slope.x, slope.y) * 0.95 * shown * shoulder;
			if (tread_kind > 4.5) {
				float steel = stud(UV.x, a) * on_tread * shown;
				ALBEDO = mix(ALBEDO, vec3(0.55), steel);
				METALLIC = steel;
				ROUGHNESS = mix(ROUGHNESS, 0.35, steel);
			}
		}
		bump.y += (cos(radius * 2600.0) * ribs * 0.25 + (word > 0.5 ? 0.12 : 0.0)) * side_detail;
		bump += (flake.rg * 2.0 - 1.0) * 0.12;
		AO = open * mix(1.0, mix(0.35, 1.0, height), shoulder * shown);
	} else {
		float chrome = step(0.7, code);
		float dark = 1.0 - step(0.5, code);
		float edge = smoothstep(0.200, 0.212, radius);
		// Salt gets under the paint first at the rim, the slots and the nuts.
		float rot = flake.b * 0.60 + (broad - 0.5) * 0.7 + (1.0 - open) * 0.28 + edge * 0.18 + 0.08 * (fine - 0.5) - chrome * 0.24;
		float rust = smoothstep(0.50, 0.53, rot);
		float lifting = smoothstep(0.40, 0.50, rot) * (1.0 - rust);
		vec3 rust_color = texture(rust_map, metres * 1.7).rgb;
		rust_color = mix(vec3(dot(rust_color, vec3(0.35, 0.55, 0.1))) * vec3(1.25, 0.95, 0.75), rust_color, 0.62) * 0.72;
		vec3 painted = rim_color * mix(0.72, 1.05, mark.a) * mix(1.0, 0.65, lifting);
		vec3 bright = mix(vec3(0.72, 0.73, 0.75), vec3(0.42, 0.40, 0.37), lifting * 0.8);
		ALBEDO = mix(mix(painted, bright, chrome), rust_color, rust);
		METALLIC = chrome * (1.0 - rust);
		ROUGHNESS = mix(mix(0.42 + 0.2 * mark.a, 0.08 + 0.16 * mark.a + 0.2 * lifting, chrome), 0.9, rust);
		SPECULAR = 0.5;
		bump = (flake.rg * 2.0 - 1.0) * clamp(lifting + rust * 0.4, 0.0, 1.0) * 0.7;
		if (dark > 0.5) {
			ALBEDO = vec3(0.014);
			METALLIC = 0.0;
			ROUGHNESS = 0.8;
		}
		// Road grime bakes on over years: thick in every recess and round the rim,
		// smeared across the bright faces.
		float smear = smoothstep(0.30, 0.68, broad * 0.55 + fine * 0.45);
		film = clamp((0.55 + mud_coat * 0.75) * mix(0.55, 1.15, smear) * mix(1.9, 0.85, open) + smoothstep(0.150, 0.205, radius) * 0.18, 0.0, 0.93);
		mud = smoothstep(0.0, 0.2, mud_coat * (0.55 + (1.0 - open) * 0.7) + (broad - 0.5) * 0.9 - 0.52 + (clod - 0.5) * 0.5);
		AO = open;
		snowy = smoothstep(0.42, 0.5, caked_snow(snow, clamp(1.25 - open + edge * 0.6, 0.0, 1.0), broad * 0.5 + fine * 0.5)) * step(0.01, snow);
	}
	// Brake dust greys it on the wheels.
	vec3 settled = mix(DUST, vec3(0.105, 0.085, 0.068), (1.0 - rubber) * 0.6);
	ALBEDO = mix(ALBEDO, settled * mix(0.6, 1.1, fine), film);
	ALBEDO = mix(ALBEDO, clay, mud);
	ALBEDO = mix(ALBEDO, snow_color(0.55), snowy);
	ROUGHNESS = mix(mix(mix(ROUGHNESS, 0.93, film), mix(0.95, 0.66, mud_coat), mud), 0.9, snowy);
	METALLIC *= (1.0 - film) * (1.0 - mud) * (1.0 - snowy);
	bump = mix(bump, (mud_bump.rg * 2.0 - 1.0) * 0.9, mud * 0.7);
	NORMAL_MAP = vec3(clamp(bump, vec2(-0.95), vec2(0.95)) * 0.5 + 0.5, 1.0);
	AO_LIGHT_AFFECT = 0.6;
	IRRADIANCE = ground_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
