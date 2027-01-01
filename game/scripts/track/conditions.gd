# SPDX-License-Identifier: GPL-3.0-or-later
# The time of day and the weather of a round: what the sky, the sun or moon,
# the air and the fair's own lamps are like for each combination. The host
# picks both (see main_menu.gd); FairDressing sets the scene from it and
# RaceTrack makes the ground as wet as it looks.
class_name Conditions
extends RefCounted

enum Daytime { NIGHT, SUNSET, DAY, MORNING }
const DAYTIME_NAMES := ["Night", "Sunset", "Day", "Morning"]
enum Weather { CLEAR, RAIN, FOG }
const WEATHER_NAMES := ["Clear", "Rain", "Fog"]

## The skies are photographs, CC0 from Poly Haven (see ASSETS.md). `sun` is
## where the sun or moon sits in each (u, v), measured from the image.
const NIGHT_SKY := "res://assets/sky/kloppenheim_02_4k.hdr"
const OVERCAST_SKY := "res://assets/sky/farmland_overcast_2k.hdr"

## By Daytime, for clear weather:
##   sky, sky_energy, sun, sun_color, sun_energy
##   snow_sun: the most sun the snow track gets, or it's blinding
##   ambient: how much of the sky's light reaches into the shade
##   fog_color, fog: the haze far off, and its density
##   haze: that over the hills, where it isn't the same (no lamps out there)
##   lowered: how many degrees to let the photo's horizon down behind the hills
##   lamps: how much of the fair's own lighting is on (0-1)
const CLEAR := [
	{"sky": NIGHT_SKY, "sky_energy": 0.2, "sun": Vector2(0.599, 0.404), "sun_color": Color(0.62, 0.7, 0.92), "sun_energy": 0.12,
		"ambient": 1.4, "fog_color": Color(0.035, 0.04, 0.05), "fog": 0.0035, "lamps": 1.0, "contrast": 1.12, "haze": Color(0.075, 0.09, 0.115), "lowered": 3.5},
	{"sky": "res://assets/sky/bambanani_sunset_2k.hdr", "sky_energy": 0.6, "sun": Vector2(0.601, 0.455), "sun_color": Color(1.0, 0.56, 0.27),
		"sun_energy": 2.2, "ambient": 1.0, "fog_color": Color(0.3, 0.2, 0.15), "fog": 0.0014, "lamps": 0.55, "contrast": 1.08, "lowered": 1.5},
	{"sky": "res://assets/sky/kloppenheim_05_2k.hdr", "sky_energy": 1.25, "sun": Vector2(0.601, 0.28), "sun_color": Color(1.0, 0.89, 0.72),
		"sun_energy": 4.6, "snow_sun": 2.4, "ambient": 0.92, "fog_color": Color(0.5, 0.55, 0.66), "fog": 0.0007, "lamps": 0.0, "contrast": 1.1, "saturation": 1.12, "lowered": 4.5},
	{"sky": "res://assets/sky/spruit_sunrise_2k.hdr", "sky_energy": 1.0, "sun": Vector2(0.599, 0.44), "sun_color": Color(1.0, 0.8, 0.55),
		"sun_energy": 2.2, "ambient": 1.0, "fog_color": Color(0.5, 0.46, 0.38), "fog": 0.0022, "lamps": 0.0, "contrast": 1.05, "lowered": 6.0},
]
## What the photoreal light trial changes in CLEAR: sun and sky in the
## proportion they have outdoors (about five to one by day), and no more
## contrast or colour than a camera would give.
const PHOTOREAL := [
	{"sky_energy": 0.1, "ambient": 2.2, "fog": 0.0016, "contrast": 1.12, "saturation": 0.96},
	{"sky": "res://assets/sky/photoreal/table_mountain_2_puresky_4k.hdr", "sky_energy": 2.0, "sun": Vector2(0.638, 0.455), "sun_color": Color(1.0, 0.66, 0.4),
		"sun_energy": 3.1, "ambient": 0.8, "lowered": 0.5, "contrast": 1.12, "saturation": 0.98},
	{"sky": "res://assets/sky/photoreal/kloppenheim_05_puresky_4k.hdr", "sky_energy": 2.1, "lowered": 0.5, "sun_energy": 5.7, "sun_color": Color(1.0, 0.91, 0.78), "ambient": 0.52, "fog": 0.0009, "contrast": 1.19, "saturation": 1.08},
	{"sky": "res://assets/sky/photoreal/table_mountain_1_puresky_4k.hdr", "sky_energy": 2.0, "sun": Vector2(0.637, 0.429), "sun_color": Color(1.0, 0.86, 0.68),
		"sun_energy": 4.0, "ambient": 0.9, "lowered": 0.5, "contrast": 1.13, "saturation": 0.98},
]
## Under cloud the sky does the lighting: its energy, the haze's colour and
## how much of the fair's lighting is on, by Daytime.
const CLOUDY := [
	{"sky": OVERCAST_SKY, "lowered": 4.0, "sky_energy": 0.022, "ambient": 2.0, "sun_energy": 0.03, "fog_color": Color(0.03, 0.034, 0.042), "lamps": 1.0},
	{"sky": OVERCAST_SKY, "lowered": 4.0, "sky_energy": 0.16, "sun_energy": 0.06, "fog_color": Color(0.12, 0.115, 0.125), "lamps": 1.0},
	{"sky": OVERCAST_SKY, "lowered": 4.0, "sky_energy": 0.72, "sun_energy": 0.3, "fog_color": Color(0.48, 0.52, 0.58), "lamps": 0.35},
	{"sky": OVERCAST_SKY, "lowered": 4.0, "sky_energy": 0.45, "sun_energy": 0.18, "fog_color": Color(0.32, 0.33, 0.35), "lamps": 0.6},
]
const RAIN_FOG := 0.006
const THICK_FOG := 0.021
## Lamplight hangs in it at night.
const NIGHT_FOG_COLOR := Color(0.23, 0.23, 0.225)

## What rain leaves of the grip drivers count on at Tires.PACE, by RaceTrack.Paving. On the
## snow track it falls as snow.
const RAIN_GRIP := [0.88, 0.7, 1.0]


## Everything FairDressing needs, as one dictionary with CLEAR's keys and
## `fog_over_sky`, how far the haze covers the sky.
static func look(daytime: Daytime, weather: Weather) -> Dictionary:
	var found: Dictionary = CLEAR[daytime].duplicate()
	if Photoreal.on("light"):
		found.merge(PHOTOREAL[daytime], true)
	found.fog_over_sky = 0.15
	if weather != Weather.CLEAR:
		found.ambient = CLEAR[daytime].ambient  # the photoreal one goes with a bright, clear sky
		found.merge(CLOUDY[daytime], true)
		found.sun_color = (found.sun_color as Color).lerp(Color(0.86, 0.92, 1.0), 0.8)
		found.fog = RAIN_FOG if weather == Weather.RAIN else THICK_FOG
		found.fog_over_sky = 0.45 if weather == Weather.RAIN else 1.0
		if weather == Weather.FOG and daytime == Daytime.NIGHT:
			found.fog_color = NIGHT_FOG_COLOR
	return found


## Light enough to do without headlights.
static func is_light(daytime: Daytime, weather: Weather) -> bool:
	return look(daytime, weather).lamps == 0.0


## "at night", "at sunset, rain": for the lobby.
static func describe(daytime: int, weather: int) -> String:
	var when: String = ["at night", "at sunset", "by day", "in the morning"][daytime]
	return when if weather == Weather.CLEAR else "%s, %s" % [when, WEATHER_NAMES[weather].to_lower()]
