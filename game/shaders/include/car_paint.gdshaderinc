// SPDX-License-Identifier: GPL-3.0-or-later
// Body of car_paint.gdshader and car_paint_lite.gdshader; LITE drops the
// clearcoat and the rust normal map for the Deck and Low presets. PANEL
// (car_panel*.gdshader) is a double-sided loose panel or cabin with a primer
// back and open windows.

uniform sampler2D rust_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_orh : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;

instance uniform vec3 paint : source_color = vec3(0.6, 0.1, 0.08);
instance uniform float rust_amount = 0.3;
instance uniform float dirt_amount = 0.3;
instance uniform float wear = 0.0;
instance uniform float seed = 0.0;
// Wheel arches: x front axle z, y rear axle z, z arch centre height,
// w radius (0 disables, e.g. on the cabin).
instance uniform vec4 arches = vec4(0.0);
// Cabin only: length, height, windshield rake, rear rake (x > 0 enables
// window openings computed here, with pillars, instead of vertex alpha).
instance uniform vec4 cabin_dims = vec4(0.0);
// Cabin only: half width at the base and how much narrower the roof is.
instance uniform vec2 cabin_shape = vec2(0.88, 0.16);
// Body only, car-local z of the panel seams: front door front edge, B seam,
// last door's rear edge, hood rear edge (99 = none).
instance uniform vec4 seams = vec4(99.0);
// Body only: trunk lid front edge z (99 = none), side trim height, trim
// kind (0 none, 1 chrome, 2 rubber), hood half width.
instance uniform vec4 seams2 = vec4(99.0, -9.0, 0.0, 0.0);
// Where badly bent metal tears open: in front of z = x or behind z = y
// (car local), where an engine bay or trunk sits behind the skin. The
// default never tears.
instance uniform vec2 tear_zone = vec2(-99.0, 99.0);

varying vec3 local_pos;
varying vec3 local_normal;
// Damage mask written by DamageVisuals: x how far this skin was pushed in,
// y how worn it is by rubs (both 0..1; absent = 0).
varying vec2 damage_mask;

float noise2(vec2 p) {
	return texture(macro_noise, p).r;
}

// Noise projected along the dominant local axis, so it wraps the body.
float body_noise(vec3 p, float scale) {
	vec3 n = abs(local_normal);
	vec2 uv = n.x > n.y && n.x > n.z ? p.zy : (n.y > n.z ? p.xz : p.xy);
	return noise2(uv * scale + seed);
}

// A thin dark panel gap at distance d from its line, fading out once it is
// thinner than a pixel so it doesn't shimmer at range.
float gap(float d) {
	float fw = max(fwidth(d), 1e-5);
	return (1.0 - smoothstep(0.0025, 0.0025 + fw, abs(d))) * clamp(0.003 / fw, 0.0, 1.0);
}

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
	damage_mask = CUSTOM0.xy;
}

void fragment() {
	// Arches: cut exact circles out of the body sides over each wheel.
	if (arches.w > 0.0 && abs(local_normal.x) > 0.35) {
		float front = length(vec2(local_pos.z - arches.x, local_pos.y - arches.z));
		float rear = length(vec2(local_pos.z - arches.y, local_pos.y - arches.z));
		if (min(front, rear) < arches.w) {
			discard;
		}
	}

	// Torn metal: the worst-bent skin rips open in jagged holes.
	float torn_edge = 0.0;
	if (damage_mask.x > 0.7 && (local_pos.z < tear_zone.x || local_pos.z > tear_zone.y)) {
		// A few big rips, their edges jagged by the fine noise.
		float rip = body_noise(local_pos, 1.4) * 0.8 + body_noise(local_pos, 9.0) * 0.2;
		float reach = mix(0.25, 0.45, smoothstep(0.7, 1.0, damage_mask.x));
		if (rip < reach) {
			discard;
		}
		torn_edge = 1.0 - smoothstep(0.0, 0.035, rip - reach);
	}

	float code = COLOR.a;
	float window = 1.0 - step(0.15, code);
	if (cabin_dims.x > 0.0) {
		float top = local_pos.y / cabin_dims.y + 0.5;
		float in_band = step(0.14, top) * (1.0 - step(0.86, top));
		float front = -cabin_dims.x * 0.5 + cabin_dims.z * top;
		float rear = cabin_dims.x * 0.5 - cabin_dims.w * top;
		float along = (local_pos.z - front) / max(rear - front, 0.01);
		float side_face = step(0.5, abs(local_normal.x));
		// A, B and C pillars on the sides; a frame round the screens.
		float pillars = 1.0 - step(0.07, along) * (1.0 - step(0.93, along)) * (1.0 - step(0.47, along) * (1.0 - step(0.53, along)));
		float half_w = cabin_shape.x * (1.0 - cabin_shape.y * top);
		float frame = step(half_w - 0.1, abs(local_pos.x));
		window = in_band * mix(1.0 - frame, 1.0 - pillars, side_face);
		code = mix(1.0, 0.0, window);
#ifdef PANEL
		// No glass on a derby car: see straight into the cab and out again.
		if (window > 0.5) {
			discard;
		}
#endif
	}
	float rust_panel = step(0.15, code) * (1.0 - step(0.5, code));
	float primer = step(0.5, code) * (1.0 - step(0.85, code));
	float painted = 1.0 - window - rust_panel - primer;

	float n1 = body_noise(local_pos, 0.25);
	float n2 = body_noise(local_pos, 0.9);
	float fine = body_noise(local_pos, 3.1);

	// Rust: whole panels, plus creep from the sills, arches and edges.
	float sill = 1.0 - smoothstep(-0.55, -0.05, local_pos.y);
	float creep = smoothstep(0.7, 0.85, n1 * 0.45 + n2 * 0.35 + fine * 0.2 + sill * 0.6 * rust_amount) * mix(0.25, 1.0, sill);
	float rust = clamp(rust_panel + creep * (painted + primer), 0.0, 1.0) * (1.0 - window);

	// Rust texture projected along the dominant axis (the bodies are boxy, so
	// a triplanar blend buys little), fetched only where there is rust.
	vec3 an = abs(local_normal);
	vec2 ruv = (an.x > an.y && an.x > an.z ? local_pos.zy : (an.y > an.z ? local_pos.xz : local_pos.xy)) * 0.9;
	vec2 rdx = dFdx(ruv);
	vec2 rdy = dFdy(ruv);
	vec3 rust_col = vec3(0.0);
	vec3 rust_nrm = vec3(0.5, 0.5, 1.0);
	float rust_rough = 0.9;
	if (rust > 0.001) {
		rust_col = textureGrad(rust_albedo, ruv, rdx, rdy).rgb;
		rust_rough = textureGrad(rust_orh, ruv, rdx, rdy).g;
#ifndef LITE
		rust_nrm = textureGrad(rust_normal, ruv, rdx, rdy).rgb;
#endif
	}

	// Paint, sun-faded on the tops; primer is flat grey.
	vec3 base = paint * COLOR.rgb;
	float faded = smoothstep(0.6, 0.95, local_normal.y) * 0.35 + n1 * 0.15;
	base = mix(base, mix(vec3(dot(base, vec3(0.3, 0.59, 0.11))), base, 0.7) * 1.15 + 0.03, faded);
	// Old paint: a slightly different shade from panel to panel.
	base *= mix(0.9, 1.05, n1);
	base = mix(base, COLOR.rgb * 0.33, primer);

	// Old scrapes through to bare steel, a few more as the zones wear down.
	float streak = noise2(vec2(local_pos.z * 0.6 + seed, local_pos.y * 9.0 + local_pos.x * 3.0));
	float scrape = smoothstep(0.8 - wear * 0.12, 0.87 - wear * 0.12, streak) * smoothstep(0.0, 0.15, wear + 0.05);

	// Fresh rubs (damage mask y): fine streaks gouged level along the rub,
	// bright steel where it went through, a dark scuff of tyre rubber and
	// wall grime round it. Streak coordinates run along the face.
	float rubbed = damage_mask.y;
	float gouged = 0.0;
	float scuff = 0.0;
	if (rubbed > 0.01) {
		vec2 along = an.x > an.z ? vec2(local_pos.z, local_pos.y) : vec2(local_pos.x, local_pos.y);
		if (an.y > max(an.x, an.z)) {
			along = vec2(local_pos.z, local_pos.x);
		}
		float lines = noise2(vec2(along.x * 0.35 + seed, along.y * 23.0));
		float lines2 = noise2(vec2(along.x * 0.9 - seed, along.y * 61.0));
		// Broken up along the rub: the contact skipped and chattered.
		float chatter = noise2(vec2(along.x * 2.7 - seed, along.y * 3.0));
		float marks = (lines * 0.6 + lines2 * 0.4) * (0.75 + 0.5 * chatter);
		gouged = smoothstep(0.95 - rubbed * 0.55, 1.0 - rubbed * 0.55, marks + rubbed * 0.2);
		scuff = smoothstep(0.05, 0.4, rubbed) * (1.0 - gouged) * (0.5 + 0.4 * lines);
	}

	// Dents (damage mask x): the paint crazes into fine cracks over bent
	// metal and flakes off to primer and steel in the deepest folds.
	float dent = damage_mask.x;
	float flaked = 0.0;
	float crazed = 0.0;
	if (dent > 0.15) {
		float cracks = body_noise(local_pos, 5.1);
		float line_w = 0.008 + 0.02 * dent;
		crazed = (1.0 - smoothstep(line_w * 0.5, line_w, abs(cracks - 0.5))) * smoothstep(0.15, 0.6, dent);
		float flakes = body_noise(local_pos, 2.3) * 0.7 + fine * 0.3;
		flaked = smoothstep(0.86, 0.9, flakes + (dent - 0.6) * 0.6) * step(0.55, dent);
	}
	// Torn edges are bright raw steel.
	scrape = max(scrape, torn_edge);
	scrape *= 1.0 - window;
	gouged *= 1.0 - window;
	flaked *= 1.0 - window;
	crazed *= 1.0 - window;
	scuff *= 1.0 - window;

	vec3 albedo = mix(base, base * 0.3, crazed * 0.8);
	albedo = mix(albedo, vec3(0.34, 0.34, 0.33), flaked);
	albedo = mix(albedo, vec3(0.52, 0.52, 0.54), scrape);
	albedo = mix(albedo, mix(vec3(dot(rust_col, vec3(0.33))), rust_col, 0.62) * vec3(0.72, 0.64, 0.6), rust);

	// Panel gaps: doors on the sides, hood and trunk lids on top.
	float seam = 0.0;
	float trim = 0.0;
	if (seams.w < 90.0) {
		vec3 an_n = abs(local_normal);
		float side = step(0.6, an_n.x);
		float topface = step(0.6, local_normal.y);
		float door_zone = side * step(-0.46, local_pos.y) * step(local_pos.y, 0.3);
		seam += door_zone * (gap(local_pos.z - seams.x) + gap(local_pos.z - seams.y) + gap(local_pos.z - seams.z));
		seam += side * step(seams.x, local_pos.z) * step(local_pos.z, seams.z) * gap(local_pos.y + 0.44);
		float hood_zone = topface * step(local_pos.z, seams.w);
		seam += topface * step(abs(local_pos.x), seams2.w) * gap(local_pos.z - seams.w);
		seam += hood_zone * gap(abs(local_pos.x) - seams2.w);
		if (seams2.x < 90.0) {
			seam += topface * step(abs(local_pos.x), seams2.w) * gap(local_pos.z - seams2.x);
			seam += topface * step(seams2.x, local_pos.z) * gap(abs(local_pos.x) - seams2.w);
		}
		seam = clamp(seam, 0.0, 1.0);
		// Side moulding along the doors and wings.
		if (seams2.z > 0.5) {
			float band = side * (1.0 - smoothstep(0.016, 0.022, abs(local_pos.y - seams2.y)));
			trim = band * step(abs(local_pos.z), 2.45);
		}
	}
	float chrome_trim = trim * step(seams2.z, 1.5);
	albedo = mix(albedo, mix(vec3(0.025), vec3(0.75), chrome_trim), trim);
	albedo *= 1.0 - 0.85 * seam;

	// Mud: thick along the bottom and behind the wheels, specks higher up.
	float mud_line = -0.62 + dirt_amount * 0.45 + (n2 - 0.5) * 0.35;
	float mud = smoothstep(mud_line + 0.08, mud_line - 0.08, local_pos.y);
	float specks = smoothstep(0.7, 0.8, fine + n2 * 0.25) * dirt_amount * (1.0 - smoothstep(-0.2, 0.6, local_pos.y));
	mud = clamp((mud + specks) * dirt_amount * 1.6, 0.0, 1.0) * (1.0 - window);
	vec3 mud_col = texture(mud_albedo, local_pos.zy * 0.6).rgb * vec3(0.62, 0.5, 0.4);
	albedo = mix(albedo, mud_col, mud);

	// A film of clay dust: heaviest low on the sides, light on the flats,
	// mottled finely rather than in blotches.
	float grain = body_noise(local_pos, 7.0) * 0.6 + body_noise(local_pos, 3.7) * 0.4;
	float low = 1.0 - smoothstep(-0.45, 0.35, local_pos.y);
	float flats = smoothstep(0.5, 0.95, local_normal.y);
	float dust = clamp((0.12 + dirt_amount) * (low * 0.75 + flats * 0.3) * mix(0.6, 1.15, grain), 0.0, 0.7) * (1.0 - window);
	if (cabin_dims.x > 0.0) {
		dust *= 0.45;
	}
	albedo = mix(albedo, vec3(0.2, 0.135, 0.09), dust * (1.0 - mud));

	// A fresh rub cuts through mud and rust alike.
	albedo = mix(albedo, albedo * 0.35 + vec3(0.025, 0.024, 0.022), scuff);
	albedo = mix(albedo, vec3(0.62, 0.62, 0.64), gouged);
	mud *= 1.0 - max(gouged, scuff);
	rust *= 1.0 - gouged;
	scrape = max(scrape, gouged);

	// Window openings: no glass on a derby car, just a dark cab.
	albedo = mix(albedo, vec3(0.012), window);

	float roughness = 0.38 + n1 * 0.2 + faded * 0.2;
	roughness = mix(roughness, 0.75, primer);
	roughness = mix(roughness, 0.8, max(max(flaked, crazed), scuff));
	roughness = mix(roughness, 0.45, scrape);
	roughness = mix(roughness, rust_rough, rust);
	roughness = mix(roughness, mix(0.6, 0.2, chrome_trim), trim);
	roughness = mix(roughness, 0.9, dust * 0.8);
	roughness = mix(roughness, 0.95, max(mud, window));

	ALBEDO = albedo;
	ROUGHNESS = roughness;
	// Bare steel scuffed matt: half metallic, so it catches the lamps
	// instead of mirroring the night sky.
	METALLIC = max(scrape * 0.55, chrome_trim * (1.0 - mud));
	SPECULAR = 0.5;
#ifndef LITE
	CLEARCOAT = painted * (1.0 - rust) * (1.0 - mud) * (1.0 - faded) * (1.0 - trim) * (1.0 - dust) * (1.0 - max(scrape, max(scuff, min(1.0, dent * 1.5)))) * 0.6;
	CLEARCOAT_ROUGHNESS = 0.25 + n1 * 0.3;
	// Years of dings: panels are never quite flat, so lamps wobble in them.
	float ding_x = body_noise(local_pos + vec3(0.05), 0.55) - body_noise(local_pos - vec3(0.05), 0.55);
	float ding_y = body_noise(local_pos + vec3(0.05, -0.05, 0.05), 0.8) - body_noise(local_pos - vec3(0.05, -0.05, 0.05), 0.8);
	vec3 skin = vec3(0.5 + clamp(ding_x, -0.2, 0.2) * 0.13, 0.5 + clamp(ding_y, -0.2, 0.2) * 0.13, 1.0);
	NORMAL_MAP = mix(skin, rust_nrm, rust * 0.9);
	NORMAL_MAP_DEPTH = 1.0;
#endif
#ifdef PANEL
	// The underside: bare primer and grime, no gloss.
	if (!FRONT_FACING) {
		ALBEDO = vec3(0.045, 0.043, 0.04) * (1.0 - 0.4 * mud);
		ROUGHNESS = 0.95;
		SPECULAR = 0.15;
		METALLIC = 0.0;
#ifndef LITE
		CLEARCOAT = 0.0;
		NORMAL_MAP = vec3(0.5, 0.5, 1.0);
#endif
	}
#endif
}
