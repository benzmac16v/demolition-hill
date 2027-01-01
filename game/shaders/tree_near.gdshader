// SPDX-License-Identifier: GPL-3.0-or-later
// The scanned trees nearest the track, as meshes: a trunk and limbs, and cards
// with pictures of clumps of the scan's own leaves (scripts/build-near-trees.py).
// Further from the camera than NEAR_TO it dissolves, dot by dot, into the
// pictures of the same tree that stand in the same place (tree_views.gdshaderinc).
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx, alpha_to_coverage;

#include "res://shaders/include/spill.gdshaderinc"
#include "res://shaders/include/tree_near.gdshaderinc"

// One layer for each tree of PhotoTrees.NEAR; the bark has two, trunk and branches.
uniform sampler2DArray look : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2DArray shape : filter_linear_mipmap, repeat_disable;
uniform sampler2DArray bark : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform float layer = 0.0;
uniform vec3 tint = vec3(1.0);
// 1 in December. Conifers catch far more of it than bare twigs do.
uniform float snow = 0.0;
uniform bool needles = false;
// There are no pictures to take over from this one far off.
uniform bool alone = false;

varying flat vec3 leaf_tint;
varying flat vec3 place;
varying flat float gone; // 0 near the camera, 1 where the pictures take over
varying float open; // how much light gets there

void vertex() {
	place = MODEL_MATRIX[3].xyz;
	leaf_tint = INSTANCE_CUSTOM.rgb;
	gone = alone ? 0.0 : near_tree_gone(place, MAIN_CAM_INV_VIEW_MATRIX[3].xyz);
	open = mix(0.7, 1.0, UV2.y);
	float tall = length(MODEL_MATRIX[1].xyz);
	// The whole tree as its pictures do it, and every clump by itself.
	float gust = textureLod(macro_noise, place.xz * 0.01 + TIME * vec2(0.03, 0.02), 0.0).r - 0.5;
	vec3 at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 lean = vec3(gust * VERTEX.y * VERTEX.y * 0.5, 0.0, 0.0);
	if (UV2.x < 0.5) {
		vec2 flutter = textureLod(macro_noise, at.xz * 0.06 + at.y * 0.03 + TIME * vec2(0.11, 0.07), 0.0).rg - 0.5;
		lean += vec3(flutter.x, flutter.y * 0.6, flutter.y) * 0.035 * tall * 0.3;
	}
	VERTEX = gone >= 1.0 ? vec3(0.0) : (inverse(MODEL_MATRIX) * vec4(at + lean, 1.0)).xyz;
}

void fragment() {
	if (near_tree_dots(FRAGCOORD.xy) < gone) {
		discard;
	}
	vec3 n = normalize(NORMAL);
	if (UV2.x > 0.5) {
		vec3 wood = texture(bark, vec3(UV, layer * 2.0 + (UV2.x > 1.5 ? 1.0 : 0.0))).rgb;
		ALBEDO = wood * 0.75 * open;
		ROUGHNESS = 0.9;
		SPECULAR = 0.2;
		AO = open;
		ALPHA = 1.0;
		ALPHA_SCISSOR_THRESHOLD = 0.4;
	} else {
		vec4 seen = texture(look, vec3(UV, layer));
		vec3 faces = texture(shape, vec3(UV, layer)).rgb;
		vec2 texels = vec2(textureSize(look, 0).xy);
		vec2 dx = dFdx(UV) * texels;
		vec2 dy = dFdy(UV) * texels;
		float level = clamp(0.5 * log2(max(dot(dx, dx), dot(dy, dy))), 0.0, 6.0);
		// Smaller mipmaps average in the gaps between the leaves.
		ALPHA = clamp(seen.a * (1.0 + level * 0.12), 0.0, 1.0);
		ALPHA_SCISSOR_THRESHOLD = 0.4;
		if (IN_SHADOW_PASS && near_tree_dots(FRAGCOORD.xy + 5.0) < 0.62) {
			// The clumps are pictures of many leaves with sky between them, and
			// leaves let light through: a crown only takes away part of the sun.
			discard;
		}
		ALPHA_ANTIALIASING_EDGE = 0.3;
		ALPHA_TEXTURE_COORDINATE = UV * texels;
		// The mesh's normals are the crown's, whichever side of a card is seen.
		if (!FRONT_FACING) {
			n = -n;
		}
		// The way the leaf lies on its card, unfolded, tips that a little.
		vec2 octa = faces.rg * 2.0 - 1.0;
		vec3 leaf = vec3(octa.x, -octa.y, 1.0 - abs(octa.x) - abs(octa.y));
		vec3 p = dFdx(VERTEX);
		vec3 q = dFdy(VERTEX);
		vec3 right = normalize(p * dFdy(UV.y) - q * dFdx(UV.y) + vec3(1e-6));
		vec3 up = normalize(q * dFdx(UV.x) - p * dFdy(UV.x) + vec3(1e-6));
		n = normalize(n + (right * leaf.x - up * leaf.y) * 0.6);
		float green = smoothstep(0.0, 0.03, seen.g - seen.r * 0.95);
		float light = open * mix(0.6, 1.0, faces.b);
		// As in the pictures: they leave out the light leaves pass on.
		ALBEDO = 1.05 * seen.rgb * tint * mix(vec3(1.0), leaf_tint, green) * mix(0.7, 1.0, light);
		ROUGHNESS = 0.7;
		SPECULAR = 0.12;
		BACKLIGHT = ALBEDO * vec3(0.7, 0.85, 0.35) * green * light;
		AO = light;
	}
	if (snow > 0.0) {
		vec3 up = normalize((INV_VIEW_MATRIX * vec4(n, 0.0)).xyz);
		vec3 at = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
		float lumps = texture(macro_noise, (at.xz + at.y * 0.9) * (needles ? 0.55 : 0.31)).r;
		float lies = snow_on(snow, up.y, lumps, open, needles);
		ALBEDO = mix(ALBEDO, TREE_SNOW * mix(0.65, 1.0, AO), lies);
		BACKLIGHT *= 1.0 - lies;
	}
	AO_LIGHT_AFFECT = 0.0;
	NORMAL = n;
	EMISSION = spilled(ALBEDO, normalize((INV_VIEW_MATRIX * vec4(n, 0.0)).xyz), place, 1.0) * 2.2;
}
