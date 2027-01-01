// SPDX-License-Identifier: GPL-3.0-or-later
// The same from across the infield, dark panes and all.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#define FAR_VERSION
#define SERVICE
#include "res://shaders/photoreal/parked_car.gdshaderinc"
