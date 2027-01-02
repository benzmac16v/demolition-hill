# SPDX-License-Identifier: GPL-3.0-or-later
# Visual side of a car: places the wheel meshes from the native sim and holds
# the paint colour. Physics lives in DHVehicle (C++), driven by notifications,
# so overriding _ready/_physics_process here is safe.
class_name Car
extends DHVehicle

signal horn_pressed(down: bool)

## Origin height a sedan is set down from, metres above the ground.
const DROP_HEIGHT := 0.8
const WHEEL_NODES := ["Wheels/FL", "Wheels/FR", "Wheels/RL", "Wheels/RR"]
const DAMAGE_VISUALS := preload("res://scripts/vehicle/damage_visuals.gd")
## Steel wheels: primer, black, rusty, white.
const RIM_TONES := [Color(0.3, 0.3, 0.31), Color(0.05, 0.05, 0.05), Color(0.3, 0.17, 0.1), Color(0.7, 0.7, 0.68)]
## Mud gained per metre driven: a full coat after about two laps.
const DIRT_PER_METRE := 1.0 / 800.0
## Wet clay sticks faster, by surface; pavement and grass leave cars alone.
const MUD_RATE := {0: 0.7, 1: 1.0, 2: 2.2}

## How fast snow packs on, per metre driven on packed (8) and loose (9) snow,
## as a share of what there's still room for: most of a coat in two laps.
const SNOW_PER_METRE := {8: 1.0 / 800.0, 9: 1.0 / 420.0}
## A slide throws up this much more.
const SLIDE_SNOW := 2.0
## Share of it a hard hit knocks off.
const KNOCKED_OFF := 0.35

## Damage zones (DHVehicle.get_zone_health).
## Side glass is gone once the door has less health than this.
const GLASS_HOLDS := 85.0
enum Zone { FRONT, REAR, LEFT, RIGHT, ENGINE, RADIATOR, WHEEL_FL, WHEEL_FR, WHEEL_RL, WHEEL_RR }

@export var paint := Color(0.55, 0.12, 0.08):
	set(value):
		paint = value
		_apply_paint()

## Which car (see CarCatalog), or -1 to keep the scene's meshes.
@export var body_style := -1
## Number painted on the doors and roof.
@export var number := 0
## What's bolted on (AccessoryCatalog numbers). Set before adding the car.
var accessories: Array = []
## Its paint job (PaintCatalog), or -1 for plain paint. Set before adding the car.
var job := -1
## Its horn (HornCatalog), or -1 for the one it came with. Set before adding the car.
var horn_sound := -1
## Add engine, tyre and crash sounds.
@export var audio_enabled := true
## Tow truck body (CarBodyBuilder.build_pickup) instead of a derby car.
@export var truck_body := false

## Show dents and smoke even when the damage simulation is off (network
## clients, where the host simulates damage and replicates it).
var show_damage := false
## Set on a network client from the host's word, which has no pedals to go
## by for other cars: this car is braking.
var remote_braking := false
## On a network client too: how the host has this car's engine turning. Shown
## while the car is moved for it (on the trailer, wrecked) and doesn't run here.
var told_rpm := 0.0
var told_gear := 1
## Somebody's pressing the horn. Whoever drives says so; see is_honking().
var horn := false:
	set(value):
		if horn != value:
			horn = value
			horn_pressed.emit(value)
## Side windows, if it has any. Derby cars had theirs knocked out before they
## were let in (docs/ASSUMPTIONS.md 53), so none of ours do.
var side_glass := false

var _wheels: Array[Node3D] = []
var _damage_visuals: Node
## 0 (clean) to 1 (caked), shown by the paint and tyre shaders.
var dirt := 0.2
## 0 to 1 likewise: snow packed on.
var snow := 0.0
const GRIME_SECONDS := 0.5
# Staggered, as in CarEffects: a whole field's at once is felt.
var _grime_timer := fposmod(get_instance_id() * 0.618034, 1.0) * GRIME_SECONDS
## Bumpers, liners and running gear, which take the snow but not the mud.
var _snow_catchers: Array[GeometryInstance3D] = []


func _ready() -> void:
	add_to_group(TrackWear.GROUP)
	for path in WHEEL_NODES:
		_wheels.append(get_node(path) as Node3D)
	if body_style >= 0:
		CarSpecs.apply(self, body_style)
		CarBodyBuilder.build(self, body_style, number, hash(name) ^ number)
		if not CarCatalog.is_monster(body_style):  # no roof racks or paint sheets for those
			Accessories.install(self)
			PaintSheet.apply(self)
	elif truck_body:
		CarBodyBuilder.build_pickup(self, hash(name))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(name) ^ number
	dirt = rng.randf_range(0.2, 0.5)
	if not CarCatalog.is_monster(body_style):
		CarBodyBuilder.dress_wheels(self, RIM_TONES[rng.randi_range(0, RIM_TONES.size() - 1)], CarBodyBuilder.wheel_look(body_style), rng, tires)
	if PhotorealCar.wanted(PhotorealCar.TRUCK if truck_body else body_style):
		PhotorealCar.dress_wheels(self)
	impacted.connect(_shake_off)
	if audio_enabled:
		var audio := CarAudio.new()
		audio.name = "Audio"
		audio.engine_sound = CarAudio.voice_for(body_style, truck_body, hash(name) ^ number)
		add_child(audio)
		if body_style >= 0:
			CarHorn.install(self)
	var effects := CarEffects.new()
	effects.name = "Effects"
	add_child(effects)
	var lights := CarLights.new()
	lights.name = "Lights"
	add_child(lights)
	if damage_enabled or show_damage:
		_damage_visuals = DAMAGE_VISUALS.new()
		_damage_visuals.name = "DamageVisuals"
		if body_style >= 0:
			_damage_visuals.half_length = CarCatalog.length_of(body_style) * 0.5
			_damage_visuals.half_width = body_size.x * 0.5
		add_child(_damage_visuals)
		var loose := LooseParts.new()
		loose.name = "LooseParts"
		add_child(loose)
	# What came off other cars is in the way. The truck only shoves it.
	wheel_collision_mask &= ~(DroppedParts.STANDING | (DroppedParts.LAYER if truck_body else 0))
	if not truck_body:
		ready.connect(_mind_dropped_parts, CONNECT_ONE_SHOT)
	_apply_paint()
	if PhotorealCar.wanted(body_style):
		CarShadow.install(self)
	if body_style >= 0:
		WindowGesture.install(self)
	var twist := BodyTwist.new()
	twist.name = "BodyTwist"
	add_child(twist)


## The horn sounds: pressed, and there's life in the battery. A wreck's is as
## dead as its engine.
func is_honking() -> bool:
	return horn and is_alive()


## Nothing between the driver's hand and the open air.
func is_window_open() -> bool:
	return not side_glass or get_zone_health(Zone.LEFT) < GLASS_HOLDS


## Once the crumple zones have made up what they look for, which leaves this out.
func _mind_dropped_parts() -> void:
	collision_mask |= DroppedParts.LAYER | DroppedParts.STANDING


func _process(delta: float) -> void:
	var bent := damage_enabled or show_damage
	for i in _wheels.size():
		var xf := get_wheel_transform(i)
		if bent:
			xf = _bend_wheel(xf, i)
		_wheels[i].transform = xf
	_update_grime(delta)


## A hammered wheel sits crooked: the top leans in. A simulated car's
## transform already has it pointing out of line; one that's only shown (a
## remote player's, the menu's) gets that here.
func _bend_wheel(xf: Transform3D, index: int) -> Transform3D:
	var wear := 1.0 - clampf(get_zone_health(Zone.WHEEL_FL + index) / 100.0, 0.0, 1.0)
	if wear < 0.15:
		return xf
	var side := -1.0 if xf.origin.x < 0.0 else 1.0
	var camber := Basis(Vector3.BACK, side * wear * 0.16)
	var toe := Basis(Vector3.UP, -side * wear * (0.07 if index < 2 else 0.035)) if freeze else Basis.IDENTITY
	return Transform3D(toe * camber * xf.basis, xf.origin)


## For the dials: a dead engine stands still, whatever the gearbox does.
func shown_rpm() -> float:
	if not is_alive():
		return 0.0
	return told_rpm if freeze else get_engine_rpm()


func shown_gear() -> int:
	return told_gear if freeze else get_gear()


## How far above the ground a car of `style` is set down, metres: just over
## where it comes to rest. From any higher a heavy one on small wheels lands on
## its belly and is wrecked before it has moved.
static func drop_height(style: int) -> float:
	return DROP_HEIGHT + CarCatalog.stands_higher(style)


## Puts the car upright at `xform` (raised slightly) and clears all motion.
func respawn(xform: Transform3D) -> void:
	var target := xform
	target.origin += Vector3.UP * drop_height(body_style)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, target)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, Vector3.ZERO)
	PhysicsServer3D.body_set_state(get_rid(), PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, Vector3.ZERO)
	reset_dynamics()
	reset_physics_interpolation()


## Sets off with old damage: the zones' health, and dents to match. Call once,
## straight after adding the car.
func arrive_damaged(health: PackedByteArray) -> void:
	set_damage_state(health)
	# First, so nobody spends time denting what isn't there.
	var loose := get_node_or_null(^"LooseParts") as LooseParts
	if loose != null:
		loose.already_lost()
	if _damage_visuals != null:
		_damage_visuals.batter(health)


func _apply_paint() -> void:
	var body := get_node_or_null("Body") as MeshInstance3D
	if body == null:
		return
	# One shared paint shader; this car's colour and grime are per instance.
	# Built bodies are seen from inside too, once panels come off.
	var mat := CarBodyBuilder.art_material(body) if body_style >= 0 or body.has_meta("photoreal") else CarBodyBuilder.paint_material()
	body.material_override = mat
	body.set_instance_shader_parameter("paint", paint)
	# Built bodies have a painted cabin with open windows, seen from both sides.
	var cabin := get_node_or_null("Cabin") as MeshInstance3D
	if cabin != null and (body_style >= 0 or truck_body):
		cabin.material_override = CarBodyBuilder.art_material(cabin)
		cabin.set_surface_override_material(0, null)
		cabin.set_instance_shader_parameter("paint", paint)
	for lid in CarBodyBuilder.panels_of(self):
		lid.material_override = CarBodyBuilder.art_material(lid)
		lid.set_instance_shader_parameter("paint", paint)
		lid.set_instance_shader_parameter("tear_zone", Vector4(99.0, -99.0, 0.0, 0.0))
	for cover in PhotorealCar.covers_of(self):
		cover.material_override = CarBodyBuilder.art_material(cover)
	for trim in find_children("*PaintTrim", "MeshInstance3D", true, false):
		(trim as MeshInstance3D).set_instance_shader_parameter("paint", paint)
		if trim.has_meta("photoreal"):  # or every car would wear the same number plate
			(trim as MeshInstance3D).set_instance_shader_parameter("seed", body.get_instance_shader_parameter("seed"))
		if body_style >= 0 and CarBodyBuilder.is_modern(CarBodyBuilder.profile(body_style)):
			# Clearcoat over plastic: it peels but never rusts.
			(trim as MeshInstance3D).set_instance_shader_parameter("style_shape", Vector4(2.0, 2.0, 1.0, CarBodyBuilder.CLEARCOAT_FLAG))
			(trim as MeshInstance3D).set_instance_shader_parameter("rust_amount", 0.0)
			(trim as MeshInstance3D).set_instance_shader_parameter("seed", body.get_instance_shader_parameter("seed"))
	var cab := get_node_or_null("Details/Cab") as MeshInstance3D
	if cab != null:
		# Stripped to the metal, a cab is the colour of the car.
		cab.set_instance_shader_parameter("paint", paint)
	for under_hood: NodePath in [^"Details/EngineBay/Near", ^"Details/EngineBay/Far"]:
		if has_node(under_hood):
			(get_node(under_hood) as MeshInstance3D).set_instance_shader_parameter("paint", paint)
	for bright in find_children("Chrome", "MeshInstance3D", true, false):
		(bright as MeshInstance3D).set_instance_shader_parameter("seed", float(hash(name) % 97) * 0.1)
	for panel in find_children("BedPanel*", "MeshInstance3D", true, false):
		(panel as MeshInstance3D).set_instance_shader_parameter("paint", paint)
	if _damage_visuals != null:
		_damage_visuals.set_base_paint(paint)


## Mud and snow in one number, as the shaders want it (caked_snow.gdshaderinc).
static func coat(mud: float, packed: float) -> float:
	return roundf(clampf(packed, 0.0, 1.0) * 64.0) + clampf(mud, 0.0, 1.0) * 0.999


## How much snow is on the car after another `metres` with a wheel on `surface`.
static func snowed_on(packed: float, surface: int, metres: float, sliding: float) -> float:
	var rate: float = SNOW_PER_METRE.get(surface, 0.0) * (1.0 + clampf(sliding, 0.0, 1.0) * SLIDE_SNOW)
	return 1.0 - (1.0 - packed) * exp(-rate * metres)


func _shake_off(_point: Vector3, _normal: Vector3, impulse: float, _damage: float) -> void:
	snow *= 1.0 - KNOCKED_OFF * clampf(impulse / 30000.0, 0.0, 1.0)


func _set_snow_catchers() -> void:
	if _snow_catchers.is_empty():
		for node in find_children("*", "MeshInstance3D", true, false):
			var mesh := node as MeshInstance3D
			var material := mesh.material_override as ShaderMaterial
			if material == null and mesh.mesh != null and mesh.mesh.get_surface_count() > 0:
				material = mesh.get_active_material(0) as ShaderMaterial
			if material != null and material.shader.resource_path.get_file() in ["car_chrome.gdshader", "car_trim.gdshader", "running_gear.gdshader"]:
				_snow_catchers.append(mesh)
	for mesh in _snow_catchers:
		if is_instance_valid(mesh):
			mesh.set_instance_shader_parameter("snow", snow)


## Mud builds up as the car runs on the clay, from a lightly dusty start, and
## snow on the snow track from nothing.
func _update_grime(delta: float) -> void:
	var speed := absf(get_forward_speed())
	if speed < 1.0:
		return
	var rate: float = MUD_RATE.get(get_wheel_surface(0), 0.0) if is_wheel_in_contact(0) else 0.0
	dirt = minf(dirt + speed * delta * DIRT_PER_METRE * rate, 1.0)
	if is_wheel_in_contact(0) and SNOW_PER_METRE.has(get_wheel_surface(0)):
		snow = snowed_on(snow, get_wheel_surface(0), speed * delta, get_wheel_slip(0).length())
	_grime_timer -= delta
	if _grime_timer > 0.0:
		return
	_grime_timer = GRIME_SECONDS
	for path in ["Body", "Cabin", "Details/PaintTrim", "Details/FrontBumper/PaintTrim", "Details/RearBumper/PaintTrim"] + PhotorealCar.also_dirty(self):
		var mesh := get_node_or_null(path) as MeshInstance3D
		if mesh != null:
			mesh.set_instance_shader_parameter("dirt_amount", coat(dirt * (0.5 if path == "Cabin" else 1.0), snow))
	for panel in CarBodyBuilder.panels_of(self):
		panel.set_instance_shader_parameter("dirt_amount", coat(dirt, snow))
	if snow > 0.0:
		_set_snow_catchers()
	for wheel in CarBodyBuilder.WHEEL_NAMES:
		var tire := get_node_or_null("Wheels/%s/Tire" % wheel) as MeshInstance3D
		if tire != null:
			tire.set_instance_shader_parameter("dirt_amount", coat(0.3 + dirt * 0.7, snow))
