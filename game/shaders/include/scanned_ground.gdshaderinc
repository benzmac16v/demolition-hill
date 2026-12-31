// SPDX-License-Identifier: GPL-3.0-or-later
// Scanned ground for the photoreal trial: layers mixed by how high each one
// stands, never repeating the same way twice, with relief that shifts as you
// pass and shades itself. Everything is laid out in world x and z, so it
// doesn't stretch round the bends, and slopes are kept as how far the ground
// rises per metre: those of a layer, a rut and a tyre print simply add up.

// Off on the Low and Deck presets. Set by Settings.apply().
global uniform float dh_terrain_detail;

// Toward the sun or moon, and how much of the light is its (0 under cloud).
uniform vec3 sun_direction = vec3(0.0, 1.0, 0.0);
uniform float sun_share = 0.0;

struct Soil {
	vec3 albedo;
	float height;
	vec2 slope;
	float roughness;
};

// Which piece of the scan lies here: two neighbours and the mix of them.
struct Patch {
	vec4 a;  // offset, then the cosine and sine of its turn
	vec4 b;
	float mix_b;
};

vec4 _piece(float index) {
	float turn = index * 2.4;
	return vec4(fract(index * vec2(0.6180, 0.7548)), cos(turn), sin(turn));
}

// `noise` 0-1, changing over a few metres. `dist` metres from the camera a scan
// is little more than its mean colour: where two pieces meet needs no blending
// there, which would look up both.
Patch patch_of(float noise, float dist) {
	float at = noise * 9.0;
	float index = floor(at);
	Patch p;
	p.a = _piece(index);
	p.b = _piece(index + 1.0);
	float soft = mix(0.1, 0.012, smoothstep(12.0, 35.0, dist));
	p.mix_b = smoothstep(0.5 - soft, 0.5 + soft, at - index) * step(0.5, dh_terrain_detail);
	return p;
}

vec2 _turned(vec2 v, vec4 piece) {
	return vec2(piece.z * v.x - piece.w * v.y, piece.w * v.x + piece.z * v.y);
}

vec2 _back(vec2 v, vec4 piece) {
	return vec2(piece.z * v.x + piece.w * v.y, -piece.w * v.x + piece.z * v.y);
}

Soil _soil(sampler2D surface, sampler2D detail, vec2 at, float tile, vec4 piece, vec2 dx, vec2 dy) {
	vec2 uv = _turned(at, piece) / tile + piece.xy;
	vec2 du = _turned(dx, piece) / tile;
	vec2 dv = _turned(dy, piece) / tile;
	vec4 s = textureGrad(surface, uv, du, dv);
	vec3 d = textureGrad(detail, uv, du, dv).rgb;
	vec2 n = d.xy * 2.0 - 1.0;
	Soil soil;
	soil.albedo = s.rgb;
	soil.height = s.a;
	soil.slope = _back(vec2(-n.x, n.y) / sqrt(max(1.0 - dot(n, n), 0.08)), piece);
	soil.roughness = d.b;
	return soil;
}

// `at` in metres; `dx`, `dy`: how far that moves from one pixel to the next.
Soil soil_at(sampler2D surface, sampler2D detail, vec2 at, float tile, Patch p, vec2 dx, vec2 dy) {
	if (p.mix_b < 0.01) {
		return _soil(surface, detail, at, tile, p.a, dx, dy);
	}
	if (p.mix_b > 0.99) {
		return _soil(surface, detail, at, tile, p.b, dx, dy);
	}
	Soil a = _soil(surface, detail, at, tile, p.a, dx, dy);
	Soil b = _soil(surface, detail, at, tile, p.b, dx, dy);
	// The higher one covers the other, rather than both showing through.
	float w = smoothstep(0.25, 0.75, p.mix_b + (b.height - a.height) * 0.6);
	a.albedo = mix(a.albedo, b.albedo, w);
	a.height = mix(a.height, b.height, w);
	a.slope = mix(a.slope, b.slope, w);
	a.roughness = mix(a.roughness, b.roughness, w);
	return a;
}

// Only the height, from the piece that shows most.
float soil_height(sampler2D surface, vec2 at, float tile, Patch p, float lod) {
	vec4 piece = p.mix_b > 0.5 ? p.b : p.a;
	return textureLod(surface, _turned(at, piece) / tile + piece.xy, lod).a;
}

// The mipmap that suits `per_pixel` metres a pixel.
float soil_lod(float per_pixel, float tile, float size) {
	return max(log2(max(per_pixel, 1e-6) / tile * size), 0.0);
}

// Laying one soil over another: what stands higher shows. `share` 0-1.
void lay_over(inout Soil under, Soil over, float share, float sharpness) {
	float w = smoothstep(-sharpness, sharpness, over.height - under.height + (share * 2.0 - 1.0) * (1.0 + sharpness));
	under.albedo = mix(under.albedo, over.albedo, w);
	under.height = mix(under.height, over.height, w);
	under.slope = mix(under.slope, over.slope, w);
	under.roughness = mix(under.roughness, over.roughness, w);
}
