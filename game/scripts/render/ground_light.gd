# SPDX-License-Identifier: GPL-3.0-or-later
# Light off the ground, on the Ultra preset: what stands on the track is lit
# from below by the clay round it, in the clay's colour and only where sun or
# floodlights reach it, and cars keep the sky off the ground around them.
#
# As the round's own first frames are drawn behind the loading screen, a
# camera over the track takes one photo of the empty ground with the light on
# it. Each surface then looks up in that photo what lies below and in front of
# it (shaders/include/ground_light.gdshaderinc). Nothing is gathered over time
# or from the screen, so nothing lags, crawls or pops.
#
# Ray tracing finds all this out by itself: a round has one or the other.
class_name GroundLight
extends Node

## Metres of ground round the track that the photo takes in.
const MARGIN := 40.0
const PHOTO_PIXELS := 1024
## Anything taller is left out of the photo: roofs aren't ground.
const HEADROOM := 1.5
## Metres to a pixel of the lie of the land.
const HEIGHT_CELL := 4.0
## Share of the ground's light that counts, by day and under the lamps. The
## daylight sky is turned down to suit the camera too (Conditions: ambient).
const DAY_SHARE := 0.9
const LAMPLIT_SHARE := 2.5
const MAX_CARS := 24
## Clearance under a car, and how much smaller its box is than all that
## sticks out of it.
const CLEARANCE := 0.25
const TRIM := Vector3(0.94, 1.0, 0.96)
## Cars are on this layer alone while the photo is taken, which its camera and
## the shadows leave out: they won't stay where they are.
const CAR_LAYER := 1 << 18
## The brightest that counts towards the sky's mean: not the sun or moon in it.
const SKY_CAP := 4.0

var _round: Node3D
var _track: RaceTrack
var _environment: Environment
## [body, the middle of its box in its own space, half its size]
var _boxes: Array = []
var _cars := Image.create_empty(MAX_CARS, 4, false, Image.FORMAT_RGBAF)
var _cars_texture: ImageTexture
## What the shaders are told: see ground_light.gdshaderinc.
var _light := Vector4.ZERO


static func attach(round_scene: Node3D, track: RaceTrack, environment: Environment, sun: DirectionalLight3D) -> GroundLight:
	var light := GroundLight.new()
	light.name = "GroundLight"
	light._round = round_scene
	light._track = track
	light._environment = environment
	light._read_sky(sun)
	round_scene.add_child(light)
	return light


func _ready() -> void:
	process_priority = 1000  # after everything that moves
	_cars_texture = ImageTexture.create_from_image(_cars)
	_tell(&"cars", _cars_texture)
	_tell(&"light", Vector4.ZERO)
	if DisplayServer.get_name() != "headless":
		_take_photo.call_deferred()


func _exit_tree() -> void:
	_tell(&"light", Vector4.ZERO)


func _process(_delta: float) -> void:
	if _light.x <= 0.0:
		return
	var places: Array[Array] = []
	for entry in _boxes:
		if is_instance_valid(entry[0]) and entry[0].is_visible_in_tree():
			var at := (entry[0] as Node3D).get_global_transform_interpolated().orthonormalized()
			places.append([at.translated_local(entry[1]), entry[2]])
	note_cars(_cars, places)
	_cars_texture.update(_cars)
	_light.w = mini(places.size(), MAX_CARS)
	_tell(&"light", _light)


static func _tell(what: StringName, value: Variant) -> void:
	RenderingServer.global_shader_parameter_set("dh_ground_" + what, value)


## Writes down where cars are, each a transform to the middle of its box and
## half the box's size, as the shaders read it: a column each.
static func note_cars(sheet: Image, places: Array[Array]) -> void:
	for i in mini(places.size(), MAX_CARS):
		var at: Transform3D = places[i][0]
		var rows: Array[Vector3] = [at.origin, at.basis.x, at.basis.z, places[i][1]]
		for row in rows.size():
			sheet.set_pixel(i, row, Color(rows[row].x, rows[row].y, rows[row].z))


## The bodywork of a car as one box in its own space, off the ground by its
## clearance. Without a size if there's nothing to see of it.
static func box_of(car: Node3D) -> AABB:
	var whole := AABB()
	for mesh: MeshInstance3D in car.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null or not mesh.visible:
			continue
		var part := car.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb()
		whole = part if whole.size == Vector3.ZERO else whole.merge(part)
	if whole.size.y <= CLEARANCE * 2.0:
		return AABB()
	var size := (whole.size - Vector3(0.0, CLEARANCE, 0.0)) * TRIM
	return AABB(whole.get_center() + Vector3(0.0, CLEARANCE * 0.5, 0.0) - size * 0.5, size)


## The ground to take in: the track and some way round it, square.
static func area_of(bounds: Rect2) -> Rect2:
	var side := maxf(bounds.size.x, bounds.size.y) + MARGIN * 2.0
	return Rect2(bounds.get_center() - Vector2.ONE * side * 0.5, Vector2.ONE * side)


## How high the ground lies over `area`.
static func heights_of(track: RaceTrack, area: Rect2) -> Image:
	var count := ceili(area.size.x / HEIGHT_CELL)
	var image := Image.create_empty(count, count, false, Image.FORMAT_RF)
	var reach := track.track_width * 0.5 + RaceTrack.embankment_width(track.track_width, deg_to_rad(track.banking_degrees()))
	for row in count:
		for column in count:
			var at := area.position + (Vector2(column, row) + Vector2.ONE * 0.5) / count * area.size
			var coords := track.track_coords(Vector3(at.x, 0.0, at.y))
			if absf(coords.y) <= reach:
				image.set_pixel(column, row, Color(track.point_at(coords.x, coords.y).y, 0.0, 0.0))
	return image


## Mean brightness of the upper half of a sky panorama, over the sphere.
static func brightness_overhead(panorama: Image) -> float:
	var total := 0.0
	var weight := 0.0
	for row in 24:
		var polar := (row + 0.5) / 48.0
		for column in 48:
			var texel := panorama.get_pixel(int((column + 0.5) / 48.0 * panorama.get_width()), int(polar * panorama.get_height()))
			total += minf(texel.get_luminance(), SKY_CAP) * sin(polar * PI)
			weight += sin(polar * PI)
	return total / weight


## What the sky gives already: see lowered_sky.gdshader.
func _read_sky(sun: DirectionalLight3D) -> void:
	var sunny := sun != null and sun.light_energy > 1.0
	_tell(&"sun", _four(sun.global_basis.z.normalized() if sunny else Vector3.UP, 0.0))
	var even := Vector3.ZERO
	_light.z = 1.0
	var sky := _environment.sky.sky_material as ShaderMaterial if _environment.sky != null else null
	if sky != null:
		var ground = sky.get_shader_parameter("ground")
		if ground is Vector4:
			even = Vector3(ground.x, ground.y, ground.z) * ground.w
		var panorama := sky.get_shader_parameter("panorama") as Texture2D
		var image := panorama.get_image() if panorama != null else null
		if image != null:
			if image.is_compressed():
				image.decompress()
			_light.z = brightness_overhead(image) * float(sky.get_shader_parameter("energy"))
	_tell(&"even", _four(even, DAY_SHARE if sunny else LAMPLIT_SHARE))


static func _four(v: Vector3, w: float) -> Vector4:
	return Vector4(v.x, v.y, v.z, w)


func _take_photo() -> void:
	# ShaderPrep compiles everything first, a little at a time, with the round
	# itself left undrawn.
	await get_tree().process_frame
	while is_inside_tree() and get_viewport().disable_3d:
		await get_tree().process_frame
	if not is_inside_tree():
		return
	var area := area_of(_track.bounds())
	var heights := heights_of(_track, area)
	var highest := 0.0
	for height in heights.get_data().to_float32_array():
		highest = maxf(highest, height)
	for car: Node3D in _bodies():
		var box := box_of(car)
		if box.size.y > 0.0 and car is Car:
			_boxes.append([car, box.get_center(), box.size * 0.5])
	var view := _build_view(area, highest + HEADROOM)
	add_child(view)
	var changed := _clear_the_ground()
	await RenderingServer.frame_post_draw
	for change in changed:
		if is_instance_valid(change[0]):
			change[0].set(change[1], change[2])
	if not is_inside_tree():
		return
	var photo := view.get_texture().get_image()
	view.queue_free()
	photo.convert(Image.FORMAT_RGBAH)
	photo.generate_mipmaps()
	_tell(&"photo", ImageTexture.create_from_image(photo))
	_tell(&"heights", ImageTexture.create_from_image(heights))
	_tell(&"area", Vector4(area.position.x, area.position.y, 1.0 / area.size.x, 1.0 / area.size.y))
	_light.y = area.size.x / PHOTO_PIXELS
	_light.x = 1.0


## Everything that drives about.
func _bodies() -> Array[Node3D]:
	var bodies: Array[Node3D] = []
	bodies.assign(_round.find_children("*", "DHVehicle", true, false))
	return bodies


## A camera over the whole track, looking straight down, for light and not
## for looks: no haze, no tone curve.
func _build_view(area: Rect2, height: float) -> SubViewport:
	var view := SubViewport.new()
	view.size = Vector2i.ONE * PHOTO_PIXELS
	view.use_hdr_2d = true
	view.positional_shadow_atlas_size = 4096
	view.render_target_update_mode = SubViewport.UPDATE_ONCE
	var env := _environment.duplicate() as Environment
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.tonemap_exposure = 1.0
	for effect: StringName in [&"adjustment", &"glow", &"fog", &"volumetric_fog", &"ssr", &"ssao", &"ssil"]:
		env.set(effect + "_enabled", false)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = area.size.x
	camera.near = 0.05
	camera.far = height + 5.0
	camera.cull_mask = 0xfffff & ~CAR_LAYER
	camera.environment = env
	camera.compositor = Compositor.new()  # none of the game's own
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var middle := area.get_center()
	camera.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(middle.x, height, middle.y))
	camera.current = true
	view.add_child(camera)
	return view


## Takes what drives about out of the picture, and lets every floodlight throw
## its shadows in it however far off. Returns what to put back: [node,
## property, what it was].
func _clear_the_ground() -> Array[Array]:
	var changed: Array[Array] = []
	for body in _bodies():
		for thing: GeometryInstance3D in body.find_children("*", "GeometryInstance3D", true, false):
			changed.append([thing, &"layers", thing.layers])
			thing.layers = CAR_LAYER
	for light: Light3D in _round.find_children("*", "Light3D", true, false):
		changed.append([light, &"shadow_caster_mask", light.shadow_caster_mask])
		light.shadow_caster_mask &= ~CAR_LAYER
		changed.append([light, &"distance_fade_enabled", light.distance_fade_enabled])
		light.distance_fade_enabled = false
	return changed
