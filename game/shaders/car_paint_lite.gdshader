// SPDX-License-Identifier: GPL-3.0-or-later
// Cheaper car paint for the Steam Deck and Low presets: no clearcoat lobe
// and no rust normal map. See car_paint.gdshader.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#define LITE
#include "res://shaders/include/car_paint.gdshaderinc"
