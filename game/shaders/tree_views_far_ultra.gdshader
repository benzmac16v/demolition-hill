// SPDX-License-Identifier: GPL-3.0-or-later
// tree_views_far.gdshader with Ultra's air (see aerial.gdshaderinc).
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx, fog_disabled, alpha_to_coverage, shadows_disabled;

#define FAR_OFF
#define ULTRA
#include "res://shaders/include/tree_views.gdshaderinc"
