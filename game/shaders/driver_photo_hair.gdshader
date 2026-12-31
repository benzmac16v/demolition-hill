// SPDX-License-Identifier: GPL-3.0-or-later
// The photoreal trial's drivers: hair and beards.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

#define HAIR
#include "res://shaders/include/driver_photo.gdshaderinc"
