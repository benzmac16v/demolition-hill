// SPDX-License-Identifier: GPL-3.0-or-later
// The modelled cars' bodywork, for car_paint_photo.gdshader, which says what the
// vertex colours and UVs mean, and with ULTRA defined car_paint_ultra.gdshader.

#include "res://shaders/include/weather.gdshaderinc"
#include "res://shaders/include/body_twist.gdshaderinc"
#include "res://shaders/include/caked_snow.gdshaderinc"
#include "res://shaders/include/ground_light.gdshaderinc"

uniform sampler2D sheet_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D sheet_mask : filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D flakes : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D marks : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D plate_glyphs : filter_linear_mipmap, repeat_disable, hint_default_black;
uniform sampler2D digits : filter_linear_mipmap, repeat_disable, hint_default_black;
// A paint job (PaintSheet), laid over the paint.
uniform sampler2D art : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_transparent;

instance uniform vec3 paint : source_color = vec3(0.6, 0.1, 0.08);
instance uniform float rust_amount = 0.3;
// Mud and snow together, see caked_snow.gdshaderinc.
instance uniform float dirt_amount = 0.3;
instance uniform float wear = 0.0;
instance uniform float seed = 0.0;
instance uniform vec4 tear_zone = vec4(-99.0, 99.0, 0.0, 0.0);
instance uniform vec4 number = vec4(0.0, 0.0, -1.0, -1.0);
instance uniform vec4 art_place = vec4(0.0);
// What the nose, front wings and doors are made of; z and w of `panel` are the
// hood and the rear quarters. As in car_paint.
instance uniform vec4 side_panels = vec4(0.0);
instance uniform vec4 panel = vec4(0.0);
#ifdef ULTRA
// What this car has been through (PhotorealCar.history), each 0-1: how much sun,
// how much shine is left, how wide its rust has spread, and whose hand painted
// the numbers.
instance uniform vec4 history = vec4(0.5);
// How much of the light is floodlights, which shine back at you where the sky
// would only gleam (PhotorealCar.under_lamps).
uniform float lamplit = 0.0;
#endif

const float TEAR_FOLDS = 1.1;
const float SHEET_METRES = 5.5;
// Where this body's panels part along the car (PhotorealCar.BODIES): back of the
// hood, front of the door, between the doors, back of the last one.
uniform vec4 joints = vec4(-1.03, -0.926, 0.25, 1.13);
// Height the cab starts at and the roof's, and where the axles are.
uniform vec4 heights = vec4(0.36, 0.72, -1.5, 1.5);
// Half the width of the hood and trunk lid.
uniform float lid = 0.8;

// Twin stripes from nose to tail, brushed on by some earlier owner.
uniform float stripes = 0.0;
// Below this height, in metres, the car is cream whatever its colour.
uniform float two_tone = -9.0;
// Printed wood on a wagon's sides: from this z back, between these heights, and
// half its width on the tailgate. None without a height to fill.
uniform vec4 wood = vec4(0.0);
// Where on the sheet, in texels, the sides of the cab lie (once for both sides of
// the car), and what is drawn smaller there than the rest, by how much.
uniform vec4 cab_sheet = vec4(0.0, 2048.0, 1940.0, 2500.0);
uniform vec4 small_sheet = vec4(0.0);
uniform float small_scale = 1.0;

varying vec3 local_pos;
varying vec3 local_normal;
varying vec2 damage_mask;

float noise2(vec2 p) {
	return texture(macro_noise, p).r;
}

// The same for places from flat_on(), which jump where side turns into top: the
// card would take that for a distant surface and draw a line of blur along it.
// `px` is how much of `p` one pixel spans.
float noise_flat(vec2 p, float px) {
	return textureLod(macro_noise, p, log2(max(px * float(textureSize(macro_noise, 0).x), 1.0))).r;
}

vec2 flat_on(vec3 p, vec3 n) {
	n = abs(n);
	return n.x > n.y && n.x > n.z ? p.zy : (n.y > n.z ? p.zx : p.xy);
}

vec4 job_color(vec3 p, vec3 n) {
	float along = p.z / (2.0 * art_place.x) + 0.5;
	float up = clamp((art_place.z - p.y) / (art_place.z - art_place.y), 0.004, 0.996);
	float across = clamp(p.x / (floor(art_place.w) * 0.02) + 0.5, 0.004, 0.996);
	bool is_side = abs(n.x) > 0.55;
	vec2 side = vec2(along, (up + (p.x > 0.0 ? 1.0 : 0.0)) * 0.31);
	vec2 top = vec2(along, 0.62 + across * 0.38);
	vec2 dx = is_side ? vec2(dFdx(along), dFdx(up) * 0.31) : vec2(dFdx(along), dFdx(across) * 0.38);
	vec2 dy = is_side ? vec2(dFdy(along), dFdy(up) * 0.31) : vec2(dFdy(along), dFdy(across) * 0.38);
	return textureGrad(art, clamp(is_side ? side : top, vec2(0.001), vec2(0.999)), dx, dy);
}

// Junkyard panels: 0 the car's own paint, 1 grey primer, 2 rusted through, 3
// sun-faded. Which one this is, from where it is on the car.
float panel_kind(vec3 p, vec3 n) {
	if (p.y > heights.x) {
		return 0.0;  // the cab is always the car's own
	}
	if (n.y > 0.6 && abs(p.x) < lid && p.z < joints.x) {
		return panel.z;
	}
	if (n.z < -0.8) {
		return side_panels.x;
	}
	if (p.z < joints.y) {
		return side_panels.y;
	}
	if (p.z < joints.z) {
		return side_panels.z;
	}
	return p.z < joints.w ? side_panels.w : panel.w;
}

// Two numbers of its own for each panel: they were painted, waxed and parked in
// the sun apart from one another, and some came off another car.
vec2 panel_mood(vec3 p, vec3 n) {
	float which = p.y > heights.x ? 7.0 : (n.y > 0.6 && abs(p.x) < lid ? (p.z < joints.x ? 5.0 : 6.0) : dot(step(vec3(joints.y, joints.z, joints.w), vec3(p.z)), vec3(1.0)) + (p.x > 0.0 ? 10.0 : 0.0));
	return fract(sin(vec2(which * 12.99 + seed * 7.3, which * 78.23 + seed * 3.1)) * 4375.85);
}

float number_field(vec2 at, vec2 size) {
	float figures = number.z < 0.0 ? 1.0 : 2.0;
	vec2 cell = vec2(at.x / size.x + figures * 0.5, 0.5 - at.y / size.y);
	if (cell.x < 0.0 || cell.x > figures || cell.y < 0.0 || cell.y > 1.0) {
		return 0.0;
	}
	float digit = figures > 1.5 && cell.x < 1.0 ? number.z : number.w;
	return textureLod(digits, vec2((digit + clamp(fract(cell.x), 0.02, 0.98)) / 10.0, cell.y), 0.0).r;
}

// A vinyl sheet printed to look like walnut boards, faded by the sun.
vec3 printed_wood(vec2 p, float px) {
	float board = floor(p.y / 0.0905);
	float shift = fract(sin(board * 91.7) * 437.5);
	// Grain lies along the boards and wanders; here and there it rounds a knot.
	vec2 at = vec2(p.x * 0.55 + shift * 7.0, p.y);
	at.y += (noise_flat(at * vec2(0.22, 0.9), px) - 0.5) * 0.11;
	float rings = noise_flat(at * vec2(0.10, 4.2) + shift, px * 4.2);
	float pores = noise_flat(at * vec2(0.9, 21.0), px * 21.0);
	vec3 tone = mix(vec3(0.118, 0.052, 0.024), vec3(0.265, 0.137, 0.066), smoothstep(0.30, 0.70, rings));
	tone *= mix(0.72, 1.12, smoothstep(0.32, 0.62, pores)) * mix(0.82, 1.14, shift);
	float seam = abs(fract(p.y / 0.0905) - 0.5) * 2.0;
	return tone * (1.0 - 0.55 * smoothstep(1.0 - 0.05 - px * 12.0, 1.0, seam));
}

// Round drops, one per cell, for `share` of the cells.
float drops(vec2 p, float share) {
	vec2 cell = floor(p);
	vec3 h = fract(sin(vec3(dot(cell, vec2(127.1, 311.7)), dot(cell, vec2(269.5, 183.3)), dot(cell, vec2(419.2, 371.9))) + seed) * 43758.5);
	float size = mix(0.10, 0.40, h.z * h.z);
	vec2 off = fract(p) - mix(vec2(size), vec2(1.0 - size), h.xy);
	return step(fract(h.x * 7.7 + h.y), share) * smoothstep(size, size * 0.6, length(off));
}

// Car-park dings and knee dents: shallow bowls here and there, as the slope they
// give the metal.
vec2 dings(vec2 p, float share) {
	vec2 cell = floor(p);
	vec3 h = fract(sin(vec3(dot(cell, vec2(113.5, 271.9)), dot(cell, vec2(246.1, 173.2)), dot(cell, vec2(395.3, 341.7))) + seed) * 43758.5);
	float size = mix(0.16, 0.42, h.y * h.y);
	vec2 off = (fract(p) - mix(vec2(size), vec2(1.0 - size), h.yz)) / size;
	float r2 = min(dot(off, off), 1.0);
	return step(h.x, share) * off * (1.0 - r2) * (1.0 - r2);
}

// Body filler over an old dent: how near the middle of such a spot this is, 0-1.
float filled(vec2 p, float share) {
	vec2 cell = floor(p);
	vec3 h = fract(sin(vec3(dot(cell, vec2(91.7, 147.3)), dot(cell, vec2(203.9, 65.1)), dot(cell, vec2(37.7, 291.3))) + seed * 1.7) * 43758.5);
	float size = mix(0.14, 0.30, h.y);
	vec2 off = (fract(p) - mix(vec2(size), vec2(1.0 - size), h.yz)) * vec2(1.0, 1.0 + h.z);
	return step(h.x, share) * clamp(1.0 - length(off) / size, 0.0, 1.0);
}

// Crumpled sheet metal: flat facets that meet in sharp folds. Which way the
// facet at `p` leans (xy), and how far off the nearest fold is, in cells (z).
vec3 crumple(vec2 p) {
	vec2 cell = floor(p);
	vec2 at = p - cell;
	vec2 to_own = vec2(0.0);
	vec2 own = vec2(0.0);
	float best = 9.0;
	for (int i = 0; i < 9; i++) {
		vec2 next = vec2(float(i % 3), float(i / 3)) - 1.0;
		vec2 to = next + fract(sin(vec2(dot(cell + next, vec2(127.1, 311.7)), dot(cell + next, vec2(269.5, 183.3)))) * 43758.5) - at;
		float d = dot(to, to);
		if (d < best) {
			best = d;
			to_own = to;
			own = cell + next;
		}
	}
	float fold = 9.0;
	for (int i = 0; i < 9; i++) {
		vec2 next = vec2(float(i % 3), float(i / 3)) - 1.0;
		vec2 to = next + fract(sin(vec2(dot(cell + next, vec2(127.1, 311.7)), dot(cell + next, vec2(269.5, 183.3)))) * 43758.5) - at;
		vec2 across = to - to_own;
		if (dot(across, across) > 0.0001) {
			fold = min(fold, dot(0.5 * (to + to_own), normalize(across)));
		}
	}
	return vec3(fract(sin(vec2(dot(own, vec2(41.3, 97.1)), dot(own, vec2(73.9, 21.7)))) * 9371.3) * 2.0 - 1.0, fold);
}

// A bend in sheet metal: round over its radius, and flat to either side. Folds
// run where a field of noise crosses its middle, so they wander and join like
// real ones. Gives the slope (xy) and the distance to the fold's crest, metres.
vec3 fold(vec2 p, float often, float radius) {
	// The noise's broad swells only, or it's creased all over like foil.
	const float SWELLS = 4.0;
	const float ASIDE = 0.02;
	float here = textureLod(macro_noise, p * often, SWELLS).r - 0.5;
	vec2 rise = vec2(textureLod(macro_noise, p * often + vec2(ASIDE, 0.0), SWELLS).r, textureLod(macro_noise, p * often + vec2(0.0, ASIDE), SWELLS).r) - 0.5 - here;
	rise *= often / ASIDE;
	float steep = max(length(rise), 0.3 * often);
	float off = here / steep;
	float x = off / radius;
	return vec3(rise / steep * x * exp(0.5 - 0.5 * x * x), abs(off));
}

#ifdef ULTRA
vec4 hash4(float x) {
	return fract(sin(x * vec4(12.99, 78.23, 37.72, 94.67) + 1.3) * 4375.85);
}

// Sheet metal that has folded: flat facets with sharp folds between them. The way
// from `p` to the middle of its facet (xy), how far off the nearest fold is, in
// cells (z), a number of that fold's own (w), and which way the facet leans.
// Half the work of crumple().
vec4 creased(vec2 p, out vec2 lean) {
	vec2 cell = floor(p);
	vec2 at = p - cell;
	vec2 first = vec2(9.0);
	vec2 second = vec2(9.0);
	vec2 a = vec2(0.0);
	vec2 b = vec2(0.0);
	float near = 99.0;
	float next = 99.0;
	for (int i = 0; i < 9; i++) {
		vec2 step_to = vec2(float(i % 3), float(i / 3)) - 1.0;
		vec2 h = fract(sin(vec2(dot(cell + step_to, vec2(127.1, 311.7)), dot(cell + step_to, vec2(269.5, 183.3)))) * 43758.5);
		vec2 to = step_to + 0.08 + 0.84 * h - at;
		float d = dot(to, to);
		if (d < near) {
			next = near;
			second = first;
			b = a;
			near = d;
			first = to;
			a = h;
		} else if (d < next) {
			next = d;
			second = to;
			b = h;
		}
	}
	float off = dot(0.5 * (first + second), normalize(second - first + 1e-5));
	lean = fract(a * 17.3 + a.yx * 5.1) * 2.0 - 1.0;
	return vec4(first, off, fract((a.x + b.x) * 9.7 + (a.y + b.y) * 3.3));
}

// Paint on a panel from another car, in the colours cars came in back then.
vec3 donor_color(float pick) {
	vec3 colors[7] = {vec3(0.42, 0.37, 0.27), vec3(0.055, 0.105, 0.060), vec3(0.045, 0.085, 0.185), vec3(0.235, 0.105, 0.040),
			vec3(0.46, 0.45, 0.41), vec3(0.030, 0.029, 0.027), vec3(0.215, 0.235, 0.245)};
	return colors[int(pick * 6.999)];
}
#endif

// The raised characters of a number plate at `at`, metres right of and above its
// middle: three of AEFO and three digits, and a line of small print over them.
float plate_raised(vec2 at, float px) {
	const float CELLS = 13.0;
	bool small = at.y > 0.040;
	float pitch = small ? 0.0125 : 0.0415;
	vec2 size = small ? vec2(0.0095, 0.0165) : vec2(0.036, 0.074);
	if (!small && abs(at.x) < 0.007) {
		return 0.0;  // the gap between the letters and the digits
	}
	float x = at.x - (small ? 0.0 : 0.007 * sign(at.x));
	float count = small ? 8.0 : 6.0;
	float place = x / pitch + count * 0.5;
	float which = floor(place);
	vec2 cell = vec2((fract(place) - 0.5) * pitch / size.x, (at.y - (small ? 0.056 : -0.010)) / size.y) + 0.5;
	if (which < 0.0 || which >= count || any(lessThan(cell, vec2(0.0))) || any(greaterThan(cell, vec2(1.0)))) {
		return 0.0;
	}
	float pick = fract(sin(which * 78.233 + fract(seed * 1.37) * 91.3 + (small ? 17.0 : 2.0)) * 43758.55);
	float glyph = small || which < 3.0 ? floor(pick * 4.0) : 4.0 + floor(pick * 9.0);
	float lod = log2(max(px * 128.0 / size.y, 1.0));
	return textureLod(plate_glyphs, vec2((glyph + clamp(cell.x, 0.03, 0.97)) / CELLS, 1.0 - cell.y), lod).r;
}

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
	damage_mask = CUSTOM0.xy;
	if (CUSTOM0.x > 0.1 && COLOR.a > 0.9) {
		// Bent metal buckles, most plainly at a panel's edge. Only outwards: the
		// car's shadow is cast by a shape that doesn't know (CarShadow), and no
		// further than the trim stands proud, or it'd bury the door handles.
		float buckle = textureLod(macro_noise, UV * 9.0 + seed * 0.31, 0.0).r;
		VERTEX += NORMAL * CUSTOM0.x * smoothstep(0.42, 0.72, buckle) * 0.012;
	}
	if (abs(COLOR.a - 0.53) < 0.03) {
		// The metal behind folds its own way in a wreck and would come through the
		// plate: draw it a little nearer, which from where you stand moves nothing.
		VERTEX += normalize((inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz - VERTEX) * 0.03;
	}
	twist_body(VERTEX, NORMAL, tear_zone.zw);
}

void fragment() {
	float mud_coat = mud_in(dirt_amount);
	float snow = snow_in(dirt_amount);
	vec3 n = normalize(local_normal);
	float code = COLOR.a;
	float solid = 1.0 - step(0.9, code);              // anything but paint
	float chrome = step(0.7, code) * solid;
	float plastic = step(0.5, code) * solid * (1.0 - chrome);
	float black = 1.0 - step(0.15, code);
	float painted = 1.0 - solid;
	float moulded = painted * (1.0 - step(0.97, code));
	vec4 mask = mix(texture(sheet_mask, UV), vec4(1.0, 0.0, 0.0, 0.25), solid);

	// Torn metal: here and there the sheet splits along its worst fold, no
	// longer than a hand.
	float dent = damage_mask.x;
	vec2 flat_at = flat_on(local_pos, n);
	float px = length(fwidth(local_pos));
	float torn_edge = 0.0;
	if (dent > 0.9 && painted > 0.5 && moulded < 0.5 && (local_pos.z < tear_zone.x || local_pos.z > tear_zone.y)) {
		float crest = fold(flat_at + seed, TEAR_FOLDS, 0.03).z;
		float gape = 0.007 * smoothstep(0.66, 0.74, noise2(flat_at * 2.3 + seed * 1.9)) * smoothstep(0.9, 1.0, dent);
		if (crest < gape) {
			discard;
		}
		torn_edge = (1.0 - smoothstep(0.0, 0.004, crest - gape)) * step(0.001, gape);
	}

	// Plastic doesn't tear. It goes pale where it's bent too far, and there it
	// splits. Brown is a bumper's irons, which only bend.
	float brittle = max(moulded, plastic * step(COLOR.r, COLOR.b * 1.15) * step(0.03, abs(code - 0.53)));
	float pale = 0.0;
	float split_edge = 0.0;
	if (dent > 0.12 && brittle > 0.5) {
		vec2 on = flat_at + vec2(seed * 1.7, seed * 0.9);
		vec2 wander = vec2(noise2(on * 1.9), noise2(on.yx * 1.9 + 0.3)) - 0.5;
		float crack = crumple((on + wander * 0.16) * vec2(3.4, 2.1)).z / 2.8 + (noise2(on * 7.0) - 0.5) * 0.008;
		// Not every line that bent has gone.
		float weak = smoothstep(0.38, 0.62, noise2(on * 0.7 + 0.5) * 0.6 + noise2(on * 2.3) * 0.4);
		float gap = smoothstep(0.20, 0.62, dent) * weak * 0.010;
		if (crack < gap) {
			discard;
		}
		split_edge = (1.0 - smoothstep(gap, gap + 0.0025 + px, crack)) * step(0.0008, gap);
		pale = exp(-max(crack - gap, 0.0) * 55.0) * smoothstep(0.10, 0.36, dent) * mix(0.35, 1.0, weak);
	}

	// Metres on the sheet. Its sides serve both sides of the car: shift one, or
	// they'd rust alike.
	vec2 texel = UV * 4096.0;
	float two_sided = max(step(texel.y, 822.0), step(cab_sheet.x, texel.x) * step(cab_sheet.y, texel.y) * step(texel.x, cab_sheet.z) * step(texel.y, cab_sheet.w));
	float shrunk = step(small_sheet.x, texel.x) * step(small_sheet.y, texel.y) * step(texel.x, small_sheet.z) * step(texel.y, small_sheet.w);
	vec2 metres = UV * SHEET_METRES / mix(1.0, small_scale, shrunk) + seed * vec2(3.17, 1.91) + two_sided * step(0.0, local_pos.x) * vec2(0.83, 0.47);
	metres = mix(metres, flat_at + seed, solid);
	float upright = 1.0 - smoothstep(0.45, 0.8, abs(n.y));
	float flat_top = smoothstep(0.45, 0.95, n.y);

	float broad = noise2(metres * 0.23);
	float mid = noise2(metres * 0.9 + 0.37);
	float fine = noise2(metres * 3.7);
	// Every car has rusted in its own way: the scans lie bigger or smaller on it
	// and either way round, and some corners of it have had it worse than others.
	vec4 own = fract(sin(seed * vec4(12.99, 78.23, 37.72, 94.67) + 1.3) * 4375.85);
	vec2 turned = vec2(own.x > 0.5 ? 1.0 : -1.0, 1.0) * mix(0.52, 0.76, own.y);
	float corner = noise2(vec2(local_pos.z * 0.085 + own.z * 7.0, local_pos.y * 0.10 + local_pos.x * 0.12 + own.w * 5.0));
	float neglect = smoothstep(0.34, 0.66, corner);
#ifdef ULTRA
	// A scan laid at the same angle on every car gives itself away.
	vec4 own2 = hash4(seed + 4.1);
	float lay = own2.x * 6.283;
	mat2 laid = mat2(vec2(cos(lay), sin(lay)), vec2(-sin(lay), cos(lay)));
	vec4 flake = texture(flakes, laid * metres * turned);
	vec2 mark_lay = vec2(own2.y > 0.5 ? 0.86 : -0.86, 0.86) * mix(vec2(0.40, 0.36), vec2(0.78, 0.70), own2.zw);
	vec4 mark = texture(marks, metres * mark_lay + own2.wy);
	// Which corner rots depends on how it was parked and where it was patched.
	// Two places have it bad; on some cars, hardly any.
	vec3 worst = vec3((own2.z > 0.5 ? 1.0 : -1.0) * 0.8, mix(-0.5, 0.3, own2.w), mix(-2.2, 2.2, own2.y));
	vec3 second_worst = vec3((own.x > 0.5 ? 0.9 : -0.9) * own.z, mix(-0.4, 0.8, own.w), mix(2.4, -2.4, own.y));
	float festering = max(1.0 - distance(local_pos, worst) / mix(0.5, 1.5, own.z), (1.0 - distance(local_pos, second_worst) / mix(0.4, 1.1, own.w)) * 0.85);
	festering = max(festering, 0.0) * smoothstep(0.15, 0.65, history.z);
	neglect = mix(neglect, smoothstep(0.44, 0.56, corner), 0.7);
#else
	vec4 flake = texture(flakes, metres * turned);
	vec4 mark = texture(marks, metres * vec2(0.55, 0.5));
#endif

	// --- Paint ----------------------------------------------------------------
	float kind = painted > 0.5 ? panel_kind(local_pos, n) : 0.0;
	float primer = step(0.5, kind) * step(kind, 1.5);
	float rusted_out = step(1.5, kind) * step(kind, 2.5) + step(0.15, code) * step(code, 0.5);
	vec3 base = paint;
#ifdef ULTRA
	vec2 told = panel_mood(local_pos, n);
	// Some "faded" panels came off another car altogether; so did a roof or two,
	// or it was done over with what was left in a can. Not under a paint job.
	float foreign = 0.0;
	if (painted > 0.5 && art_place.x <= 0.0) {
		vec4 dealt = hash4(seed * 3.7 + 9.2);
		bool cab = local_pos.y > heights.x;
		foreign = cab ? step(dealt.x, 0.16) * smoothstep(0.35, 0.6, n.y) : step(2.5, kind) * step(0.30, told.x);
		base = mix(base, donor_color(cab ? dealt.y : fract(told.y * 5.3 + dealt.z)), foreign);
		if (cab && dealt.x > 0.16 && dealt.x < 0.28) {
			primer = smoothstep(0.35, 0.6, n.y);
		}
	}
#endif
	// A paint job went on over whatever stripes, cream or wood there was.
	bool own_look = art_place.x <= 0.0;
#ifndef NO_ART
	if (art_place.x > 0.0) {
		vec4 picture = job_color(local_pos, n);
		base = mix(base, picture.rgb, picture.a);
	}
#endif
	if (own_look && local_pos.y < two_tone && painted > 0.5) {
		base = vec3(0.60, 0.565, 0.47);
	}
	float printed = 0.0;
	if (own_look && wood.z > wood.y && painted > 0.5 && local_pos.y > wood.y && local_pos.y < wood.z && local_pos.z > wood.x && (abs(n.x) > 0.6 || (n.z > 0.7 && abs(local_pos.x) < wood.w && local_pos.y > -0.15))) {
		// Scuffed through to the paint, and lifting where the glue let go.
		printed = 1.0 - smoothstep(0.60, 0.63, mark.r * 0.5 + mid * 0.3 + fine * 0.2);
		primer *= 1.0 - printed;
		base = mix(base, printed_wood(flat_at + vec2(0.0, 0.31), px), printed);
	}
	if (own_look && stripes > 0.5 && painted > 0.5 && (n.y > 0.35 || abs(n.z) > 0.5)) {
		float off = abs(local_pos.x);
		float soft = max(px, 0.0015);  // no fwidth() here: undefined where this branch begins
		float band = smoothstep(0.085 - soft, 0.085 + soft, off) * (1.0 - smoothstep(0.255 - soft, 0.255 + soft, off));
		band = max(band, 1.0 - smoothstep(0.006, 0.006 + soft, abs(off - 0.280)));
		// Worn through where hands and tarpaulins rubbed.
		band *= 1.0 - 0.75 * smoothstep(0.56, 0.72, mark.r * 0.5 + mid * 0.35 + fine * 0.25);
		vec3 tone = mix(vec3(0.66, 0.62, 0.53), vec3(0.028), step(0.4, dot(paint, vec3(0.3, 0.6, 0.1))));
		base = mix(base, tone, band * 0.95);
	}
	// Decades of sun: enamel turns to chalk, worst on the flats, in soft clouds
	// that keep a little shine where water stood or a hand polished.
#ifdef ULTRA
	float faded = step(2.5, kind) * (1.0 - foreign) + (history.x * 1.5 - 0.5) * smoothstep(0.35, 0.9, n.y) * (1.0 - foreign);
#else
	float faded = step(2.5, kind);
#endif
	float chalk = clamp(flat_top * 0.75 + smoothstep(0.35, 0.7, broad * 0.6 + mid * 0.4) * mix(0.32, 0.6, flat_top) + faded * 0.35 - 0.2 + (mark.a - 0.5) * 0.35, 0.0, 1.0);
	vec2 mood = panel_mood(local_pos, n);
	chalk = clamp(chalk + (mood.x - 0.5) * 0.36, 0.0, 1.0);
#ifdef ULTRA
	// Kept under a roof, or waxed by someone who cared, it has its skin yet.
	chalk *= mix(1.05, 0.35, history.y * (1.0 - 0.6 * smoothstep(0.5, 1.0, history.x) * flat_top));
#endif
	float grey = dot(base, vec3(0.3, 0.59, 0.11));
	// Enamel browns and dulls as it ages; only its very skin goes pale.
	base = mix(base, vec3(grey) * vec3(1.12, 0.98, 0.82), 0.16) * vec3(0.90, 0.87, 0.82);
	base = mix(base, mix(vec3(grey) * vec3(1.10, 0.98, 0.86), base, 0.80) * 1.06 + 0.006, chalk * 0.85);
#ifdef ULTRA
	// A roof that stood in the sun for thirty years has lost half its colour.
	float bleached = flat_top * smoothstep(0.45, 1.0, history.x) * (1.0 - foreign) * painted * mix(0.55, 1.0, smoothstep(0.38, 0.60, broad * 0.5 + mid * 0.5));
	base = mix(base, mix(vec3(grey) * vec3(1.05, 1.0, 0.92), base, 0.50) * 1.08 + 0.012, bleached);
#endif
	base *= mix(0.74, 1.14, broad * 0.6 + mid * 0.4) * mix(0.86, 1.10, mood.y);
	// Where the clear coat has let go: chalk with a ragged pale rim, next to paint
	// that still shines. Sun does it, so it's the roof, hood and trunk.
	float letting_go = broad * 0.50 + mid * 0.34 + (flake.a - 0.5) * 0.16 + fine * 0.10 + faded * 0.10 - (1.0 - flat_top) * 0.16;
	float peeled = smoothstep(0.580, 0.592, letting_go) * painted * (1.0 - primer);
	float peel_rim = smoothstep(0.562, 0.580, letting_go) * (1.0 - smoothstep(0.592, 0.612, letting_go)) * painted * (1.0 - primer);
	base = mix(base, mix(vec3(grey), base, 0.80) * 1.12 + 0.008, peeled * 0.65);
	base = mix(base, base * 1.15 + 0.022, peel_rim * 0.40);
	chalk = mix(chalk * 0.72, 0.95, peeled);
	// Lap-by-lap grime that has worked into the finish.
	float grime = smoothstep(0.45, 0.95, flake.a) * (0.35 + 0.4 * upright);
	base *= 1.0 - 0.28 * grime;
	// Primer went on from a can: thin at the edges of the panel, in passes, and
	// it has weathered in blotches since.
	float coats = 0.62 + 0.55 * noise2(metres * vec2(0.35, 1.6) + 0.2) + 0.25 * (mid - 0.5) - 0.40 * mask.b - 0.22 * smoothstep(0.55, 0.75, mark.a);
#ifdef ULTRA
	// Grey, red oxide or black, whichever can was nearest.
	float can = fract(own2.x * 3.7 + told.y * 0.45);
	vec3 can_color = can < 0.62 ? vec3(0.195, 0.194, 0.192) : (can < 0.79 ? vec3(0.100, 0.044, 0.033) : vec3(0.036, 0.036, 0.038));
	vec3 grey_coat = can_color * mix(0.80, 1.20, broad) * mix(0.82, 1.12, mark.a) * (1.0 - 0.3 * grime);
#else
	vec3 grey_coat = mix(vec3(0.155, 0.155, 0.158), vec3(0.235, 0.232, 0.225), broad) * mix(0.82, 1.12, mark.a) * (1.0 - 0.3 * grime);
#endif
	primer *= smoothstep(0.42, 0.66, coats);
	base = mix(base, grey_coat, primer * 0.97);
	// Somebody once knocked a dent out, filled it and never got round to paint:
	// tan filler in a ring of sanded primer.
#ifdef ULTRA
	float mend = filled(metres * 1.15 + 0.31, 0.13) * painted * (1.0 - flat_top * 0.6);
#else
	float mend = filled(metres * 1.15 + 0.31, 0.24) * painted * (1.0 - flat_top * 0.6);
#endif
	mend += (mid - 0.5) * 0.35 * step(0.001, mend) + (fine - 0.5) * 0.14 * step(0.001, mend);
	float sanded = smoothstep(0.10, 0.30, mend);
	float filler = smoothstep(0.40, 0.50, mend);
	base = mix(base, grey_coat * 1.15, sanded * 0.85);
	base = mix(base, vec3(0.36, 0.27, 0.17) * mix(0.75, 1.05, mark.a), filler * 0.9);
	primer = max(primer, sanded);

	// --- The number, brushed on by hand -----------------------------------------
	float ink = 0.0;
#ifdef ULTRA
	// Everyone paints their own: brush or spray can, big or small, straight or
	// not, whatever paint there was, and the other door came out differently.
	if (number.w >= 0.0 && painted > 0.5) {
		bool on_roof = n.y > 0.45 && local_pos.y > heights.y;
		bool on_door = !on_roof && abs(n.x) > 0.4 && local_pos.y < heights.y;
		if (on_roof || on_door) {
			vec4 hand = hash4(history.w * 9.0);
			vec4 knack = hash4(history.w * 9.0 + (on_roof ? 2.0 : (local_pos.x > 0.0 ? 1.0 : 0.3)));
			vec2 at = on_roof ? vec2(local_pos.x, number.x - local_pos.z) : vec2((number.x - local_pos.z) * sign(local_pos.x), local_pos.y - number.y);
			vec2 size = (on_roof ? vec2(0.36, 0.54) : vec2(0.25, 0.375)) * mix(0.88, 1.16, hand.x) * vec2(mix(0.84, 1.10, hand.y), 1.0);
			vec2 on = at + (on_roof ? vec2(knack.x - 0.5, knack.y - 0.5) * 0.10 : vec2(knack.x - 0.5, knack.y - 0.5) * 0.06);
			float tip = (knack.z - 0.5) * 0.20;
			on += vec2(-on.y, on.x) * tip;
			on.x -= on.y * (hand.z - 0.35) * 0.34;
			bool sprayed = hand.w > 0.55;
			// Unsteady: strokes wander, and no two are as wide.
			vec2 shake = vec2(noise_flat(on * 0.9 + history.w * 3.0, px * 0.9), noise_flat(on.yx * 0.9 + history.w * 5.0 + 0.4, px * 0.9)) - 0.5;
			on += shake * 0.032;
			float field = number_field(on, size);
			// Too much paint in one spot runs down. Only from the foot of a
			// figure: higher up it would close the loops of an 8.
			if (on_door && on.y < size.y * -0.22) {
				float lane = noise_flat(vec2(on.x * 11.0 + history.w * 7.0, 0.63), px * 11.0);
				float run = smoothstep(0.56, 0.66, lane) * (sprayed ? 0.13 : 0.05);
				field = max(field, min(number_field(on + vec2(0.0, run), size), smoothstep(0.55, 0.64, lane) * 0.60));
			}
			field += (fine - 0.5) * (sprayed ? 0.09 : 0.05);
			float weight = mix(0.45, 0.51, fract(hand.x * 7.3 + knack.w * 0.2)) + (sprayed ? 0.09 : 0.0);
			float soft = max(px * 9.0, sprayed ? 0.050 : 0.014);
			float figure = smoothstep(weight - soft, weight + soft, field);
			float lit = dot(base, vec3(0.3, 0.6, 0.1));
			float dark_car = step(lit, 0.16);
			float pick = fract(hand.y * 5.7);
			vec3 tone = dark_car > 0.5 ? (pick < 0.55 ? vec3(0.70, 0.68, 0.61) : (pick < 0.80 && lit < 0.08 ? vec3(0.66, 0.47, 0.055) : vec3(0.60, 0.60, 0.60)))
					: (pick < 0.60 ? vec3(0.020) : (pick < 0.80 ? vec3(0.245, 0.022, 0.016) : vec3(0.018, 0.035, 0.120)));
			vec3 under = dark_car > 0.5 ? vec3(0.022) : vec3(0.66, 0.64, 0.58);
			float trick = fract(hand.z * 3.9);
			float backing = 0.0;
			if (trick < 0.30) {
				backing = smoothstep(weight - 0.17 - soft, weight - 0.17 + soft, field);
			} else if (trick < 0.55) {
				// A patch rolled on first, so that it can be read at all.
				float digits_wide = number.z < 0.0 ? 1.0 : 2.0;
				vec2 in_from = vec2(size.x * digits_wide * 0.5 + 0.045, size.y * 0.5 + 0.03) - abs(on + shake * 0.10);
				float round_one = size.y * 0.5 * (digits_wide > 1.5 ? 1.32 : 1.05) - length(on + shake * 0.10);
				float inside = (trick < 0.43 ? min(in_from.x, in_from.y) : round_one) + (mid - 0.5) * 0.03;
				backing = smoothstep(-0.004 - px, 0.004 + px, inside);
			}
			// Brush marks, and thin where the brush ran dry.
			float cover = mix(0.97, 0.80, smoothstep(0.50, 0.68, mark.r * 0.45 + fine * 0.30 + noise_flat(vec2(on.x * 1.3, on.y * 9.0), px * 9.0) * 0.25));
			base = mix(base, under * mix(0.82, 1.02, mid) * (1.0 - 0.25 * grime), backing * cover);
			base = mix(base, tone * mix(0.80, 1.06, mid) * (1.0 - 0.25 * grime), figure * cover);
			ink = max(figure, backing);
		}
	}
#else
	if (number.w >= 0.0 && painted > 0.5) {
		float field = 0.0;
		if (n.y > 0.45 && local_pos.y > heights.y) {
			field = number_field(vec2(local_pos.x, number.x - local_pos.z), vec2(0.36, 0.54));
		} else if (abs(n.x) > 0.4 && local_pos.y < heights.y) {
			field = number_field(vec2((number.x - local_pos.z) * sign(local_pos.x), local_pos.y - number.y), vec2(0.25, 0.375));
		}
		field += (fine - 0.5) * 0.045;
		float soft = max(fwidth(field), 0.01);
		float outline = smoothstep(0.32 - soft, 0.32 + soft, field);
		float figure = smoothstep(0.47 - soft, 0.47 + soft, field);
		float light = step(0.4, dot(paint, vec3(0.3, 0.6, 0.1)));
		vec3 cream = vec3(0.74, 0.71, 0.63) * mix(0.82, 1.02, mid) * (1.0 - 0.25 * grime);
		vec3 dark = vec3(0.022);
		base = mix(base, mix(mix(dark, cream, light), mix(cream, dark, light), figure), outline * 0.97);
		ink = outline;
	}
#endif

	// --- Rust -------------------------------------------------------------------
	// The scan's own patches, grown where the car would rot and shrunk elsewhere.
	float rot = flake.b * 0.62 + (broad - 0.5) * 0.55 + (mid - 0.5) * 0.30 + mask.a * (0.20 + 0.42 * rust_amount) * mix(0.45, 1.30, neglect) + (neglect - 0.5) * 0.07 + mask.b * 0.08 + rust_amount * 0.07 - 0.02;
	rot -= ink * 0.12;
#ifdef ULTRA
	rot += festering * (0.16 + 0.10 * (flake.b - 0.4)) + (history.z - 0.45) * 0.13 - (1.0 - neglect) * mask.a * 0.05;
#endif
	// A rusty panel has gone first where wet lies and the edges are thin; islands
	// of paint hold on between. Bare steel (code 0.33) is rust all over.
	float bare = step(0.15, code) * step(code, 0.5);
	rot += clamp(rusted_out, 0.0, 1.0) * (0.06 + 0.10 * flat_top + 0.10 * smoothstep(0.35, 0.65, broad) + 0.10 * mask.a);
	rot += primer * (0.10 * mask.b + 0.05 * mask.a);
	// Pits: the border of a patch breaks up into specks.
	float pit = texture(rust_map, metres * 2.6).a;
	float rust_grain = noise2(metres * 11.0);
	rot += (pit - 0.5) * 0.13 + (fine - 0.5) * 0.06;
	rot += 0.035 - moulded;
	rot = mix(rot, 1.0, bare);
	float edge_px = max(fwidth(rot), 0.004);
	const float ROT = 0.62;
	// It eats in under the paint: solid in the middle, then a border of pinholes
	// and thinning stain, never an outline.
	float eaten = rot + (pit - 0.5) * 0.10 + (rust_grain - 0.5) * 0.07;
	float rust = smoothstep(ROT - edge_px - 0.045, ROT + edge_px + 0.060, eaten) * painted;
	rust = max(rust, bare * painted);
	float lifting = smoothstep(ROT - 0.10, ROT - 0.01, rot) * (1.0 - rust) * painted;
	// Rust stains the paint well beyond itself, ochre fading out.
	float halo = smoothstep(ROT - 0.30, ROT - 0.02, rot) * (1.0 - rust) * painted;
	vec4 rust_tex = texture(rust_map, metres * 1.1);
	vec4 rust_bump = texture(rust_normal, metres * 1.1);
	// Old rust is browner than the scan's.
	vec3 rust_color = mix(vec3(dot(rust_tex.rgb, vec3(0.35, 0.55, 0.1))) * vec3(1.25, 0.95, 0.75), rust_tex.rgb, 0.62) * 0.66 * mix(vec3(0.62, 0.56, 0.54), vec3(1.0, 0.92, 0.85), smoothstep(ROT, ROT + 0.2, rot));
	// Seen from afar the scan evens out: older, darker rust in blotches, black
	// in the pits, and a dark line where the paint is about to go.
	rust_color *= mix(0.45, 1.25, smoothstep(0.30, 0.70, noise2(metres * 1.7 + 0.6) * 0.55 + pit * 0.45));
	// Young rust along the border is orange, and thin enough to glow.
	rust_color = mix(vec3(0.27, 0.098, 0.026) * mix(0.55, 1.25, pit), rust_color * 1.25, smoothstep(ROT - 0.03, ROT + 0.10, eaten));
	// Water carries it down the side: what's rusty above here, by how far.
	float bled = 0.0;
	if (painted * upright > 0.01) {
		float lane = noise_flat(vec2(flat_at.x * 7.0 + seed, 0.31), px * 7.0) * 0.55 + noise_flat(vec2(flat_at.x * 23.0 - seed, 0.77), px * 23.0) * 0.45;
		for (int i = 1; i <= 3; i++) {
			vec2 above = metres - vec2(0.0, float(i) * 0.075 * mix(0.6, 1.3, lane));
#ifdef ULTRA
			float there = texture(flakes, laid * above * turned).b * 0.62 + (noise2(above * 0.23) - 0.5) * 0.55 + (noise2(above * 0.9 + 0.37) - 0.5) * 0.30 + mask.a * (0.14 + 0.30 * rust_amount) * mix(0.45, 1.30, neglect) + (neglect - 0.5) * 0.07 + rust_amount * 0.07 - 0.02 + festering * 0.16 + (history.z - 0.45) * 0.13;
#else
			float there = texture(flakes, above * turned).b * 0.62 + (noise2(above * 0.23) - 0.5) * 0.55 + (noise2(above * 0.9 + 0.37) - 0.5) * 0.30 + mask.a * (0.14 + 0.30 * rust_amount) * mix(0.45, 1.30, neglect) + (neglect - 0.5) * 0.07 + rust_amount * 0.07 - 0.02;
#endif
			bled = max(bled, smoothstep(ROT - 0.10, ROT + 0.02, there) * (1.0 - float(i) * 0.24));
		}
		bled *= 1.0 - moulded;
		bled *= smoothstep(0.40, 0.62, lane) * upright * painted * (1.0 - rust);
	}
	// Fresh chips along the folds, still grey.
	float chip = smoothstep(0.60, 0.64, mark.r * 0.55 + mask.b * 0.34 + (fine - 0.5) * 0.25 + wear * 0.10) * painted * (1.0 - rust);

	// --- Damage -----------------------------------------------------------------
	float rubbed = damage_mask.y;
	float gouged = 0.0;
	float scuff = 0.0;
	if (rubbed > 0.01) {
		vec2 along = abs(n.y) > 0.7 ? local_pos.zx : (abs(n.x) > abs(n.z) ? local_pos.zy : local_pos.xy);
		float lines = noise2(vec2(along.x * 0.35 + seed, along.y * 23.0));
		float lines2 = noise2(vec2(along.x * 0.9 - seed, along.y * 61.0));
		float chatter = noise2(vec2(along.x * 2.7 - seed, along.y * 3.0));
		float streaks = (lines * 0.6 + lines2 * 0.4) * (0.75 + 0.5 * chatter);
		gouged = smoothstep(0.95 - rubbed * 0.55, 1.0 - rubbed * 0.55, streaks + rubbed * 0.2);
		scuff = smoothstep(0.05, 0.4, rubbed) * (1.0 - gouged) * (0.5 + 0.4 * lines);
	}
	float crazed = 0.0;
	float flaked = 0.0;
	vec2 facet = vec2(0.0);
#ifdef ULTRA
	vec2 to_middle = vec2(0.0);  // of the facet this is on, metres
	float keen = 0.0;   // the nearest fold's own number
	float bared = 0.0;  // down to the primer
	// How sharply the metal turns outwards here, from the mesh itself.
	vec3 px_x = dFdx(local_pos);
	vec3 px_y = dFdy(local_pos);
	vec2 across_x = dFdx(metres);
	vec2 across_y = dFdy(metres);
	vec3 turns_x = dFdx(NORMAL);
	vec3 turns_y = dFdy(NORMAL);
	float ridge = smoothstep(2.5, 11.0, (dot(dFdx(n), px_x) + dot(dFdy(n), px_y)) / max(dot(px_x, px_x) + dot(px_y, px_y), 1e-9)) * smoothstep(0.012, 0.005, px);
#endif
#ifdef ULTRA
	if (dent > 0.07) {
#else
	if (dent > 0.15) {
#endif
		float line_w = 0.006 + 0.016 * dent;
		crazed = (1.0 - smoothstep(line_w * 0.4, line_w, abs(noise2(metres * 5.1) - 0.5))) * smoothstep(0.15, 0.6, dent);
		flaked = smoothstep(0.60, 0.63, mark.r * 0.6 + flake.b * 0.25 + (dent - 0.45) * 0.22) * step(0.4, dent);
		// Folds and, where it's bent further, smaller ones between, with the
		// paint cracked and sprung off along their crests.
#ifdef ULTRA
		float bent = smoothstep(0.07, 0.42, dent);
#else
		float bent = smoothstep(0.12, 0.60, dent);
#endif
#ifdef ULTRA
		// Long facets, longest up and down a side and across a lid.
		vec2 spread = flat_top > 0.5 ? vec2(3.1, 5.2) : vec2(4.6, 2.5);
		vec2 wander = vec2(mid, noise2(metres.yx * 0.9 + 0.71)) - 0.5;
		vec2 lean;
		vec4 big = creased(metres * spread + wander * 0.35 + seed, lean);
		float across = 1.0 / max(spread.x, spread.y);
		float crest = big.z * across;
		float flat_here = bent * smoothstep(0.0, 0.005 + px, crest);
		facet = lean * vec2(0.36, 0.30) * flat_here;
		to_middle = big.xy / spread * flat_here;
		keen = big.w;
		if (dent > 0.38) {
			float tight = smoothstep(0.38, 0.85, dent);
			vec4 small = creased(metres * spread * 2.7 + wander * 0.7 + 3.7, lean);
			facet += lean * 0.24 * tight * smoothstep(0.0, 0.004 + px, small.z * across / 2.7);
			float finer = small.z * across / 2.7 + 0.008 * (1.0 - tight) + 0.004 * small.w;
			keen = finer < crest ? small.w : keen;
			crest = min(crest, finer);
		}
#else
		vec3 big = fold(metres, 0.75, 0.045);
		facet = big.xy * 0.38 * bent;
		float crest = big.z;
		if (dent > 0.35) {
			float tight = smoothstep(0.35, 0.9, dent);
			vec3 small = fold(metres + 3.7, 1.9, 0.014);
			facet += small.xy * 0.20 * tight;
			crest = min(crest, small.z + 0.01 * (1.0 - tight));
		}
#endif
#ifdef ULTRA
		float sprung = (mark.r * 0.45 + flake.b * 0.35 + fine * 0.35 - 0.47 + 0.14 * keen) * 0.036 * bent;
#else
		float sprung = (mark.r * 0.45 + flake.b * 0.35 + mid * 0.35 - 0.43) * 0.032 * bent;
#endif
		float soft = max(px, 0.0008);
		flaked = max(flaked, (1.0 - smoothstep(sprung - soft, sprung + soft, crest)) * smoothstep(0.0, 0.004, sprung));
#ifdef ULTRA
		// Where the sheet itself has come to an edge, the paint is off as well.
		flaked = max(flaked, smoothstep(0.50, 0.56, ridge * 0.42 * bent + mark.r * 0.45 + flake.b * 0.15 + (fine - 0.5) * 0.3));
		// It lets go of the primer last: a rim of that, and hairline cracks along
		// the folds where it still holds.
		bared = max(bared, (1.0 - smoothstep(sprung + 0.004, sprung + 0.006 + soft, crest)) * smoothstep(0.0, 0.004, sprung));
		bared *= 1.0 - flaked;
		crazed = (1.0 - smoothstep(0.0008, 0.0016 + px, crest)) * bent * step(0.25, keen);
#endif
	}
	gouged *= 1.0 - black;
	scuff *= 1.0 - black;
	crazed *= painted;
	flaked *= painted;
	// Plastic covers don't crease, and their paint holds on for longer; bent
	// chrome creases softly.
	facet *= mix(painted * (1.0 - moulded), 0.35, chrome);
	flaked *= 1.0 - 0.7 * moulded;
#ifdef ULTRA
	bared *= painted * (1.0 - moulded);
#endif
	float scratch = mark.g * smoothstep(0.15, 0.6, mid) * (0.35 + 0.65 * smoothstep(0.0, 0.3, wear)) * painted * (1.0 - rust);
	float steel = max(max(torn_edge, gouged), max(chip, flaked * 0.8));

	vec3 albedo = base;
	albedo = mix(albedo, albedo * 0.50 + vec3(0.165, 0.066, 0.015) * mix(0.6, 1.1, fine), pow(halo, 1.4) * 0.85);
	albedo = mix(albedo, albedo * 0.55 + vec3(0.105, 0.042, 0.011), lifting * 0.7);
	albedo = mix(albedo, albedo * 0.50 + vec3(0.105, 0.043, 0.011), bled * 0.75);
	// Rust bleeding down from the seams and patches, and plain dirty rain.
#ifdef ULTRA
	float runs = mark.b * upright * painted * mix(0.15, 1.15, own2.w) * mix(0.35, 1.0, neglect);
#else
	float runs = mark.b * upright * painted;
#endif
	albedo = mix(albedo, albedo * 0.6 + vec3(0.085, 0.036, 0.010) * rust_amount, runs * (0.30 + 0.6 * mask.a * rust_amount + 0.5 * halo));
	albedo = mix(albedo, albedo * 1.3 + 0.03, scratch * 0.6);
	albedo = mix(albedo, albedo * 0.25, crazed * 0.8);
#ifdef ULTRA
	albedo = mix(albedo, can_color * mix(0.85, 1.25, mark.a), bared * 0.9);
#endif
	// Under the paint is steel, or a bumper's black plastic.
	albedo = mix(albedo, mix(vec3(0.36, 0.36, 0.37), vec3(0.035), moulded), chip * 0.85);
	albedo = mix(albedo, mix(vec3(0.33), vec3(0.05), moulded) * mix(0.7, 1.35, mark.a), flaked);
	albedo = mix(albedo, vec3(0.56), torn_edge);
	albedo = mix(albedo, rust_color, rust);
#ifdef ULTRA
	// Dull, not matt: what skin the enamel has left still takes the sky. Some
	// were waxed once. Under lamps anything smoother or shinier has a pale patch
	// as wide as the hood, so there the gleam is turned down as well.
	float roughness = mix(mix(mix(0.46, 0.34, history.y), 0.62, smoothstep(0.25, 1.0, chalk)), mix(mix(0.64, 0.56, history.y), 0.72, smoothstep(0.25, 1.0, chalk)), lamplit);
#else
	float roughness = mix(0.27, 0.80, chalk);
#endif
	roughness = mix(roughness, 0.72, primer);
	roughness += (mark.a - 0.5) * 0.18 + grime * 0.12;
	roughness = mix(roughness, 0.74, max(runs * 0.4, max(lifting, halo * 0.6)));
	roughness = mix(roughness, 0.40, steel);
	roughness = mix(roughness, mix(0.72, 1.0, rust_bump.b), rust);
	float metal = steel * 0.75 * (1.0 - moulded);
	float coat = (1.0 - bled * 0.6) * (1.0 - chalk) * (1.0 - primer) * (1.0 - rust) * (1.0 - lifting) * (1.0 - halo * 0.7) * (1.0 - steel) * (1.0 - runs * 0.6) * (1.0 - min(1.0, dent * 1.3)) * painted;

	vec2 plate_bump = vec2(0.0);
	// --- What isn't paint ---------------------------------------------------------
	if (solid > 0.5) {
		float pits = smoothstep(0.66, 0.72, flake.b * 0.55 + broad * 0.32 + fine * 0.22 + rust_amount * 0.05);
		float bloom = smoothstep(0.50, 0.68, flake.b * 0.55 + broad * 0.32 + fine * 0.22);
		vec3 bright = mix(vec3(0.70, 0.71, 0.73), vec3(0.42, 0.40, 0.37), bloom * 0.8);
		vec3 dull = COLOR.rgb * mix(0.75, 1.5, mid) + 0.012 * flat_top;
		albedo = mix(dull, mix(bright, rust_color * 0.7, pits), chrome) * (1.0 - black * 0.96);
		roughness = mix(mix(0.58, 0.82, mid), mix(0.05 + 0.14 * mark.a + 0.24 * bloom, 0.9, pits), chrome);
		metal = chrome * (1.0 - pits);
		rust = pits * chrome;
		if (black > 0.5) {
			albedo = vec3(0.008);
			roughness = 0.95;
		}
		coat = 0.0;
		if (abs(code - 0.53) < 0.03) {
			vec2 at = (vec2(UV.x, 1.0 - UV.y) - 0.5) * vec2(0.306, 0.153);
			vec2 in_from = vec2(0.153, 0.0765) - abs(at);
			float border = smoothstep(0.0018, 0.0034, abs(min(in_from.x, in_from.y) - 0.0065));
			float raised = plate_raised(at, px);
			plate_bump = vec2(raised - plate_raised(at - vec2(0.0012, 0.0), px), raised - plate_raised(at - vec2(0.0, 0.0012), px));
			// The paint on the raised parts is what has been rubbed off first.
			float rubbed_off = smoothstep(0.54, 0.66, mark.r * 0.45 + fine * 0.35 + mid * 0.2 + own.y * 0.08);
			float soft = clamp(px * 90.0, 0.06, 0.4);
			float inked = smoothstep(0.45 - soft, 0.45 + soft, raised) * (1.0 - 0.75 * rubbed_off);
			vec3 sheet = own.x < 0.4 ? COLOR.rgb : (own.x < 0.75 ? vec3(0.64, 0.64, 0.61) : vec3(0.60, 0.44, 0.10));
			vec3 dye = own.z < 0.45 ? vec3(0.020, 0.035, 0.115) : (own.z < 0.75 ? vec3(0.022, 0.075, 0.040) : vec3(0.030, 0.028, 0.026));
			vec3 print = at.y > 0.040 && own.x < 0.75 ? vec3(0.32, 0.040, 0.030) : dye;
			sheet *= mix(0.66, 1.02, mid * 0.5 + mark.a * 0.5);
			sheet = mix(sheet, print, inked * 0.93);
			sheet = mix(sheet, dye * 1.4, (1.0 - border) * 0.75 * (1.0 - 0.6 * rubbed_off));
			// Scraped to bare steel in places, rusting from there and the screws.
			vec2 to_screw = vec2(abs(at.x) - 0.089, at.y - 0.063);
			float stain = exp(-length(to_screw * vec2(1.0, to_screw.y < 0.0 ? 0.30 : 1.0)) * 75.0) * mix(0.5, 1.2, fine);
			float gone = smoothstep(0.600, 0.625, flake.b * 0.30 + mid * 0.24 + fine * 0.34 + smoothstep(0.012, 0.0, min(in_from.x, in_from.y)) * 0.11 + rust_amount * 0.07);
			sheet = mix(sheet, sheet * 0.5 + vec3(0.105, 0.045, 0.012), clamp(stain, 0.0, 0.85));
			sheet = mix(sheet, rust_color, gone);
			albedo = mix(sheet, vec3(0.34), mark.g * 0.5 * (1.0 - gone));
			float screw = smoothstep(0.0068, 0.0060, length(to_screw));
			albedo = mix(albedo, vec3(0.13, 0.105, 0.085), screw);
			plate_bump += vec2(to_screw.x * sign(at.x), to_screw.y) * -90.0 * screw;
			roughness = mix(mix(0.42, 0.62, mark.a), 0.9, gone);
			metal = 0.0;
			rust = gone;
		}
	}
	albedo = mix(albedo, albedo * 0.55 + vec3(0.235, 0.235, 0.230), pale * mix(0.75, 0.45, moulded));
	albedo = mix(albedo, vec3(0.045), split_edge * 0.8);
	roughness = mix(roughness, 0.75, pale);
	coat *= 1.0 - pale;
	// Dirt no wash reaches, in the gaps.
	float slot = smoothstep(0.35, 1.0, mask.g);
	albedo *= 1.0 - 0.55 * smoothstep(0.1, 0.7, mask.g) * (0.5 + 0.5 * fine);
	albedo *= 1.0 - 0.85 * smoothstep(0.93, 1.0, mask.g);
	roughness = mix(roughness, 0.9, slot * 0.8);

	// --- Dust and mud ---------------------------------------------------------------
	vec4 mud_tex = texture(mud_map, metres * 1.45);
	vec4 mud_bump = texture(mud_normal, metres * 1.45);
	float low = 1.0 - smoothstep(-0.50, 0.30, local_pos.y);
	// Thrown off the back of each tyre: a fan of streaks from where it leaves the
	// ground, thickest behind the wheel, thinning up and back.
	float road = 0.0;
	float fan = 0.0;
	for (int i = 0; i < 2; i++) {
		vec2 from = vec2(local_pos.z - (i == 0 ? heights.z : heights.w) - 0.20, local_pos.y + 0.66);
		float behind = from.x - 0.14;
		float near = exp(-max(behind, 0.0) * 1.25) * smoothstep(-0.75, 0.0, behind);
		if (near > road) {
			road = near;
			fan = noise2(vec2(atan(from.y, from.x) * 2.3 + seed, length(from) * 0.35)) - 0.5;
		}
	}
	fan *= upright * smoothstep(0.1, 0.5, road);
	// No car here has been washed since it was towed in.
	float dirty = mix(0.26, 1.0, mud_coat);
	float thrown = clamp(road * (1.0 - smoothstep(-0.45, 0.35, local_pos.y)) * 1.1 + low * 0.35, 0.0, 1.0) * dirty;
	// Laid on by height: the clods show first, then the hollows fill.
	// Who drove through what: one side or end has always caught more of it.
	float caught = noise2(vec2(local_pos.z * 0.07 + own.w * 9.0, local_pos.x * 0.14 + own.x * 3.0));
	thrown *= mix(0.55, 1.45, smoothstep(0.32, 0.68, caught));
	float cover = thrown * 1.75 + smoothstep(-0.26, -0.56, local_pos.y) * dirty * 0.9 + (broad + mid - 1.0) * 0.45 + fan * 1.5 * dirty - 0.58;
	// Crisp brown flakes on grey plastic look like rust. Clay smears on it: soft
	// at the edges, paler where it's thin and dry, in a haze of its own dust.
	float clay = plastic * step(0.03, abs(code - 0.53));
	float mud = smoothstep(0.0, mix(0.16, 0.42, clay), cover + (mix(mud_tex.a, mid * 0.6 + fine * 0.4, clay * 0.55) - 0.5) * 0.75 + 0.10 * clay) * (1.0 - flat_top);
	float splash = clamp(thrown * (1.3 + fan * 3.0) + 0.045 * mud_coat * (1.0 - smoothstep(0.0, 0.7, local_pos.y)), 0.0, 1.0);
	vec2 spat = vec2(flat_at.x * 0.72, flat_at.y);
	// Drops land ragged, not round.
	spat += vec2(noise_flat(flat_at * 9.0, px * 9.0) - 0.5, noise_flat(flat_at.yx * 9.0 + 0.4, px * 9.0) - 0.5) * 0.045 + (mud_tex.a - 0.5) * 0.006;
	splash *= 1.0 - 0.45 * clay;
	float spots = max(drops(spat * 23.0, splash * 0.34), max(drops(spat * 57.0 + 7.3, splash * 0.62), px < 0.010 ? drops(spat * 121.0 + 3.1, splash * 0.85) : 0.0));
	mud = max(mud, spots * 0.92 * mix(0.35, 1.0, upright)) * (1.0 - black) ;
	// The scan has leaves in it: keep its light and dark, in the track's colour.
	vec3 mud_color = mix(0.55, 1.25, smoothstep(0.02, 0.32, dot(mud_tex.rgb, vec3(0.3, 0.6, 0.1)))) * vec3(0.262, 0.158, 0.094) * mix(1.1, 0.75, mud_coat);
	float mud_tone = dot(mud_color, vec3(0.3, 0.6, 0.1));
	mud_color = mix(mud_color, mix(vec3(mud_tone), mud_color, 0.62) * mix(1.45, 1.05, mud * mud_coat), clay);
	// Dry film: settles on the flats, sticks low on the sides, wiped thin on edges.
	float film = (0.10 + dirty * 0.85) * (low * 0.70 + flat_top * 0.38 + 0.10) * mix(0.45, 1.25, fine * 0.5 + mark.a * 0.5) * (1.0 - mask.b * 0.6);
	// Thick in some places and brushed off in others, and on the sides drawn
	// into streaks by dew and the odd shower.
	film *= mix(mix(0.35, 1.65, smoothstep(0.30, 0.70, broad * 0.45 + mid * 0.55)), 0.75 + 0.5 * broad, flat_top * 0.65);
	float streaked = noise_flat(vec2(flat_at.x * 5.3 + seed, flat_at.y * 0.30), px * 5.3) * 0.6 + noise_flat(vec2(flat_at.x * 14.0 - seed, flat_at.y * 0.55), px * 14.0) * 0.4;
	film *= mix(1.0, mix(0.35, 1.75, smoothstep(0.34, 0.66, streaked)), upright * (1.0 - solid));
	// It gathers in the gaps, along the folds and under whatever overhangs.
	float recess = clamp(mask.g * 0.8 + smoothstep(0.30, 0.95, 1.0 - mask.r) * 0.75, 0.0, 1.0) * (1.0 - step(0.93, mask.g));
	film = clamp(film + recess * (0.12 + 0.55 * mud_coat) * mix(0.6, 1.2, fine), 0.0, 0.80) * (1.0 - black);
	film = min(film + clay * (1.0 - black) * clamp(smoothstep(-0.45, 0.25, cover) * 0.55 + 0.10, 0.0, 0.6), 0.85);
	film *= mix(1.0, 0.7, chrome) * (1.0 - 0.55 * rust);
	albedo = mix(albedo, mix(vec3(0.255, 0.168, 0.106), vec3(0.262, 0.205, 0.150), clay), film);
	albedo = mix(albedo, mud_color, mud);
	albedo = mix(albedo, albedo * 0.35 + vec3(0.022), scuff);
	albedo = mix(albedo, vec3(0.44, 0.44, 0.46), gouged);
	mud *= 1.0 - max(gouged, scuff);
	film *= 1.0 - gouged;
#ifdef ULTRA
	// Thin dust dims what the paint mirrors before it blurs it.
	roughness = mix(roughness, 0.93, smoothstep(0.10, 0.75, film) * 0.95);
#else
	roughness = mix(roughness, 0.93, film * 0.95);
#endif
	roughness = mix(roughness, mix(0.95, 0.62, mud_coat), mud);
	roughness = mix(roughness, 0.8, scuff);
	metal *= (1.0 - mud) * (1.0 - film * 0.9);
	coat *= (1.0 - mud) * (1.0 - film * 1.25) * (1.0 - scuff);

	// Rain fills the grain of old paint and darkens what soaks it up.
	albedo *= 1.0 - dh_wet * 0.35 * max(max(rust, mud), max(primer, max(chalk * 0.7, film)));
	roughness = mix(roughness, 0.10 + roughness * 0.3, dh_wet * (1.0 - black));

	// --- Bumps ------------------------------------------------------------------------
	vec2 bump = vec2(0.0);
#ifdef ULTRA
#define FLAKE_SLOPE ((flake.rg * 2.0 - 1.0) * laid * vec2(sign(turned.x), 1.0))
#else
#define FLAKE_SLOPE ((flake.rg * 2.0 - 1.0) * vec2(sign(turned.x), 1.0))
#endif
	if (painted > 0.5) {
		bump = texture(sheet_normal, UV).rg * 2.0 - 1.0;
		// Never quite flat: years of leaning, slamming and hammering out.
		vec2 e = vec2(0.03, 0.0);
		vec2 wave = vec2(noise2((metres + e.xy) * 0.42) - noise2((metres - e.xy) * 0.42), noise2((metres + e.yx) * 0.42) - noise2((metres - e.yx) * 0.42));
		bump += wave * 0.13 * (1.0 + 2.0 * wear);
		vec2 slow = vec2(noise2((metres + e.xy * 3.0) * 0.13) - noise2((metres - e.xy * 3.0) * 0.13), noise2((metres + e.yx * 3.0) * 0.13) - noise2((metres - e.yx * 3.0) * 0.13));
		bump += slow * 0.16;
		// Knocks from other years, half beaten out again.
		bump += dings(metres * 1.25 + 5.1, 0.55) * 0.26 + dings(metres * vec2(2.3, 1.7) + 1.7, 0.30) * 0.22;
		bump += (vec2(mid, fine) - 0.5) * 0.10 * sanded + facet;
		bump += dings(metres * 3.1, 0.34 + 0.3 * wear) * 0.20 + dings(metres * 7.7 + 3.3, 0.16 + 0.2 * wear) * 0.16;
		bump += FLAKE_SLOPE * clamp(lifting * 0.8 + 0.05 + 0.5 * rust * step(rot, ROT + 0.05), 0.0, 1.0);
		// Blisters: rust pushing the paint up before it breaks through.
		// Too small to make out from further off.
		if (px < 0.008) {
			bump -= (dings(metres * 34.0, 0.7) + dings(metres * 61.0 + 2.7, 0.6)) * 0.9 * smoothstep(ROT - 0.17, ROT - 0.03, rot) * (1.0 - rust);
		}
	}
#ifdef ULTRA
	// The dent itself is as round as its mesh: give each facet the slope its
	// middle has, and round bulges become flats that meet in folds.
	if (dent > 0.07 && painted > 0.5 && moulded < 0.5) {
		float area = across_x.x * across_y.y - across_x.y * across_y.x;
		vec2 steps = vec2(to_middle.x * across_y.y - to_middle.y * across_y.x, across_x.x * to_middle.y - across_x.y * to_middle.x) / (abs(area) < 1e-12 ? 1e-12 : area);
		vec3 turn = turns_x * steps.x + turns_y * steps.y;
		NORMAL = normalize(NORMAL + turn * min(1.0, 0.55 / max(length(turn), 0.001)));
	}
#endif
	bump += facet * chrome;
	bump += plate_bump * vec2(-1.1, -1.1) * smoothstep(0.006, 0.001, px);
	bump = mix(bump, rust_bump.rg * 2.0 - 1.0, rust * 0.75);
	bump = mix(bump, (mud_bump.rg * 2.0 - 1.0) * 0.9, mud * 0.85);
	NORMAL_MAP = vec3(clamp(bump, vec2(-0.95), vec2(0.95)) * 0.5 + 0.5, 1.0);

	// Snow, where the same wheels throw it (see car_paint.gdshaderinc).
	if (snow > 0.0) {
		vec2 front_hub = local_pos.zy - vec2(heights.z, -0.3);
		vec2 rear_hub = local_pos.zy - vec2(heights.w, -0.3);
		vec2 hub = dot(front_hub, front_hub) < dot(rear_hub, rear_hub) ? front_hub : rear_hub;
		float ring = length(hub);
		// Packed against the arch in lumps, most where the tyre throws it: behind,
		// and hardly any ahead.
		vec2 round_it = hub / max(ring, 0.01);
		float lump = noise2(round_it * 0.21 + vec2(seed + (local_pos.x > 0.0 ? 0.37 : 0.0), ring * 0.25));
		float place = exp(-max(ring - 0.40, 0.0) * mix(22.0, 6.5, smoothstep(-0.7, 0.9, round_it.x))) * mix(0.45, 1.20, smoothstep(0.34, 0.64, lump)) * mix(0.70, 1.0, smoothstep(-0.5, 0.6, round_it.x)) * upright;
		// The sills are dragged through it.
		place = max(place, (1.0 - smoothstep(-0.66, -0.26 + 0.28 * (broad - 0.5), local_pos.y)) * mix(0.75, 1.0, caught));
		place = max(place, road * upright * (0.75 + 1.1 * fan) * (1.0 - smoothstep(-0.35, 0.45, local_pos.y)));
		// What the car drags along settles on its tail, and the nose meets what the
		// others throw; both round the corners, thinning out.
		place = max(place, smoothstep(0.15, 0.9, n.z + (broad - 0.5) * 0.5) * mix(0.48, 0.78, smoothstep(0.35, 0.62, broad * 0.5 + caught * 0.5)) * (1.0 - 0.75 * smoothstep(-0.25, 0.45, local_pos.y + (mid - 0.5) * 0.35)));
		place = max(place, smoothstep(0.10, 0.9, -n.z + (broad - 0.5) * 0.5) * 0.62 * (1.0 - smoothstep(-0.30, 0.25, local_pos.y + (mid - 0.5) * 0.45)));
		place = max(place, flat_top * 0.12);
		place = min(place + recess * 0.25, 1.0);
		// Seams stay open, and the marshals have wiped the plate.
		place *= (1.0 - 0.7 * smoothstep(0.75, 1.0, mask.g)) * mix(1.0, 0.55, step(abs(code - 0.53), 0.03));
		float lumps = broad * 0.35 + mid * 0.35 + (mud_tex.a * 0.5 + 0.25) * 0.3;
		float thick = caked_snow(snow, place, lumps);
		float snowed = smoothstep(0.42, 0.5, thick) * (1.0 - black);
		// A dusting: drifts on the flats that the wind has left, finer than paint
		// shows through. Turned and in odd sizes, or the pattern repeats in rows.
		vec2 askew = vec2(metres.x * 0.79 - metres.y * 0.61, metres.x * 0.61 + metres.y * 0.79);
		float drift = noise2(askew * 0.31) * 0.45 + noise2(askew * 1.13 + 0.4) * 0.35 + rust_grain * 0.20;
		float powder = snow * max(place * 0.75, flat_top * 0.55) * smoothstep(0.40, 0.72, drift + 0.10 * recess) * mix(0.55, 1.0, smoothstep(0.35, 0.6, rust_grain)) * (1.0 - black);
		albedo = mix(mix(albedo, vec3(0.6, 0.65, 0.72), powder), snow_color(thick) * mix(0.80, 1.06, smoothstep(0.25, 0.75, mud_tex.a * 0.5 + rust_grain * 0.3 + mid * 0.2)), snowed);
		roughness = mix(roughness, 0.9, max(powder, snowed));
		NORMAL = mix(NORMAL, swell(NORMAL, VERTEX, clamp(thick - 0.42, 0.0, 0.4) * 0.07), snowed);
		bump = mix(bump, (mud_bump.rg * 2.0 - 1.0) * 0.45, 0.9 * snowed);
		NORMAL_MAP = vec3(clamp(bump, vec2(-0.95), vec2(0.95)) * 0.5 + 0.5, 1.0);
		snowed = max(snowed, powder);
		metal *= 1.0 - snowed;
		coat *= 1.0 - snowed;
	}
	ALBEDO = albedo;
	ROUGHNESS = clamp(roughness, 0.04, 1.0);
	METALLIC = metal;
#ifdef ULTRA
	SPECULAR = mix(mix(0.75, 0.22, lamplit), 0.18 + 0.07 * (1.0 - lamplit), max(max(chalk * chalk * painted * 0.6, smoothstep(0.1, 0.9, film)), mud));
	CLEARCOAT = clamp(coat * mix(mix(0.40, 0.90, history.y), mix(0.06, 0.22, history.y), lamplit), 0.0, 1.0);
	// Never a mirror, or every lamp is a white spot.
	CLEARCOAT_ROUGHNESS = clamp(0.75 + 0.20 * mark.a + 0.20 * chalk, 0.0, 1.0);
#else
	SPECULAR = mix(0.5, 0.25, max(max(chalk * painted, film), mud));
	CLEARCOAT = clamp(coat, 0.0, 1.0);
	CLEARCOAT_ROUGHNESS = clamp(0.02 + 0.13 * mark.a * mark.a + 0.22 * chalk + 0.10 * grime, 0.0, 1.0);
#endif
	AO = mask.r;
	AO_LIGHT_AFFECT = 0.45;
	IRRADIANCE = ground_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	if (!FRONT_FACING) {
		// The back of the panel: old primer, seam sealer and grime.
		vec3 back = mix(vec3(0.085, 0.08, 0.072) * mix(0.6, 1.1, fine), rust_color * 0.5, smoothstep(0.45, 0.75, mid) * 0.6);
		// Overhead what's left of the headliner: perforated board, brown from
		// smoke and damp.
		float board = smoothstep(0.55, 0.75, n.y) * step(heights.y, local_pos.y);
		vec3 lining = vec3(0.20, 0.175, 0.14) * mix(0.62, 1.1, broad * 0.5 + mark.a * 0.5);
		lining = mix(lining, lining * vec3(0.62, 0.48, 0.34), smoothstep(0.48, 0.62, mid));
		vec2 hole = fract(flat_at * 80.0) - 0.5;
		float near_by = clamp(1.4 - fwidth(flat_at.x) * 160.0, 0.0, 1.0);
		lining *= 1.0 - 0.7 * near_by * (1.0 - smoothstep(0.10, 0.16, length(hole)));
		ALBEDO = mix(back, lining, board) * (1.0 - black * 0.9);
		ROUGHNESS = 0.95;
		SPECULAR = 0.15;
		METALLIC = 0.0;
		CLEARCOAT = 0.0;
	}
}
