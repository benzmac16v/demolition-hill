// SPDX-License-Identifier: GPL-3.0-or-later
// Ultra's sky: lowered_sky.gdshader's photograph, with clouds of our own in
// front of it, a far range of hills behind the near ones and the fair's glow at
// night. The clouds drift; the rest is for the eye alone. Nothing here may use
// TIME or POSITION, or the cube maps that light the place and show in paint and
// puddles are made anew every frame. So what the eye sees moving comes in global
// uniforms, and the cube maps have the material's own, which are brought up to
// date now and then: setting one has them made again.
shader_type sky;

uniform sampler2D panorama : source_color, filter_linear, repeat_enable, hint_default_black;
uniform float energy = 1.0;
uniform float brightest = 65504.0;
uniform float lowered = 0.0;
uniform vec4 ground = vec4(0.0);
uniform float blot = 99.0;

// See scripts/photoreal/build-clouds.py.
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;
uniform vec3 toward_sun = vec3(0.0, 1.0, 0.0);
// A cloud's colour in the light and in its own shade, and the rim round it
// where the sun or moon is behind.
uniform vec3 lit = vec3(2.0);
uniform vec3 shaded = vec3(0.7);
uniform vec3 rim = vec3(0.0);
// How much of the sky they take up, 0-1: the heaps along the horizon, those
// overhead and the streaks above them.
uniform float band = 0.5;
uniform float overhead = 0.3;
uniform float cirrus = 0.3;
// Whether the cube maps have the clouds too.
uniform bool mirrored = true;
// How far the wind has carried the clouds since the round began: see
// PhotoSky.drift(). xy moves the heaps overhead and zw their lumps against
// them, so their shapes change.
global uniform vec4 dh_sky_heaps;
// The same for the streaks high up.
global uniform vec4 dh_sky_streaks;
// The heaps along the horizon: x how far round (turns), yz their lumps.
global uniform vec4 dh_sky_band;
// The same three as the cube maps last had them.
uniform vec4 mirror_heaps = vec4(0.0);
uniform vec4 mirror_streaks = vec4(0.0);
uniform vec4 mirror_band = vec4(0.0);
// Shafts of rain hanging from them.
uniform float rain = 0.0;
// The air low in the sky: colour and how much.
uniform vec4 mist = vec4(0.0);
// The far range: its colour and how much of it.
uniform vec4 range = vec4(0.0);
// The fair's own lamps on the haze, and a town beyond the hills.
uniform vec3 glow = vec3(0.0);
uniform vec3 town = vec3(0.0);

const float BASE = 0.07; // how high the heaps along the horizon stand, radians

// How thick a heap of the horizon band is: `at` is round (turns) and up
// (radians), `height` 0 at its flat base and 1 at the tallest it can be.
float heaped(vec2 at, float height, float cover, vec2 churn) {
	vec2 uv = vec2(at.x * 7.0, -at.y * 2.6);
	float shape = textureLod(clouds, uv * vec2(1.0, 1.4), 1.0).r;
	float lumps = textureLod(clouds, uv * vec2(3.0, 3.6) + 0.31 + churn, 1.0).r - 0.5;
	float puff = textureLod(clouds, uv * vec2(2.0, 2.8) - churn.yx, 1.5).g - 0.5;
	// Only here and there along the horizon, some far taller than others.
	float where = textureLod(clouds, vec2(at.x * 2.0, 0.37), 2.0).r;
	float edge = 1.0 - cover * 0.72 + height * height * 0.5 - (where - 0.5) * 0.5;
	return smoothstep(edge - 0.02, edge + 0.3, shape + lumps * 0.4 + puff * 0.14);
}

float sheet(vec2 flat_at, float cover, vec2 churn) {
	float shape = textureLod(clouds, flat_at, 0.5).r;
	float lumps = textureLod(clouds, flat_at * 3.0 + 0.17 + churn, 1.0).r - 0.5;
	float puff = textureLod(clouds, flat_at * 2.5 - churn.yx, 1.5).g - 0.5;
	float edge = 1.0 - cover * 0.72;
	return smoothstep(edge - 0.04, edge + 0.36, shape + lumps * 0.5 + puff * 0.16);
}

void sky() {
	float up = asin(clamp(EYEDIR.y, -1.0, 1.0));
	float turn = atan(EYEDIR.x, -EYEDIR.z) / TAU;
	float let_down = up + lowered * (1.0 - smoothstep(0.0, max(0.4, lowered * 3.0), up));
	vec2 at = vec2(fract(turn), 0.5 - let_down / PI);
	COLOR = textureLod(panorama, at, 0.0).rgb;
	COLOR *= energy * min(1.0, brightest / max(max(COLOR.r, max(COLOR.g, COLOR.b)), 1e-4));
	if (!AT_CUBEMAP_PASS) {
		float light = dot(COLOR, vec3(0.2126, 0.7152, 0.0722));
		COLOR *= light > blot ? (blot + (light - blot) * 0.3) / light : 1.0;
	}
	if ((mirrored || !AT_CUBEMAP_PASS) && up > -0.02) {
		vec4 carried = AT_CUBEMAP_PASS ? mirror_heaps : dh_sky_heaps;
		vec4 carried_high = AT_CUBEMAP_PASS ? mirror_streaks : dh_sky_streaks;
		vec4 carried_band = AT_CUBEMAP_PASS ? mirror_band : dh_sky_band;
		float sunward = max(dot(EYEDIR, toward_sun), 0.0);
		float glare = pow(sunward, 24.0);
		float sun_turn = atan(toward_sun.x, -toward_sun.z) / TAU;
		// Which way round the sun lies from here.
		float aside = fract(sun_turn - turn + 0.5) - 0.5;
		vec2 flat_dir = EYEDIR.xz / (max(EYEDIR.y, 0.0) + 0.16);

		// Streaks of ice high up, in front of the photograph's own sky.
		if (cirrus > 0.0) {
			vec2 high_at = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * flat_dir * 0.16 - carried_high.xy;
			float streak = textureLod(clouds, high_at + 0.21, 0.0).b;
			float wisp = smoothstep(1.0 - cirrus, 1.35 - cirrus * 0.5, streak + (textureLod(clouds, high_at * 7.0 + carried_high.zw, 0.0).g - 0.5) * 0.12);
			COLOR = mix(COLOR, lit * 0.85 + rim * glare, wisp * 0.6 * smoothstep(0.04, 0.3, up));
		}
		// Fair-weather cumulus overhead, thinning into the distance.
		if (overhead > 0.0 && up > 0.1) {
			vec2 p = flat_dir * 0.2 + 0.53 - carried.xy;
			float thick = sheet(p, overhead, carried.zw);
			if (thick > 0.0) {
				vec2 sunny = normalize(toward_sun.xz + vec2(1e-4, 0.0));
				float over = sheet(p + sunny * 0.018, overhead, carried.zw);
				// Seen from below, the thick of it is in its own shade.
				vec3 colour = mix(shaded, lit, clamp(0.95 - over * 0.55 - thick * thick * 0.35, 0.0, 1.0));
				colour += rim * glare * (1.0 - thick);
				COLOR = mix(COLOR, colour, thick * 0.94 * smoothstep(0.1, 0.24, up));
			}
		}
		// A far range, behind the fields and woods that are really there.
		if (!AT_CUBEMAP_PASS && range.a > 0.0 && up < 0.12) {
			float ridge = 0.028 + 0.07 * textureLod(clouds, vec2(turn * 3.0, 0.71), 2.0).r
					+ 0.012 * textureLod(clouds, vec2(turn * 17.0, 0.13), 1.0).r;
			float edge = smoothstep(ridge + 0.0012, ridge - 0.0012, up);
			if (edge > 0.0) {
				float wooded = textureLod(clouds, vec2(turn * 40.0, up * 14.0), 0.0).r;
				vec3 far_side = range.rgb * mix(0.88, 1.08, wooded);
				// Mist lies in the foot of it.
				far_side = mix(far_side, mist.rgb, (1.0 - smoothstep(0.0, ridge, up)) * mist.a);
				COLOR = mix(COLOR, far_side, edge * range.a);
			}
		}
		// Heaps standing along the horizon, flat underneath.
		if (band > 0.0 && up > BASE - 0.012 && up < BASE + 0.16) {
			float height = (up - BASE) / 0.15;
			vec2 round_at = vec2(turn - carried_band.x, up);
			float thick = heaped(round_at, height, band, carried_band.yz) * smoothstep(BASE - 0.012, BASE + 0.006, up);
			if (thick > 0.0) {
				vec2 sunny = vec2(clamp(aside * 4.0, -1.0, 1.0) * 0.004, 0.012);
				float over = heaped(round_at + sunny, height + 0.08, band, carried_band.yz);
				// Grey underneath, white where the tops catch the light.
				float light = clamp(smoothstep(-0.05, 0.55, height) * 0.75 + (thick - over) * 0.9 + 0.08, 0.0, 1.0);
				vec3 colour = mix(shaded, lit, light) + rim * glare * (1.0 - over);
				// Far off: the air between takes some of them.
				colour = mix(colour, mist.rgb, mist.a * (1.0 - smoothstep(BASE, BASE + 0.12, up)) * 0.7);
				COLOR = mix(COLOR, colour, thick);
			}
		}
		if (!AT_CUBEMAP_PASS) {
			// Here and there over the hills a shower shows as a darker curtain.
			if (rain > 0.0 && up < 0.18) {
				float shaft = textureLod(clouds, vec2((turn - carried_band.x) * 2.0 + up * 0.08, 0.41), 2.0).r;
				COLOR = mix(COLOR, shaded, rain * 0.5 * smoothstep(0.55, 0.85, shaft) * smoothstep(0.18, 0.08, up));
			}
			// The air is thickest along the ground.
			COLOR = mix(COLOR, mist.rgb, mist.a * exp(-max(up, 0.0) * 14.0));
			COLOR += glow * (exp(-max(up, 0.0) * 5.0) + exp(-max(up, 0.0) * 18.0));
			// A town somewhere over the hills, to one side of the moon.
			float off_town = fract(turn - sun_turn + 0.5 - 0.31) - 0.5;
			COLOR += town * exp(-off_town * off_town * 90.0 - max(up, 0.0) * 13.0);
		}
	}
	COLOR = mix(COLOR, ground.rgb, ground.a * smoothstep(0.0, -0.06, EYEDIR.y));
}
