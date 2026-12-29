// SPDX-License-Identifier: GPL-3.0-or-later
// Trees: bark and sprays of leaves cut from one texture. The normals point
// out of the crown rather than off each spray, so it's shaded as one round
// thing. COLOR.r is how much light gets in there and .g is 1 on leaves; the
// instance colour is the foliage's.

uniform sampler2D leaves : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;

#ifdef FAR_OFF
uniform vec3 haze_color : source_color = vec3(0.5);
uniform float haze = 0.0007;
#endif

varying flat vec3 foliage;
varying vec2 lit;
varying vec3 crown;

void vertex() {
	foliage = INSTANCE_CUSTOM.rgb;
	lit = COLOR.rg;
	crown = (MODELVIEW_NORMAL_MATRIX * NORMAL).xyz;
	vec3 root = MODEL_MATRIX[3].xyz;
	float gust = textureLod(macro_noise, root.xz * 0.01 + VERTEX.xz * 0.05 + TIME * vec2(0.03, 0.02), 0.0).r - 0.5;
	VERTEX.xz += gust * COLOR.g * VERTEX.y * VERTEX.y * 0.035;
}

void fragment() {
	vec4 spray = texture(leaves, UV);
	// Smaller mipmaps average the gaps in: without this, far trees go bare.
	vec2 texels = UV * vec2(textureSize(leaves, 0));
	float level = max(0.0, 0.5 * log2(max(dot(dFdx(texels), dFdx(texels)), dot(dFdy(texels), dFdy(texels)))));
	ALPHA = lit.g > 0.5 ? spray.a * (1.0 + level * 0.22) : 1.0;
	ALPHA_SCISSOR_THRESHOLD = 0.45;
	ALBEDO = lit.g > 0.5 ? foliage * spray.rgb * 1.6 * mix(0.35, 1.0, lit.r) : vec3(0.09, 0.065, 0.045);
	ROUGHNESS = 0.8;
	SPECULAR = 0.2;
	BACKLIGHT = ALBEDO * 0.5 * lit.g;
	AO = lit.r;
	AO_LIGHT_AFFECT = 0.3;
	// As it is on both sides: it belongs to the crown, not to the spray.
	NORMAL = normalize(crown);
#ifdef FAR_OFF
	float hazy = 1.0 - exp(-haze * length(VERTEX));
	ALBEDO *= 1.0 - hazy;
	SPECULAR *= 1.0 - hazy;
	BACKLIGHT *= 1.0 - hazy;
	EMISSION = haze_color * hazy;
#endif
}
