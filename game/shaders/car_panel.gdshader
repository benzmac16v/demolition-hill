// SPDX-License-Identifier: GPL-3.0-or-later
// Car paint for loose panels (hood, trunk lid): double-sided, with a bare
// primer underside that shows when the panel pops open. See car_paint.gdshader.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

#define PANEL
#include "res://shaders/include/car_paint.gdshaderinc"
