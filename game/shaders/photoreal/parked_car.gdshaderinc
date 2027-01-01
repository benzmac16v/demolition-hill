// SPDX-License-Identifier: GPL-3.0-or-later
// The spectators' cars, all but their glass. INSTANCE_CUSTOM = the paint and a
// number that's this car's own. COLOR: r = light that gets there, g = edges,
// b = dirt, a = what it's made of (STUFF in scripts/photoreal/parked_cars.py).
#include "res://shaders/include/weather.gdshaderinc"
#include "res://shaders/include/spill.gdshaderinc"
#include "res://shaders/include/ground_light.gdshaderinc"
#include "res://shaders/photoreal/parked_swap.gdshaderinc"

uniform sampler2D macro_noise : filter_linear_mipmap_anisotropic, repeat_enable;
uniform float snow = 0.0;

// Albedo and roughness of each stuff; paint's own is the car's.
const vec4 LOOKS[16] = vec4[](
	vec4(1.0, 1.0, 1.0, 0.3), vec4(0.018, 0.018, 0.019, 0.55), vec4(0.022, 0.021, 0.02, 0.85), vec4(0.56, 0.56, 0.55, 0.14), vec4(0.34, 0.34, 0.33, 0.38),
	vec4(0.5, 0.52, 0.53, 0.08), vec4(0.55, 0.17, 0.012, 0.15), vec4(0.24, 0.008, 0.007, 0.15), vec4(0.42, 0.42, 0.4, 0.15), vec4(0.1, 0.1, 0.1, 0.95),
	vec4(0.52, 0.53, 0.5, 0.4), vec4(0.006, 0.006, 0.006, 0.9), vec4(0.028, 0.028, 0.03, 0.7), vec4(0.012, 0.014, 0.014, 0.05), vec4(0.06, 0.057, 0.052, 0.95),
	vec4(0.42, 0.075, 0.02, 0.45));

#ifdef SERVICE
#include "res://shaders/photoreal/service_wear.gdshaderinc"
#endif

varying flat vec4 car;
varying flat float kind;
varying vec3 at;
varying vec3 world_pos;
varying vec3 world_up;
#ifdef SERVICE
varying vec3 facing;
#endif

float own(float n) {
	return fract(sin(car.a * 61.3 + n * 13.7) * 3751.7);
}

void vertex() {
	car = INSTANCE_CUSTOM;
	kind = floor(COLOR.a * 16.0);
	at = VERTEX;
#ifdef SERVICE
	facing = NORMAL;
#endif
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_up = normalize(mat3(MODEL_MATRIX) * NORMAL);
	if (hidden(MODEL_MATRIX, MAIN_CAM_INV_VIEW_MATRIX[3].xyz)) {
		VERTEX = vec3(0.0);
	}
}

void fragment() {
	int stuff = int(kind);
	vec4 look = LOOKS[clamp(stuff, 0, 15)];
	vec3 up = normalize(world_up);
	vec3 shifted = at + vec3(car.a * 9.0);
	float broad = texture(macro_noise, shifted.zy * vec2(0.23, 0.4) + shifted.x * 0.2).r;
	float fine = texture(macro_noise, shifted.zy * vec2(2.1, 2.7) + shifted.xz * 1.3).r;
	vec3 albedo = look.rgb;
	float rough = look.a;
	float metal = stuff == 3 ? 0.9 : (stuff == 4 ? 0.55 : 0.0);
	float coat = 0.0;
	vec3 lean = vec3(0.0);
	if (stuff == 0) {
		albedo = car.rgb;
		// Old lacquer goes chalky where the sun gets it, on some more than others.
		float chalk = smoothstep(0.55, 1.0, own(1.0)) * smoothstep(0.5, 0.95, up.y) * smoothstep(0.3, 0.6, broad);
		albedo = mix(albedo, albedo * 0.8 + vec3(0.09), chalk * 0.6);
		// Half of them have flakes in the paint, which mirror the sky a little.
		metal = 0.4 * step(0.5, own(5.0)) * (1.0 - chalk);
		rough = mix(0.24, 0.65, chalk);
		coat = 1.0 - chalk;
		// Rust starts at the arches and the sills.
		float rust = step(0.6, own(2.0)) * smoothstep(1.12, 1.28, COLOR.b + fine * 0.55 + broad * 0.3);
		albedo = mix(albedo, vec3(0.12, 0.045, 0.02) * (0.6 + fine), rust);
		rough = mix(rough, 0.95, rust);
		coat *= 1.0 - rust;
	} else if (stuff >= 5 && stuff <= 8) {
		// Moulded glass and plastic: ribs that break the light up.
		float rib = sin(at.x * (stuff == 5 ? 420.0 : 700.0));
		float seen = 1.0 - smoothstep(0.2, 0.6, fwidth(at.x) * 200.0);
		lean.x = rib * 0.22 * seen;
		albedo *= stuff == 5 ? mix(0.35, 1.1, fract(at.y * 9.0 + 0.2)) : mix(0.75, 1.2, 0.5 + 0.5 * rib * seen);
		coat = 1.0;
	} else if (stuff == 9 || stuff == 14) {
		// Greys, tans, dark reds and blues, as they came.
		float which = own(3.0);
		vec3 cloth = which < 0.4 ? vec3(0.085, 0.085, 0.09) : (which < 0.65 ? vec3(0.2, 0.145, 0.09) : (which < 0.82 ? vec3(0.11, 0.025, 0.025) : vec3(0.035, 0.05, 0.1)));
		albedo = cloth * (stuff == 9 ? 1.0 : 0.65) * (0.8 + 0.4 * fine);
	}
#ifdef SERVICE
	Worn worn = Worn(albedo, rough, metal, coat, lean);
	wear_out(worn, stuff, at, normalize(facing), COLOR.g, COLOR.b, car.a);
	albedo = worn.albedo;
	rough = worn.rough;
	metal = worn.metal;
	coat = worn.coat;
	lean = worn.lean;
#endif
	// They came down a dirt road: caked behind the wheels, a film on top.
	bool inside = stuff == 9 || stuff == 14;
	float much = mix(0.35, 1.1, own(4.0));
	float dust = inside ? 0.05 : clamp(smoothstep(0.3, 1.05, COLOR.b * 0.85 + (fine - 0.5) * 0.7 + (broad - 0.5) * 0.5) * 0.85 * much
			+ (0.05 + 0.16 * max(up.y, 0.0) * smoothstep(0.3, 0.7, broad)) * much, 0.0, 0.92);
	dust *= stuff == 11 ? 0.35 : 1.0;
	albedo = mix(albedo, vec3(0.27, 0.185, 0.12) * (0.8 + 0.4 * fine), dust);
	rough = mix(rough, 0.95, dust);
	coat *= 1.0 - smoothstep(0.0, 0.6, dust);
	metal *= 1.0 - dust;
	if (snow > 0.0 && !inside) {
		float lying = snow * smoothstep(0.45, 0.75, up.y + (fine - 0.5) * 0.3 + (broad - 0.5) * 0.4);
		albedo = mix(albedo, vec3(0.78, 0.8, 0.83), lying);
		rough = mix(rough, 0.85, lying);
		coat *= 1.0 - lying;
		metal *= 1.0 - lying;
	}
	albedo *= mix(1.0, stuff == 0 ? 0.85 : 0.65, dh_wet);
	ALBEDO = albedo;
	METALLIC = metal;
	ROUGHNESS = clamp(rough * mix(1.0, 0.55, dh_wet), 0.05, 1.0);
	SPECULAR = 0.5;
	CLEARCOAT = coat;
	CLEARCOAT_ROUGHNESS = 0.06;
#ifdef SERVICE
	lean = mat3(MODEL_MATRIX) * lean;
#endif
	NORMAL = normalize(NORMAL + (VIEW_MATRIX * vec4(lean, 0.0)).xyz);
	AO = mix(0.12, 1.0, COLOR.r) * (inside ? 0.6 : 1.0);
	AO_LIGHT_AFFECT = inside ? 0.6 : 0.2;
	EMISSION = spilled(albedo, up, world_pos, 0.25) * mix(0.2, 1.0, COLOR.r) * (inside ? 0.3 : 1.0);
	IRRADIANCE = ground_light(world_pos, normalize(up));
}
