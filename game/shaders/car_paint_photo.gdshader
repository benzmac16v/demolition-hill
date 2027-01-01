// SPDX-License-Identifier: GPL-3.0-or-later
// The photoreal trial's bodywork (PhotorealCar): paint, chrome, rubber, rust and
// mud from scanned maps, in one material so a whole car needs no other for its
// metal. It takes the same per-car values as car_paint.gdshader, so colour,
// number, rust, mud, dents and scrapes come from the same code.
//
// Vertex alpha says what a surface is: 1 paint, 0.94 paint on plastic, 0.8 chrome, 0.6 plastic or
// rubber (rgb its colour), 0.53 a number plate (UVs across its face), 0.33 bare
// rust, 0 flat black. UVs lie on the car's
// own sheet (scripts/photoreal/sedan_shape.py), which is 5.5 m across, so they
// give metres for the tiling maps too: those stay put when the metal bends.
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx, cull_disabled;

#include "res://shaders/include/car_paint_photo.gdshaderinc"
