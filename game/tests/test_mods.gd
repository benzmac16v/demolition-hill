# SPDX-License-Identifier: GPL-3.0-or-later
# Mods: reading recipes, good and bad, and cars from them everywhere ours go.
extends "res://tests/test_base.gd"

const NET_SESSION := preload("res://scripts/net/net_session.gd")
const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const HILL_ROUND := preload("res://scenes/hill/hill_round.tscn")
const MENU := preload("res://scenes/menu/main_menu.tscn")
const FOLDER := "user://test_mods"
const PLAIN := '{"name": "Plain", "base": "coupe", "drive": {"mass": 2000}}'


func _with_folder() -> void:
	_wipe(FOLDER)
	Mods.folder = FOLDER
	DirAccess.make_dir_recursive_absolute(FOLDER)


func cleanup() -> void:
	super()
	if Mods.folder == FOLDER:
		_wipe(FOLDER)
		Mods.folder = "user://mods"
		Mods.found.clear()
		CarCatalog.unlist()


func _wipe(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for sub in DirAccess.get_directories_at(path):
		_wipe(path.path_join(sub))
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(FOLDER.path_join(path).get_base_dir())
	FileAccess.open(FOLDER.path_join(path), FileAccess.WRITE).store_string(text)


func _car(style: int) -> Car:
	var car: Car = SEDAN.instantiate()
	car.body_style = style
	car.audio_enabled = false
	spawn(car)
	return car


func _examples() -> Array:
	_with_folder()
	assert_true(Mods.add_example() == OK, "couldn't write the example")
	Mods.refresh([])
	assert_true(Mods.found.size() == 1 and Mods.found[0].problems.is_empty(), "problems: %s" % [Mods.found.map(func(m): return m.problems)])
	return Mods.found[0].cars if not Mods.found.is_empty() else []


func test_example_cars_build_and_stand_on_their_wheels() -> void:
	var cars := _examples()
	assert_true(cars.size() == 5, "%d example cars" % cars.size())
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(shape)
	spawn(ground)
	var x := 0.0
	for style: int in cars:
		var car := _car(style)
		x += 8.0
		car.global_position = Vector3(x, 1.6, 0.0)
		car.set_meta("style", style)
		car.set_driver_input(0.0, 0.0, 0.0, true)  # or it creeps off
	await physics_frames(480)
	for car in _spawned.filter(func(n): return n is Car):
		var title := CarBodyBuilder.style_name(car.body_style)
		assert_true(car.global_basis.y.y > 0.99 and car.linear_velocity.length() < 0.2, "%s doesn't settle: up %.2f, %.2f m/s" % [title, car.global_basis.y.y, car.linear_velocity.length()])
		for wheel in 4:
			assert_true(car.is_wheel_in_contact(wheel), "%s: wheel %d is off the ground" % [title, wheel])
		var bounds: AABB = (car.get_node("Body") as MeshInstance3D).mesh.get_aabb()
		var wanted: float = CarBodyBuilder.profile(car.body_style).length
		assert_almost(bounds.size.z, wanted, "%s's length" % title, 0.1 if CarCatalog.recipe(car.body_style).model == "" else ModModels.MISFIT)
		assert_almost(car.mass, CarSpecs.of(car.body_style).mass, "%s's weight" % title, 0.5)


func test_example_cars_drive_and_dent() -> void:
	var cars := _examples()
	var ground := StaticBody3D.new()
	ground.set_meta("dh_surface", 1)
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(shape)
	spawn(ground)
	for i in cars.size():
		var car := _car(cars[i])
		car.damage_enabled = true
		car.can_sleep = false
		car.global_position = Vector3(i * 9.0, 1.4, 0.0)
	await physics_frames(200)
	for car in _spawned.filter(func(n): return n is Car):
		car.set_driver_input(1.0, 0.0, 0.0, 0.0)
	await physics_frames(480)
	for car in _spawned.filter(func(n): return n is Car):
		var title := CarBodyBuilder.style_name(car.body_style)
		assert_true(car.get_forward_speed() > 5.0, "%s reaches %.1f m/s in four seconds" % [title, car.get_forward_speed()])
		var nose := Vector3(0.0, 0.0, -car.body_size.y * 0.5)
		assert_true(car.apply_impact(nose, 20000.0) > 0.0 and car.get_zone_health(Car.Zone.FRONT) < 100.0 and car.get_zone_health(Car.Zone.REAR) == 100.0, "%s's nose doesn't take the hit" % title)


func test_huge_wheels_under_heavy_cars_still_pull() -> void:
	_set_down_extremes()
	await physics_frames(200)
	for car in _spawned.filter(func(n): return n is Car):
		car.set_driver_input(1.0, 0.0, 0.0, 0.0)
	await physics_frames(360)
	for car in _spawned.filter(func(n): return n is Car):
		assert_true(car.get_forward_speed() > 2.0, "%s: %.1f m/s in three seconds" % [CarBodyBuilder.style_name(car.body_style), car.get_forward_speed()])


func test_set_down_and_put_back_heavy_cars_on_small_wheels_take_no_damage() -> void:
	_set_down_extremes()
	await physics_frames(200)
	for car in _spawned.filter(func(n): return n is Car):
		car.respawn(Transform3D(Basis.IDENTITY, Vector3(car.global_position.x, 0.0, car.global_position.z)))
	await physics_frames(200)
	for car in _spawned.filter(func(n): return n is Car):
		for zone in Car.Zone.values():
			assert_true(car.get_zone_health(zone) == 100.0, "%s: zone %d at %.0f" % [CarBodyBuilder.style_name(car.body_style), zone, car.get_zone_health(zone)])


## Every extreme of wheel size and weight a mod may ask for, set on the ground
## from as high as a round starts them.
func _set_down_extremes() -> void:
	var ground := StaticBody3D.new()
	ground.set_meta("dh_surface", 1)
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	ground.add_child(shape)
	spawn(ground)
	var i := 0
	for radius in [0.2, 0.5, 1.0]:
		for mass in [500, 4000, 20000]:
			var car := _car(CarCatalog.admit("test/w%d" % i, JSON.stringify({"name": "%s m, %d kg" % [radius, mass], "size": {"wheel_radius": radius}, "drive": {"mass": mass, "power": mass / 1900.0 * radius / 0.36}})))
			car.can_sleep = false
			car.global_position = Vector3(i * 9.0, Car.drop_height(car.body_style), 0.0)
			i += 1


func test_the_driven_wheels_choose_the_back_axle() -> void:
	var driven := {}
	for front in [0.0, 1.0]:
		driven[front] = _car(CarCatalog.admit("test/d%d" % front, JSON.stringify({"name": "Driven %d" % front, "drive": {"front_drive": front, "locked": 0.5}})))

	assert_true(driven[0.0].limited_slip and not driven[1.0].limited_slip, "clutches between wheels nothing drives")
	assert_true(driven[1.0].rear_roll_center < driven[0.0].rear_roll_center, "a live axle behind driven front wheels")


func test_our_cars_are_untouched() -> void:
	_examples()
	var plain := _car(-1)
	var sedan := _car(CarBodyBuilder.Style.SEDAN)
	assert_true(plain.body_size == sedan.body_size and plain.wheelbase == sedan.wheelbase, "a sedan was refitted")
	assert_true((sedan.get_node("LowerCollider") as CollisionShape3D).shape.size.is_equal_approx(Vector3(1.3, 0.7, 4.2)), "its collider changed")
	assert_almost((sedan.get_node("FrontCollider") as CollisionShape3D).shape.size.x, 1.6, "its axle's collider changed")


func test_a_car_goes_anywhere_and_comes_back_the_same() -> void:
	var style := CarCatalog.admit("test/plain", PLAIN)
	var packed := CarCatalog.pack({"style": style, "number": 5})
	assert_true(packed.style == 0 and packed.car.id == "test/plain", "packed as %s" % packed)
	assert_true(CarCatalog.unpack(packed).style == style, "it came back as another car")
	assert_true(CarCatalog.pack({"style": 3}) == {"style": 3}, "one of ours was packed up")

	var other := CarCatalog.admit("test/plain", PLAIN.replace("2000", "2100"))
	assert_true(other != style, "a changed recipe is the same car")


func test_somebody_elses_numbers_mean_nothing_here() -> void:
	CarCatalog.admit("test/plain", PLAIN)
	for bad in [{"style": CarCatalog.OURS}, {"style": -3}, {"style": "x"}, {"car": 5}, {"car": {"id": 1, "recipe": 2}}, {"car": {"id": "a", "recipe": "{"}},
			{"car": {"id": "a", "recipe": "x".repeat(CarCatalog.MAX_RECIPE + 1)}}, {"style": NAN}]:
		assert_true(CarCatalog.is_ours(CarCatalog.unpack_style(bad)), "took %s" % str(bad).left(60))


func test_bad_recipes_say_what_is_wrong() -> void:
	for pair: Array in [
			['[1]', "hold one"], ['{"name": "x", "base": "tank"}', "\"base\""], ['{"base": "van"}', "\"name\""], ['{"name": "x", "colour": 1}', "colour"],
			['{"name": "x", "drive": {"mass": 0}}', "drive.mass"], ['{"name": "x", "drive": {"mass": "big"}}', "drive.mass"],
			['{"name": "x", "size": {"length": 900}}', "size.length"], ['{"name": "x", "shape": {"top": [[1, 2], [0, 2]]}}', "shape.top"],
			['{"name": "x", "shape": {"top": 5}}', "shape.top"], ['{"name": "x", "shape": {"cabin": {"height": 1e30}}}', "shape.cabin.height"],
			['{"name": "x", "shape": {"spacing": 0.0001}}', "shape.spacing"], ['{"name": "x", "shape": {"half_width": 0}}', "width"],
			['{"name": "x", "engine": "jet"}', "\"engine\""], ['{"name": "x", "wheels": 3}', "\"wheels\""], ['{"name": "x", "physics": {"grip_scale": 1e9}}', "grip_scale"],
			['{"name": "x", "physics": {"script": "res://x.gd"}}', "script"], ['{"name": "x", "decade": "old"}', "decade"], ['{"name": "x"', "line 1"]]:
		var problems := PackedStringArray()
		assert_true(CarCatalog.admit("test/bad", pair[0], problems) == -1, "accepted %s" % pair[0])
		assert_true("; ".join(problems).contains(pair[1]), "%s says only: %s" % [pair[0], "; ".join(problems)])


## Whatever passes the checks has to build.
func test_any_accepted_recipe_builds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var built := 0
	for i in 60:
		var size := {}
		for key in CarCatalog.SIZES:
			if rng.randf() < 0.4:
				size[key] = lerpf(CarCatalog.SIZES[key][0], CarCatalog.SIZES[key][1], rng.randf())
		var drive := {}
		for key in CarCatalog.DRIVE:
			if rng.randf() < 0.3:
				drive[key] = lerpf(CarCatalog.DRIVE[key][0], CarCatalog.DRIVE[key][1], rng.randf() * rng.randf())
		var shape := {"cabin": {"height": rng.randf_range(0.25, 1.8)}, "lights": ["wrap", "round1", "none"][rng.randi() % 3], "bumper": {"cover": rng.randf() < 0.5}}
		var text := JSON.stringify({"name": "R%d" % i, "base": str(CarBodyBuilder.STYLE_NAMES[i % CarCatalog.OURS]).to_lower(), "decade": 1950 + i, "size": size, "drive": drive, "shape": shape})
		var style := CarCatalog.admit("test/random%d" % i, text)
		if style < 0:
			continue
		built += 1
		var car := _car(style)
		var mesh: Mesh = (car.get_node("Body") as MeshInstance3D).mesh
		assert_true(mesh.get_aabb().is_finite() and mesh.get_aabb().size.z > 2.0, "recipe %s builds %s" % [text, mesh.get_aabb()])
		await physics_frames(2)
		assert_true(car.global_position.is_finite(), "recipe %s flies off" % text)
		car.free()
		_spawned.clear()
	assert_true(built > 25, "only %d of 60 could be built" % built)


func test_mods_come_as_a_folder_a_zip_or_one_file() -> void:
	_with_folder()
	_write("county/mod.json", '{"name": "County cars", "author": "Pat", "version": "2"}')
	_write("county/cars/one.json", PLAIN)
	_write("county/cars/broken.json", '{"base": "van"}')
	_write("lonely.json", PLAIN)
	var zip := ZIPPacker.new()
	zip.open(FOLDER.path_join("zipped.zip"))
	for file: Array in [["zipped/cars/two.json", PLAIN], ["zipped/run.gd", "extends Node"], ["../../evil.json", PLAIN]]:
		zip.start_file(file[0])
		zip.write_file(str(file[1]).to_utf8_buffer())
		zip.close_file()
	zip.close()
	_write("junk.zip", "not a zip")
	Mods.refresh([])

	var by_id := {}
	for mod in Mods.found:
		by_id[mod.id] = mod
	assert_true(by_id.size() == 4, "found %s" % [by_id.keys()])
	assert_true(by_id.county.name == "County cars" and by_id.county.author == "Pat" and by_id.county.cars.size() == 1, "county is %s" % by_id.county)
	assert_true(by_id.county.problems.size() == 1 and by_id.county.problems[0].begins_with("broken.json"), "says %s" % by_id.county.problems)
	assert_true(by_id.lonely.cars.size() == 1 and by_id.zipped.cars.size() == 1, "lonely %s, zipped %s" % [by_id.lonely, by_id.zipped])
	assert_true(by_id.junk.cars.is_empty() and not by_id.junk.problems.is_empty(), "junk is fine?")
	assert_true(CarCatalog.choices().size() == CarCatalog.OURS + 3, "%d to pick from" % CarCatalog.choices().size())

	Mods.refresh(["county", "zipped"])
	assert_true(CarCatalog.choices().size() == CarCatalog.OURS + 1, "switched off, yet %d to pick from" % CarCatalog.choices().size())


func test_a_zip_that_unpacks_into_a_monster_is_left_packed() -> void:
	_with_folder()
	var zip := ZIPPacker.new()
	zip.open(FOLDER.path_join("bomb.zip"))
	zip.start_file("cars/big.json")
	zip.write_file(" ".repeat(CarCatalog.MAX_RECIPE * 4).to_utf8_buffer())
	zip.close_file()
	zip.close()
	Mods.refresh([])

	assert_true(Mods.found[0].cars.is_empty() and Mods.found[0].problems[0].contains("too long"), "says %s" % Mods.found[0].problems)


func test_roster_entries_carry_the_car() -> void:
	var style := CarCatalog.admit("test/plain", PLAIN)
	var there := CarCatalog.pack(NET_SESSION._entry("Pat", {"style": style}))
	assert_true(typeof(there.car.recipe) == TYPE_STRING and var_to_bytes(there).size() < 1000, "sent as %s" % there)
	assert_true(NET_SESSION._entry("Pat", NET_SESSION._look_from(there)).style == style, "arrived as another car")


func test_careers_keep_mod_cars() -> void:
	var style := CarCatalog.admit("test/plain", PLAIN)
	var career := Career.new("", 3)
	career.cars = [{"style": style, "paint": Color.RED, "number": 4, "health": PackedByteArray([100, 100, 100, 100, 100, 100, 100, 100, 100, 100])}]
	var again := Career.new("", 4)
	assert_true(again.from_dict(JSON.parse_string(JSON.stringify(career.to_dict()))), "the save was refused")
	assert_true(again.cars.size() == 1 and again.cars[0].style == style, "the garage holds %s" % [again.cars])
	assert_true(Career.price_of(style, again.cars[0].health) == Career.PRICES[CarBodyBuilder.Style.COUPE], "it's worth something else")


func test_menu_offers_mod_cars() -> void:
	var cars := _examples()
	var look: Dictionary = Net.local_look.duplicate()
	var menu = spawn(MENU.instantiate())
	await tree.process_frame
	menu._open("mods")
	menu._open("garage")
	var list: OptionButton = menu._style_option
	assert_true(list.item_count == CarCatalog.OURS + 5 + MonsterTruck.ours().size(), "%d cars listed" % list.item_count)
	menu.pick_car(cars[0])
	assert_true(Net.local_look.style == cars[0] and list.get_selected_id() == cars[0], "picked %d" % Net.local_look.style)
	Mods.refresh(["example"])
	menu._keep_up_with_mods()
	assert_true(Net.local_look.style == 0, "still driving a car that's switched off")
	Net.local_look = look


func test_a_round_runs_with_mod_cars() -> void:
	var cars := _examples()
	var specs: Array = []
	for i in 8:
		specs.append({"kind": "human" if i == 0 else "bot", "peer": 1 if i == 0 else 0, "name": "C%d" % i, "paint": Color.RED, "style": cars[i % 4], "number": i})
	Game.round_config = {"mode": 0, "seed": 5, "contest": 1, "cars": specs}
	var hill = HILL_ROUND.instantiate()
	hill.countdown = 0.1
	spawn(hill)
	await physics_frames(1500)
	Game.round_config = {}
	for i in range(1, 8):
		var car: Car = hill.cars[i]
		assert_true(car.global_position.is_finite() and car.global_position.y < 6.0 and car.global_position.y > -1.0, "%s is at %s" % [CarBodyBuilder.style_name(car.body_style), car.global_position])
	var moving: int = hill.cars.slice(1).filter(func(c): return c.linear_velocity.length() > 4.0).size()
	assert_true(moving >= 4, "only %d of 7 are racing" % moving)


func test_a_mod_brings_its_own_engine_and_gears() -> void:
	var car := {"name": "Screamer", "base": "hatch", "drive": {"redline": 9000, "idle": 1100, "ratios": [3.1, 2.0, 1.5, 1.2, 1]}}
	var problems := PackedStringArray()
	var made := CarCatalog.read(car, problems)
	assert_true(problems.is_empty() and made.spec.redline == 9000.0 and made.spec.ratios.size() == 5, "read as %s, %s" % [made.get("spec"), problems])
	car.drive = {"gears": 4}
	assert_true(CarCatalog.read(car, problems).spec.ratios == CarSpecs.GEARS[4], "the old way to say it")
	for bad in [[], [1, 2], [3, 3], "three", [30, 1], [2, null]]:
		problems.clear()
		car.drive = {"ratios": bad}
		CarCatalog.read(car, problems)
		assert_true(problems.size() == 1, "%s passed: %s" % [bad, problems])
	problems.clear()
	car.drive = {"redline": 2000, "idle": 1500}
	CarCatalog.read(car, problems)
	assert_true(problems.size() == 1, "redlines at idle: %s" % problems)
