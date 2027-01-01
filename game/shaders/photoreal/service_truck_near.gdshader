// SPDX-License-Identifier: GPL-3.0-or-later
// A truck that works the track: a parked car's body with the derby cars' wear.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#define SERVICE
#include "res://shaders/photoreal/parked_car.gdshaderinc"
