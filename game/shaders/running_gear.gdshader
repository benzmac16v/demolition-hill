// SPDX-License-Identifier: GPL-3.0-or-later
// Frame, engine, suspension and steering behind the panels: one mesh, one
// draw call. UV.x is the axle a part belongs to (0 none, 1 front, 2 rear)
// and UV2 how far it follows that axle's left and right wheel up and down,
// so arms swing and springs squash. UV.y = 1 turns with the front wheels.
// Vertex colour alpha is how bare and shiny the metal is.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

#include "res://shaders/include/caked_snow.gdshaderinc"
#include "res://shaders/include/ground_light.gdshaderinc"

uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform sampler2D rust_albedo : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_orh : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
instance uniform vec4 travel = vec4(0.0);  // each wheel above rest, metres
// 0-1, see Car.coat().
instance uniform float snow = 0.0;
instance uniform float steer = 0.0;        // front wheels, radians
instance uniform vec2 hub = vec2(0.8, -1.5); // front wheels' |x| and z

varying vec3 local_pos;
varying vec3 local_normal;

void vertex() {
	local_pos = VERTEX;
	local_normal = NORMAL;
	if (UV.x > 0.5) {
		VERTEX.y += dot(UV2, UV.x < 1.5 ? travel.xy : travel.zw);
	}
	if (UV.y > 0.5) {
		vec2 pivot = vec2(sign(VERTEX.x) * hub.x, hub.y);
		mat2 turn = mat2(vec2(cos(steer), -sin(steer)), vec2(sin(steer), cos(steer)));
		VERTEX.xz = pivot + turn * (VERTEX.xz - pivot);
		NORMAL.xz = turn * NORMAL.xz;
	}
}

void fragment() {
	float grime = texture(macro_noise, local_pos.xz * 1.3 + local_pos.y).r * 0.6 + texture(macro_noise, local_pos.zy * 5.0 + local_pos.x).r * 0.4;
	float oily = smoothstep(0.45, 0.7, grime);
	// Rust photographed on plate, thickest on bare unpainted steel.
	vec3 n = abs(local_normal);
	vec2 uv = (n.x > n.y && n.x > n.z ? local_pos.zy : (n.y > n.z ? local_pos.xz : local_pos.xy)) * 1.8;
	vec3 rusty = texture(rust_albedo, uv).rgb;
	vec4 orh = texture(rust_orh, uv);
	float patches = texture(macro_noise, uv * 0.35 + 0.3).r * 0.7 + orh.b * 0.3;
	float rust = smoothstep(0.4, 0.8, patches) * mix(0.6, 0.25, COLOR.a);
	vec3 base = mix(COLOR.rgb * mix(0.75, 1.0, orh.b), rusty * 0.7, rust);
	ALBEDO = base * mix(1.15, 0.35, oily * mix(0.6, 1.0, grime));
	METALLIC = COLOR.a * 0.8 * (1.0 - oily) * (1.0 - rust);
	ROUGHNESS = mix(mix(0.8, 0.32, COLOR.a), orh.g, rust) - oily * 0.15;
	AO = mix(1.0, orh.r, rust);
	IRRADIANCE = ground_light((INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz, (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	SPECULAR = 0.4;
	if (snow > 0.0) {
		// It sticks to whatever hangs in the wheel wells; the engine is hot.
		float thick = caked_snow(snow, mix(1.0 - smoothstep(-0.5, 0.0, local_pos.y), 1.0, step(0.5, UV.x)), grime);
		float snowed = smoothstep(0.42, 0.5, thick);
		ALBEDO = mix(ALBEDO, snow_color(thick), snowed);
		ROUGHNESS = mix(ROUGHNESS, 0.9, snowed);
		METALLIC *= 1.0 - snowed;
	}
}
