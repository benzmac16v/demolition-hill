# SPDX-License-Identifier: GPL-3.0-or-later
# The photoreal trial's cars (--photoreal=car): modelled bodies with scanned
# materials in place of the generated ones. Their pieces get the same names and
# LooseParts metadata as a generated car's, so denting, torn-off wings, lids and
# bumpers, lights, mud and paint jobs all work as they do there. The models and
# their sheets come from scripts/photoreal/.
class_name PhotorealCar
extends RefCounted

## The tow truck, which is no style of derby car: BODIES has it under this number.
const TRUCK := -2
const FOLDER := "res://assets/photoreal/"
const SHADER := preload("res://shaders/car_paint_photo.gdshader")
const SHADER_ULTRA := preload("res://shaders/car_paint_ultra.gdshader")
const LAMP_SHADER := preload("res://shaders/car_lamp_photo.gdshader")
const WHEEL_SHADER := preload("res://shaders/car_tire_photo.gdshader")
const CAB_SHADER := preload("res://shaders/car_interior_photo.gdshader")
## The styles there are models of. `model` and `sheets` name their files; the rest
## repeats measurements from scripts/photoreal/<model>_shape.py: `joints` (back of
## the hood, front of the first door, between the doors, back of the last one),
## `heights` (foot of the cab, roof, front and rear axle), where the number goes
## on door and roof, the height of the bumpers, and the wheel that goes with it.
## The van's sheet is laid out differently: `cab_sheet` is where the sides of its
## box are and `small_sheet` where its roof is, drawn smaller than the rest.
## `capped` wheels are steel ones with a hub cap, `wood` is where a wagon has
## printed wood: from which z, between which heights, how wide on the tailgate.
## `lid` is half the width of the hood, 0.8 if not given.
## `cover`: its bumpers are plastic skins on clips (BumperBeam), which a hard hit
## cracks and pops loose long before a steel one lets go.
const BODIES := {
	CarBodyBuilder.Style.SEDAN: {"model": "sedan", "sheets": "sheet", "joints": Vector4(-1.03, -0.926, 0.25, 1.13), "heights": Vector4(0.36, 0.72, -1.5, 1.5),
		"door_number": -0.33, "roof_number": 0.37, "bumper": -0.215, "wheel": "WheelCover", "stripes": 0.0},
	CarBodyBuilder.Style.MUSCLE: {"model": "muscle", "sheets": "muscle", "joints": Vector4(-0.53, -0.428, 0.90, 0.90), "heights": Vector4(0.45, 0.68, -1.475, 1.475),
		"door_number": 0.24, "roof_number": 0.56, "bumper": -0.185, "wheel": "WheelMag", "stripes": 1.0},
	CarBodyBuilder.Style.VAN: {"model": "van", "sheets": "van", "joints": Vector4(-1.86, -1.12, -0.19, -0.19), "heights": Vector4(0.40, 1.16, -1.6, 1.6),
		"door_number": -0.655, "roof_number": 0.40, "bumper": -0.25, "wheel": "WheelSteel", "stripes": 0.0,
		"two_tone": 0.0, "cab_sheet": Vector4(955, 3195, 4096, 4000), "small_sheet": Vector4(0, 2048, 1300, 2600), "small_scale": 0.4},
	CarBodyBuilder.Style.COUPE: {"model": "coupe", "sheets": "coupe", "joints": Vector4(-0.65, -0.548, 0.826, 0.826), "heights": Vector4(0.44, 0.68, -1.46, 1.46),
		"door_number": 0.13, "roof_number": 0.42, "bumper": -0.23, "wheel": "WheelRally", "stripes": 0.0, "lid": 0.74},
	CarBodyBuilder.Style.WAGON: {"model": "wagon", "sheets": "wagon", "joints": Vector4(-1.08, -0.976, 0.278, 1.18), "heights": Vector4(0.38, 0.76, -1.54, 1.54),
		"door_number": -0.35, "roof_number": 0.19, "bumper": -0.218, "wheel": "WheelCover", "stripes": 0.0, "wood": Vector4(-2.42, -0.285, 0.128, 0.64),
		"cab_sheet": Vector4(955, 3195, 4096, 4000), "small_sheet": Vector4(0, 2048, 950, 2600), "small_scale": 0.41},
	CarBodyBuilder.Style.FLEET: {"model": "fleet", "sheets": "fleet", "joints": Vector4(-1.068, -0.963, 0.222, 1.12), "heights": Vector4(0.37, 0.73, -1.46, 1.46),
		"door_number": -0.37, "roof_number": 0.37, "bumper": -0.215, "wheel": "WheelDish", "capped": true, "stripes": 0.0},
	CarBodyBuilder.Style.HATCH: {"model": "hatch", "sheets": "hatch", "joints": Vector4(-0.808, -0.704, 0.496, 0.496), "heights": Vector4(0.39, 0.76, -1.2, 1.2),
		"door_number": -0.11, "roof_number": 0.44, "bumper": -0.24, "wheel": "WheelCap", "capped": true, "stripes": 0.0, "lid": 0.625},
	CarBodyBuilder.Style.WEDGE: {"model": "wedge", "sheets": "wedge", "joints": Vector4(-0.83, -0.696, 0.69, 0.69), "heights": Vector4(0.44, 0.70, -1.275, 1.275),
		"door_number": -0.02, "roof_number": 0.36, "bumper": -0.235, "wheel": "WheelAlloy", "cover": true, "stripes": 0.0, "lid": 0.70},
	CarBodyBuilder.Style.ECONOBOX: {"model": "econobox", "sheets": "econobox", "joints": Vector4(-0.993, -0.892, 0.183, 1.135), "heights": Vector4(0.39, 0.74, -1.25, 1.25),
		"door_number": -0.34, "roof_number": 0.32, "bumper": -0.235, "wheel": "WheelPlastic", "cover": true, "stripes": 0.0, "lid": 0.672},
	CarBodyBuilder.Style.COMPACT: {"model": "compact", "sheets": "compact", "joints": Vector4(-1.045, -0.89, 0.47, 0.47), "heights": Vector4(0.43, 0.74, -1.315, 1.315),
		"door_number": -0.20, "roof_number": 0.30, "bumper": -0.225, "wheel": "WheelPlastic", "cover": true, "stripes": 0.0, "lid": 0.64},
	CarBodyBuilder.Style.MINIVAN: {"model": "minivan", "sheets": "minivan", "joints": Vector4(-1.360, -0.971, 0.162, 1.180), "heights": Vector4(0.40, 1.02, -1.48, 1.48),
		"door_number": -0.40, "roof_number": 0.90, "bumper": -0.22, "wheel": "WheelAlloy", "cover": true, "stripes": 0.0, "lid": 0.715,
		"cab_sheet": Vector4(0, 2046, 2795, 2725), "small_sheet": Vector4(1465, 2725, 2395, 3325), "small_scale": 0.4},
	CarBodyBuilder.Style.SUV: {"model": "suv", "sheets": "suv", "joints": Vector4(-0.998, -0.843, 0.255, 1.187), "heights": Vector4(0.46, 1.01, -1.425, 1.425),
		"door_number": -0.29, "roof_number": 0.90, "bumper": -0.20, "wheel": "WheelAlloy", "cover": true, "stripes": 0.0, "lid": 0.745,
		"cab_sheet": Vector4(0, 2046, 2795, 2725), "small_sheet": Vector4(1465, 2725, 2395, 3325), "small_scale": 0.4},
	CarBodyBuilder.Style.CRUISER: {"model": "cruiser", "sheets": "cruiser", "joints": Vector4(-1.147, -1.042, 0.214, 1.19), "heights": Vector4(0.42, 0.71, -1.46, 1.46),
		"door_number": -0.41, "roof_number": 0.34, "bumper": -0.235, "wheel": "WheelPlastic", "cover": true, "stripes": 0.0, "lid": 0.735},
	CarBodyBuilder.Style.MIDSIZE: {"model": "midsize", "sheets": "midsize", "joints": Vector4(-1.165, -1.06, 0.196, 1.12), "heights": Vector4(0.47, 0.75, -1.36, 1.36),
		"door_number": -0.43, "roof_number": 0.35, "bumper": -0.235, "wheel": "WheelAlloy", "cover": true, "stripes": 0.0, "lid": 0.69},
	CarBodyBuilder.Style.OFFROADER: {"model": "offroader", "sheets": "offroader", "joints": Vector4(-0.79, -0.643, 0.227, 1.097), "heights": Vector4(0.467, 1.11, -1.425, 1.425),
		"door_number": -0.208, "roof_number": 0.72, "bumper": -0.19, "wheel": "WheelSteel", "stripes": 0.0, "lid": 0.70,
		"cab_sheet": Vector4(0, 2046, 2795, 2725), "small_sheet": Vector4(1465, 2725, 2395, 3325), "small_scale": 0.4},
	CarBodyBuilder.Style.BACKWOODS: {"model": "backwoods", "sheets": "backwoods", "joints": Vector4(-0.78, -0.635, 0.444, 0.444), "heights": Vector4(0.459, 1.065, -1.3, 1.3),
		"door_number": -0.095, "roof_number": 0.14, "bumper": -0.19, "wheel": "WheelSteel", "stripes": 0.0, "lid": 0.68,
		"cab_sheet": Vector4(0, 2046, 2795, 2725), "small_sheet": Vector4(1465, 2725, 2395, 3325), "small_scale": 0.4},
	TRUCK: {"model": "truck", "sheets": "truck", "joints": Vector4(-1.545, -1.345, 0.150, 0.376), "heights": Vector4(0.40, 1.19, -1.75, 1.75),
		"wheel": "WheelSteel", "stripes": 0.0,
		"cab_sheet": Vector4(1395, 995, 2895, 1675), "small_sheet": Vector4(2525, 0, 4096, 822), "small_scale": 0.73},
}
## Radius and width of the modelled wheels; other sizes are scaled from them.
const WHEEL_RADIUS := 0.36
const WHEEL_WIDTH := 0.255
## The modelled tail ends this much further in than the generated one.
const SPARE_IN := -0.05
## Scanned maps they all share.
const MAPS := {"flakes": "flakes", "marks": "marks",
	"rust_map": "rust", "rust_normal": "rust_normal", "mud_map": "mud", "mud_normal": "mud_normal"}

## Of a hundred wheel covers that made it to the track, how many are gone.
const COVERS_LOST := 35

## Parts ray tracing does without: nothing shows whether they're there.
const TOO_SMALL := ["FrontBumper/Lamps", "MirrorL/PaintTrim", "MirrorR/PaintTrim", "Exhaust/PaintTrim"]

## Test hook: as if started with --photoreal=car.
static var forced := false
## Test hook: as if started with --ultra=1.
static var forced_ultra := false
static var _meshes := {}     # model -> {name: ArrayMesh}
static var _reading: Array[String] = []  # files, see prepare()
static var _materials := {}  # [style, paint job or null, for Ultra] -> ShaderMaterial
static var _lamplight := 0.0  # see under_lamps()
static var _lamp_material: ShaderMaterial
static var _wheel_material: ShaderMaterial
static var _cab_material: ShaderMaterial


static func wanted(style: int) -> bool:
	return BODIES.has(style) and (forced or Photoreal.on("car"))


## Fills in for everything CarBodyBuilder generates.
static func build(car: DHVehicle, body: MeshInstance3D, cabin: MeshInstance3D, details: Node3D, p: Dictionary, arch: Vector4, number: int, rng: RandomNumberGenerator) -> void:
	var style: int = (car as Car).body_style
	var made: Dictionary = BODIES[style]
	var joints: Vector4 = made.joints
	var kinds := CarBodyBuilder.pick_panels(rng)
	var value := clampi(number, 0, 99)
	var tens := floorf(value / 10.0) if value > 9 else -1.0
	var ones := float(value % 10)
	_wear(body, style, "Body", kinds)
	body.transform = Transform3D.IDENTITY
	body.set_instance_shader_parameter("number", Vector4(made.door_number, 0.0, tens, ones))
	body.set_instance_shader_parameter("tear_zone", Vector4(joints.x, joints.w + 0.1, 0.0, 0.0))
	_wear(cabin, style, "Cabin", [0, 0, 0, 0, 0, 0])
	cabin.transform = Transform3D.IDENTITY
	cabin.set_surface_override_material(0, null)
	cabin.set_instance_shader_parameter("cabin_dims", Vector4.ZERO)
	cabin.set_instance_shader_parameter("number", Vector4(made.roof_number, 0.0, tens, ones))
	var half: float = p.length * 0.5
	# [holder, mesh's node, mesh, zone, pops at, tears off at, opens to, air]
	for lid: Array in [["HoodPanel", "Hood", "Hood", Car.Zone.FRONT, 60.0, 16.0, 1.45, 1.0], ["TrunkPanel", "TrunkLid", "Trunk", Car.Zone.REAR, 55.0, 6.0, 1.3, 0.15]]:
		if not has_mesh(lid[2], style):
			continue  # a van has no trunk
		var bounds := mesh_of(lid[2], style).get_aabb()
		var hood: bool = lid[2] == "Hood"
		var hinge := Vector3(0.0, bounds.end.y - 0.02, bounds.end.z if hood else bounds.position.z)
		_piece(details, lid[0], [_part(style, lid[1], lid[2], kinds)], {"zone": lid[3], "hinge": hinge, "reach": Vector3(0.0, -0.06, -bounds.size.z if hood else bounds.size.z),
			"axis": Vector3.RIGHT, "dangle_at": lid[4], "drop_at": lid[5], "max_angle": lid[6], "lift": true, "air": lid[7]})
	for i in 4:
		var name: String = CarBodyBuilder.WHEEL_NAMES[i]
		var bounds := mesh_of("Wing" + name, style).get_aabb()
		var side := -1.0 if i % 2 == 0 else 1.0
		var seam := bounds.end.z if i < 2 else bounds.position.z
		_piece(details, "Wing" + name, [_part(style, "Wing", "Wing" + name, kinds)], {"zone": Car.Zone.WHEEL_FL + i, "hinge": Vector3(side * p.half_width, 0.0, seam),
			"reach": Vector3(0.0, 0.0, (bounds.position.z if i < 2 else bounds.end.z) - seam), "axis": Vector3.UP, "dangle_at": -1.0, "drop_at": 80.0,
			"max_angle": 0.1, "tears": true, "end_zone": Car.Zone.FRONT if i < 2 else Car.Zone.REAR})
	var span: float = p.half_width - 0.12
	for bumper in [["FrontBumper", Car.Zone.FRONT, -half], ["RearBumper", Car.Zone.REAR, half]]:
		var meshes: Array[MeshInstance3D] = [_part(style, "PaintTrim", bumper[0], kinds)]
		if bumper[0] == "FrontBumper" and has_mesh("FrontBumperLamps", style):
			meshes.append(_lamps(style, "FrontBumperLamps"))
		_piece(details, bumper[0], meshes, {"zone": bumper[1], "hinge": Vector3(span, made.bumper, bumper[2]), "reach": Vector3(-2.0 * span, 0.0, 0.0),
			"axis": Vector3.BACK, "dangle_at": 68.0 if made.get("cover", false) else 50.0, "drop_at": 12.0, "max_angle": 1.0})
	for mirror: String in ["MirrorL", "MirrorR"]:
		if not has_mesh(mirror, style):
			continue  # only later cars have one on the right
		var box := mesh_of(mirror, style).get_aabb()
		var left := mirror == "MirrorL"
		_piece(details, mirror, [_part(style, "PaintTrim", mirror, kinds)], {"zone": Car.Zone.LEFT if left else Car.Zone.RIGHT, "hinge": Vector3(box.end.x if left else box.position.x, box.position.y, box.get_center().z),
			"reach": Vector3(-0.12 if left else 0.12, 0.0, 0.0), "axis": Vector3.BACK, "dangle_at": 70.0, "drop_at": 35.0, "max_angle": 1.75})
	_piece(details, "Exhaust", [_part(style, "PaintTrim", "Exhaust", kinds)], {"zone": Car.Zone.REAR, "hinge": Vector3(0.55, -0.43, half - 0.4), "reach": Vector3(0.0, 0.0, 0.4),
		"axis": Vector3.RIGHT, "dangle_at": 62.0, "drop_at": 25.0, "max_angle": 1.0})
	if p.has("spare"):
		# A fifth of the wheels it drives on. dress_wheels() colours it.
		var at := CarBodyBuilder.spare_place(p) + Vector3(0.0, 0.0, SPARE_IN)
		var spare := MeshInstance3D.new()
		spare.name = "Tire"
		spare.mesh = mesh_of("WheelSteel")
		spare.material_override = _wheel_look()
		spare.transform = Transform3D(Basis(Vector3.UP, -PI * 0.5) * Basis.from_scale(_wheel_size(p.spare_size.wheel_radius, p.spare_size)), at)
		_piece(details, "Spare", [spare], CarBodyBuilder.spare_meta(at, p.spare_size.wheel_radius))
	for small: Node in details.find_children("*", "MeshInstance3D", true, false):
		if str(details.get_path_to(small)) in TOO_SMALL:
			small.set_meta(RayScene.APART, true)
	details.add_child(_part(style, "PaintTrim", "Fittings", kinds))
	details.add_child(_lamps(style, "Lamps"))
	# A little narrower than the generated car's: this one's doors are pressed in
	# below the crease, and the door cards must stay behind them.
	var room := p.duplicate(true)
	room.cabin["half_width"] = float(p.cabin.half_width) - 0.07
	room.cabin["length"] = float(p.cabin.length) - 0.10  # and the dash behind the pillars
	room["photoreal"] = true
	room["number"] = number
	CabInterior.install(details, null, room, arch, false, rng)
	# The bar the harness bolts to, and the rest of the cage.
	var cage := CarParts.new()
	CarBodyBuilder._add_cage(cage, room, arch, rng)
	cage.commit(details)
	if arch.w > 0.0:
		RunningGear.install(details, p, arch, absf(car.get_wheel_transform(0).origin.x), rng)
		EngineBay.install(details, car as Car)


static func ultra() -> bool:
	return forced_ultra or Photoreal.ultra()


## What a car with this number has been through: how much sun, how much shine is
## left, how wide its rust has spread and whose hand painted the numbers, each
## 0 to 1, and as `seed` (0 to 10) where all of it is. Goes by nothing but what
## every player's game knows about the car, and is the same from round to round.
static func history(number: int, style: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([number, style, "history"])
	# A few are nearly sound and a few nearly gone.
	return {"seed": rng.randf() * 10.0, "life": Vector4(rng.randf(), rng.randf(), rng.randf(), rng.randf())}


## Gives a built car its history. One for the whole car: its cab was there too.
static func live(car: Node, number: int, style: int) -> void:
	var past := history(number, style)
	var metal := CarBodyBuilder.panels_of(car)
	for path: NodePath in [^"Body", ^"Cabin", ^"Details/PaintTrim", ^"Details/FrontBumper/PaintTrim", ^"Details/RearBumper/PaintTrim"]:
		var part := car.get_node_or_null(path) as MeshInstance3D
		if part != null:
			metal.append(part)
	for part in metal:
		part.set_instance_shader_parameter("seed", past.seed)
		part.set_instance_shader_parameter("rust_amount", lerpf(0.1, 0.7, (past.life as Vector4).z))
		part.set_instance_shader_parameter("history", past.life)


## The tow truck. Nothing dents it and nothing comes off it, so it's a few big
## pieces: far fewer to draw than the generated one.
static func build_truck(car: Node3D, body: MeshInstance3D, cabin: MeshInstance3D, details: Node3D, p: Dictionary, arch: Vector4, rng: RandomNumberGenerator) -> void:
	var clean: Array[int] = [0, 0, 0, 0, 0, 0]  # it's the organisers', and all one colour
	for piece: Array in [[body, "Body"], [cabin, "Cabin"]]:
		_wear(piece[0], TRUCK, piece[1], clean)
		piece[0].transform = Transform3D.IDENTITY
		piece[0].set_surface_override_material(0, null)
	details.add_child(_part(TRUCK, "PaintTrim", "Fittings", clean))
	details.add_child(_lamps(TRUCK, "Lamps"))
	var room := p.duplicate(true)
	room.cabin["half_width"] = float(p.cabin.half_width) - 0.06
	room.cabin["length"] = float(p.cabin.length) - 0.08
	room["photoreal"] = true
	CabInterior.install(details, null, room, arch, true, rng)


## Modelled wheels in place of those CarBodyBuilder.dress_wheels fitted, which has
## also picked their colour, tyres and which of them kept their cover.
static func dress_wheels(car: Node3D) -> void:
	var style: int = TRUCK if (car as Car).truck_body else (car as Car).body_style
	var made: Dictionary = BODIES[style]
	var size := _wheel_size((car as DHVehicle).wheel_radius, CarBodyBuilder.SIZES.get(style, {}))
	for wheel: String in CarBodyBuilder.WHEEL_NAMES:
		var tire := car.get_node_or_null("Wheels/%s/Tire" % wheel) as MeshInstance3D
		if tire == null:
			continue
		var look: Vector2 = tire.get_instance_shader_parameter("wheel_look")
		# Covers fly off at the first good knock, and good wheels get sold.
		var kept: bool = (look.x > 0.5 or made.get("capped", false)) and hash(str(car.name) + wheel) % 100 >= COVERS_LOST
		tire.mesh = mesh_of(made.wheel, style) if kept and has_mesh(made.wheel, style) else mesh_of("WheelSteel")
		tire.material_override = _wheel_look()
		# Modelled with its outside to the right.
		tire.transform = Transform3D(Basis(Vector3.UP, PI if wheel.ends_with("L") else 0.0).scaled(size), Vector3.ZERO)


## How a modelled wheel is stretched: to its radius, and where a style's are
## narrower for their height than a road car's, to its `wheel_width`.
static func _wheel_size(radius: float, sizes: Dictionary) -> Vector3:
	var tall := radius / WHEEL_RADIUS
	return Vector3(float(sizes.wheel_width) / WHEEL_WIDTH if sizes.has("wheel_width") else tall, tall, tall)


static func _wheel_look() -> ShaderMaterial:
	if _wheel_material == null:
		_wheel_material = ShaderMaterial.new()
		_wheel_material.shader = WHEEL_SHADER
		for map: String in ["flakes", "marks", "rust_map", "mud_map", "mud_normal"]:
			_wheel_material.set_shader_parameter(map, load(FOLDER + MAPS[map] + ".png"))
		_wheel_material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	return _wheel_material


## The material all of a style's metal is drawn with; `art` is a paint job's sheet.
static func material(art: Texture2D = null, style := CarBodyBuilder.Style.SEDAN) -> ShaderMaterial:
	var key := [style, art, ultra()]
	if not _materials.has(key):
		var look: Dictionary = BODIES[style]
		var made := ShaderMaterial.new()
		made.shader = SHADER_ULTRA if ultra() else SHADER
		for map: String in MAPS:
			made.set_shader_parameter(map, load(FOLDER + MAPS[map] + ".png"))
		for sheet: String in ["normal", "mask"]:
			made.set_shader_parameter("sheet_" + sheet, load("%s%s_%s.png" % [FOLDER, look.sheets, sheet]))
		for value: String in ["joints", "heights", "stripes", "two_tone", "cab_sheet", "small_sheet", "small_scale", "wood", "lid"]:
			if look.has(value):
				made.set_shader_parameter(value, look[value])
		if ultra():
			made.set_shader_parameter("lamplit", _lamplight)
		made.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		made.set_shader_parameter("plate_glyphs", load(FOLDER + "plate.png"))
		made.set_shader_parameter("digits", load("res://assets/textures/numbers/digits.png"))
		if art != null:
			made.set_shader_parameter("art", art)
		_materials[key] = made
	return _materials[key]


## Tells Ultra's paint how much of this round's light is floodlights, 0 to 1.
static func under_lamps(share: float) -> void:
	_lamplight = share
	for made: ShaderMaterial in _materials.values():
		if made.shader == SHADER_ULTRA:
			made.set_shader_parameter("lamplit", share)


## What else of a modelled car takes the mud and snow, by its path from the car:
## its lamps, mirrors and exhaust are drawn with these shaders too.
static func also_dirty(car: Node3D) -> Array:
	var body := car.get_node_or_null(^"Body")
	if body == null or not body.has_meta("photoreal"):
		return []
	return ["Details/Lamps", "Details/FrontBumper/Lamps", "Details/MirrorL/PaintTrim", "Details/MirrorR/PaintTrim", "Details/Exhaust/PaintTrim"]


## A modelled car's plastic bumpers: in the car's colour, whoever painted it
## didn't stop at them.
static func covers_of(car: Node3D) -> Array[MeshInstance3D]:
	var covers: Array[MeshInstance3D] = []
	for path in ["Details/FrontBumper/PaintTrim", "Details/RearBumper/PaintTrim"]:
		var skin := car.get_node_or_null(path) as MeshInstance3D
		if skin != null and skin.has_meta("photoreal") and BODIES[skin.get_meta("photoreal")].get("cover", false):
			covers.append(skin)
	return covers


static func forget_art(art: Texture2D) -> void:
	for style: int in BODIES:
		_materials.erase([style, art, false])
		_materials.erase([style, art, true])


static func lamp_material() -> ShaderMaterial:
	if _lamp_material == null:
		_lamp_material = ShaderMaterial.new()
		_lamp_material.shader = LAMP_SHADER
		_lamp_material.set_shader_parameter("marks", load(FOLDER + "marks.png"))
	return _lamp_material


static func cab_material() -> ShaderMaterial:
	if _cab_material == null:
		_cab_material = ShaderMaterial.new()
		_cab_material.shader = CAB_SHADER
		for map: String in ["flakes", "rust_map", "rust_normal", "mud_map", "mud_normal"]:
			_cab_material.set_shader_parameter(map, load(FOLDER + MAPS[map] + ".png"))
		for map: String in ["vinyl", "weave"]:
			_cab_material.set_shader_parameter(map, load(FOLDER + map + ".png"))
		_cab_material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	return _cab_material


## A piece of the model, in car space, with coarser versions for a distance.
## They only leave out vertices, so they still fit once the metal is dented:
## DamageVisuals passes them on (see "lods").
static func mesh_of(title: String, style := CarBodyBuilder.Style.SEDAN) -> ArrayMesh:
	return _model(style)[title]


static func has_mesh(title: String, style: int) -> bool:
	return _model(style).has(title)


static func _model(style: int) -> Dictionary:
	var model: String = BODIES[style].model
	if not _meshes.has(model):
		_meshes[model] = meshes_in("%s%s.glb" % [FOLDER, model])
	return _meshes[model]


## Starts reading the files of these body styles in the background, while
## something else is being built. Call prepared() when the cars are done.
static func prepare(styles: Array) -> void:
	for style in styles:
		if not BODIES.has(style) or _meshes.has(BODIES[style].model):
			continue
		for path in files_of(style):
			if path not in _reading and ResourceLoader.load_threaded_request(path) == OK:
				_reading.append(path)


## Takes in what prepare() began; cars built since share it.
static func prepared() -> void:
	for path in _reading:
		ResourceLoader.load_threaded_get(path)
	_reading.clear()


static func files_of(style: int) -> Array[String]:
	var look: Dictionary = BODIES[style]
	return ["%s%s.glb" % [FOLDER, look.model], "%s%s_normal.png" % [FOLDER, look.sheets], "%s%s_mask.png" % [FOLDER, look.sheets]]


static func meshes_in(model: String) -> Dictionary:
	var names: Array[String] = []
	var shapes := []
	var scene := (load(model) as PackedScene).instantiate()
	for node: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		names.append(str(node.name))
		shapes.append(node.mesh.surface_get_arrays(0))
	scene.free()
	# Coarser versions take a while to work out, and need nothing of the
	# graphics card, so every core can do some.
	var lods: Array[Dictionary] = []
	for i in shapes.size():
		lods.append({})
	var work := WorkerThreadPool.add_group_task(func(i: int) -> void: _find_lods(shapes[i], lods[i]), shapes.size(), -1, true, "Coarser car parts")
	WorkerThreadPool.wait_for_group_task_completion(work)
	var found := {}
	for i in shapes.size():
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, shapes[i], [], lods[i])
		mesh.set_meta("lods", lods[i])
		found[names[i]] = mesh
	return found


## Adds to `lods` by how far off each may be, as a mesh takes them.
static func _find_lods(arrays: Array, lods: Dictionary) -> void:
	var maker := ImporterMesh.new()
	maker.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
	maker.generate_lods(25.0, 60.0, [])
	for i in maker.get_surface_lod_count(0):
		lods[maker.get_surface_lod_size(0, i)] = maker.get_surface_lod_indices(0, i)


static func _wear(instance: MeshInstance3D, style: int, title: String, kinds: Array[int]) -> void:
	instance.mesh = mesh_of(title, style)
	instance.set_meta("photoreal", style)
	instance.material_override = material(null, style)
	instance.set_instance_shader_parameter("side_panels", Vector4(kinds[0], kinds[1], kinds[2], kinds[3]))
	instance.set_instance_shader_parameter("panel", Vector4(0.0, 0.0, kinds[4], kinds[5]))


static func _part(style: int, title: String, mesh: String, kinds: Array[int]) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = title
	_wear(instance, style, mesh, kinds)
	return instance


static func _lamps(style: int, mesh: String) -> MeshInstance3D:
	var lenses := MeshInstance3D.new()
	lenses.name = "Lamps"
	lenses.mesh = mesh_of(mesh, style)
	lenses.material_override = lamp_material()
	lenses.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return lenses


static func _piece(details: Node3D, title: String, meshes: Array, meta: Dictionary) -> void:
	CarBodyBuilder._add_piece(details, title, meshes, meta)
