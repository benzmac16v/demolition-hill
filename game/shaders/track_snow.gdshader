// SPDX-License-Identifier: GPL-3.0-or-later
// The track in December: snow packed grey where the cars run, drifts against
// the walls, bare ice in the hollows, and slush that wears through to the
// clay as the round goes on (wear_map, painted by TrackWear).
//
// UV and COLOR are the same as in track_dirt.gdshader, and so is where the
// ice lies (that shader's damp patches): TrackGround tells the tyres.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/terrain.gdshaderinc"
#include "res://shaders/include/ruts.gdshaderinc"

uniform sampler2D packed_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D packed_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D packed_orh : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D loose_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D loose_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D loose_orh : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D tread_prints : filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
// R: driven over, G: freshly scuffed.
uniform sampler2D wear_map : hint_default_black, filter_linear, repeat_enable;

uniform float tread_tile = 7.0;
uniform float groove_center = 0.38;
uniform float groove_width = 0.32;
uniform float lap_length = 401.0;
uniform float track_width = 18.0;
uniform bool start_line = true;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float macro = texture(macro_noise, world_pos.xz * 0.011).r;
	float detail = texture(macro_noise, world_pos.xz * 0.07 + vec2(0.3, 0.7)).r;
	float across = UV.x * track_width;
	float along = UV.y * lap_length;
	float close = smoothstep(60.0, 25.0, length(VERTEX));
	vec2 track_size = vec2(track_width, lap_length);
	Ground ruts = Ground(0.0, vec2(0.0));
	if (close > 0.01) {
		vec2 right = normalize((INV_VIEW_MATRIX * vec4(TANGENT, 0.0)).xz);
		vec2 back = normalize((INV_VIEW_MATRIX * vec4(BINORMAL, 0.0)).xz);
		vec2 onward = vec2(right.y, -right.x);
		vec3 view = vec3(dot(VIEW, TANGENT), dot(VIEW, BINORMAL), dot(VIEW, NORMAL));
		if (ruts_from_above) {
			vec2 at = world_pos.xz;
			ruts = look_into_ruts(at, right, back, view, track_size, close);
			across += dot(at - world_pos.xz, right);
			along += dot(at - world_pos.xz, onward);
		} else {
			vec2 at = vec2(across, along);
			ruts = look_into_ruts(at, vec2(1.0, 0.0), vec2(0.0, sign(dot(back, onward))), view, track_size, close);
			across = at.x;
			along = at.y;
		}
	}
	vec2 wear = texture(wear_map, UV).rg;

	float off_groove = abs(UV.x - groove_center) / groove_width + (macro - 0.5) * 0.7;
	float groove = clamp(1.0 - smoothstep(0.55, 1.05, off_groove) + wear.r * 0.9, 0.0, 1.0);
	float cushion = smoothstep(0.82, 0.98, UV.x) * COLOR.r + smoothstep(0.06, 0.0, UV.x) * 0.6 * COLOR.g;
	groove *= 1.0 - cushion;
	// Read only the snow that shows.
	Layer packed;
	Layer loose;
	vec2 packed_uv = world_pos.xz / 3.0;
	vec2 loose_uv = world_pos.xz / 2.4 + vec2(0.17, 0.41);
	LayerGrads packed_at = layer_grads(packed_uv);
	LayerGrads loose_at = layer_grads(loose_uv);
	if (groove > ONLY_A) {
		packed = sample_layer_at(packed_albedo, packed_normal, packed_orh, packed_uv, detail, packed_at);
	}
	if (groove < ONLY_B) {
		loose = sample_layer_at(loose_albedo, loose_normal, loose_orh, loose_uv, detail, loose_at);
	}
	Layer l;
	if (groove <= ONLY_A) {
		l = loose;
	} else if (groove >= ONLY_B) {
		l = packed;
	} else {
		l = blend_layers(loose, packed, groove, 0.2);
	}

	// Wheel tracks run the length of the lap; the deepest are down to slush.
	float wander = (texture(macro_noise, vec2(along * 0.004, 0.37)).r - 0.5) * 3.0;
	float fine = texture(macro_noise, vec2((across + wander * 0.4) * 1.1, along * 0.0125 + 0.5)).r;
	float rut = clamp(ruts.depth / 0.035, 0.0, 1.0) * 0.7 + fine * 0.3;
	float slush = groove * clamp(smoothstep(0.45, 0.85, rut) * 0.45 + wear.r * 0.55 + (detail - 0.5) * 0.35, 0.0, 1.0);

	vec3 albedo = l.albedo * mix(vec3(0.82, 0.86, 0.92), vec3(0.62, 0.64, 0.67), groove) * mix(0.88, 1.06, macro);
	albedo = mix(albedo, vec3(0.17, 0.135, 0.11), slush * 0.72);
	float roughness = mix(0.88, 0.62, groove);
	roughness = mix(roughness, 0.4, slush * 0.6);
	vec3 normal = l.normal;
	normal.xy -= ruts.slope * 0.55 * close;
	// Down in a rut less of the sky shows.
	albedo *= mix(1.0, 0.78, clamp(ruts.depth / DEEPEST, 0.0, 1.0));

	// Tread prints, clearest in fresh snow that somebody has just crossed.
	float near = smoothstep(26.0, 9.0, length(VERTEX));
	float printed = near * (1.0 - cushion) * mix(0.3, 1.0, groove) * smoothstep(0.25, 0.6, detail + wear.r * 0.5);
	if (printed > 0.01) {
		vec3 prints = texture(tread_prints, vec2(across / tread_tile, UV.y * round(lap_length / tread_tile))).rgb;
		normal.xy += (prints.xy - 0.5) * printed * 0.9;
		albedo *= mix(1.0, mix(0.8, 1.05, prints.z), printed);
	}

	// Ice: dark, glassy, with snow blown over its edges.
	float patchy = texture(macro_noise, vec2(across * 0.035, along * 0.012) + 0.21).r;
	float ice = smoothstep(0.56, 0.7, patchy) * (1.0 - cushion);
	float dusting = smoothstep(0.5, 0.75, detail * 0.6 + l.height * 0.4 - ice * 0.12);
	ice = smoothstep(0.25, 0.75, ice) * (1.0 - dusting * 0.7);
	float veins = 1.0 - smoothstep(0.0, 0.02 + fwidth(fine), abs(texture(macro_noise, world_pos.xz * 0.09).r - 0.5));
	albedo = mix(albedo, mix(vec3(0.07, 0.105, 0.13), vec3(0.32, 0.38, 0.42), veins * 0.5), ice * 0.85);
	roughness = mix(roughness, 0.07, ice);
	normal.xy = mix(normal.xy, vec2(0.5), ice * 0.9);

	// Snow thrown up by spinning wheels.
	albedo = mix(albedo, vec3(0.75, 0.79, 0.84), wear.g * 0.35 * (1.0 - ice));

	// Start line: sprayed on in red and green.
	float from_line = along - lap_length * step(0.5, UV.y);
	if (start_line && abs(from_line) < 1.0) {
		vec2 cell = floor(vec2(across, from_line + 1.0));
		vec3 paint = mix(vec3(0.42, 0.02, 0.02), vec3(0.02, 0.22, 0.05), mod(cell.x + cell.y, 2.0));
		float kept = smoothstep(0.3, 0.6, detail * 0.7 + 0.25 - wear.r * 0.4);
		albedo = mix(albedo, paint, kept * 0.85 * smoothstep(1.0, 0.96, abs(from_line)));
	}

	ALBEDO = albedo;
	ROUGHNESS = roughness;
	AO = l.ao;
	AO_LIGHT_AFFECT = 0.3;
	NORMAL_MAP = clamp(normal, 0.0, 1.0);
	NORMAL_MAP_DEPTH = 1.1;
	SPECULAR = mix(0.3, 0.6, ice);
}
