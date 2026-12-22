// SPDX-License-Identifier: GPL-3.0-or-later
// Shared sampling for photoscanned PBR layers (albedo, GL normal, and an
// ORH map: R = ambient occlusion, G = roughness, B = height).

struct Layer {
	vec3 albedo;
	vec3 normal;  // tangent space, 0..1 encoded like NORMAL_MAP
	float ao;
	float roughness;
	float height;
};

// 1 = full detail; 0 (Deck/Low presets) drops the anti-tiling second
// sample. Set by Settings.apply().
global uniform float dh_terrain_detail;

Layer _fetch(sampler2D albedo, sampler2D normal, sampler2D orh, vec2 uv, vec2 dx, vec2 dy) {
	vec4 o = textureGrad(orh, uv, dx, dy);
	Layer l;
	l.albedo = textureGrad(albedo, uv, dx, dy).rgb;
	l.normal = textureGrad(normal, uv, dx, dy).rgb;
	l.ao = o.r;
	l.roughness = o.g;
	l.height = o.b;
	return l;
}

// Two samples of the same layer at unrelated scales/rotations, blended by a
// low-frequency mask, so a 2-4 m tile doesn't repeat visibly across a
// 300 m oval. Pixels fully on one side of the mask fetch once; gradients
// are taken up front so mip selection survives the branch.
Layer sample_layer(sampler2D albedo, sampler2D normal, sampler2D orh, vec2 uv, float mask) {
	const mat2 ROT = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	vec2 uv2 = ROT * uv * 0.71 + vec2(0.37, 0.61);
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	vec2 dx2 = ROT * dx * 0.71;
	vec2 dy2 = ROT * dy * 0.71;
	float w = smoothstep(0.35, 0.65, mask) * step(0.5, dh_terrain_detail);
	if (w < 0.01) {
		return _fetch(albedo, normal, orh, uv, dx, dy);
	}
	if (w > 0.99) {
		return _fetch(albedo, normal, orh, uv2, dx2, dy2);
	}
	Layer a = _fetch(albedo, normal, orh, uv, dx, dy);
	Layer b = _fetch(albedo, normal, orh, uv2, dx2, dy2);
	a.albedo = mix(a.albedo, b.albedo, w);
	a.normal = mix(a.normal, b.normal, w);
	a.ao = mix(a.ao, b.ao, w);
	a.roughness = mix(a.roughness, b.roughness, w);
	a.height = mix(a.height, b.height, w);
	return a;
}


// Height-based blend: where both layers meet, the higher one shows through,
// like loose dirt filling the low spots of packed clay.
Layer blend_layers(Layer a, Layer b, float t, float sharpness) {
	float ha = a.height + (1.0 - t);
	float hb = b.height + t;
	float w = smoothstep(-sharpness, sharpness, hb - ha);
	Layer l;
	l.albedo = mix(a.albedo, b.albedo, w);
	l.normal = mix(a.normal, b.normal, w);
	l.ao = mix(a.ao, b.ao, w);
	l.roughness = mix(a.roughness, b.roughness, w);
	l.height = mix(a.height, b.height, w);
	return l;
}
