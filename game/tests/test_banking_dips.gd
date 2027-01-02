# SPDX-License-Identifier: GPL-3.0-or-later
# Where the banking changes sides between opposite turns the road dips and
# rises again. A dip too sharp to drive is rounded off, and said so.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const RACER := preload("res://scripts/vehicle/racer_driver.gd")
## Two S-bends with 18 and 25 m of straight between the turns, banked 14 degrees.
const SHARP := """{"name": "Sharp dips", "width": 24, "banking": 14, "corners":
	[[200, -190, 75], [20, -190, 70], [-40, -80, 90], [-200, -110, 60], [-200, 190, 80], [200, 190, 80]]}"""
const BOTTOM := 834.0  # m along the lap, the sharper of them
## Of ours, the ones whose layout still needs rounding.
const KNOWN_SAGS := ["arcade/salvage_speedway"]


## Holds a steady pace through the dips.
class Steady extends "res://scripts/vehicle/racer_driver.gd":
	const PACE := 25.0

	func _drive_to(target: Vector3, desired: float) -> void:
		var here := track.where(_car).x
		if here >= 780.0:
			desired = PACE
		else:
			desired = minf(desired, sqrt(PACE * PACE + 8.0 * (780.0 - here)))
		super(target, desired)


func _sharp_track() -> RaceTrack:
	var track := RaceTrack.new()
	track.layout = TrackCatalog.admit("test/sharp_dips", SHARP)
	return spawn(track)


func test_shipped_tracks_load_without_rounded_dips_except_known_ones() -> void:
	var layouts: Array[int] = [0, 1, 2]
	layouts.append_array(TrackCatalog.our_long_ones())
	for layout in layouts:
		for paving in RaceTrack.PAVING_NAMES.size():
			var track := RaceTrack.new()
			track.layout = layout
			track.paving = paving
			spawn(track)

			var sags := track.path.get_sags()

			if not TrackCatalog.id_of(layout) in KNOWN_SAGS:
				assert_true(sags.size() == 0, "%s, paving %d has a sharp dip" % [TrackCatalog.id_of(layout), paving])
			track.free()


func test_sag_warning_sharp_dips_names_both_places() -> void:
	var problems := PackedStringArray()

	var recipe := TrackCatalog.read(JSON.parse_string(SHARP), problems)

	assert_true(problems.size() == 0, "a dip is no reason to turn a track down")
	assert_true(recipe.sags.size() == 2, "places")
	assert_true("834 m and 969 m" in TrackCatalog.sag_warning(recipe), TrackCatalog.sag_warning(recipe))


func test_editor_check_sharp_dips_marks_them_on_the_map() -> void:
	var draft := TrackDraft.parse(SHARP)

	var checked := draft.check()

	assert_true(checked.spots.size() == 2, "marks")


func test_road_rounded_dip_is_solid_where_it_is_drawn() -> void:
	var track := _sharp_track()
	await tree.physics_frame
	var space := track.get_world_3d().direct_space_state
	for lateral: float in [-11.0, 0.0, 11.0]:
		var there := track.point_at(BOTTOM, lateral)

		var ray := PhysicsRayQueryParameters3D.create(there + Vector3.UP * 3.0, there + Vector3.DOWN * 3.0)
		var hit := space.intersect_ray(ray)

		assert_true(there.y > 0.4, "the bottom is raised: %.2f" % there.y)
		assert_almost(hit.get("position", Vector3.INF).y, there.y, "the road at lateral %.0f" % lateral, 0.05)


func test_rounded_dips_compact_at_racing_speed_takes_no_damage() -> void:
	var track := _sharp_track()
	var car: Car = SEDAN.instantiate()
	car.body_style = 10  # the compact came off worst
	car.audio_enabled = false
	car.transform = track.transform_at(600.0).translated(Vector3.UP * 0.9)
	spawn(car)
	track.place(car, 600.0)
	var bot := Steady.new()
	bot.track = track
	bot.skill = 0.95
	car.add_child(bot)
	var along := 600.0
	var at_the_dip := 0.0

	for tick in 40 * 120:
		await tree.physics_frame
		along = track.where(car).x
		if along < BOTTOM:
			at_the_dip = car.get_forward_speed()
		if along >= 1030.0:
			break

	var lost := 0.0
	for zone in Car.Zone.size():
		lost += 100.0 - car.get_zone_health(zone)
	assert_true(along >= 1030.0, "only got to %.0f m" % along)
	assert_true(at_the_dip > 22.0, "%.1f m/s into the dip is no test" % at_the_dip)
	assert_almost(lost, 0.0, "damage from the road itself", 0.01)
