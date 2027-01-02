// SPDX-License-Identifier: GPL-3.0-or-later
// Everything under a photoreal car's hood, in one mesh (EngineBay;
// scripts/photoreal/build-engines.py): what each corner carries is described in
// scripts/photoreal/engine_kit.py. Old paint, castings, rubber and rust come from
// one sheet of eight small squares and the rust scan the bodywork has.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2DArray stuff_map : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D macro_noise : filter_linear_mipmap, repeat_enable;
// How far the nose is pushed in on the left, in the middle and on the right,
// metres, and 0 to 1 how wrecked everything is.
instance uniform vec4 crushed = vec4(0.0);
// How far the engine has gone: to the right, up, back, and nose up (radians).
instance uniform vec4 shoved = vec4(0.0);
// The fan's hub, and how far it has turned.
instance uniform vec4 fan = vec4(0.0);
instance uniform vec3 paint : source_color = vec3(0.4);
instance uniform vec3 block_paint : source_color = vec3(0.3, 0.08, 0.02);
instance uniform vec3 cover_paint : source_color = vec3(0.3, 0.08, 0.02);
// Where its dirt is, how rusty, how oily and how dusty, 0 to 1.
instance uniform vec4 life = vec4(0.0, 0.5, 0.5, 0.5);

const float SQUARE = 8.0;  // of the sheet to a metre
const float HANGS = 0.22;  // metres, at the most
const float HALF_WIDE = 0.7;

// By material (engine_kit.py): the square, how bare the metal is, how rough, how
// fast it rusts; then how strongly the square shows, how oil and dust take to it.
const vec4 STUFF[16] = {
	vec4(0.0, 0.0, 0.45, 0.45), vec4(2.0, 0.0, 0.32, 0.40), vec4(0.0, 0.25, 0.80, 0.95), vec4(1.0, 0.75, 0.50, 0.0),
	vec4(3.0, 0.90, 0.36, 0.50), vec4(2.0, 0.0, 0.42, 0.42), vec4(4.0, 0.0, 0.70, 0.0), vec4(6.0, 0.0, 0.50, 0.0),
	vec4(5.0, 0.35, 0.55, 0.10), vec4(7.0, 0.0, 0.50, 0.0), vec4(3.0, 0.70, 0.40, 0.18), vec4(3.0, 0.65, 0.48, 0.62),
	vec4(2.0, 0.0, 0.40, 0.20), vec4(2.0, 0.0, 0.40, 0.45), vec4(6.0, 0.0, 0.35, 0.0), vec4(2.0, 0.95, 0.14, 0.34)};
const vec3 WEAR[16] = {
	vec3(1.0, 1.0, 0.8), vec3(0.8, 0.5, 1.0), vec3(1.0, 0.4, 0.5), vec3(1.0, 0.8, 0.8),
	vec3(0.8, 0.7, 0.5), vec3(0.9, 0.6, 1.0), vec3(1.0, 0.3, 0.9), vec3(1.0, 0.3, 1.0),
	vec3(1.0, 0.4, 0.9), vec3(1.0, 0.3, 0.9), vec3(0.8, 0.5, 0.6), vec3(0.8, 0.1, 0.3),
	vec3(0.9, 0.4, 0.8), vec3(0.35, 0.35, 0.7), vec3(0.6, 0.2, 0.8), vec3(0.7, 0.3, 0.9)};
const int ENGINE_PAINT = 0;
const int COVER_PAINT = 1;
const int CORE = 8;
const int EXHAUST = 11;
const int BODY = 13;
const int CLEAR = 14;

varying flat int kind;
varying vec3 at;       // in the car, before any crash
varying vec3 faces;

void vertex() {
	kind = int(UV2.x);
	float with_nose = clamp((fract(UV2.x) - 0.05) / 0.9, 0.0, 1.0);
	float with_engine = clamp((fract(UV2.y) - 0.05) / 0.9, 0.0, 1.0);
	float hang = floor(UV2.y);
	at = VERTEX;
	faces = NORMAL;
	if (hang > 30.5) {
		vec2 turn = vec2(cos(fan.w), sin(fan.w));
		mat2 turned = mat2(turn, vec2(-turn.y, turn.x));
		VERTEX.xy = fan.xy + turned * (VERTEX.xy - fan.xy);
		NORMAL.xy = turned * NORMAL.xy;
		TANGENT.xy = turned * TANGENT.xy;
		hang = 0.0;
	}
	// The nose comes in, and what it pushes rides up a little.
	float side = clamp(VERTEX.x / HALF_WIDE, -1.0, 1.0);
	float push = side < 0.0 ? mix(crushed.y, crushed.x, -side) : mix(crushed.y, crushed.z, side);
	VERTEX.z += push * with_nose;
	VERTEX.y += push * with_nose * 0.12 * smoothstep(-0.3, 0.2, at.y);
	VERTEX.y += shoved.w * (-0.9 - at.z) * with_engine;
	VERTEX.xyz += shoved.xyz * with_engine;
	VERTEX.y -= hang / 30.0 * HANGS * crushed.w;
}

void fragment() {
	vec4 look = STUFF[kind];
	vec3 wear = WEAR[kind];
	vec2 uv = UV * SQUARE;
	vec4 map = texture(stuff_map, vec3(uv, look.x));
	// Dirt and rust lie where they lie in the car, whatever the part.
	vec3 n = abs(faces);
	vec2 flat_ = n.x > n.y && n.x > n.z ? at.zy : (n.y > n.z ? at.xz : at.xy);
	vec2 spot = flat_ * 1.7 + at.yz * 0.31 + life.x;
	vec3 broad = vec3(texture(macro_noise, spot).r, texture(macro_noise, spot * 0.83 + 0.37).r, 0.0);
	broad.b = 0.5 + (broad.g - broad.r) * 0.7;
	float fine = texture(macro_noise, flat_ * 9.0 + life.x * 3.0).r;
	float grain = texture(macro_noise, flat_ * 34.0 + life.x).r;
	float shade = COLOR.a;
	float hollow = 1.0 - shade;

	vec3 color = COLOR.rgb;
	if (kind == ENGINE_PAINT) {
		color *= block_paint;
	} else if (kind == COVER_PAINT) {
		color *= cover_paint;
	} else if (kind == BODY) {
		// Never polished, so duller than the outside.
		color *= mix(paint, vec3(dot(paint, vec3(0.3, 0.5, 0.2))), 0.25) * 0.75;
	}
	float light = map.b * 2.0;
	float metal = look.y;
	float rough = look.z + (map.a - 0.5) * 0.7;
	vec2 lean = (map.rg * 2.0 - 1.0) * wear.x;
	color *= mix(1.0, light, kind == CORE ? 1.0 : 0.8);
	// Paint bakes and fades unevenly.
	color *= mix(0.72, 1.12, broad.r);

	// Pipes straw, brown and blue where they ran hottest, nearest the ports.
	if (kind == EXHAUST) {
		float heat = clamp(broad.r * 0.9 + fine * 0.25 + smoothstep(-0.25, 0.1, at.y) * 0.25, 0.0, 1.0);
		vec3 tint = mix(vec3(0.42, 0.34, 0.25), vec3(0.36, 0.22, 0.10), smoothstep(0.35, 0.55, heat));
		tint = mix(tint, vec3(0.16, 0.15, 0.25), smoothstep(0.6, 0.78, heat));
		color = tint * mix(0.7, 1.0, light * 0.5);
	}

	// Rust: from the chips, the edges and where water stood.
	vec3 rust = texture(rust_map, flat_ * 2.2 + life.x).rgb;
	float level = broad.r * 0.55 + fine * 0.30 + (0.5 - map.b) * 0.5 + hollow * 0.10;
	float eaten = 1.03 - look.w * mix(0.45, 0.80, life.y);
	float rusty = look.w > 0.0 ? smoothstep(eaten - 0.10, eaten + 0.03, level + 0.12) : 0.0;
	float stain = look.w > 0.0 ? smoothstep(eaten - 0.28, eaten - 0.02, level + 0.12) : 0.0;
	color = mix(color, color * vec3(0.72, 0.50, 0.34), stain * 0.55 * (1.0 - rusty));
	color = mix(color, rust * mix(0.45, 0.75, fine), rusty);
	metal *= 1.0 - rusty;
	rough = mix(rough + stain * 0.15, 0.92, rusty);

	// Oil, and what stuck in it: low down, in corners and in runs.
	float runs = texture(macro_noise, vec2((at.x + at.z) * 7.0 + life.x, at.y * 0.9)).r;
	float oily = smoothstep(0.52, 0.86, broad.g * 0.40 + runs * 0.20 + grain * 0.12 + hollow * 0.55 + smoothstep(0.12, -0.25, at.y) * 0.18 + life.z * 0.14);
	oily *= wear.y;
	color = mix(color, color * 0.22 + vec3(0.010, 0.008, 0.006), oily * 0.88);
	metal *= 1.0 - oily * 0.85;
	rough = mix(rough, mix(0.30, 0.78, fine), oily);

	// Clay dust, dried on whatever looks up.
	float up = smoothstep(0.15, 0.95, faces.y);
	float dusty = wear.z * clamp(smoothstep(0.10, 1.0, broad.b * 0.40 + fine * 0.22 + grain * 0.28 + life.w * 0.2) * (0.25 + 0.65 * up) + hollow * 0.18, 0.0, 1.0);
	dusty *= 0.75 * mix(0.5, 1.0, life.w) * (1.0 - oily * 0.5);
	color = mix(color, vec3(0.235, 0.165, 0.105) * mix(0.75, 1.1, fine), dusty);
	metal *= 1.0 - dusty;
	rough = mix(rough, 0.95, dusty);

	if (kind == CLEAR) {
		// Gone yellow, with the dregs showing through.
		color *= mix(vec3(1.0, 0.93, 0.72), vec3(0.62, 0.66, 0.60), smoothstep(0.02, -0.02, at.y - 0.06 - broad.r * 0.02));
	}
	ALBEDO = color;
	METALLIC = metal;
	ROUGHNESS = clamp(rough, 0.08, 1.0);
	SPECULAR = 0.45;
	NORMAL_MAP = vec3(lean * mix(1.0, 0.5, max(oily, dusty)) * 0.5 + 0.5, 1.0);
	AO = mix(0.12, 1.0, shade * shade);
	AO_LIGHT_AFFECT = 0.55;
}
