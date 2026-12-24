# SPDX-License-Identifier: GPL-3.0-or-later
# The picture behind the menu: the fairground at night, with the player's own
# car parked on the track, or everyone's in a row while a lobby fills up.
class_name MenuStage
extends Node3D

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const FAIR := preload("res://scripts/track/fair_dressing.gd")
const RIDE_HEIGHT := 0.72
const LINE_GAP := 3.1
## Two rows at most: the grandstand is close behind.
const SHORTEST_ROW := 4
const ROW_GAP := 6.0
## Spreads the cost of building cars over frames.
const REBUILD_DELAY := 0.12

var _track: RaceTrack
var _spot: Transform3D
var _camera: Camera3D
var _entries: Array[Dictionary] = []
var _cars: Array[Node3D] = []
var _shown: Array[Dictionary] = []
var _pending := 0.0
var _clock := 0.0
## Where the camera looks from and at, eased toward.
var _eye := Vector3.ZERO
var _look := Vector3.ZERO
var _settled := false


func _ready() -> void:
	var world := WorldEnvironment.new()
	world.name = "WorldEnvironment"
	world.environment = Environment.new()
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	add_child(sun)
	_track = RaceTrack.new()
	_track.name = "Track"
	add_child(_track)
	var fair := FAIR.new()
	fair.name = "FairDressing"
	add_child(fair)
	Settings.apply_to_environment(world.environment)
	# In front of the grandstand, noses toward the infield.
	var stand := _track.stand()
	var middle: Vector3 = stand.front - stand.back * (_track.track_width * 0.5 + 1.5)
	_spot = Transform3D(Basis.looking_at(-stand.back, Vector3.UP), middle)
	_camera = Camera3D.new()
	_camera.fov = 34.0
	add_child(_camera)
	_camera.make_current()
	# A key light on the cars, warm, from beside the camera.
	for side in [[Vector3(-5.0, 5.5, -9.0), 5.0, Color(1.0, 0.86, 0.68)], [Vector3(8.0, 4.0, -3.0), 2.5, Color(0.7, 0.8, 1.0)]]:
		var lamp := SpotLight3D.new()
		lamp.light_energy = side[1]
		lamp.light_color = side[2]
		lamp.spot_range = 40.0
		lamp.spot_angle = 48.0
		lamp.shadow_enabled = Settings.shadowed_lights() > 0
		add_child(lamp)
		lamp.look_at_from_position(_spot * side[0], _spot * Vector3(0.0, 0.3, 0.0))


## Which cars to show, first one nearest: {"paint", "style", "number", "tires", "name"}.
## A name puts a tag over the car.
func show_cars(entries: Array[Dictionary]) -> void:
	if entries == _entries:
		return
	_entries = entries.duplicate(true)
	_pending = REBUILD_DELAY


## Builds every car anew: what they're made of has changed.
func start_over() -> void:
	for car in _cars:
		car.free()
	_cars.clear()
	_shown.clear()
	_pending = REBUILD_DELAY


func _process(delta: float) -> void:
	_clock += delta
	if _pending > 0.0:
		_pending -= delta
		if _pending <= 0.0:
			_rebuild()
	_aim(delta)


func _rebuild() -> void:
	while _cars.size() > _entries.size():
		(_cars.pop_back() as Node3D).free()
		_shown.pop_back()
	for i in _entries.size():
		if i < _shown.size() and _shown[i] == _entries[i]:
			_cars[i].transform = _place(i)
			continue
		var car := _build_car(i)
		if i < _cars.size():
			_cars[i].free()
			_cars[i] = car
			_shown[i] = _entries[i]
		else:
			_cars.append(car)
			_shown.append(_entries[i])


func _build_car(i: int) -> Node3D:
	var entry := _entries[i]
	var car: Car = SEDAN.instantiate()
	car.name = "Parked%d" % (i if i > 0 else 1000 + int(entry.style))
	car.audio_enabled = false
	car.freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	car.freeze = true
	car.body_style = entry.style
	car.number = entry.number
	car.tires = entry.get("tires", 0)
	car.accessories = AccessoryCatalog.clean(entry.get("accessories"))
	car.job = PaintCatalog.clean(entry.get("job"))
	car.paint = entry.paint
	car.transform = _place(i).translated(Vector3.UP * CarCatalog.stands_higher(entry.style))
	add_child(car)
	if entry.has("health"):
		car.arrive_damaged(entry.health)
	if not str(entry.get("name", "")).is_empty():
		var tag := Label3D.new()
		tag.text = entry.name
		tag.font = FairTheme.BOLD
		tag.font_size = 64
		tag.outline_size = 18
		tag.pixel_size = 0.005
		tag.modulate = FairTheme.GREEN if entry.get("ready", false) else FairTheme.CREAM
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.position = Vector3(0.0, 1.55, 0.0)
		car.add_child(tag)
	return car


## One car stands three-quarters on. A lobby parks in rows with every nose
## toward the camera.
func _place(i: int) -> Transform3D:
	if _entries.size() <= 1:
		return _spot * Transform3D(Basis(Vector3.UP, 0.62), Vector3(0.0, RIDE_HEIGHT, 0.0))
	var per_row := _per_row()
	var row := i / per_row
	var in_row := mini(per_row, _entries.size() - row * per_row)
	var across := (i % per_row - (in_row - 1) * 0.5) * LINE_GAP
	return _spot * Transform3D(Basis(Vector3.UP, 0.18), Vector3(-across, RIDE_HEIGHT, row * ROW_GAP))


func _per_row() -> int:
	return mini(_entries.size(), maxi(SHORTEST_ROW, ceili(_entries.size() * 0.5)))


func _aim(delta: float) -> void:
	var count := maxi(1, _entries.size())
	var width := (_per_row() - 1) * LINE_GAP if count > 1 else 0.0
	var back := 11.5 if count == 1 else 11.0 + width * 1.15
	# The panel covers the left of the screen: look left of the cars so they
	# sit in the open part.
	var aside := 1.7 if count == 1 else 2.0 + width * 0.3
	var sway := sin(_clock * 0.13) * 0.5
	# A lobby is seen from over the infield wall.
	var eye := _spot * Vector3(aside * 0.6 + sway, 1.55 if count == 1 else 3.0 + width * 0.16, -back)
	var look := _spot * Vector3(aside, 0.85 if count == 1 else 1.0, 0.0)
	var ease := 1.0 if not _settled else 1.0 - exp(-delta * 3.0)
	_eye = _eye.lerp(eye, ease)
	_look = _look.lerp(look, ease)
	_settled = true
	_camera.look_at_from_position(_eye, _look)
