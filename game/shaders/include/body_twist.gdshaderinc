// SPDX-License-Identifier: GPL-3.0-or-later
// Winds the bodywork round the car's length as the body twists (BodyTwist).
// twist.x is how much, radians per metre along the car; twist.y where the mesh
// sits on the car: its height in whole centimetres above -10 m, plus how far
// along, (z + 10) / 20.
void twist_body(inout vec3 vertex, inout vec3 normal, vec2 twist) {
	if (twist.x == 0.0) {
		return;
	}
	float up = floor(twist.y) * 0.01 - 10.0;
	float a = twist.x * (vertex.z + fract(twist.y) * 20.0 - 10.0);
	mat2 turn = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a)));
	vertex.xy = turn * (vertex.xy + vec2(0.0, up)) - vec2(0.0, up);
	normal.xy = turn * normal.xy;
}
