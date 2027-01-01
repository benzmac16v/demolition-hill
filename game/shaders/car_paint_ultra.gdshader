// SPDX-License-Identifier: GPL-3.0-or-later
// The photoreal bodywork as the Ultra preset draws it: every car with a history
// of its own, old enamel that still mirrors the sky, and dents that are creased
// instead of rounded. See car_paint_photo.gdshader, which High keeps.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

#define ULTRA
#include "res://shaders/include/car_paint_photo.gdshaderinc"
