// SPDX-License-Identifier: GPL-3.0-or-later
// A burst of wet mud or dry snow in the air: one of the four on the sheet, each drop with
// its own roundness and shine (scripts/photoreal/build-dust.py).
shader_type spatial;
render_mode cull_disabled, depth_draw_never;

// Relief in red and green, a shade in blue, cover in alpha.
uniform sampler2D sheet : filter_linear_mipmap, repeat_disable;
uniform float roughness = 0.45;

varying flat vec3 to_right;
varying flat vec3 to_up;
varying flat vec2 cell;
varying float ahead;

void vertex() {
	float turn = INSTANCE_CUSTOM.x;
	float size = length(MODEL_MATRIX[0].xyz);
	to_right = vec3(cos(turn), sin(turn), 0.0);
	to_up = vec3(-sin(turn), cos(turn), 0.0);
	vec3 middle = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	MODELVIEW_MATRIX = mat4(vec4(to_right * size, 0.0), vec4(to_up * size, 0.0), vec4(0.0, 0.0, size, 0.0), vec4(middle, 1.0));
	ahead = -middle.z;
	float pick = float(INSTANCE_ID % 4);
	cell = vec2(mod(pick, 2.0), floor(pick * 0.5));
}

void fragment() {
	vec4 drop = texture(sheet, (cell + UV) * 0.5);
	vec2 lean = drop.rg * 2.0 - 1.0;
	NORMAL = normalize(to_right * lean.x + to_up * lean.y + vec3(0.0, 0.0, sqrt(max(1.0 - dot(lean, lean), 0.05))));
	ALBEDO = COLOR.rgb * mix(0.6, 1.5, drop.b);
	ROUGHNESS = roughness;
	SPECULAR = 0.4;
	ALPHA = drop.a * COLOR.a * smoothstep(1.0, 2.5, ahead);
}
