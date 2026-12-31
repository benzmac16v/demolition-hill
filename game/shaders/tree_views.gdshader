// SPDX-License-Identifier: GPL-3.0-or-later
// Scanned trees beside the track (see the include). They throw
// shadows but don't catch any: the card would lie in the shade of itself.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx, alpha_to_coverage, shadows_disabled;

#include "res://shaders/include/tree_views.gdshaderinc"
