// SPDX-License-Identifier: GPL-3.0-or-later
// Cast concrete that cars have been thrown at for years. The wall and the
// signs painted on it share this, in world space, so mud, rubber and chips
// run on across both.
#include "res://shaders/include/weather.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D worn_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D worn_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_height : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap_anisotropic, repeat_enable;

const float CAST = 2.16;
const float WORN = 3.0;

struct Wall {
	vec3 albedo;
	vec2 bump;
	float roughness;
	float ao;
	float specular;
	// How far the surface has lost its skin, for what's painted on it.
	float broken;
	float height;
};

float wall_noise(vec2 at) {
	return texture(macro_noise, at).r;
}

// `at`: metres along the wall and up from the track. `shade`: this panel's own.
Wall bare_wall(vec2 at, float shade) {
	Wall w;
	vec2 uv = vec2(at.x + floor(shade * 7.0) * 0.61, -at.y) / CAST;
	vec2 uv2 = vec2(at.x + 0.7, -at.y) / WORN;
	vec4 orm = texture(orm_tex, uv);
	// Where it has weathered through to the coarse stuff.
	float broad = wall_noise(at * vec2(0.055, 0.11) + shade * 3.1);
	float fine = wall_noise(at * vec2(0.6, 0.75));
	w.broken = smoothstep(0.5, 0.62, broad * 0.6 + fine * 0.42 + (0.5 - orm.b) * 0.15);
	w.albedo = mix(texture(albedo_tex, uv).rgb * vec3(1.55, 1.48, 1.44), texture(worn_albedo, uv2).rgb * 0.74, w.broken * 0.85);
	w.albedo = mix(vec3(dot(w.albedo, vec3(0.3, 0.6, 0.1))), w.albedo, 0.65) * mix(0.8, 1.12, shade);
	vec2 cast = texture(normal_tex, uv).rg * 2.0 - 1.0;
	vec2 worn = texture(worn_normal, uv2).rg * 2.0 - 1.0;
	w.bump = mix(cast, worn * 1.3, w.broken);
	w.roughness = mix(orm.g, 0.94, w.broken);
	w.ao = mix(mix(1.0, orm.r, 0.5), 0.95, w.broken);
	w.specular = 0.35;
	w.height = orm.b;
	return w;
}

// Everything the track has put on it since. `top`: how high the wall is.
void dirty_wall(inout Wall w, vec2 at, float shade, float top) {
	float broad = wall_noise(at * vec2(0.045, 0.0) + 0.37);
	float mid = wall_noise(at * vec2(0.31, 0.22));
	float fine = wall_noise(at * vec2(1.7, 1.9));
	float grain = wall_noise(at * vec2(6.3, 5.7) + 0.4);

	// Rain has washed soot and dust down from the top in long thin runs.
	float runs = wall_noise(vec2(at.x * 1.15, at.y * 0.035 + shade));
	float thin = wall_noise(vec2(at.x * 4.1, at.y * 0.06 + shade * 2.0));
	float below_top = smoothstep(0.0, 0.9, (at.y + 0.1) / top);
	float grime = smoothstep(0.46, 0.72, runs * 0.65 + thin * 0.4) * below_top;
	w.albedo *= mix(vec3(1.0), vec3(0.52, 0.49, 0.45), grime * 0.75);
	w.albedo *= mix(1.0, 0.78, smoothstep(top - 0.1, top, at.y) * smoothstep(0.35, 0.6, mid));

	// Bumpers and tyres: long scuffs that follow the wall, darkest at hub
	// height, each a bundle of scratches.
	float lane = exp(-pow((at.y - 0.5) / 0.2, 2.0));
	float where = smoothstep(0.42, 0.58, wall_noise(vec2(at.x * 0.075, at.y * 0.5 + 0.21)));
	float scratches = smoothstep(0.42, 0.7, wall_noise(vec2(at.x * 0.16, at.y * 9.0)) * 0.7 + wall_noise(vec2(at.x * 0.5, at.y * 23.0)) * 0.38);
	float rubber = lane * where * scratches;
	w.albedo = mix(w.albedo, vec3(0.022, 0.021, 0.02), rubber * 0.86);
	w.roughness = mix(w.roughness, 0.6, rubber);
	// Paint left behind by whoever hit it: a few colours, thin and broken.
	float smear = smoothstep(0.62, 0.7, wall_noise(vec2(at.x * 0.06 + 0.5, at.y * 0.9)))
		* smoothstep(0.5, 0.62, wall_noise(vec2(at.x * 0.22, at.y * 6.0 + 0.3)) * 0.75 + scratches * 0.2) * exp(-pow((at.y - 0.62) / 0.16, 2.0)) * step(0.35, w.height + grain * 0.4);
	float whose = fract(floor(at.x / 11.0) * 0.618);
	vec3 paint = whose < 0.3 ? vec3(0.33, 0.03, 0.02) : (whose < 0.55 ? vec3(0.62, 0.6, 0.55) : (whose < 0.8 ? vec3(0.06, 0.09, 0.17) : vec3(0.5, 0.3, 0.02)));
	w.albedo = mix(w.albedo, paint, smear * mix(0.25, 0.8, fine));

	// Clay: caked on along the foot, thinning to spatter and then dust. The
	// clay's own relief breaks up its edge.
	float relief = texture(mud_height, at * 0.55).b;
	float reach = 0.02 + broad * 0.36 + mid * 0.2;
	float cake = smoothstep(0.05, -0.09, at.y - reach + (0.5 - relief) * 0.3 + (fine - 0.5) * 0.22);
	float up_wall = smoothstep(top * 1.05, 0.1, at.y);
	// Thrown drops, in bursts, drawn out along the wall.
	float burst = smoothstep(0.4, 0.62, wall_noise(at * vec2(0.23, 0.4) + 0.13)) * (0.35 + 0.65 * up_wall);
	float spatter = smoothstep(0.80 - 0.19 * burst, 0.84 - 0.19 * burst, wall_noise(at * vec2(2.6, 4.4)) * 0.72 + grain * 0.28);
	float mud = clamp(max(cake, spatter * 0.85), 0.0, 1.0);
	float dust = up_wall * (0.34 + 0.5 * smoothstep(0.35, 0.65, mid)) * (0.6 + 0.4 * (1.0 - w.height));
	vec3 clay = texture(mud_albedo, at * 0.55).rgb * vec3(0.98, 0.9, 0.8);
	// It greys as it dries on the wall; at full colour it reads as rust.
	clay = mix(vec3(dot(clay, vec3(0.3, 0.6, 0.1))), clay, 0.62) * vec3(1.04, 0.97, 0.88);
	// Thin edges have dried paler.
	vec3 dried = clay * 1.45 + vec3(0.02, 0.012, 0.006);
	w.albedo = mix(w.albedo, w.albedo * 0.55 + vec3(0.21, 0.125, 0.072) * 0.5, dust * 0.7);
	w.albedo = mix(w.albedo, mix(dried, clay, smoothstep(0.35, 1.0, mud)), smoothstep(0.1, 0.7, mud));
	vec2 lumps = texture(mud_normal, at * vec2(0.55, 0.8)).rg * 2.0 - 1.0;
	w.bump = mix(w.bump, lumps * 1.1, smoothstep(0.1, 0.8, mud));
	w.roughness = mix(w.roughness, 0.93, max(mud, dust * 0.6));
	w.specular = mix(w.specular, 0.25, mud);
	// Little light gets in where the wall meets the ground.
	w.ao *= mix(0.7, 1.0, smoothstep(-0.02, 0.2, at.y));

	// Rain soaks in from the foot and runs down.
	float wet = dh_wet * mix(0.75, 1.0, runs);
	w.albedo *= mix(1.0, 0.5, wet);
	w.roughness *= mix(1.0, 0.42, wet);
	w.specular = mix(w.specular, 0.5, wet);
	w.bump *= mix(1.0, 0.6, wet);
}
