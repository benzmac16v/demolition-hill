// SPDX-License-Identifier: GPL-3.0-or-later
// A parked car from across the lot, dark panes and all. The rays only know
// the other one.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#define FAR_VERSION
#include "res://shaders/photoreal/parked_car.gdshaderinc"
