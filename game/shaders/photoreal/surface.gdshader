// SPDX-License-Identifier: GPL-3.0-or-later
// Anything built for the photoreal trial's fairground: a scanned material, or
// paint over steel, that ages where scripts/photoreal/fairkit.py says it does.
// UV is in metres. COLOR: r = light that gets there, g = corners and edges,
// b = where dirt gathers.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/weather.gdshaderinc"
#include "res://shaders/include/spill.gdshaderinc"
#include "res://shaders/include/ground_light.gdshaderinc"

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D orm_tex : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap_anisotropic, repeat_enable;
// Metres one copy of the scan covers.
uniform float tile = 2.0;
uniform vec3 tint : source_color = vec3(1.0);
// 1: `tint` is a coat of paint and the scan only lends it its unevenness.
uniform float painted : hint_range(0.0, 1.0) = 0.0;
uniform float metal : hint_range(0.0, 1.0) = 0.0;
// 1: wood under the paint, not steel, so it wears to the scan.
uniform float wooden : hint_range(0.0, 1.0) = 0.0;
uniform float bump : hint_range(0.0, 2.0) = 1.0;
uniform float gloss : hint_range(0.0, 1.0) = 0.5;
// How far gone it is: rust, and bare corners.
uniform float wear : hint_range(0.0, 1.0) = 0.3;
uniform float dirt : hint_range(0.0, 1.5) = 0.6;
// 1: clay in two wheel tracks along the trailer.
uniform float tracks : hint_range(0.0, 1.0) = 0.0;

// Years of weather: runs, damp and patches that differ from bay to bay.
uniform float stains : hint_range(0.0, 1.0) = 0.0;
// Metres to a sheet of roofing; each has faded its own way.
uniform float sheets = 0.0;
// How much of what faces up is under snow.
uniform float snow = 0.0;
// Metres from rib to rib of a level roof.
uniform float ribs = 0.0;
// Lowest and highest the ribbed sheet goes in its model.
uniform vec2 rib_levels = vec2(0.0);

// Old steel out of doors: coats of paint flaking off each other, rust creeping
// up from the ground, and leaks through a roof.
uniform float chipped : hint_range(0.0, 1.0) = 0.0;

varying vec3 world_pos;
varying vec3 world_up;
varying vec3 local_pos;
varying float lateral;
// Copies of a model stand side by side, but no two have aged alike.
varying flat vec2 elsewhere;

void vertex() {
	if (ribs > 0.0) {
		// The ribs' depth beats against the pixels too, in every shadow worked
		// out from the screen. Flat far off, and just outside the sheet the
		// rays know, or that would shade it.
		float far = distance((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
		VERTEX.y = mix(VERTEX.y, NORMAL.y > 0.0 ? rib_levels.y : rib_levels.x, smoothstep(9.0, 20.0, far));
	}
	local_pos = VERTEX;
	lateral = VERTEX.x;
	elsewhere = fract(sin(floor(MODEL_MATRIX[3].xz * 2.0 + 0.5) * vec2(12.99, 78.23)) * 437.6) * step(0.001, chipped);
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_up = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

float noise_at(vec2 at) {
	return texture(macro_noise, at).r;
}

void fragment() {
	vec4 worn = COLOR;
	float smoothed = 0.0;
	if (ribs > 0.0) {
		// Ribs finer than a few pixels beat against them in rings. Far off
		// they're a level sheet, as bright as ribs are on average.
		smoothed = smoothstep(0.1, 0.32, fwidth(local_pos.x) / ribs);
		worn = mix(worn, vec4(0.86, 0.3, 0.2, 1.0), smoothed);
		NORMAL = normalize(mix(NORMAL, (VIEW_MATRIX * vec4(0.0, sign(world_up.y), 0.0, 0.0)).xyz, smoothed));
	}
	vec2 at = UV + elsewhere * 5.0;
	vec2 uv = vec2(at.x, -at.y) / tile;
	vec3 scan = texture(albedo_tex, uv).rgb;
	vec3 orm = texture(orm_tex, uv).rgb;
	float broad = noise_at(at * 0.21 + local_pos.xz * 0.05);
	float mid = noise_at(at * vec2(0.9, 1.1) + 0.3);
	float fine = noise_at(at * 4.3 + 0.7);
	vec3 albedo = mix(scan * tint, tint * mix(0.78, 1.08, broad), painted);
	float rough = mix(orm.g, mix(0.75, 0.22, gloss) + (mid - 0.5) * 0.3, painted);
	float metallic = metal * (1.0 - painted);
	vec2 lean = (texture(normal_tex, uv).rg * 2.0 - 1.0) * bump * mix(1.0, mix(0.25, 0.9, wooden), painted);

	// Corners first, then in from there; steel shines through before it rusts.
	float gone = worn.g * 0.22 + broad * 0.35 + mid * 0.45 + fine * 0.28 + (1.0 - orm.r) * 0.2;
	float bare = smoothstep(1.02 - wear * 0.5, 1.1 - wear * 0.5, gone);
	float pitted = dot(texture(rust_albedo, uv * tile * 0.5).rgb, vec3(0.33));
	vec3 rusty = mix(vec3(0.045, 0.02, 0.012), vec3(0.3, 0.125, 0.05), smoothstep(0.02, 0.3, pitted) * 0.7 + fine * 0.3);
	rusty = mix(rusty, scan * 0.9, wooden);
	albedo = mix(albedo, rusty, bare * max(painted, metal));
	float shine = bare * smoothstep(0.55, 0.65, fine) * worn.g * (1.0 - wooden);
	albedo = mix(albedo, vec3(0.42, 0.4, 0.38), shine * 0.6 * painted);
	metallic = mix(metallic, shine * 0.8, bare);
	rough = mix(rough, mix(0.86, 0.4, shine), bare * max(painted, metal));
	// Rust runs down from it.
	float run = smoothstep(0.52, 0.75, noise_at(vec2(at.x * 3.1, at.y * 0.22)) * 0.7 + broad * 0.35) * wear * painted * (1.0 - wooden * 0.7);
	albedo = mix(albedo, albedo * vec3(0.62, 0.44, 0.32), run * 0.7);

	if (stains > 0.0) {
		vec2 flat_at = world_pos.xz;
		float along = world_pos.x + world_pos.z;
		float wall = 1.0 - smoothstep(0.4, 0.8, abs(world_up.y));
		float big = noise_at(flat_at * 0.13 + world_pos.y * 0.07);
		float damp = noise_at(flat_at * 0.41 + vec2(world_pos.y * 0.3, 0.2));
		// Water comes over an edge and dries on its way down.
		float runs = smoothstep(0.5, 0.72, noise_at(vec2(along * 0.9, world_pos.y * 0.09)) * 0.75 + noise_at(vec2(along * 3.7, 0.4)) * 0.3) * wall;
		float pools = smoothstep(0.52, 0.6, damp) * (1.0 - smoothstep(0.6, 0.78, damp) * 0.6) * (1.0 - wall);
		albedo *= mix(1.0, mix(0.55, 1.2, smoothstep(0.3, 0.7, big)), stains);
		albedo = mix(albedo, albedo * vec3(0.42, 0.4, 0.37), clamp(runs * 0.8 + pools * 0.6, 0.0, 1.0) * stains);
		// Gum, spilt drinks, cigarette ends.
		float spots = smoothstep(0.72, 0.76, noise_at(flat_at * 6.1)) * (1.0 - wall) * (1.0 - painted);
		albedo = mix(albedo, albedo * 0.35, spots * 0.7 * stains);
		rough = clamp(rough - pools * 0.12 * stains, 0.05, 1.0);
	}
	if (sheets > 0.0) {
		float sheet = floor(local_pos.x / sheets);
		float own = fract(sin(sheet * 12.7 + floor(world_pos.x * 0.17 + world_pos.z * 0.17) * 3.1) * 437.5);
		albedo *= mix(0.62, 1.25, own);
		// Laps rust first, and so do the lines of screws.
		float lap = smoothstep(0.05, 0.0, abs(fract(local_pos.x / sheets) - 0.02) * sheets);
		float screws = smoothstep(0.09, 0.0, abs(fract(local_pos.z / 1.12 + 0.08) - 0.5) * 1.12) * mid;
		albedo = mix(albedo, rusty, clamp(lap * 0.55 * mid * 1.6 + screws * 0.8, 0.0, 0.85) * (1.0 - smoothed));
	}

	if (chipped > 0.0) {
		float level = abs(world_up.y);
		bool under = sheets > 0.0 && world_up.y < 0.0;
		// Flakes with a hard edge: an older coat first, then rust.
		float flaking = noise_at(at * 1.7 + 0.13) * 0.55 + noise_at(at * 7.3) * 0.3 + broad * 0.35 + worn.g * 0.12;
		float older = smoothstep(0.735, 0.75, flaking) * (1.0 - smoothed);
		float through = smoothstep(0.79, 0.81, flaking) * (1.0 - smoothed);
		albedo = mix(albedo, sheets > 0.0 ? vec3(0.3, 0.3, 0.29) * (0.7 + 0.5 * fine) : vec3(0.1, 0.13, 0.1) * (0.8 + 0.4 * mid), older * chipped);
		albedo = mix(albedo, rusty, through * chipped);
		rough = mix(rough, 0.8, max(older, through) * chipped);
		if (sheets > 0.0) {
			// Now and then a sheet was replaced, and never painted.
			float number = floor(local_pos.x / sheets);
			float mended = step(0.93, fract(sin(number * 7.31 + dot(elsewhere, vec2(31.7, 57.1))) * 917.3));
			albedo = mix(albedo, vec3(0.34, 0.35, 0.35) * mix(0.55, 1.05, mid), mended * (1.0 - bare) * chipped);
		}
		if (under) {
			// Where it leaked: brown within, a darker tide mark round it, and
			// a run down the slope of the sheet.
			float leak = noise_at(world_pos.xz * 0.23 + 0.4) * 0.6 + noise_at(world_pos.xz * 0.9) * 0.3 + fine * 0.12;
			float inside = smoothstep(0.56, 0.64, leak);
			float rim = inside * (1.0 - smoothstep(0.64, 0.71, leak));
			float drip = smoothstep(0.6, 0.8, noise_at(vec2(world_pos.x * 1.9, world_pos.z * 0.11)));
			albedo = mix(albedo, albedo * vec3(0.7, 0.52, 0.36), clamp(inside * 0.7 + drip * 0.45, 0.0, 1.0) * chipped);
			albedo = mix(albedo, vec3(0.05, 0.028, 0.016), rim * 0.65 * chipped);
			// Decades of dust and exhaust hang in the corners.
			albedo *= mix(1.0, mix(0.6, 1.0, worn.r), chipped);
		} else if (sheets == 0.0) {
			// Wet feet: rust climbs a post from its plate, blistering as it goes.
			float foot = smoothstep(0.75, 0.05, local_pos.y + (mid - 0.5) * 0.7 + (fine - 0.5) * 0.3) * (1.0 - level * 0.5);
			albedo = mix(albedo, rusty * mix(0.7, 1.25, fine), foot * 0.9 * chipped);
			rough = mix(rough, 0.92, foot * chipped);
			metallic *= 1.0 - foot * chipped;
			// Rubbed pale and greasy where people lean and hold on.
			float hands = smoothstep(0.7, 0.35, abs(local_pos.y - 1.45)) * smoothstep(0.4, 0.62, mid) * (1.0 - level);
			albedo = mix(albedo, albedo * 1.5 + 0.012, hands * 0.4 * chipped);
			rough = mix(rough, 0.34, hands * 0.6 * chipped);
		}
	}

	// Clay, thickest where it was thrown or carried.
	float relief = 1.0 - orm.r;
	float lie = worn.b * dirt * 0.95 + (mid - 0.5) * 0.8 + (fine - 0.5) * 0.5 + (broad - 0.5) * 0.6 + relief * 0.25;
	float lane = tracks * exp(-pow((abs(lateral) - 0.78) / 0.25, 2.0));
	lie += lane * 0.55 - tracks * 0.06;
	float mud = smoothstep(0.52, 0.86, lie);
	float dust = clamp(worn.b * dirt, 0.0, 1.0) * (0.35 + 0.35 * mid);
	vec3 clay = texture(mud_albedo, at * 0.5).rgb * vec3(0.98, 0.9, 0.8);
	// Rolled flat in bars by the tread.
	float bars = smoothstep(0.35, 0.6, abs(fract(local_pos.z * 9.0 + abs(lateral) * 3.0) - 0.5) * 2.0);
	clay *= mix(1.0, 0.72 + 0.4 * bars, lane);
	albedo = mix(albedo, albedo * 0.5 + vec3(0.16, 0.1, 0.06) * 0.6, dust);
	albedo = mix(albedo, clay, mud * 0.94);
	rough = mix(rough, 0.9, max(mud, dust));
	metallic *= (1.0 - mud) * (1.0 - dust * 0.7);
	lean = mix(lean, (texture(mud_normal, at * 0.5).rg * 2.0 - 1.0), mud * 0.85);

	if (snow > 0.0) {
		// Lies on what faces up, thinner on a slope, and drifts off in patches.
		float lying = snow * smoothstep(0.3, 0.62, world_up.y + (mid - 0.5) * 0.5 + (fine - 0.5) * 0.15);
		albedo = mix(albedo, vec3(0.78, 0.8, 0.83) * mix(0.9, 1.05, broad), lying);
		rough = mix(rough, 0.85, lying);
		metallic *= 1.0 - lying;
		lean *= 1.0 - lying * 0.8;
	}
	ALBEDO = albedo * mix(1.0, 0.6, dh_wet);
	ROUGHNESS = clamp(rough * mix(1.0, 0.5, dh_wet), 0.06, 1.0);
	METALLIC = metallic;
	SPECULAR = 0.4;
	AO = mix(0.25, 1.0, worn.r) * mix(1.0, orm.r, 0.7);
	AO_LIGHT_AFFECT = 0.35;
	EMISSION = spilled(ALBEDO, world_up, world_pos, 0.3) * AO;
	IRRADIANCE = ground_light(world_pos, normalize(world_up));
	NORMAL_MAP = vec3(lean * (1.0 - smoothed) * 0.5 + 0.5, 1.0);
	NORMAL_MAP_DEPTH = 1.0;
}
