// SPDX-License-Identifier: GPL-3.0-or-later
// A photographed sky with its horizon let down by `lowered` radians, so the
// photo's own blurry trees are behind the hills in front of it (Countryside).
// Higher up it's where it always was.
shader_type sky;

uniform sampler2D panorama : source_color, filter_linear, repeat_enable, hint_default_black;
uniform float energy = 1.0;
// The most the photo may shine: its sun is a light of its own in the scene.
uniform float brightest = 65504.0;
uniform float lowered = 0.0;
// Light off the ground, seen below the horizon in place of the photo's own
// ground; alpha is how much of it. Lights walls and chrome from below.
uniform vec4 ground = vec4(0.0);
// The long exposure that caught the stars also blew the moon up into a wide
// white blot: light above this is turned down, where the camera looks.
uniform float blot = 99.0;

void sky() {
	float up = asin(clamp(EYEDIR.y, -1.0, 1.0));
	up += lowered * (1.0 - smoothstep(0.0, max(0.4, lowered * 3.0), up));
	vec2 at = vec2(fract(atan(EYEDIR.x, -EYEDIR.z) / TAU), 0.5 - up / PI);
	// Not its mipmaps: the wrap round the back would pick the smallest.
	COLOR = textureLod(panorama, at, 0.0).rgb;
	COLOR *= energy * min(1.0, brightest / max(max(COLOR.r, max(COLOR.g, COLOR.b)), 1e-4));
	if (!AT_CUBEMAP_PASS) {
		float light = dot(COLOR, vec3(0.2126, 0.7152, 0.0722));
		COLOR *= light > blot ? (blot + (light - blot) * 0.3) / light : 1.0;
	}
	COLOR = mix(COLOR, ground.rgb, ground.a * smoothstep(0.0, -0.06, EYEDIR.y));
}
