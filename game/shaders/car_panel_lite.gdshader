// SPDX-License-Identifier: GPL-3.0-or-later
// Lite (Deck / Low) paint for loose panels. See car_panel.gdshader.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

#define LITE
#define PANEL
#include "res://shaders/include/car_paint.gdshaderinc"
