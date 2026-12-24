// SPDX-License-Identifier: GPL-3.0-or-later
// Car paint with a mod's own picture on it. See car_panel.gdshader.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

#define PANEL
#define ART
#include "res://shaders/include/car_paint.gdshaderinc"
