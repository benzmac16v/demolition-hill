// SPDX-License-Identifier: GPL-3.0-or-later
// Trees beyond the fairground. They do their own haze: the fair's lamplit air
// ends well before them, but the engine would lay all of it over them.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx, fog_disabled;

#define FAR_OFF
#include "res://shaders/include/leaves.gdshaderinc"
