# SPDX-License-Identifier: GPL-3.0-or-later
# Paint jobs: reading them, wearing them on every car, sending and buying them.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const NET_SESSION := preload("res://scripts/net/net_session.gd")


func _car(style: int, job: int) -> Car:
	var car: Car = SEDAN.instantiate()
	car.body_style = style
	car.number = 42
	car.job = job
	car.audio_enabled = false
	car.freeze = true
	spawn(car)
	return car


func test_ours_all_read() -> void:
	assert_true(PaintCatalog.count() >= PaintCatalog.OURS.size(), "only %d" % PaintCatalog.count())
	for number in PaintCatalog.OURS.size():
		assert_true(PaintCatalog.recipe(number).id == PaintCatalog.OURS[number], "%d is %s" % [number, PaintCatalog.recipe(number).id])


func test_every_car_can_be_painted() -> void:
	for style in CarCatalog.OURS:
		var car := _car(style, style % PaintCatalog.OURS.size())
		var numbered: bool = PaintCatalog.recipe(car.job).numbered
		for panel in [car.get_node("Body"), car.get_node("Cabin")] + CarBodyBuilder.panels_of(car):
			var title := "%s's %s" % [CarBodyBuilder.STYLE_NAMES[style], panel.name]
			assert_true(panel.material_override.shader in [CarBodyBuilder.ART_SHADER, CarBodyBuilder.ART_SHADER_LITE], "%s isn't painted" % title)
			var place: Vector4 = panel.get_instance_shader_parameter("art_place")
			assert_true(absf(place.x - CarCatalog.length_of(style) * 0.5) < 0.05 and place.z > place.y + 1.0, "%s has the sheet at %s" % [title, place])
			if panel.name == "Cabin":
				assert_almost(fposmod(place.w, 1.0) * 20.0 - 10.0, panel.position.z, title, 0.002)
		assert_true(fmod((car.get_node("Cabin").get_instance_shader_parameter("style_shape") as Vector4).w, 8.0) == 0.0, "%s has something over its roof" % CarBodyBuilder.STYLE_NAMES[style])
		if numbered:
			assert_true(car.get_node("Body").get_instance_shader_parameter("number").w < 0.0, "two numbers")
	var plain := _car(0, -1)
	assert_true(plain.get_node("Body").material_override == CarBodyBuilder.panel_material(), "a plain car is painted")


func test_letters_read_the_right_way_on_both_sides() -> void:
	# From the reader's metres to the sheet and back out through the shader's rule.
	var size := Vector2(1024, 300)
	var nose_left := PaintSheet.to_band("left", size) * PaintSheet.seen("left", Vector2(0.5, 0.4))
	var nose_right := PaintSheet.to_band("right", size) * PaintSheet.seen("right", Vector2(0.5, 0.4))
	assert_true(nose_left.is_equal_approx(nose_right), "the sides differ: %s and %s" % [nose_left, nose_right])
	assert_true(PaintSheet.to_band("left", size).determinant() > 0.0 and PaintSheet.to_band("right", size).determinant() < 0.0, "mirror writing")
	var top := PaintSheet.to_band("top", Vector2(1024, 389)) * PaintSheet.seen("top", Vector2(0.5, 1.0))
	assert_true(top.is_equal_approx(Vector2(1024 / 5.4, 389 * 0.75)), "the top puts it at %s" % top)


func test_bad_ones_say_what_is_wrong() -> void:
	for pair: Array in [["[]", "hold one"], ['{"parts": [{"is": "disc", "at": [1, 1], "radius": 1}]}', "name"], ['{"name": "x"}', "parts"], ['{"name": "x", "parts": [{"is": "spray"}]}', "needs an"],
			['{"name": "x", "parts": [{"is": "disc", "at": [1, 1]}]}', "radius"], ['{"name": "x", "parts": [{"is": "shape", "points": [[0, 0], [1, 1], [1, 0], [0, 1]]}]}', "crosses"],
			['{"name": "x", "parts": [{"is": "picture", "file": "../a.png", "at": [0, 0], "size": [1, 1]}]}', "file"], ['{"name": "x", "parts": [{"is": "disc", "at": [1, "a"], "radius": 1}]}', "at"],
			['{"name": "x", "parts": [{"is": "disc", "at": [1, 1], "radius": 1, "color": "nope"}]}', "color"], ['{"name": "x", "parts": [{"is": "checks", "from": [0, 0], "to": [5, 1], "step": 0.00001}]}', "step"]]:
		var problems := PackedStringArray()
		assert_true(PaintCatalog.admit("test/bad", pair[0], problems) == -1, "accepted %s" % pair[0])
		assert_true("; ".join(problems).contains(pair[1]), "%s says only: %s" % [pair[0], "; ".join(problems)])


func test_they_travel() -> void:
	var text := '{"name": "Dot", "parts": [{"is": "disc", "at": [2, 0.5], "radius": 0.3}]}'
	var dot := PaintCatalog.admit("test/dot", text)
	for job in [-1, 1, dot]:
		var there := CarCatalog.pack(NET_SESSION._entry("Pat", {"job": job}))
		assert_true(typeof(there.job) != TYPE_INT, "sent as %s" % there.job)
		assert_true(NET_SESSION._entry("Pat", NET_SESSION._look_from(there)).job == job, "%d arrived as another" % job)
	for bad in [5, null, "nonsense", {"id": 1, "recipe": 2}, {"id": "a", "recipe": "{"}, []]:
		assert_true(PaintCatalog.unpack(bad) == -1, "took %s" % str(bad))


func test_career_paints_the_car_you_drive() -> void:
	# Arrange
	var career := Career.new("", 5)
	var health := PackedByteArray()
	health.resize(10)
	health.fill(100)
	for i in 2:
		career.cars.append({"style": i, "paint": Color.RED, "number": 7, "health": health.duplicate()})
	var price: int = PaintCatalog.recipe(1).price
	career.money = price

	# Act / Assert
	assert_true(career.paint_car(1) and career.money == 0, "$%d left" % career.money)
	assert_true(not career.paint_car(1) and not career.paint_car(0) and not career.paint_car(9999), "painted for nothing")
	var again := Career.new("", 6)
	assert_true(again.from_dict(JSON.parse_string(JSON.stringify(career.to_dict()))) and again.cars[0].job == 1 and again.cars[1].job == -1, "saved as %s" % [again.cars])
	assert_true(career.round_config(career.events[0]).cars[0].job == 1, "raced in plain paint")
	assert_true(career.paint_car(-1) and career.car().job == -1, "can't go back to plain")


func test_the_menu_offers_them() -> void:
	var look: Dictionary = Net.local_look.duplicate()
	var menu = spawn(preload("res://scenes/menu/main_menu.tscn").instantiate())
	await tree.process_frame
	assert_true(menu._job_option.item_count == PaintCatalog.choices().size() + 1, "%d listed" % menu._job_option.item_count)
	menu._job_option.select(2)
	menu._job_option.item_selected.emit(2)
	assert_true(Net.local_look.job == 1, "picked %d" % Net.local_look.job)
	Net.local_look = look
