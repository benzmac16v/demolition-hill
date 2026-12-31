// SPDX-License-Identifier: GPL-3.0-or-later
// Scanned trees beyond the fairground, with the haze of leaves_far.gdshader.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx, fog_disabled, alpha_to_coverage, shadows_disabled;

#define FAR_OFF
#include "res://shaders/include/tree_views.gdshaderinc"
