// SPDX-License-Identifier: GPL-3.0-or-later
// A parked car's windows: tinted a little, dusty, and mirrors at a slant.
shader_type spatial;
render_mode blend_mix, depth_draw_never, diffuse_burley, specular_schlick_ggx;

#include "res://shaders/photoreal/parked_glass.gdshaderinc"
