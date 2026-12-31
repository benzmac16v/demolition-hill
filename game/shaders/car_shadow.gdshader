// SPDX-License-Identifier: GPL-3.0-or-later
// CarShadow's shape: never seen, only its shadow. It twists with the body.
shader_type spatial;
render_mode unshaded, cull_disabled;

#include "res://shaders/include/body_twist.gdshaderinc"

instance uniform vec2 body_twist = vec2(0.0);

void vertex() {
	twist_body(VERTEX, NORMAL, body_twist);
}
