// SPDX-License-Identifier: GPL-3.0-or-later
// A scanned tree as pictures from sixteen sides on a card that turns to the
// camera (or to the sun, for its shadow). The pictures hold colour and the way
// each leaf faces, not light, so it's lit like anything else. They're made by
// scripts/bake-tree-views.py. The instance colour tints it.

// One layer for each kind of tree.
uniform sampler2DArray look : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2DArray shape : filter_linear_mipmap, repeat_disable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
// How wide and high a kind's pictures are, in heights of the tree.
uniform float spans[10];
// Brings trees scanned in different light to one summer.
uniform vec3 tints[10];
// 1 in December. Conifers catch far more of it than bare twigs do.
uniform float snow = 0.0;
// The first kind that has needles, of those with snow on them.
uniform float needles_from = 100.0;

#ifdef FAR_OFF
#include "res://shaders/include/distance.gdshaderinc"
uniform vec3 haze_color : source_color = vec3(0.5);
uniform float haze = 0.0007;
#endif
#ifdef ULTRA
#include "res://shaders/include/aerial.gdshaderinc"
#endif

#include "res://shaders/include/spill.gdshaderinc"
#include "res://shaders/include/tree_near.gdshaderinc"

const float VIEWS = 16.0;
const float COLUMNS = 4.0;

varying flat vec3 leaf_tint;
varying flat float kind;
varying flat vec3 place;
varying flat float here; // less than 1 while its mesh is there instead (tree_near.gdshader)
varying flat vec3 across; // the card's own right
varying flat float mirrored; // -1 for every other tree
varying flat float shade; // clouds over the hills
varying flat vec2 spin; // cosine and sine of how it's planted
varying flat float side; // which picture, and how far toward the next

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	vec2 size = vec2(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz));
	spin = normalize(vec2(MODEL_MATRIX[0].x, -MODEL_MATRIX[0].z));
	place = root;
	leaf_tint = INSTANCE_CUSTOM.rgb;
	// Seen in a mirror it's another tree.
	int which = int(INSTANCE_CUSTOM.a + 0.5); // twice the kind, and one more for a mirrored tree
	here = 1.0;
	if (which >= 100) { // a mesh of it stands in the same place
		which -= 100;
		here = near_tree_gone(root, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	}
	mirrored = which % 2 == 1 ? -1.0 : 1.0;
	kind = float(which / 2);
	float span = spans[which / 2];
	shade = 1.0;
#ifdef FAR_OFF
	shade = cloud_shade(macro_noise, root.xz);
#endif
	// Shadows are drawn from the light, which has a direction and no place.
	vec3 toward = PROJECTION_MATRIX[3][3] > 0.5 ? INV_VIEW_MATRIX[2].xyz : CAMERA_POSITION_WORLD - root;
	vec2 facing = normalize(toward.xz + vec2(1e-4, 0.0));
	vec2 own = vec2(spin.x * facing.x - spin.y * facing.y, spin.y * facing.x + spin.x * facing.y);
	side = fract(atan(own.x, own.y) / TAU) * VIEWS;
	vec3 right = vec3(facing.y, 0.0, -facing.x);
	across = right;
	float up = VERTEX.y * span * size.y;
	float gust = textureLod(macro_noise, root.xz * 0.01 + TIME * vec2(0.03, 0.02), 0.0).r - 0.5;
	vec3 at = root + right * (VERTEX.x * span * size.x + gust * VERTEX.y * VERTEX.y * 0.5) + vec3(0.0, up, 0.0);
	VERTEX = here <= 0.0 ? vec3(0.0) : (inverse(MODEL_MATRIX) * vec4(at, 1.0)).xyz;
	NORMAL = vec3(0.0, 1.0, 0.0);
}

// `rim`: how near its edge the picture next to it starts to blend in.
vec2 picture(vec2 uv, float number, float rim) {
	number = mod(number, VIEWS);
	return (clamp(uv, rim, 1.0 - rim) + vec2(mod(number, COLUMNS), floor(number / COLUMNS))) / COLUMNS;
}

void fragment() {
	if (near_tree_dots(FRAGCOORD.xy) >= here) {
		discard;
	}
	float from = floor(side);
	float next = smoothstep(0.35, 0.65, side - from);
	vec2 uv = vec2(mirrored < 0.0 ? 1.0 - UV.x : UV.x, UV.y);
	vec2 dx = dFdx(uv) / COLUMNS;
	vec2 dy = dFdy(uv) / COLUMNS;
	vec2 texels = vec2(textureSize(look, 0).xy);
	float level = clamp(0.5 * log2(max(dot(dx * texels, dx * texels), dot(dy * texels, dy * texels))), 0.0, 7.0);
	float rim = min(exp2(ceil(level)) * COLUMNS / texels.x, 0.25);
	bool needles = kind > needles_from - 0.5;
	bool bare = snow > 0.0 && !needles;
	if (bare) {
		// Bare twigs melt into a solid crown in the mipmaps that would suit them:
		// these are finer, for the anti-aliasing to deal with.
		dx *= 0.5;
		dy *= 0.5;
	} else {
		// And leaves to a wash of green.
		dx *= 0.62;
		dy *= 0.62;
	}
	vec2 at = picture(uv, next < 0.5 ? from : from + 1.0, rim);
	vec4 seen = textureGrad(look, vec3(at, kind), dx, dy);
	if (next > 0.01 && next < 0.99) {
		// Between two pictures: fade the one into the other.
		vec4 other = textureGrad(look, vec3(picture(uv, next < 0.5 ? from + 1.0 : from, rim), kind), dx, dy);
		float share = next < 0.5 ? next : 1.0 - next;
		seen = vec4(mix(seen.rgb, other.rgb, share), mix(seen.a, other.a, share));
	}
	// The far mipmaps average in the gaps between the leaves.
	ALPHA = clamp(seen.a * (1.0 + (bare ? max(level - 1.0, 0.0) * 0.12 : level * 0.16)), 0.0, 1.0);
	// Most of a card is air, which needs nothing more worked out.
	if (ALPHA < 0.05) {
		discard;
	}
	vec3 faces = textureGrad(shape, vec3(at, kind), dx, dy).rgb;
	ALPHA_SCISSOR_THRESHOLD = 0.4;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = at * texels;

	vec2 octa = faces.rg * 2.0 - 1.0;
	vec3 n = vec3(octa.x, 1.0 - abs(octa.x) - abs(octa.y), octa.y);
	if (n.y < 0.0) {
		n.xz = (1.0 - abs(n.zx)) * vec2(n.x >= 0.0 ? 1.0 : -1.0, n.z >= 0.0 ? 1.0 : -1.0);
	}
	n.xz = vec2(spin.x * n.x + spin.y * n.z, -spin.y * n.x + spin.x * n.z);
	if (mirrored < 0.0) {
		n -= 2.0 * dot(n, across) * across;
	}
	n = normalize(n);
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	float green = smoothstep(0.0, 0.03, seen.g - seen.r * 0.95);
	// Deep in the crown hardly any light gets through.
	float light = mix(0.16, 1.0, faces.b * faces.b * (3.0 - 2.0 * faces.b));
	// The pictures leave out the light leaves pass on to one another.
	ALBEDO = 0.95 * seen.rgb * tints[int(kind + 0.5)] * mix(vec3(1.0), leaf_tint, green) * mix(0.5, 1.06, light);
	ROUGHNESS = 0.75;
	SPECULAR = 0.25;
	BACKLIGHT = ALBEDO * vec3(1.15, 1.35, 0.6) * green * light;
	if (snow > 0.0) {
		float lumps = texture(macro_noise, uv * vec2(1.7, 2.3) + place.xz * 0.13).r;
		float lies = snow_on(snow, n.y, lumps, faces.b, needles);
		ALBEDO = mix(ALBEDO, TREE_SNOW * mix(0.65, 1.0, light), lies);
		BACKLIGHT *= 1.0 - lies;
	}
	AO = light;
	ALBEDO *= shade;
	BACKLIGHT *= shade;
	AO_LIGHT_AFFECT = 0.75;
	// A crown is deep: light bounces on from leaf to leaf inside it.
	EMISSION = spilled(ALBEDO, n, place, 1.0) * 2.8 * light;
#ifdef FAR_OFF
#ifdef ULTRA
	vec4 between = aerial(place, CAMERA_POSITION_WORLD, 1.0 - exp(-haze * length(VERTEX)), haze_color);
	float hazy = between.a;
	vec3 air_colour = between.rgb;
#else
	float hazy = 1.0 - exp(-haze * length(VERTEX));
	vec3 air_colour = haze_color;
#endif
	ALBEDO *= 1.0 - hazy;
	SPECULAR *= 1.0 - hazy;
	BACKLIGHT *= 1.0 - hazy;
	EMISSION = EMISSION * (1.0 - hazy) + air_colour * hazy;
#endif
}
