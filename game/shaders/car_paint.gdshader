// SPDX-License-Identifier: GPL-3.0-or-later
// Derby car body: weathered single-stage paint with a thin clearcoat,
// primer and rusted panels, rust creeping up from the sills, mud thrown up
// from the clay, and scrapes through to bare steel as the car takes damage.
//
// One material is shared by every car; per-car values are instance
// uniforms. Vertex colour carries the panel: rgb tint, alpha the surface
// (1 paint, ~0.66 primer, ~0.33 rust, 0 window opening).
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

#include "res://shaders/include/car_paint.gdshaderinc"
