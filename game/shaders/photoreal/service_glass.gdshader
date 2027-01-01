// SPDX-License-Identifier: GPL-3.0-or-later
// A service truck's windows, thick with dust but for the wipers' sweep.
shader_type spatial;
render_mode blend_mix, depth_draw_never, diffuse_burley, specular_schlick_ggx;

#define SERVICE
#include "res://shaders/photoreal/parked_glass.gdshaderinc"
