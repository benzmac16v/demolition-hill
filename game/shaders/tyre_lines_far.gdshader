// SPDX-License-Identifier: GPL-3.0-or-later
// The map of TyreLines at a quarter of its size, for the ground further off:
// what a viewport draws has no mipmaps.
shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D lines : filter_linear, repeat_enable;

void fragment() {
	vec2 texel = 1.0 / vec2(textureSize(lines, 0));
	// Each tap lies between four texels, so four of them see all sixteen.
	COLOR = 0.25 * (texture(lines, UV + texel * vec2(-1.0, -1.0)) + texture(lines, UV + texel * vec2(1.0, -1.0))
		+ texture(lines, UV + texel * vec2(-1.0, 1.0)) + texture(lines, UV + texel * vec2(1.0, 1.0)));
}
