# SPDX-License-Identifier: GPL-3.0-or-later
# A car's horn, behind its grille: sounds for as long as it's pressed
# (Car.is_honking), then dies away as its recipe says. One behind a crushed
# nose is weak, flat and unsteady. Costs nothing while it's quiet.
class_name CarHorn
extends AudioStreamPlayer3D

## With the crashes and tyres, and so under their volume slider.
const BUS := &"Effects"
## Level where the two-tone horn is about as strong as the car's own engine at
## full throttle (docs/AUDIO.md).
const LOUD_DB := 2.0
const SAMPLE_DB := -4.0
## Front health below which it starts to suffer, and what's left of its pitch
## and loudness when there's none.
const HURT_BELOW := 60.0
const HURT_PITCH := 0.8
const HURT_DB := -11.0

var _car: Car
var _recipe := {}
var _trim := 0.0
var _held := false
var _let_go := 0.0  # seconds since it was let go of
var _time := 0.0


static func install(car: Car) -> CarHorn:
	var horn := CarHorn.new()
	horn.name = "Horn"
	horn._car = car
	horn.choose(HornCatalog.heard(car.horn_sound, car.body_style))
	horn.position = Vector3(0.0, 0.2, 0.3 - CarCatalog.length_of(car.body_style) * 0.5)
	car.add_child(horn)
	return horn


## How much a horn is turned up or down: mods' come at any level.
static func trim_of(number: int) -> float:
	var sound := HornCatalog.stream(number)
	return float(sound.get_meta(&"gain_db", 0.0)) if sound != null else 0.0


func choose(number: int) -> void:
	_recipe = HornCatalog.recipe(number)
	stream = HornCatalog.stream(number)
	_trim = trim_of(number)


func _ready() -> void:
	bus = BUS
	unit_size = 10.0
	max_distance = 260.0
	max_db = 20.0
	attenuation_filter_cutoff_hz = 9000.0
	attenuation_filter_db = -14.0
	doppler_tracking = DOPPLER_TRACKING_PHYSICS_STEP
	set_process(false)
	_car.horn_pressed.connect(func(down: bool) -> void:
		if down:
			set_process(true))


func _process(delta: float) -> void:
	_time += delta
	var down := _car.is_honking()
	if down != _held:
		_held = down
		_let_go = 0.0
		if down and not (_recipe.once and playing):
			play()
	elif not down:
		_let_go += delta
	var left := 1.0
	if not _held and not _recipe.once:
		left = 1.0 - _let_go / _recipe.release
	if left <= 0.0 or not (_held or playing):
		stop()
		set_process(false)
		return
	var suffers := hurt(_car.get_zone_health(Car.Zone.FRONT))
	pitch_scale = pitch_of(suffers, _time) * (1.0 - _recipe.sag * (1.0 - left))
	volume_db = LOUD_DB + _trim + HURT_DB * suffers + linear_to_db(left)


## 0 for a horn in one piece to 1 for one that's been through the radiator.
static func hurt(front_health: float) -> float:
	return clampf(1.0 - front_health / HURT_BELOW, 0.0, 1.0)


static func pitch_of(suffers: float, time: float) -> float:
	return lerpf(1.0, HURT_PITCH, suffers) * (1.0 + 0.02 * suffers * sin(time * 19.0) * sin(time * 4.3))
