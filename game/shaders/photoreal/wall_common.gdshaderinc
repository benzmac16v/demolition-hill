// SPDX-License-Identifier: GPL-3.0-or-later
// Cast concrete that cars have been thrown at for years. The wall and the
// boards bolted to it share this, laid out along the lap, so mud, rubber and
// damp run on across both.
#include "res://shaders/include/weather.gdshaderinc"
#include "res://shaders/include/spill.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D worn_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D worn_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
// The clay the track is made of, as scanned for it: colour and height, then
// slope and roughness.
uniform sampler2D clay_surface : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D clay_detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec3 clay_tint = vec3(1.0);
// How much of it the track throws: all of it on clay, little on pavement.
uniform float clay_thrown = 1.0;
// 1: what's thrown is snow.
uniform float winter = 0.0;
uniform sampler2D macro_noise : filter_linear_mipmap_anisotropic, repeat_enable;

const float CAST = 2.16;
const float WORN = 3.0;

struct Wall {
	vec3 albedo;
	vec2 bump;
	float roughness;
	float ao;
	float specular;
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
	vec3 orm = texture(orm_tex, uv).rgb;
	// Where the cement skin has weathered off and left sand.
	float broad = wall_noise(at * vec2(0.055, 0.11) + shade * 3.1);
	float fine = wall_noise(at * vec2(0.6, 0.75));
	float sandy = smoothstep(0.46, 0.64, broad * 0.6 + fine * 0.42 + (0.5 - orm.b) * 0.2);
	w.albedo = mix(texture(albedo_tex, uv).rgb * vec3(1.5, 1.46, 1.43), texture(worn_albedo, uv2).rgb * 0.8, sandy * 0.8);
	w.albedo = mix(vec3(dot(w.albedo, vec3(0.3, 0.6, 0.1))), w.albedo, 0.7);
	vec2 cast = texture(normal_tex, uv).rg * 2.0 - 1.0;
	vec2 worn = texture(worn_normal, uv2).rg * 2.0 - 1.0;
	w.bump = mix(cast * 0.8, worn * 1.2, sandy);
	w.roughness = mix(orm.g, 0.94, sandy);
	w.ao = mix(mix(1.0, orm.r, 0.5), 0.95, sandy);
	w.specular = 0.3;
	w.height = orm.b;
	return w;
}

// Everything the track has put on it since. `top`: how high the wall is;
// `raced`: 1 on the side cars rub along, 0 behind it.
void dirty_wall(inout Wall w, vec2 at, float shade, float top, float raced) {
	float broad = wall_noise(vec2(at.x * 0.045, 0.37));
	float mid = wall_noise(at * vec2(0.31, 0.22));
	float fine = wall_noise(at * vec2(1.7, 1.9));
	float grain = wall_noise(at * vec2(6.3, 5.7) + 0.4);

	// Rain has washed soot and dust down from the top in long thin runs, some
	// of them white with lime out of the cement.
	float runs = wall_noise(vec2(at.x * 1.15, at.y * 0.035 + shade));
	float thin = wall_noise(vec2(at.x * 4.1, at.y * 0.06 + shade * 2.0));
	float reaches = smoothstep(0.1, 0.95, (at.y + (runs - 0.5) * 1.5) / top);
	float grime = smoothstep(0.44, 0.68, runs * 0.6 + thin * 0.44) * reaches;
	w.albedo *= mix(vec3(1.0), vec3(0.46, 0.43, 0.38), grime * 0.8);
	float lime = smoothstep(0.64, 0.74, wall_noise(vec2(at.x * 1.9 + 0.33, at.y * 0.05)) * 0.8 + fine * 0.2) * smoothstep(0.1, 0.5, at.y);
	w.albedo = mix(w.albedo, vec3(0.5, 0.49, 0.46), lime * 0.4);
	// The top edge stays damp and has gone black.
	float sooty = smoothstep(top - 0.16 - 0.12 * mid, top, at.y) * smoothstep(0.3, 0.6, mid * 0.6 + thin * 0.4);
	w.albedo *= mix(vec3(1.0), vec3(0.5, 0.48, 0.43), sooty * 0.75);

	// Bumpers and tyres: long scuffs that follow the wall, darkest at hub
	// height, each a bundle of scratches, lifting a little as the car climbs.
	float climb = at.y - (wall_noise(vec2(at.x * 0.027, 0.7)) - 0.5) * 0.32;
	float lane = exp(-pow((climb - 0.48) / 0.21, 2.0));
	float where = smoothstep(0.4, 0.56, wall_noise(vec2(at.x * 0.075, climb * 0.5 + 0.21)));
	float scratches = smoothstep(0.42, 0.7, wall_noise(vec2(at.x * 0.13, climb * 8.0)) * 0.7 + wall_noise(vec2(at.x * 0.45, climb * 23.0)) * 0.38);
	float rubber = lane * where * scratches * raced;
	// Here and there a wheel has ground its way along and left it black.
	float burnt = smoothstep(0.6, 0.72, wall_noise(vec2(at.x * 0.11 + 0.8, climb * 0.9))) * exp(-pow((climb - 0.42) / 0.17, 2.0)) * raced;
	rubber = max(rubber, burnt * smoothstep(0.25, 0.6, scratches * 0.5 + fine * 0.6));
	w.albedo = mix(w.albedo, vec3(0.03, 0.029, 0.028), rubber * 0.82);
	w.roughness = mix(w.roughness, 0.62, rubber);
	// Steel has scraped it pale.
	float scraped = smoothstep(0.66, 0.74, wall_noise(vec2(at.x * 0.19 + 0.4, climb * 15.0)) * 0.75 + grain * 0.25) * exp(-pow((climb - 0.6) / 0.24, 2.0)) * raced;
	w.albedo = mix(w.albedo, vec3(0.5, 0.48, 0.44), scraped * 0.6);
	// Paint left behind by whoever hit it: a few colours, thin and broken.
	float smear = smoothstep(0.6, 0.68, wall_noise(vec2(at.x * 0.06 + 0.5, climb * 0.9)))
		* smoothstep(0.5, 0.62, wall_noise(vec2(at.x * 0.22, climb * 9.0 + 0.3)) * 0.75 + scratches * 0.2) * exp(-pow((climb - 0.62) / 0.16, 2.0)) * step(0.35, w.height + grain * 0.4) * raced;
	float whose = fract(floor(at.x / 11.0) * 0.618);
	vec3 paint = whose < 0.3 ? vec3(0.3, 0.035, 0.025) : (whose < 0.55 ? vec3(0.55, 0.54, 0.5) : (whose < 0.8 ? vec3(0.06, 0.09, 0.17) : vec3(0.42, 0.26, 0.03)));
	w.albedo = mix(w.albedo, paint, smear * mix(0.2, 0.75, fine));

	// Moss and algae, where it stays wet: along the foot behind, on top, less
	// where cars rub.
	float damp = smoothstep(0.5, 0.0, at.y - mid * 0.35) + 0.7 * smoothstep(top - 0.1, top, at.y);
	float moss = smoothstep(0.52, 0.72, wall_noise(at * vec2(0.17, 0.3) + 0.61) * 0.62 + fine * 0.3 + grain * 0.12) * clamp(damp, 0.0, 1.0) * mix(1.0, 0.25, raced) * (1.0 - winter * 0.5);
	w.albedo = mix(w.albedo, mix(vec3(0.045, 0.055, 0.018), vec3(0.11, 0.115, 0.04), grain), moss * 0.85);
	w.bump *= 1.0 - moss * 0.5;

	// Clay. First dust over all of it, thinning upward in no clear line, then
	// spatter, then what's caked on along the foot.
	vec4 clod = texture(clay_surface, at / 1.1);
	vec3 clay = clod.rgb * clay_tint;
	vec3 dried = mix(clay * 1.25, vec3(0.27, 0.18, 0.112), 0.55);
	vec3 thrown = mix(dried, vec3(0.56, 0.58, 0.62), winter);
	float up_wall = exp(-max(at.y - 0.06, 0.0) / (0.3 + 0.7 * broad * broad + 0.4 * (mid - 0.4)));
	float much = clay_thrown * mix(0.55, 1.0, raced);
	float dust = clamp(up_wall * 1.05 + 0.16 * mid, 0.0, 1.0) * (0.55 + 0.45 * smoothstep(0.3, 0.65, fine * 0.6 + thin * 0.4)) * mix(1.0, 0.75, w.height);
	w.albedo = mix(w.albedo, thrown, min(dust * 0.95, 0.92) * much);
	// Drops, in bursts, each with a tail down or along the wall.
	float burst = smoothstep(0.34, 0.66, wall_noise(at * vec2(0.19, 0.3) + 0.13)) * (0.3 + 0.7 * up_wall);
	float drops = wall_noise(at * vec2(3.4, 4.6)) * 0.62 + wall_noise(at * vec2(9.0, 12.0) + 0.2) * 0.38;
	float spatter = smoothstep(0.76 - 0.2 * burst, 0.83 - 0.18 * burst, drops) * mix(0.3, 1.0, raced);
	float reach = 0.1 + broad * 0.3 + (mid - 0.5) * 0.42 + (fine - 0.5) * 0.2;
	float cake = smoothstep(0.1, -0.08, at.y - reach + (0.5 - clod.a) * 0.26) * mix(0.6, 1.0, raced);
	float mud = clamp(max(cake, spatter * 0.75), 0.0, 1.0) * clamp(much * 1.2, 0.0, 1.0);
	// Lower down it's still damp.
	vec3 wet_clay = mix(clay * mix(1.0, 0.72, smoothstep(0.12, 0.0, at.y)), vec3(0.6, 0.62, 0.66), winter);
	w.albedo = mix(w.albedo, mix(thrown, wet_clay, cake), mud);
	vec3 lumps = texture(clay_detail, at / 1.1).rgb;
	w.bump = mix(w.bump, lumps.rg * 2.0 - 1.0, cake * much);
	w.roughness = mix(w.roughness, 0.95, max(mud, dust * 0.8));
	w.specular = mix(w.specular, 0.2, mud);
	// Little light gets in where the wall meets the ground.
	w.ao *= mix(0.55, 1.0, smoothstep(-0.04, 0.22, at.y));

	// Rain soaks in from the foot and runs down.
	float wet = dh_wet * mix(0.7, 1.0, runs);
	w.albedo *= mix(1.0, 0.5, wet);
	w.roughness *= mix(1.0, 0.45, wet);
	w.specular = mix(w.specular, 0.5, wet);
	w.bump *= mix(1.0, 0.6, wet);
}
