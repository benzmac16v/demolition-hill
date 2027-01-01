# SPDX-License-Identifier: GPL-3.0-or-later
# Light off the ground (GroundLight): what its shaders are told about the track
# and the cars. Tests run without a graphics card, so the light itself is
# checked by eye.
extends "res://tests/test_base.gd"

const SHADERS := ["car_paint_photo", "car_tire_photo", "car_trim", "running_gear", "track_dirt_photo", "track_asphalt_photo",
	"track_snow_photo", "ground_photo", "trailer_deck", "photoreal/wall", "photoreal/wall_sign", "photoreal/surface"]


func _track(layout := RaceTrack.Layout.OVAL) -> RaceTrack:
	var track := RaceTrack.new()
	track.layout = layout
	tree.root.add_child(track)
	return track


func _car_with(size: Vector3, at: Vector3) -> Node3D:
	var car := Node3D.new()
	var body := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	body.mesh = box
	body.position = at
	car.add_child(body)
	tree.root.add_child(car)
	return car


func test_area_of_long_track_is_square_with_margin() -> void:
	# Act
	var area := GroundLight.area_of(Rect2(-50.0, -100.0, 100.0, 200.0))

	# Assert
	assert_true(area.size == Vector2.ONE * (200.0 + GroundLight.MARGIN * 2.0), "area is %s" % area.size)
	assert_true(area.get_center().is_equal_approx(Vector2.ZERO), "middle is %s" % area.get_center())


func test_heights_of_banked_oval_rise_in_the_turns_only() -> void:
	# Arrange
	var track := _track()
	var area := GroundLight.area_of(track.bounds())

	# Act
	var heights := GroundLight.heights_of(track, area)

	# Assert
	var highest := 0.0
	for height in heights.get_data().to_float32_array():
		highest = maxf(highest, height)
	var middle := heights.get_pixel(heights.get_width() / 2, heights.get_height() / 2).r
	assert_true(highest > 0.5 and highest < 10.0, "highest ground is %.2f m" % highest)
	assert_true(absf(middle) < 0.01, "the infield is %.2f m up" % middle)
	track.free()


func test_box_of_car_leaves_clearance_under_it() -> void:
	# Arrange: 1.4 m tall, standing on the ground.
	var car := _car_with(Vector3(2.0, 1.4, 5.0), Vector3(0.0, 0.7, 0.0))

	# Act
	var box := GroundLight.box_of(car)

	# Assert
	assert_true(absf(box.position.y - GroundLight.CLEARANCE) < 0.001, "its floor is at %.3f" % box.position.y)
	assert_true(absf(box.end.y - 1.4) < 0.001, "its roof is at %.3f" % box.end.y)
	assert_true(box.size.x < 2.0 and box.size.x > 1.7, "it is %.2f wide" % box.size.x)
	car.free()


func test_box_of_car_without_meshes_has_no_size() -> void:
	# Arrange
	var car := Node3D.new()

	# Act and assert
	assert_true(GroundLight.box_of(car).size == Vector3.ZERO, "nothing should take no room")
	car.free()


func test_note_cars_writes_place_sides_and_size_in_a_column() -> void:
	# Arrange
	var sheet := Image.create_empty(GroundLight.MAX_CARS, 4, false, Image.FORMAT_RGBAF)
	var at := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(3.0, 1.0, -7.0))

	# Act
	GroundLight.note_cars(sheet, [[Transform3D.IDENTITY, Vector3.ONE], [at, Vector3(1.0, 0.6, 2.5)]])

	# Assert
	assert_true(sheet.get_pixel(1, 0).is_equal_approx(Color(3.0, 1.0, -7.0)), "place is %s" % sheet.get_pixel(1, 0))
	assert_true(absf(sheet.get_pixel(1, 1).b + 1.0) < 0.001, "its right is %s" % sheet.get_pixel(1, 1))
	assert_true(sheet.get_pixel(1, 3).is_equal_approx(Color(1.0, 0.6, 2.5)), "size is %s" % sheet.get_pixel(1, 3))


func test_note_cars_more_than_fit_keeps_the_first() -> void:
	# Arrange
	var sheet := Image.create_empty(GroundLight.MAX_CARS, 4, false, Image.FORMAT_RGBAF)
	var places: Array[Array] = []
	for i in GroundLight.MAX_CARS + 5:
		places.append([Transform3D(Basis.IDENTITY, Vector3(i, 0.0, 0.0)), Vector3.ONE])

	# Act
	GroundLight.note_cars(sheet, places)

	# Assert
	assert_true(sheet.get_pixel(GroundLight.MAX_CARS - 1, 0).r == GroundLight.MAX_CARS - 1.0, "the last column is wrong")


func test_brightness_overhead_ignores_ground_and_caps_the_sun() -> void:
	# Arrange: a sky of 0.5 over bright ground, with a sun in it.
	var sky := Image.create_empty(96, 48, false, Image.FORMAT_RGBF)
	sky.fill_rect(Rect2i(0, 0, 96, 24), Color(0.5, 0.5, 0.5))
	sky.fill_rect(Rect2i(0, 24, 96, 24), Color(9.0, 9.0, 9.0))
	sky.fill_rect(Rect2i(40, 10, 2, 2), Color(5000.0, 5000.0, 5000.0))

	# Act
	var bright := GroundLight.brightness_overhead(sky)

	# Assert
	assert_true(bright >= 0.5 and bright < 0.52, "the sky is %.3f bright" % bright)


func test_shaders_of_what_stands_on_the_track_take_its_light() -> void:
	for file: String in SHADERS:
		var code := (load("res://shaders/%s.gdshader" % file) as Shader).code
		# The car paint's body is in a file that High and Ultra share.
		var shared := "res://shaders/include/%s.gdshaderinc" % file
		if FileAccess.file_exists(shared):
			code += FileAccess.get_file_as_string(shared)
		assert_true(code.contains("IRRADIANCE = ground_light("), "%s isn't lit by the ground" % file)


func test_attach_without_sky_or_sun_waits_dark_for_its_photo() -> void:
	# Arrange
	var track := _track()

	# Act
	var light := GroundLight.attach(track, track, Environment.new(), null)

	# Assert
	assert_true(light._light.x == 0.0, "it shines before there's a photo")
	assert_true(light._light.z == 1.0, "the sky counts %.2f" % light._light.z)
	track.free()
