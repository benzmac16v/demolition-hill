// SPDX-License-Identifier: GPL-3.0-or-later
// A driver of the photoreal trial's car (PhotorealDriver): photographed skin and
// cloth, moved like the ones in driver.gdshader. COLOR.r is how open a spot is
// to the light, .g how far it goes along with the wheel (0 shoulder, 1 hand; on
// a cap 1 for its front, on gear which piece it is, on hair 1 where a hat or
// longer hair covers it, on a beard how far out of the skin), .b how far along with the head.
// COLOR.a says what it is: 1 skin, 0.85 shirt, 0.7 trousers, 0.55 eye, 0.47
// gear, 0.4 hair, 0.33 beard, 0.25 belt, 0.1 cap, 0 metal.
// HAIR: what is seen through between its strands.
uniform sampler2D sheet : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D bumps : filter_linear_mipmap_anisotropic;
#ifdef HAIR
uniform sampler2D hair_sheet : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D bristles : filter_linear_mipmap_anisotropic, repeat_enable;
#endif
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
uniform float dyed = 0.0;       // how much of the shirt's colour is the person's own choice
uniform float cloth_light = 0.6;  // how light the shirt is in its picture
instance uniform vec3 wheel_pivot = vec3(0.0);
instance uniform vec3 head_pivot = vec3(0.0);
instance uniform float steer = 0.0;
instance uniform vec2 sway = vec2(0.0);
instance uniform vec3 cloth = vec3(0.3);
instance uniform vec3 hair = vec3(0.05);
instance uniform vec3 strap = vec3(0.05);
instance uniform vec3 cap_color = vec3(0.1);
instance uniform vec3 cap_front = vec3(0.5);
#ifndef HAIR
instance uniform vec4 arm_away = vec4(0.0);  // the left arm is out of the window: where its stump goes
#endif
#ifdef HAIR
instance uniform float hatted = 0.0;  // 1 hides the hair a hat covers, 2 their own under longer hair
#endif

#include "res://shaders/include/glance.gdshaderinc"

const float ARM_FROM = 0.06;  // as in build-window-arm.py
const vec3 COLUMN = vec3(0.0, 0.42, 0.9075);  // as in car_interior.gdshader

varying float code;

vec3 turn(vec3 v, float angle) {
	return v * cos(angle) + cross(COLUMN, v) * sin(angle) + COLUMN * dot(COLUMN, v) * (1.0 - cos(angle));
}

void vertex() {
	code = COLOR.a;
	float head = COLOR.b;
	if (COLOR.a > 0.6) {
		// The hands ride the rim part of the way, then shuffle.
		vec3 hand = VERTEX - wheel_pivot;
		VERTEX += (turn(hand, clamp(steer * 0.45, -0.75, 0.75)) - hand) * COLOR.g * COLOR.g;
	}
	// Eyes on where the car is going, and a look about now and then, each
	// in their own time: at a mirror, at whoever is alongside.
	float yaw = (clamp(steer * 0.16, -0.5, 0.5) + glance(TIME, dot(cloth, vec3(37.0, 11.0, 23.0)), 0.0, 0.3)) * head;
	mat2 turned = mat2(vec2(cos(yaw), -sin(yaw)), vec2(sin(yaw), cos(yaw)));
	VERTEX.xz = turned * (VERTEX.xz - head_pivot.xz) + head_pivot.xz;
	NORMAL.xz = turned * NORMAL.xz;
	// The hips are belted in; the chest gives a little and the head the most.
	// Hands stay on the wheel.
	float loose = mix(0.45 * smoothstep(0.05, 0.55, VERTEX.y - head_pivot.y + 0.706), 1.0, head);
	loose *= COLOR.a > 0.6 ? 1.0 - smoothstep(0.3, 1.0, COLOR.g) : 1.0;
#ifndef HAIR
	// WindowArm shows it instead.
	bool away = arm_away.w > 0.5 && COLOR.a > 0.6 && COLOR.g > ARM_FROM && VERTEX.x < 0.0;
#endif
	VERTEX += vec3(sway.x, -abs(sway.x) * 0.25, sway.y) * loose;
#ifndef HAIR
	VERTEX = away ? arm_away.xyz : VERTEX;
#endif
}

void fragment() {
	vec4 picture = texture(sheet, UV);
	vec3 bump = vec3(0.0, 0.0, 1.0);
#ifdef HAIR
	float strand;
	if (code < 0.365) {
		// A beard: layers over the skin, each showing the hairs taller than it.
		picture = texture(bristles, UV);
		strand = (picture.a - COLOR.g) * 4.5 + 0.5;
		picture.rgb = vec3(0.012 + 0.055 * picture.r * picture.r);
	} else {
		if (UV.x > 1.0) {
			picture = texture(hair_sheet, UV - vec2(1.0, 0.0));
			if (COLOR.g > 0.5 && hatted > 0.5 && hatted < 1.5) {
				discard;
			}
		} else if (COLOR.g > 0.5 && hatted > 1.5) {
			discard;
		}
		strand = (picture.a - 0.16) * 2.6;
	}
	// Dithered over the width of a hair's edge, which temporal anti-aliasing
	// turns into something soft; solid inside, so it isn't grainy without it.
	ALPHA = clamp(strand, 0.0, 1.0);
	ALPHA_HASH_SCALE = 1.0;
#else
	bump = texture(bumps, UV).xyz * 2.0 - 1.0;
#endif
	bump.z = sqrt(max(1.0 - dot(bump.xy, bump.xy), 0.0));
	vec3 color = picture.rgb;
	float light = dot(color, vec3(0.3, 0.59, 0.11));
	float depth = 1.0;
	ROUGHNESS = 0.9;
	SPECULAR = 0.3;
	AO = COLOR.r;
	AO_LIGHT_AFFECT = 0.35;
	if (code > 0.92) {
		// Skin: light gets into it and comes out red, and it's greasy on a hot
		// night in a car, nose and brow most.
		float shine = texture(macro_noise, UV * 23.0).r;
		ROUGHNESS = mix(0.42, 0.62, shine);
		SPECULAR = 0.42;
		SSS_STRENGTH = 0.22;
		color = mix(color, color * vec3(1.08, 0.9, 0.84), 0.6);
		// Muck off the wheel and the car.
		float muck = smoothstep(0.5, 0.75, texture(macro_noise, UV * 7.0).r) * 0.35;
		color = mix(color, color * vec3(0.5, 0.42, 0.35), muck * (0.25 + 0.75 * step(0.8, COLOR.g)));
	} else if (code > 0.78) {
		color = mix(color, cloth * light / cloth_light, dyed);
		float dust = smoothstep(0.45, 0.8, texture(macro_noise, UV * 9.0).r);
		color = mix(color, vec3(0.2, 0.145, 0.095) * (0.4 + light), dust * 0.3);
		depth = 1.2;
	} else if (code > 0.62) {
		float dust = smoothstep(0.4, 0.8, texture(macro_noise, UV * 9.0).r);
		color = mix(color * 0.8, vec3(0.2, 0.145, 0.095) * (0.4 + light), dust * 0.35);
		depth = 1.2;
	} else if (code > 0.51) {
		ROUGHNESS = 0.06;
		SPECULAR = 0.5;
		color *= 0.72;  // in the shade of the lids
	} else if (code > 0.435) {
		// Gear: what of it this is stands in green.
		float worn = texture(macro_noise, UV * 3.0 + head_pivot.xy * 5.0).r;
		float what = COLOR.g;
		if (what < 0.08) {          // a hard hat's shell
			color = cap_color * mix(0.7, 1.1, worn);
			ROUGHNESS = mix(0.28, 0.55, worn);
			SPECULAR = 0.5;
		} else if (what < 0.22) {   // a beer can
			color = cap_front;
			METALLIC = 0.45;
			ROUGHNESS = 0.3;
		} else if (what < 0.38) {   // its cradle
			color = vec3(0.02);
			ROUGHNESS = 0.6;
		} else if (what < 0.52) {   // dark glass
			color = vec3(0.010, 0.011, 0.010);
			ROUGHNESS = 0.06;
			SPECULAR = 0.8;
		} else if (what < 0.68) {   // a straw
			color = vec3(0.50, 0.075, 0.055);
			ROUGHNESS = 0.35;
			SPECULAR = 0.5;
		} else if (what < 0.76) {   // cigarette paper,
			color = vec3(0.62, 0.60, 0.55);
		} else if (what < 0.79) {   // its filter,
			color = vec3(0.42, 0.22, 0.08);
		} else if (what < 0.85) {   // and the lit end
			color = vec3(0.10, 0.09, 0.085);
			EMISSION = vec3(1.0, 0.20, 0.03) * (0.5 + 0.25 * sin(TIME * 0.7 + head_pivot.z * 9.0));
		} else {
			color = vec3(0.62, 0.50, 0.26);
			METALLIC = 1.0;
			ROUGHNESS = 0.3;
		}
	} else if (code > 0.29) {
		ROUGHNESS = 0.52;
		SPECULAR = 0.35;
		// The picture's strands in the person's own colour, never quite black.
		color = mix(color, hair * clamp(light / 0.035, 0.3, 2.5), code < 0.365 ? 1.0 : 0.7) + 0.004;
	} else if (code > 0.17) {
		float worn = texture(macro_noise, UV * 11.0).r;
		color = mix(strap, vec3(0.16, 0.12, 0.085), worn * 0.45) * light * 1.3;
		ROUGHNESS = 0.7;
	} else if (code > 0.05) {
		color = mix(cap_color, cap_front * 0.6, step(0.5, COLOR.g)) * light * 1.3;
		float sweat = texture(macro_noise, UV * 6.0).r;
		color *= mix(0.6, 1.1, sweat);
		ROUGHNESS = 0.95;
	} else {
		color = vec3(0.55) * light * 1.6;
		METALLIC = 1.0;
		ROUGHNESS = 0.38;
	}
	// The sheet's own axes, for its bumps.
	vec3 dx = dFdx(VERTEX);
	vec3 dy = dFdy(VERTEX);
	vec2 ux = dFdx(UV);
	vec2 uy = dFdy(UV);
	vec3 n = normalize(NORMAL);
	vec3 across = cross(dy, n) * ux.x + cross(n, dx) * uy.x;
	vec3 down = cross(dy, n) * ux.y + cross(n, dx) * uy.y;
	float size = inversesqrt(max(max(dot(across, across), dot(down, down)), 1e-20));
	NORMAL = normalize(n * bump.z + (across * bump.x - down * bump.y) * size * depth);
	ALBEDO = color;
}
