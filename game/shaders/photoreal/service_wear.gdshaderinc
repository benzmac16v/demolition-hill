// SPDX-License-Identifier: GPL-3.0-or-later
// What years on a dirt track do to a truck: chips and rust from the edges in,
// scratches, sun-bleached flats, scuffed bumpers, and mud caked up from the
// sills. The maps are the derby cars' own (scripts/photoreal/wear_maps.py).
uniform sampler2D flakes : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D marks : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rust_normal : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_map : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D mud_normal : filter_linear_mipmap_anisotropic, repeat_enable;

struct Worn {
	vec3 albedo;
	float rough;
	float metal;
	float coat;
	vec3 lean;
};

// Everything here is in the truck's own axes. `edge`: near a corner; `low`: how
// much dirt gets there, as modelled.
void wear_out(inout Worn w, int stuff, vec3 p, vec3 n, float edge, float low, float who) {
	if (stuff == 9 || stuff == 11 || stuff == 13 || stuff == 14) {
		return;  // inside, and what's black anyway
	}
	vec3 a = abs(n);
	int axis = a.x > a.y && a.x > a.z ? 0 : (a.y > a.z ? 1 : 2);
	vec2 at = (axis == 0 ? p.zy : (axis == 1 ? p.xz : p.xy)) + vec2(who * 7.0 + (axis == 0 && p.x > 0.0 ? 0.83 : 0.0), who * 3.0);
	// The jump from side to top would count as a great distance.
	vec2 dx = axis == 0 ? dFdx(p.zy) : (axis == 1 ? dFdx(p.xz) : dFdx(p.xy));
	vec2 dy = axis == 0 ? dFdy(p.zy) : (axis == 1 ? dFdy(p.xz) : dFdy(p.xy));
	vec3 u = axis == 0 ? vec3(0.0, 0.0, 1.0) : vec3(1.0, 0.0, 0.0);
	vec3 v = axis == 1 ? vec3(0.0, 0.0, 1.0) : vec3(0.0, 1.0, 0.0);
	float broad = textureLod(macro_noise, at * 0.23, 0.0).r;
	float mid = textureGrad(macro_noise, at * 0.9 + 0.37, dx * 0.9, dy * 0.9).r;
	float fine = textureGrad(macro_noise, at * 3.7, dx * 3.7, dy * 3.7).r;
	vec4 mark = textureGrad(marks, at * 0.52, dx * 0.52, dy * 0.52);
	vec4 flake = textureGrad(flakes, at * 0.64, dx * 0.64, dy * 0.64);
	float flat_top = smoothstep(0.45, 0.95, n.y);
	float upright = 1.0 - smoothstep(0.45, 0.8, a.y);
	bool painted = stuff == 0 || stuff == 15 || stuff == 8;
	if (painted) {
		// The sun has bleached what faces it, in clouds, and each panel's dull.
		float chalk = clamp(flat_top * 0.75 + smoothstep(0.35, 0.7, broad * 0.6 + mid * 0.4) * 0.45 + (mark.a - 0.5) * 0.4, 0.0, 1.0);
		float grey = dot(w.albedo, vec3(0.3, 0.59, 0.11));
		w.albedo = mix(w.albedo, mix(vec3(grey) * vec3(1.1, 0.98, 0.86), w.albedo, 0.7) * 0.95 + 0.012, chalk);
		w.albedo *= mix(0.76, 1.08, broad * 0.6 + mid * 0.4);
		// Grime in the runs rain makes of it.
		float run = textureGrad(macro_noise, vec2(at.x * 2.9, at.y * 0.22), dx * vec2(2.9, 0.22), dy * vec2(2.9, 0.22)).r;
		w.albedo *= mix(vec3(1.0), vec3(0.7, 0.64, 0.56), smoothstep(0.5, 0.8, run * 0.45 + mid * 0.35 + broad * 0.25) * upright * 0.6);
		w.rough = mix(0.34, 0.72, chalk);
		w.coat *= 0.6 * (1.0 - chalk);
		w.metal = 0.0;
		// Scratches down to the primer, along the sides.
		float scratch = smoothstep(0.35, 0.75, mark.g) * smoothstep(0.4, 0.62, mid + edge * 0.2);
		w.albedo = mix(w.albedo, vec3(0.3, 0.29, 0.27), scratch * 0.55);
		// Chips and rot: from the edges, the sills and the gutters.
		float rot = flake.b * 0.62 + (broad - 0.5) * 0.6 + (mid - 0.5) * 0.3 + edge * 0.16 + low * 0.17 + (fine - 0.5) * 0.16 - 0.015;
		float soft = max(fwidth(rot), 0.006);
		float primer = smoothstep(0.5 - soft, 0.515 + soft, rot);
		float rust = smoothstep(0.575 - soft, 0.6 + soft, rot + (flake.a - 0.5) * 0.1);
		vec3 scan = textureGrad(rust_map, at * 1.1, dx * 1.1, dy * 1.1).rgb;
		w.albedo = mix(w.albedo, vec3(0.22, 0.13, 0.075) * mix(0.7, 1.2, fine), smoothstep(0.43, 0.52, rot) * 0.22);
		w.albedo = mix(w.albedo, vec3(0.19, 0.185, 0.18) * mix(0.8, 1.15, mark.a), primer * 0.85);
		w.albedo = mix(w.albedo, scan * 0.8, rust);
		w.rough = mix(w.rough, 0.9, max(primer, rust));
		w.coat *= 1.0 - max(primer, rust);
		vec2 bump = textureGrad(rust_normal, at * 1.1, dx * 1.1, dy * 1.1).rg * 2.0 - 1.0;
		w.lean += (u * bump.x + v * bump.y) * rust * 0.6;
	} else if (stuff == 3 || stuff == 4) {
		// Chrome gone cloudy, peppered with rust, scraped bright here and there.
		float pits = smoothstep(0.5, 0.62, flake.b * 0.6 + (mid - 0.5) * 0.5 + edge * 0.12 + low * 0.2);
		w.albedo = mix(w.albedo * mix(0.55, 0.95, mark.a), textureGrad(rust_map, at * 1.7, dx * 1.7, dy * 1.7).rgb * 0.7, pits);
		w.rough = mix(max(w.rough, 0.24 + 0.3 * mid), 0.9, pits);
		w.metal *= 1.0 - pits;
	} else if (stuff == 1) {
		// Bars and plastic: paint and concrete rubbed off on them.
		float scuff = smoothstep(0.3, 0.7, mark.g + edge * 0.25) * smoothstep(0.35, 0.6, mid);
		w.albedo = mix(w.albedo + 0.012, vec3(0.2, 0.19, 0.175), scuff * 0.6);
		w.albedo = mix(w.albedo, vec3(0.16, 0.075, 0.035), smoothstep(0.56, 0.66, flake.b * 0.6 + (broad - 0.5) * 0.5 + edge * 0.2) * 0.8);
		w.rough = mix(w.rough, 0.8, scuff);
	}
	// Mud: a dry film thickening downward, drawn into streaks, and clods where
	// the wheels throw them.
	vec4 clod = textureGrad(mud_map, at * 1.45, dx * 1.45, dy * 1.45);
	vec3 clay = mix(0.6, 1.25, smoothstep(0.02, 0.32, dot(clod.rgb, vec3(0.3, 0.6, 0.1)))) * vec3(0.262, 0.162, 0.1);
	float streaks = textureGrad(macro_noise, vec2(at.x * 5.3, at.y * 0.35), dx * vec2(5.3, 0.35), dy * vec2(5.3, 0.35)).r;
	float film = (low * 0.55 + flat_top * 0.3 + 0.12) * mix(0.4, 1.5, smoothstep(0.34, 0.66, streaks * 0.6 + mid * 0.4));
	float cake = smoothstep(0.0, 0.16, low * 1.55 + (broad + mid - 1.0) * 0.6 + (clod.a - 0.5) * 0.8 - 0.98);
	float spat = smoothstep(0.69, 0.73, textureGrad(macro_noise, at * 8.3, dx * 8.3, dy * 8.3).r * 0.7 + fine * 0.3 + low * 0.1) * smoothstep(0.1, 0.5, low);
	cake = max(cake, spat);
	float dirt = clamp(max(film, cake), 0.0, 0.96);
	w.albedo = mix(w.albedo, clay * mix(1.1, 0.72, cake) * mix(1.0, 0.6, dh_wet * cake), dirt);
	w.rough = mix(w.rough, 0.95, dirt);
	w.coat *= 1.0 - dirt;
	w.metal *= 1.0 - dirt;
	vec2 lump = textureGrad(mud_normal, at * 1.45, dx * 1.45, dy * 1.45).rg * 2.0 - 1.0;
	w.lean += (u * lump.x + v * lump.y) * cake * 0.7;
}
