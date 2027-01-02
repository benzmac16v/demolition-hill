// SPDX-License-Identifier: GPL-3.0-or-later
// Body of car_paint.gdshader and car_paint_lite.gdshader; LITE drops the
// clearcoat and the rust normal map for the Deck and Low presets. PANEL
// (car_panel*.gdshader) is a double-sided loose panel or cabin with a primer
// back and open windows.

#include "res://shaders/include/weather.gdshaderinc"
#include "res://shaders/include/body_twist.gdshaderinc"
#include "res://shaders/include/caked_snow.gdshaderinc"

uniform sampler2D rust_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_orh : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
// Digits 0-9 side by side: distance to the edge of each figure (0.5 = edge).
uniform sampler2D digits : filter_linear_mipmap, repeat_disable, hint_default_black;

#ifdef ART
// Laid over the paint where it isn't see-through; it fades, rusts and scrapes
// along with it.
uniform sampler2D art : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_transparent;
// For a paint job (PaintSheet), where on the car the sheet goes: half its
// length, the sheet's lowest and highest point, and its half width in whole
// centimetres plus this panel's own middle, (z + 10) / 20. All zero for a
// model with its own UVs.
instance uniform vec4 art_place = vec4(0.0);

// The sheet's colour here. It holds the left side, right side and top.
vec4 job_color(vec3 p, vec3 n) {
	float z = p.z + fract(art_place.w) * 20.0 - 10.0;
	float along = z / (2.0 * art_place.x) + 0.5;
	float up = clamp((art_place.z - p.y) / (art_place.z - art_place.y), 0.004, 0.996);
	float across = clamp(p.x / (floor(art_place.w) * 0.02) + 0.5, 0.004, 0.996);
	vec2 side = vec2(along, (up + (p.x > 0.0 ? 1.0 : 0.0)) * 0.31);
	vec2 top = vec2(along, 0.62 + across * 0.38);
	// Slopes from before the choice, or there's a line where it changes.
	bool is_side = abs(n.x) > 0.55;
	vec2 dx = is_side ? vec2(dFdx(along), dFdx(up) * 0.31) : vec2(dFdx(along), dFdx(across) * 0.38);
	vec2 dy = is_side ? vec2(dFdy(along), dFdy(up) * 0.31) : vec2(dFdy(along), dFdy(across) * 0.38);
	return textureGrad(art, clamp(is_side ? side : top, vec2(0.001), vec2(0.999)), dx, dy);
}
#endif

instance uniform vec3 paint : source_color = vec3(0.6, 0.1, 0.08);
instance uniform float rust_amount = 0.3;
// Mud and snow together, see caked_snow.gdshaderinc.
instance uniform float dirt_amount = 0.3;
instance uniform float wear = 0.0;
instance uniform float seed = 0.0;
// Wheel arches: x front axle z, y rear axle z, z arch centre height,
// w radius (0 disables, e.g. on the cabin).
instance uniform vec4 arches = vec4(0.0);
// Cabin only: length, height, windshield rake, rear rake (x > 0 enables
// window openings computed here, with pillars, instead of vertex alpha).
instance uniform vec4 cabin_dims = vec4(0.0);
// Cabin only: half width at the base, how much narrower the roof is, and how
// far the windscreen and rear window wrap back at their edges.
instance uniform vec4 cabin_shape = vec4(0.88, 0.16, 0.1, 0.1);
// Body only, car-local z of the panel seams: front door front edge, B seam,
// last door's rear edge, hood rear edge (99 = none).
instance uniform vec4 seams = vec4(99.0);
// Body only: trunk lid front edge z (99 = a tailgate, 95 = neither), side trim height, trim
// kind (0 none, 1 chrome, 2 rubber), hood half width.
instance uniform vec4 seams2 = vec4(99.0, -9.0, 0.0, 0.0);
// Where badly bent metal tears open: in front of z = x or behind z = y
// (car local), where an engine bay or trunk sits behind the skin. The
// default never tears. z and w are the body's twist (see twist_body): a car
// has no room for another value of its own.
instance uniform vec4 tear_zone = vec4(-99.0, 99.0, 0.0, 0.0);

// Body: fuel door z and y, then what the hood and the rear quarter are made
// of (see panel_tint). Cabin: where the pillars stand (fractions of
// its length, 9 = none), the trim kind, and 1 for a moulding round the screens.
instance uniform vec4 panel = vec4(0.0);
// What the nose, front wing, front door and rear door are made of.
instance uniform vec4 side_panels = vec4(0.0);

// Painted number: centre z and y (doors; z only on a roof), tens and ones
// (tens < 0: one figure; ones < 0: no number).
instance uniform vec4 number = vec4(0.0, 0.0, -1.0, -1.0);

// The style's own touches (see STYLES in car_body_builder.gd).
// Body: how square the front and rear wheel openings are (2 = round), how
// tall the rear one is for its width, and the finish (0 plain, 1 wood
// sides, 2 twin stripes, 3 two-tone van with a sliding door, 4 grey plastic
// cladding), +8 for a car new enough to have clearcoat.
// Cabin: metal behind the last side window, half a door pillar, metal beside
// the rear window (+1 for a post down its middle) and the roof (0 paint,
// 1 black vinyl, 2 tan vinyl, 3 stripes).
instance uniform vec4 style_shape = vec4(2.0, 2.0, 1.0, 0.0);

// style_shape.w without the clearcoat flag.
float finish_kind() {
	return mod(style_shape.w, 8.0);
}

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

// Junkyard panels: 0 the car's own paint, 1 grey primer, 2 rusted through,
// 3 sun-faded. Same coding as the vertex colours.
vec4 panel_tint(float kind) {
	if (kind < 0.5) {
		return vec4(1.0);
	}
	if (kind < 1.5) {
		return vec4(0.55, 0.56, 0.58, 0.66);
	}
	return kind < 2.5 ? vec4(1.0, 1.0, 1.0, 0.33) : vec4(1.2, 1.17, 1.1, 1.0);
}

// Which panel this bit of skin belongs to, changing right at the gaps.
float panel_kind(vec3 p, vec3 n) {
	if (n.y > 0.55 && abs(p.x) < seams2.w && p.z < seams.w) {
		return panel.z;
	}
	if (p.z < arches.x - arches.w - 0.17) {
		return side_panels.x;
	}
	if (p.z < seams.x) {
		return side_panels.y;
	}
	if (p.z < (seams.y < 90.0 ? seams.y : seams.z)) {
		return side_panels.z;
	}
	return p.z < seams.z ? side_panels.w : panel.w;
}

// Distance field of the painted number at `at` (metres right and up of its
// centre), in figures `size` metres: above 0.5 is inside a figure.
float number_field(vec2 at, vec2 size) {
	float figures = number.z < 0.0 ? 1.0 : 2.0;
	vec2 cell = vec2(at.x / size.x + figures * 0.5, 0.5 - at.y / size.y);
	if (cell.x < 0.0 || cell.x > figures || cell.y < 0.0 || cell.y > 1.0) {
		return 0.0;
	}
	float digit = figures > 1.5 && cell.x < 1.0 ? number.z : number.w;
	return textureLod(digits, vec2((digit + clamp(fract(cell.x), 0.02, 0.98)) / 10.0, cell.y), 0.0).r;
}

// Round drops scattered over `p`, one per cell, for `share` of the cells.
float drops(vec2 p, float share) {
	vec2 cell = floor(p);
	vec3 h = fract(sin(vec3(dot(cell, vec2(127.1, 311.7)), dot(cell, vec2(269.5, 183.3)), dot(cell, vec2(419.2, 371.9))) + seed) * 43758.5);
	float size = mix(0.12, 0.42, h.z * h.z);
	vec2 off = fract(p) - mix(vec2(size), vec2(1.0 - size), h.xy);
	return step(fract(h.x * 7.7 + h.y), share) * smoothstep(size, size * 0.7, length(off));
}

float rounded_box(vec2 at, vec2 half_size, float radius) {
	vec2 q = abs(at) - half_size + radius;
	return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

// Distance from the axle, measured so that a wheel opening of this
// squareness is where it equals the arch radius.
float arch_reach(vec2 at, float square) {
	at = pow(abs(at) + 1e-5, vec2(square));
	return pow(at.x + at.y, 1.0 / square);
}

// Distance from a point on the skin to the nearest panel gap: door shut
// lines with rounded corners, rocker, fuel door, hood and trunk lids.
float gap_distance(vec3 p, float side) {
	float d = 1.0;
	if (side > 0.5) {
		float split = seams.y < 90.0 ? seams.y : seams.z;
		// The top runs on past the beltline, into the window frame.
		vec2 low = vec2(seams.x, -0.41);
		vec2 high = vec2(split, 0.9);
		d = abs(rounded_box(vec2(p.z, p.y) - (low + high) * 0.5, (high - low) * 0.5, 0.07));
		if (seams.y < 90.0) {
			low.x = seams.y;
			high.x = seams.z;
			d = min(d, abs(rounded_box(vec2(p.z, p.y) - (low + high) * 0.5, (high - low) * 0.5, 0.07)));
		}
		// Rocker panel, between the wheels.
		if (p.z > arches.x && p.z < arches.y) {
			d = min(d, abs(p.y + 0.455));
		}
		// Front wing to nose panel, and the fuel door on the right.
		d = min(d, abs(p.z - (arches.x - arches.w - 0.17)));
		if (p.x > 0.0) {
			d = min(d, abs(rounded_box(vec2(p.z, p.y) - panel.xy, vec2(0.085, 0.075), 0.03)));
			if (abs(finish_kind() - 3.0) < 0.5) {
				// A sliding door and the track it runs back along.
				low.x = seams.z + 0.05;
				high.x = arches.y - arches.w - 0.05;
				d = min(d, abs(rounded_box(vec2(p.z, p.y) - (low + high) * 0.5, (high - low) * 0.5, 0.07)));
				d = min(d, max(abs(p.y - 0.17), abs(p.z - high.x - 0.62) - 0.6));
			}
		}
	} else {
		float x = abs(p.x);
		if (p.z < seams.w + 0.05) {
			d = max(abs(p.z - seams.w), x - seams2.w);
			d = min(d, max(abs(x - seams2.w), p.z - seams.w));
		} else if (seams2.x < 90.0 && p.z > seams2.x - 0.05) {
			d = max(abs(p.z - seams2.x), x - seams2.w);
			d = min(d, max(abs(x - seams2.w), seams2.x - p.z));
		}
	}
	return d;
}

const float GAP = 0.0045;     // half width of a shut line, metres
const float GAP_EDGE = 0.013; // how far its folded edges round over

// Height of the pressed skin (metres): shut lines sink, with rolled edges;
// a crease runs down the side and a softer swage below it.
float relief(vec3 p, float side) {
	float h = -0.007 * (1.0 - smoothstep(GAP * 0.5, GAP_EDGE, gap_distance(p, side)));
	if (side > 0.5) {
		h += 0.007 * smoothstep(-0.028, 0.0, p.y - 0.13) * (1.0 - smoothstep(0.0, 0.16, p.y - 0.13));
		h -= 0.006 * exp(-pow((p.y + 0.26) / 0.035, 2.0));
	}
	return h;
}

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
	damage_mask = CUSTOM0.xy;
	twist_body(VERTEX, NORMAL, tear_zone.zw);
}

void fragment() {
	float mud_coat = mud_in(dirt_amount);
	float finish = finish_kind();
	float clearcoat = step(7.5, style_shape.w);
	float arch_gap = 1.0;  // to the edge of the nearest wheel opening
	// Arches: cut exact circles out of the body sides over each wheel.
	// Bent metal never wraps a wheel: whatever is pushed in there is gone,
	// with a ragged margin, however it faces.
	if (arches.w > 0.0 && (abs(local_pos.x) > 0.5 || (abs(local_normal.x) > 0.35 && COLOR.a > 0.1))) {
		float front = arch_reach(vec2(local_pos.z - arches.x, local_pos.y - arches.z), style_shape.x);
		float up = local_pos.y - arches.z;
		float rear = arch_reach(vec2(local_pos.z - arches.y, up > 0.0 ? up / style_shape.z : up), style_shape.y);
		float bent = smoothstep(0.1, 0.5, damage_mask.x);
		float bite = arches.w * (COLOR.a > 0.1 ? 1.0 : 0.985);
		if (bent > 0.0) {
			bite *= 1.0 + bent * 0.35 * body_noise(local_pos, 2.1);
		}
		if (min(front, rear) < bite) {
			discard;
		}
		arch_gap = min(front, rear) - arches.w;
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

	vec4 tint = COLOR;
	if (seams.w < 90.0 && COLOR.a > 0.9) {
		tint = panel_tint(panel_kind(local_pos, local_normal));
	}
	float code = tint.a;
	float window = 1.0 - step(0.15, code);
	float seal = 0.0;        // rubber round the window openings
	float bright = 0.0;      // chrome window trim
	float pillar_gap = 1.0;  // to the door shut line up a pillar
	float vinyl = 0.0;       // a covered roof
	if (cabin_dims.x > 0.0) {
		float top = local_pos.y / cabin_dims.y + 0.5;
		float in_band = step(0.1, top) * (1.0 - step(0.9, top));
		// The edges of the side, where the screens have wrapped round to it.
		float swell = 0.035 * 4.0 * top * (1.0 - top);
		float front = -cabin_dims.x * 0.5 + cabin_dims.z * top + cabin_shape.z - swell;
		float rear = cabin_dims.x * 0.5 - cabin_dims.w * top - cabin_shape.w + swell;
		float along = (local_pos.z - front) / max(rear - front, 0.01);
		float side_face = step(0.5, abs(local_normal.x));
		// Rounded openings: distance to the nearest edge, negative inside.
		float d;
		float mid = (top - 0.5) * cabin_dims.y;
		if (side_face > 0.5) {
			float len = rear - front;
			// Posts rise from the door seams, leaning only a little.
			vec2 posts = vec2(min(panel.x, panel.y), max(panel.x, panel.y));
			vec2 lean = 0.3 * top * (cabin_dims.z * (1.0 - posts) - cabin_dims.w * posts);
			posts = mix(((posts - 0.5) * cabin_dims.x + lean - front) / len, vec2(9.0), step(1.5, posts));
			float cuts[4] = { 0.0, posts.x, posts.y, 1.0 };
			d = 1.0;
			float from = 0.0;
			for (int i = 1; i < 4; i++) {
				if (cuts[i] > 1.5) {
					continue;
				}
				// Slim pillars between doors, stouter ones at each end.
				float a = from * len + (from < 0.01 ? 0.06 : style_shape.y);
				float b = min(cuts[i] * len - style_shape.y, len - min(style_shape.x, 1.0));
				if (cuts[i] > 0.99 && style_shape.x > 1.0) {
					b = a;  // sheet metal all the way back
				}
				if (b - a > 0.1) {
					vec2 half_size = vec2((b - a) * 0.5, cabin_dims.y * 0.355);
					d = min(d, rounded_box(vec2(along * len - (a + b) * 0.5, mid), half_size, min(0.055, half_size.x * 0.4)));
				}
				from = cuts[i];
			}
			for (int i = 1; i < 3; i++) {
				if (cuts[i] < 1.0) {
					pillar_gap = min(pillar_gap, abs(along - cuts[i]) * len);
				}
			}
		} else {
			float half_w = cabin_shape.x * (1.0 - cabin_shape.y * top);
			d = abs(local_normal.y) > 0.985 ? 1.0 : rounded_box(vec2(local_pos.x, mid), vec2(half_w - (local_normal.z > 0.0 ? fract(style_shape.z) : 0.085), cabin_dims.y * 0.37), 0.08);
			if (style_shape.z > 0.99 && local_normal.z > 0.0) {
				d = max(d, 0.045 - abs(local_pos.x));
				pillar_gap = abs(local_pos.x);
			}
		}
		window = step(d, 0.0) * in_band;
		seal = (1.0 - smoothstep(0.013, 0.017, d)) * (1.0 - window);
		bright = smoothstep(0.013, 0.017, d) * (1.0 - smoothstep(0.026, 0.03, d)) * max(step(0.5, panel.z) * step(panel.z, 1.5), panel.w * (1.0 - side_face));
		// The openings' dark vertex colour isn't for the metal round them, and a
		// roof rack keeps its own.
		float shell = step(abs(COLOR.a - 0.66), 0.02);  // a bolted-on top, all in its own colour
		tint.rgb = local_pos.y > cabin_dims.y * 0.5 || shell > 0.5 ? COLOR.rgb : vec3(1.0);
		code = local_pos.y > cabin_dims.y * 0.5 + 0.045 && COLOR.a < 0.9 ? 0.66 : mix(mix(1.0, 0.66, shell), 0.0, window);
		vinyl = step(0.5, finish) * step(finish, 2.5) * step(0.5, code) * max(step(0.55, along), step(0.91, top));
#ifdef PANEL
		// No glass on a derby car: see straight into the cab and out again.
		// Nor a floor of its own: that belongs to the interior.
		if (window > 0.5 || (local_normal.y < -0.6 && local_pos.y < -cabin_dims.y * 0.45)) {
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
	// Mud packs behind the lip of a wheel opening and rots it from inside.
	float lip = arches.w > 0.0 ? exp(-max(arch_gap, 0.0) * 11.0) : 0.0;
	float rot = n1 * 0.45 + n2 * 0.35 + fine * 0.2 + (sill * 0.6 + lip * 0.42) * rust_amount;
	float creep = smoothstep(0.7, 0.78, rot) * mix(0.25, 1.0, max(sill, lip));
	float rust = clamp(rust_panel + creep * (painted + primer), 0.0, 1.0) * (1.0 - window);
	// Round it the paint has lifted in blisters, stained from underneath.
	float blister = smoothstep(0.6, 0.7, rot) * (1.0 - creep) * (painted + primer) * max(sill, lip);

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
	vec3 base = paint * tint.rgb;
#ifdef ART
	vec4 picture = art_place.x > 0.0 ? job_color(local_pos, normalize(local_normal)) : texture(art, UV);
	base = mix(base, picture.rgb, picture.a * painted);
#endif
	float faded = smoothstep(0.6, 0.95, local_normal.y) * 0.35 + n1 * 0.15;
	base = mix(base, mix(vec3(dot(base, vec3(0.3, 0.59, 0.11))), base, 0.7) * 1.15 + 0.03, faded);
	// Pigment goes first: old reds turn brick, blues slate. Then whole areas
	// drift apart, as resprays and touch-ups age at their own pace.
	base = mix(base, vec3(dot(base, vec3(0.3, 0.59, 0.11))) * vec3(1.06, 1.0, 0.9), mix(0.3, 0.12, clearcoat));
	base *= mix(1.0, mix(0.7, 1.22, smoothstep(0.35, 0.65, n1 * 0.7 + n2 * 0.3)), mix(1.0, 0.45, clearcoat));
	// Decades of sun, worst on the flats. Enamel turns to chalk in clouds;
	// clearcoat holds its shine, then peels off in sheets with ragged edges.
	float sunned = smoothstep(0.25, 0.85, local_normal.y);
	float chalk = 0.0;
	float peel = 0.0;
	if (clearcoat < 0.5) {
		chalk = clamp(sunned * 0.55 + smoothstep(0.35, 0.65, n1 * 0.6 + n2 * 0.4) * mix(0.3, 0.45, sunned), 0.0, 1.0) * painted;
		float grey = dot(base, vec3(0.3, 0.59, 0.11));
		base = mix(base, mix(vec3(grey), base, 0.62) * 1.12 + 0.035, chalk);
	} else {
		float age = fract(seed * 3.7);  // some were garaged
		float lift = n1 * 0.68 + n2 * 0.24 + fine * 0.08 + sunned * 0.14 + age * 0.22;
		peel = smoothstep(0.735, 0.75, lift) * smoothstep(0.05, 0.4, sunned) * painted;
		float edge = smoothstep(0.715, 0.735, lift) * smoothstep(0.05, 0.4, sunned) * painted * (1.0 - peel);
		float grey = dot(base, vec3(0.3, 0.59, 0.11));
		base = mix(base, mix(vec3(grey), base, 0.72) * 1.12 + 0.03, peel);
		base = mix(base, vec3(0.62), edge * 0.3);
	}
	// Old paint: a slightly different shade from panel to panel.
	base *= mix(0.9, 1.05, n1);
	base = mix(base, tint.rgb * 0.33, primer);
	float clad = 0.0;
	if (finish > 0.5) {
		float on_paint = step(0.5, painted);
		if (cabin_dims.x > 0.0 ? finish > 2.5 : finish > 1.5 && finish < 2.5) {
			// Twin stripes from nose to tail.
			float x = abs(local_pos.x);
			float soft = max(fwidth(local_pos.x), 0.001);
			float stripe = smoothstep(0.085 - soft, 0.085 + soft, x) * (1.0 - smoothstep(0.27 - soft, 0.27 + soft, x));
			stripe = max(stripe, 1.0 - smoothstep(0.007, 0.007 + soft, abs(x - 0.3)));
			vec3 ink_color = dot(paint, vec3(0.3, 0.6, 0.1)) > 0.25 ? vec3(0.025) : vec3(0.62, 0.6, 0.52);
			base = mix(base, ink_color * mix(0.85, 1.05, n1), stripe * on_paint * (1.0 - 0.5 * smoothstep(0.62, 0.75, fine)));
		} else if (cabin_dims.x > 0.0) {
			// Grained vinyl, cracked and faded on top.
			vec3 cover = finish < 1.5 ? vec3(0.022, 0.021, 0.02) : vec3(0.3, 0.215, 0.13);
			base = mix(base, cover * mix(0.75, 1.5, faded + fine * 0.35), vinyl);
		} else if (finish < 1.5) {
			// Printed wood in a pale frame.
			// On the sides, and again across the tailgate.
			float gate = step(0.7, local_normal.z) * step(2.0, local_pos.z);
			float d = gate > 0.5 ? rounded_box(local_pos.xy - vec2(0.0, 0.04), vec2(0.6, 0.15), 0.03) : rounded_box(vec2(local_pos.z - 0.06, local_pos.y + 0.075), vec2(2.42, 0.215), 0.04);
			float side = max(step(0.55, abs(local_normal.x)), gate) * on_paint;
			float run = gate > 0.5 ? local_pos.x : local_pos.z;
			float grain = noise2(vec2(run * 0.22 + seed, local_pos.y * 5.0)) * 0.65 + noise2(vec2(run * 0.6, local_pos.y * 19.0)) * 0.35;
			float board = smoothstep(0.0, 0.05, abs(fract((local_pos.y + 0.29) / 0.1075) - 0.5) * -1.0 + 0.5);
			vec3 wood = mix(vec3(0.085, 0.036, 0.016), vec3(0.3, 0.15, 0.065), smoothstep(0.25, 0.75, grain)) * mix(0.5, 1.0, board);
			float soft = max(fwidth(d), 0.001);
			base = mix(base, wood, (1.0 - smoothstep(-soft, 0.0, d)) * side);
			base = mix(base, vec3(0.46, 0.33, 0.19), (1.0 - smoothstep(0.012, 0.012 + soft, abs(d))) * side);
		} else if (finish > 3.5) {
			// Unpainted cladding along the bottom, grey from the sun.
			float soft = max(fwidth(local_pos.y), 0.001);
			clad = (1.0 - smoothstep(-soft, soft, local_pos.y - seams2.y)) * step(local_normal.y, 0.7);
			base = mix(base, vec3(0.062, 0.062, 0.065) * mix(0.75, 1.5, n2), clad);
			rust *= 1.0 - clad;
			blister *= 1.0 - clad;
		} else {
			// Two-tone: cream below the trim.
			float soft = max(fwidth(local_pos.y), 0.001);
			float below = (1.0 - smoothstep(-soft, soft, local_pos.y - seams2.y)) * step(local_normal.y, 0.7);
			base = mix(base, vec3(0.56, 0.52, 0.42) * mix(0.85, 1.05, n1), below * on_paint);
		}
	}

	// The number, sprayed on by hand: thin at the edges and over rust.
	float ink = 0.0;
	if (number.w >= 0.0) {
		float field = 0.0;
		if (cabin_dims.x > 0.0) {
			if (local_normal.y > 0.45) {
				field = number_field(vec2(local_pos.x, number.x - local_pos.z), vec2(0.36, 0.54));
			}
		} else if (abs(local_normal.x) > 0.4) {
			field = number_field(vec2((number.x - local_pos.z) * sign(local_pos.x), local_pos.y - number.y), vec2(0.25, 0.375));
		}
		field += (fine - 0.5) * 0.05;
		float soft = max(fwidth(field), 0.012);
		float outline = smoothstep(0.32 - soft, 0.32 + soft, field);
		float figure = smoothstep(0.47 - soft, 0.47 + soft, field);
		// Black figures on light paint, cream ones on anything darker.
		float light = step(0.4, dot(paint, vec3(0.3, 0.6, 0.1)));
		vec3 cream = vec3(0.8, 0.77, 0.68) * mix(0.8, 1.05, n2);
		base = mix(base, mix(mix(vec3(0.03), cream, light), mix(cream, vec3(0.03), light), figure), outline * 0.96);
		ink = outline;
		rust *= 1.0 - ink * mix(0.7, 0.97, fine);
	}

	// Old scrapes through to bare steel, a few more as the zones wear down.
	// Slanted across the panel: straight, it shows the same scratch in a row.
	float streak = noise2(vec2(local_pos.z * 0.6 + (local_pos.x + local_pos.y * 1.7) * 0.47 + seed, local_pos.y * 9.0 + local_pos.x * 3.0));
	float scrape = smoothstep(0.8 - wear * 0.12, 0.87 - wear * 0.12, streak) * smoothstep(0.0, 0.15, wear + 0.05);
	// Here and there, not all over: the streaks repeat if you see them in rows.
	scrape *= smoothstep(0.5, 0.6, body_noise(local_pos, 0.37));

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

	base = mix(base, base * 0.55 + vec3(0.05, 0.022, 0.008), blister * 0.75);
	// Rain has carried rust and grime down the sides in thin runs.
	float upright = smoothstep(0.45, 0.8, abs(local_normal.x) + abs(local_normal.z)) * step(local_normal.y, 0.6) * (1.0 - window);
	float across_run = abs(local_normal.x) > 0.5 ? local_pos.z : local_pos.x;
	float runs = noise2(vec2(across_run * 7.0 + seed, local_pos.y * 0.3)) * 0.6 + noise2(vec2(across_run * 2.1 - seed, local_pos.y * 0.5)) * 0.4;
	runs = smoothstep(0.54, 0.72, runs) * upright;
	base = mix(base, base * 0.62 + vec3(0.045, 0.024, 0.01) * rust_amount, runs * 0.75);
	// Road film, thickest low down and across the tail where the air drags it.
	float film = upright * clamp(0.75 - local_pos.y * 1.1 + step(0.6, local_normal.z) * 0.35, 0.0, 1.0) * smoothstep(0.25, 0.7, n2 * 0.6 + fine * 0.4);
	base = mix(base, vec3(0.075, 0.058, 0.043), film * 0.42);

	vec3 albedo = mix(base, base * 0.3, crazed * 0.8);
	albedo = mix(albedo, vec3(0.34, 0.34, 0.33), flaked);
	albedo = mix(albedo, vec3(0.52, 0.52, 0.54), scrape);
	albedo = mix(albedo, mix(vec3(dot(rust_col, vec3(0.33))), rust_col, 0.62) * vec3(0.72, 0.64, 0.6), rust);

	// Panel gaps, lids and creases, with the light bending over their edges.
	float seam = 0.0;
	float trim = 0.0;
	if (seams.w < 90.0) {
		vec3 an_n = abs(local_normal);
		float side = step(0.6, an_n.x);
		float skin_face = max(side, step(0.6, local_normal.y));
		float pixel = max(length(fwidth(local_pos)), 1e-5);
		// Thinner than a pixel: fade out rather than shimmer.
		float d = gap_distance(local_pos, side);
		seam = skin_face * (1.0 - smoothstep(GAP, GAP + pixel, d)) * clamp(GAP * 2.5 / pixel, 0.0, 1.0);
		// Dirt no wash reaches, along the gaps.
		float crevice = (1.0 - smoothstep(0.004, 0.04, d)) * skin_face * (0.35 + 0.65 * fine);
		albedo *= 1.0 - 0.5 * crevice;
		float close = clamp(1.6 - pixel * 110.0, 0.0, 1.0) * skin_face;
		if (close > 0.01) {
			float e = max(0.0015, pixel * 0.5);
			float h = relief(local_pos, side);
			vec3 across = side > 0.5 ? vec3(0.0, e, 0.0) : vec3(e, 0.0, 0.0);
			vec3 slope = (across * (relief(local_pos + across, side) - h) + vec3(0.0, 0.0, e) * (relief(local_pos + vec3(0.0, 0.0, e), side) - h)) / (e * e);
			vec3 bent = (VIEW_MATRIX * MODEL_MATRIX * vec4(slope, 0.0)).xyz;
			NORMAL = normalize(NORMAL - (bent - NORMAL * dot(bent, NORMAL)) * close * (FRONT_FACING ? 1.0 : -1.0));
		}
		// Tailgates and barn doors.
		if (seams2.x > 98.0 && local_normal.z > 0.6 && local_pos.z > 0.0) {
			float gate = abs(rounded_box(local_pos.xy - vec2(0.0, 0.17), vec2(0.66, 0.34), 0.05));
			if (abs(finish - 3.0) < 0.5) {
				gate = min(gate, abs(local_pos.x));
			}
			seam = (1.0 - smoothstep(GAP, GAP + pixel, gate)) * clamp(GAP * 2.5 / pixel, 0.0, 1.0);
		}
		// Side moulding along the doors and wings.
		if (seams2.z > 0.5) {
			float band = side * (1.0 - ink) * (1.0 - smoothstep(0.016, 0.022, abs(local_pos.y - seams2.y)));
			trim = band * step(abs(local_pos.z), 2.45);
		}
	}
	float chrome_trim = trim * step(seams2.z, 1.5);
	albedo = mix(albedo, mix(vec3(0.025), vec3(0.75), chrome_trim), trim);
	albedo *= 1.0 - 0.94 * seam;
	if (cabin_dims.x > 0.0) {
		float fw = max(fwidth(pillar_gap), 1e-5);
		albedo *= 1.0 - 0.9 * (1.0 - smoothstep(GAP, GAP + fw, pillar_gap)) * clamp(GAP * 2.5 / fw, 0.0, 1.0) * step(local_normal.y, 0.7) * step(local_pos.y, cabin_dims.y * 0.42);
		albedo = mix(albedo, vec3(0.75), bright);
		albedo = mix(albedo, vec3(0.015), seal);
	}

	// Mud: thick along the bottom and behind the wheels, specks higher up.
	float mud_line = -0.62 + mud_coat * 0.45 + (n2 - 0.5) * 0.35;
	float mud = smoothstep(mud_line + 0.08, mud_line - 0.08, local_pos.y);
	float specks = smoothstep(0.7, 0.8, fine + n2 * 0.25) * mud_coat * (1.0 - smoothstep(-0.2, 0.6, local_pos.y));
	// Spatter: fans thrown up and back from each wheel, big drops low down and
	// fine ones reaching the roof.
	float side_face = smoothstep(0.35, 0.7, abs(local_normal.x));
	float fan = 0.0;
	if (arches.w > 0.0) {
		vec2 behind = vec2(local_pos.z) - arches.xy - vec2(arches.w * 0.8);
		vec2 reach = exp(-max(behind, vec2(0.0)) * 1.1) * smoothstep(-0.7, 0.0, behind);
		fan = max(reach.x, reach.y) * (1.0 - smoothstep(-0.35, 0.55, local_pos.y));
	}
	float splash = clamp(fan * 1.1 + 0.1 * (1.0 - smoothstep(-0.2, 1.0, local_pos.y)), 0.0, 1.0) * mud_coat;
	vec2 flat_at = vec2(local_pos.z * 0.75, abs(local_normal.y) > 0.7 ? local_pos.x : local_pos.y);
	float spots = max(drops(flat_at * 19.0, splash * 0.5), max(drops(flat_at * 41.0 + 7.3, splash * 0.8), drops(flat_at * 83.0 + 3.1, splash))) * mix(0.5, 1.0, side_face);
	mud = clamp((mud + specks) * mud_coat * 1.6 + smoothstep(0.55, 0.95, splash + (fine - 0.5) * 0.7) * side_face, 0.0, 1.0);
#ifndef LITE
	// Wet mud runs: streaks that hang down the sides from where it landed,
	// longer the more of it there is, with a bead at the tip.
	if (mud_coat > 0.2 && side_face > 0.1) {
		float across = (local_pos.z + (noise2(vec2(local_pos.y * 0.7, seed)) - 0.5) * 0.07) * 19.0;
		vec3 h = fract(sin(floor(across) * vec3(127.1, 269.5, 419.2) + seed * 13.0) * 43758.5);
		float down = mix(-0.22, 0.24, h.x) - local_pos.y;
		float reach = (0.05 + 0.5 * h.y * h.y) * smoothstep(0.2, 1.0, mud_coat);
		float half_width = mix(0.07, 0.17, h.z) * (0.65 + 0.5 * smoothstep(reach - 0.05, reach - 0.01, down));
		float run = step(0.0, down) * (1.0 - smoothstep(reach - 0.012, reach, down)) * (1.0 - smoothstep(half_width * 0.6, half_width, abs(fract(across) - 0.5)));
		mud = max(mud, run * step(fract(h.x * 13.7), 0.18 + 0.7 * splash) * 0.9);
	}
#endif
	mud = max(mud, spots * 0.95) * (1.0 - window);
	vec3 mud_col = texture(mud_albedo, local_pos.zy * 0.6).rgb * vec3(0.62, 0.5, 0.4);
	albedo = mix(albedo, mud_col, mud);

	// A film of clay dust: heaviest low on the sides, light on the flats,
	// mottled finely rather than in blotches.
	float grain = body_noise(local_pos, 7.0) * 0.6 + body_noise(local_pos, 3.7) * 0.4;
	float low = 1.0 - smoothstep(-0.45, 0.35, local_pos.y);
	float flats = smoothstep(0.5, 0.95, local_normal.y);
	float dust = clamp((0.12 + mud_coat) * (low * 0.75 + flats * 0.3) * mix(0.6, 1.15, grain), 0.0, 0.7) * (1.0 - window);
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

	float roughness = mix(0.52 + n1 * 0.2 + faded * 0.15, 0.4 + n1 * 0.16, clearcoat);
	roughness = mix(roughness, 0.78, max(chalk * 0.85, max(peel, clad)));
	roughness = mix(roughness, 0.7, max(max(runs * 0.5, film * 0.6), blister));
	roughness = mix(roughness, 0.75, primer);
	roughness = mix(roughness, 0.72, vinyl);
	roughness = mix(roughness, 0.8, max(max(flaked, crazed), scuff));
	roughness = mix(roughness, 0.45, scrape);
	roughness = mix(roughness, rust_rough, rust);
	roughness = mix(roughness, mix(0.6, 0.2, chrome_trim), trim);
	roughness = mix(roughness, 0.9, dust * 0.8);
	// Still wet where it is thickest.
	roughness = mix(roughness, mix(0.95, 0.55, mud_coat), mud);
	roughness = mix(roughness, 0.95, max(window, seam));
	roughness = mix(mix(roughness, 0.2, bright), 0.7, seal);

	// Rain fills the grain of old paint and darkens what soaks it up.
	float soaked = dh_wet * (1.0 - max(window, seam));
	albedo *= 1.0 - soaked * 0.35 * max(max(rust, mud), max(primer, max(chalk, dust)));
	roughness = mix(roughness, 0.2 + roughness * 0.35, soaked);
	// Snow off the tyres packs into the wheel openings, along the sills and
	// behind each wheel, and what the car drags along settles on the tail.
	float snow = snow_in(dirt_amount);
	float snowed = 0.0;
	if (snow > 0.0) {
		float ring = arches.w > 0.0 ? exp(-max(arch_gap, 0.0) * 9.0) * step(0.3, abs(local_normal.x)) : 0.0;
		float bottom = 1.0 - smoothstep(-0.62, -0.18, local_pos.y);
		float tail = smoothstep(0.5, 0.9, local_normal.z) * (1.0 - 0.6 * smoothstep(0.0, 0.6, local_pos.y)) * 0.75;
		float nose = smoothstep(0.5, 0.9, -local_normal.z) * (1.0 - smoothstep(-0.2, 0.4, local_pos.y)) * 0.6;
		float place = max(max(ring, bottom), max(max(fan, tail), max(nose, flats * 0.16)));
		float lumps = body_noise(local_pos, 1.9) * 0.45 + body_noise(local_pos + 0.37, 6.3) * 0.35 + fine * 0.2;
		float thick = caked_snow(snow, place, lumps);
		snowed = smoothstep(0.42, 0.5, thick) * (1.0 - window);
		// Fine powder clings round it, thinner.
		float powder = clamp(snow * max(place, flats * 0.6) * 0.55, 0.0, 0.5) * smoothstep(0.3, 0.7, fine * 0.5 + lumps * 0.5) * (1.0 - window);
		albedo = mix(mix(albedo, vec3(0.6, 0.65, 0.72), powder), snow_color(thick), snowed);
		roughness = mix(roughness, 0.9, max(powder, snowed));
		NORMAL = mix(NORMAL, swell(NORMAL, VERTEX, clamp(thick - 0.42, 0.0, 0.4) * 0.07), snowed);
		snowed = max(snowed, powder);
	}
	ALBEDO = albedo;
	ROUGHNESS = roughness;
	// Bare steel scuffed matt: half metallic, so it catches the lamps
	// instead of mirroring the night sky.
	METALLIC = max(scrape * 0.55, max(chrome_trim * (1.0 - mud), bright)) * (1.0 - snowed);
	SPECULAR = mix(0.4, 0.25, max(chalk, clad));
	// Little light gets in under the sills and into the wheel openings.
	if (arches.w > 0.0) {
		AO = mix(1.0, 0.45, max(1.0 - smoothstep(-0.55, -0.2, local_pos.y), lip * 0.5));
		AO_LIGHT_AFFECT = 0.35;
	}
#ifndef LITE
	CLEARCOAT = painted * (1.0 - vinyl) * (1.0 - rust) * (1.0 - mud) * (1.0 - faded * (1.0 - clearcoat)) * (1.0 - max(chalk * 0.9, max(peel, clad))) * (1.0 - film * 0.7) * (1.0 - max(trim, seam)) * (1.0 - max(seal, bright)) * (1.0 - dust) * (1.0 - max(scrape, max(scuff, min(1.0, dent * 1.5)))) * (1.0 - snowed) * 0.3;
	CLEARCOAT_ROUGHNESS = 0.34 + n1 * 0.3;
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
