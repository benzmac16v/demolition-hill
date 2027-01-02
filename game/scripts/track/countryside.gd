# SPDX-License-Identifier: GPL-3.0-or-later
# What lies beyond the fairground: rolling farmland out to the horizon, with
# trees in groves near the fair and woods on the hills. It stands in front of
# the sky photograph's own horizon, which is only a blur a few pixels high.
class_name Countryside
extends Node3D

enum Kind { BROADLEAF, TALL, CONIFER }

const FARMLAND := preload("res://shaders/farmland.gdshader")
const LEAVES := preload("res://shaders/leaves.gdshader")
const FAR_LEAVES := preload("res://shaders/leaves_far.gdshader")
const SKY := preload("res://shaders/lowered_sky.gdshader")
## Metres beyond the fairground's edge (see _edge).
const HILLS_FROM := 95.0
const HILLS_TO := 1500.0
const GROVES_FROM := 38.0
## Trees less far out than this can be told from pictures (PhotoTrees).
const NEAR_TREES := 80.0
## Beyond this a tree is a few dozen pixels: far ones have fewer sprays.
const FAR := 190.0
const SECTORS := 12  # what's behind the camera isn't drawn
## Of the scanned trees near by, which throw shadows: each piece is drawn again
## for those, and its trees cost next to nothing.
const NEAR_SECTORS := 4

const GREENS := [Color(0.1, 0.15, 0.035), Color(0.075, 0.12, 0.03), Color(0.11, 0.15, 0.04), Color(0.085, 0.13, 0.05), Color(0.13, 0.145, 0.04)]
const PINES := [Color(0.035, 0.07, 0.03), Color(0.045, 0.08, 0.035), Color(0.03, 0.06, 0.035)]
const FROSTED := [Color(0.42, 0.47, 0.5), Color(0.3, 0.36, 0.37), Color(0.5, 0.54, 0.58)]

static var _materials := {}
static var _meshes := {}

var planted: Array[Vector3] = []

var _middle: Vector3
var _reach: Vector2
var _shape := FastNoiseLite.new()
var _folds: FastNoiseLite  # smaller valleys, in the photoreal trial
var _keep_clear: Array[Rect2] = []
var _far_trees := {}  # the scanned ones of each sector, for deepen()


## The middle of the fairground, and how far it goes from there in x and z.
func middle() -> Vector3:
	return _middle


func reach() -> Vector2:
	return _reach


## `plenty` is for graphics cards that can take twice the trees.
func build(track: RaceTrack, look: Dictionary, snowy: bool, plenty: bool) -> void:
	name = "Countryside"
	var bounds := track.bounds().grow(track.track_width * 0.5)
	_middle = Vector3(bounds.get_center().x, 0.0, bounds.get_center().y)
	_reach = bounds.size * 0.5 * sqrt(2.0)
	_shape.seed = 11
	_shape.frequency = 0.0021
	_shape.fractal_octaves = 3
	if Photoreal.on("ground"):
		_folds = FastNoiseLite.new()
		_folds.seed = 4
		_folds.frequency = 0.0021
		_folds.fractal_octaves = 3
	# Where people park, and round the Ferris wheel.
	_keep_clear = [Rect2(bounds.end.x, _middle.z - 65.0, 85.0, 135.0), Rect2(_middle.x - 34.0, bounds.position.y - 75.0, 68.0, 80.0)]
	if Photoreal.on("ground"):
		PhotoTrees.set_winter(snowy)
	_build_hills(snowy, look)
	_plant(snowy, plenty, look.lamps <= 0.0)
	_set_haze(_leafy(true), look)
	if Photoreal.on("ground"):
		_set_haze(PhotoTrees.material(true), look)


## The sky behind it all.
static func sky(panorama: Texture2D, energy: float, lowered_degrees: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SKY
	material.set_shader_parameter("panorama", panorama)
	material.set_shader_parameter("energy", energy)
	material.set_shader_parameter("lowered", deg_to_rad(lowered_degrees))
	return material


## What Ultra adds (see PhotoSky), after build(): woods and hedgerows filled
## out, thicker air, and in the dark the lamps of farms. Needs the ground trial.
func deepen(daytime: Conditions.Daytime, weather: Conditions.Weather, snowy: bool, toward_sun: Vector3) -> void:
	_add_woods(snowy)
	var hills := (get_node("Hills") as MeshInstance3D).material_override as ShaderMaterial
	hills.shader = load(PhotoSky.HILLS)
	var dark := daytime == Conditions.Daytime.NIGHT and weather == Conditions.Weather.CLEAR
	hills.set_shader_parameter("edge_light", Vector3(0.006, 0.008, 0.013) if dark else Vector3.ZERO)
	for material: ShaderMaterial in [hills, PhotoTrees.material(true)]:
		PhotoSky.air(material, daytime, weather, toward_sun)
	var lamps: float = PhotoSky.mood(daytime, weather).lamps
	if lamps > 0.0:
		add_child(PhotoSky.lamps(self, lamps))


## More trees on the hills, in the beds of the far ones that are there, so
## nothing more is drawn for them but the cards.
func _add_woods(snowy: bool) -> void:
	var woods := _woods(snowy)
	for sector: int in woods:
		var trees: Array = _far_trees.get(sector, []) + woods[sector]
		var there := get_node_or_null("Trees0_1_%d" % sector) as MultiMeshInstance3D
		if there == null:
			add_child(PhotoTrees.bed("Trees0_1_%d" % sector, trees, true))
		else:
			_fill(there.multimesh, trees)


## Thick where the woods are (PhotoSky.wood_at), and in rows where the fields
## meet: lists of PhotoTrees.pick() by sector.
func _woods(snowy: bool) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 53
	var woods := {}
	var left := PhotoSky.MORE_TREES / (2 if snowy else 1)  # bare ones cost more
	for attempt in left * 20:
		if left == 0:
			break
		var turn := rng.randf() * TAU
		var out := lerpf(FAR, 850.0, rng.randf())
		var at := ground_at(turn, out)
		var flat := Vector2(at.x, at.z)
		if attempt % 4 == 0:
			if PhotoGround.hedge_at(flat) > 4.0:
				continue
		elif PhotoSky.wood_at(flat) < 0.7:
			continue
		left -= 1
		planted.append(at)
		var kind := Kind.CONIFER if _shape.get_noise_2d(at.x * 2.0 + 300.0, at.z * 2.0) > 0.1 else Kind.BROADLEAF
		var sector := int(turn / TAU * SECTORS)
		if not woods.has(sector):
			woods[sector] = []
		woods[sector].append(PhotoTrees.pick(standing(at, kind, rng), kind, rng))
	return woods


static func _set_haze(material: ShaderMaterial, look: Dictionary) -> void:
	material.set_shader_parameter("haze_color", look.get("haze", look.fog_color))
	material.set_shader_parameter("haze", look.fog)


# --- Lie of the land --------------------------------------------------------------

## How far the fairground's edge, an ellipse round the track, is from its
## middle toward `turn`.
func _edge(turn: float) -> float:
	return 1.0 / sqrt(pow(cos(turn) / _reach.x, 2.0) + pow(sin(turn) / _reach.y, 2.0))


## The ground `out` metres beyond the fairground's edge.
func ground_at(turn: float, out: float) -> Vector3:
	var at := _middle + Vector3(cos(turn), 0.0, sin(turn)) * (_edge(turn) + out)
	var roll := _shape.get_noise_2d(at.x, at.z) * 0.5 + 0.5
	at.y = smoothstep(HILLS_FROM, 900.0, out) * (38.0 + 70.0 * roll * roll) - 0.4 * (1.0 - smoothstep(HILLS_FROM, HILLS_FROM + 12.0, out))
	if _folds != null:
		# Spurs and gullies: slopes that catch the sun or lie in the shade.
		at.y += smoothstep(HILLS_FROM + 40.0, 520.0, out) * (_folds.get_noise_2d(at.x, at.z) * 58.0 - 4.0)
	return at


func _build_hills(snowy: bool, look: Dictionary) -> void:
	var round_by := 144 if _folds == null else 288
	var rings := 26 if _folds == null else 60
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	for ring in rings + 1:
		var out := lerpf(HILLS_FROM, HILLS_TO, pow(float(ring) / rings, 1.6))
		for step in round_by:
			st.add_vertex(ground_at(TAU * step / round_by, out))
	for ring in rings:
		for step in round_by:
			var a := ring * round_by + step
			var b := ring * round_by + (step + 1) % round_by
			for index in [a, a + round_by, b, b, a + round_by, b + round_by]:
				st.add_index(index)
	st.generate_normals()
	var hills := MeshInstance3D.new()
	hills.name = "Hills"
	hills.mesh = st.commit()
	var material := ShaderMaterial.new()
	material.shader = FARMLAND
	if Photoreal.on("ground"):
		PhotoGround.farm(material)
	material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	material.set_shader_parameter("snow", 1.0 if snowy else 0.0)
	_set_haze(material, look)
	hills.material_override = material
	hills.set_meta(RayScene.APART, true)
	hills.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(hills)


# --- Trees ------------------------------------------------------------------------

## Swaying shadows have every lamp redraw its own each frame, so scanned trees
## only throw them in `daylight`. In winter that's only the nearest: the sun
## shines through the others.
func _plant(snowy: bool, plenty: bool, daylight: bool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var groves := FastNoiseLite.new()
	groves.seed = 5
	groves.frequency = 0.011
	var beds := {}
	var near := []  # scanned trees that get a mesh as well
	var scanned := Photoreal.on("ground")
	# Groves near by (the old snow level has its own wood there), then the hills.
	for stretch: Array in [[GROVES_FROM, FAR, 0 if snowy and not scanned else (420 if plenty else 260), 0.08], [FAR, 800.0, 2400 if plenty else 1100, 0.26]]:
		var left: int = stretch[2]
		if scanned:
			left = int(left * ((PhotoTrees.MORE_IN_WINTER if snowy else PhotoTrees.MORE) if stretch[1] > FAR else 1.0))
		for attempt in left * 12:
			if left == 0:
				break
			var turn := rng.randf() * TAU
			var out := lerpf(stretch[0], stretch[1], pow(rng.randf(), 0.8))
			var at := ground_at(turn, out)
			# On the hills many of them stand in rows, where fields meet.
			var hedge: bool = scanned and stretch[1] > FAR and attempt % 3 != 0
			if hedge and PhotoGround.hedge_at(Vector2(at.x, at.z)) > 5.0:
				continue
			if not hedge and groves.get_noise_2d(at.x, at.z) < stretch[3]:
				continue
			if _keep_clear.any(func(rect: Rect2) -> bool: return rect.has_point(Vector2(at.x, at.z))):
				continue
			left -= 1
			planted.append(at)
			var kind := Kind.CONIFER if (snowy and not scanned) or groves.get_noise_2d(at.x * 0.4 + 900.0, at.z * 0.4) > 0.12 else (Kind.TALL if rng.randf() < 0.2 else Kind.BROADLEAF)
			# Scanned trees of all kinds are drawn together.
			var key := [0 if scanned else kind, out >= FAR, int(turn / TAU * (NEAR_SECTORS if scanned and out < FAR else SECTORS))]
			if not beds.has(key):
				beds[key] = []
			if not scanned:
				beds[key].append([standing(at, kind, rng), foliage(kind, snowy, rng)])
				continue
			var close := plenty and out < NEAR_TREES and near.size() < PhotoTrees.MOST_NEAR
			beds[key].append(PhotoTrees.pick(standing(at, kind, rng), kind, rng, close))
			if beds[key].back()[1].a >= 100.0:  # it gets a mesh
				near.append(beds[key].back())
	for bed in PhotoTrees.meshes("Trees_near", near, daylight and not snowy):
		add_child(bed)
	for key: Array in beds:
		if scanned:
			if key[1]:
				_far_trees[key[2]] = beds[key]
			add_child(PhotoTrees.bed("Trees%d_%d_%d" % [key[0], int(key[1]), key[2]], beds[key], true, daylight and not key[1] and not snowy))
			continue
		add_child(bed("Trees%d_%d_%d" % [key[0], int(key[1]), key[2]], tree(key[0], key[1]), beds[key], true))


## A tree of that kind, rooted at `at`.
static func standing(at: Vector3, kind: Kind, rng: RandomNumberGenerator) -> Transform3D:
	var tall := rng.randf_range(7.5, 13.0) if kind != Kind.TALL else rng.randf_range(12.0, 17.0)
	var wide := tall * rng.randf_range(0.85, 1.15)
	return Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(wide, tall, wide)), at)


static func foliage(kind: Kind, snowy: bool, rng: RandomNumberGenerator) -> Color:
	var from: Array = FROSTED if snowy else (PINES if kind == Kind.CONIFER else GREENS)
	return (from[rng.randi() % from.size()] as Color) * rng.randf_range(0.8, 1.2)


## `trees` is a list of [transform, colour], drawn in one go; `beyond` the
## fairground they have the haze of the hills.
static func bed(title: String, mesh: Mesh, trees: Array, beyond := false) -> MultiMeshInstance3D:
	var all := MultiMesh.new()
	all.transform_format = MultiMesh.TRANSFORM_3D
	all.use_custom_data = true
	all.mesh = mesh
	_fill(all, trees)
	var instance := MultiMeshInstance3D.new()
	instance.name = title
	instance.multimesh = all
	instance.material_override = _leafy(beyond)
	instance.set_meta(RayScene.APART, true)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return instance


static func _fill(all: MultiMesh, trees: Array) -> void:
	all.instance_count = trees.size()
	for i in trees.size():
		all.set_instance_transform(i, trees[i][0])
		all.set_instance_custom_data(i, trees[i][1])


## One metre tall, for bed().
static func tree(kind: Kind, far: bool) -> ArrayMesh:
	var key := [kind, far]
	if not _meshes.has(key):
		_meshes[key] = _grow(kind, far)
	return _meshes[key]


static func _grow(kind: Kind, far: bool) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3 + kind
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sides := 3 if far else 6
	for k in sides:
		var a := Vector3(cos(TAU * k / sides), 0.0, sin(TAU * k / sides))
		var b := Vector3(cos(TAU * (k + 1) / sides), 0.0, sin(TAU * (k + 1) / sides))
		st.set_color(Color(0.7, 0.0, 0.0))
		for corner in [[a * 0.024, a], [a * 0.01 + Vector3.UP * 0.7, a], [b * 0.024, b], [b * 0.024, b], [a * 0.01 + Vector3.UP * 0.7, a], [b * 0.01 + Vector3.UP * 0.7, b]]:
			st.set_uv(Vector2.ZERO)
			st.set_normal(corner[1])
			st.add_vertex(corner[0])
	var sprays := 30 if far else 170
	var boughs: Array[Vector4] = [Vector4(0.0, 0.76, 0.0, 0.2)]
	var spread := 0.19 if kind == Kind.BROADLEAF else 0.07
	for k in 7:
		var turn := k * 2.39996 + rng.randf_range(-0.4, 0.4)
		var out := spread * rng.randf_range(0.7, 1.25)
		boughs.append(Vector4(cos(turn) * out, lerpf(0.34, 0.72, k / 6.0) + rng.randf_range(-0.04, 0.04), sin(turn) * out, rng.randf_range(0.13, 0.19) * (1.0 if kind == Kind.BROADLEAF else 0.75)))
	for i in sprays:
		var turn := i * 2.39996 + rng.randf_range(-0.3, 0.3)
		var up := (i + 0.5) / sprays
		var middle: Vector3
		var core: Vector3
		var size: float
		var depth := sqrt(rng.randf_range(0.35, 1.0))
		if kind == Kind.CONIFER:
			# Boughs in a cone, drooping.
			var out := (1.0 - up) * 0.2 + 0.015
			middle = Vector3(cos(turn) * out * depth, lerpf(0.12, 0.95, up), sin(turn) * out * depth)
			core = Vector3(0.0, middle.y - out * 0.6, 0.0)
			size = lerpf(0.13, 0.05, up)
		else:
			# Round heads of leaves on a few boughs, so the outline's uneven.
			var bough: Vector4 = boughs[i % boughs.size()]
			var y := rng.randf_range(-0.8, 1.0)
			var flat := sqrt(1.0 - y * y)
			core = Vector3(bough.x, bough.y, bough.z)
			middle = core + Vector3(cos(turn) * flat, y * 0.85, sin(turn) * flat) * bough.w * depth
			core = core.lerp(Vector3(0.0, 0.5, 0.0), 0.6)
			size = 0.085
		if far:
			size *= 1.75
		size *= rng.randf_range(0.8, 1.2)
		var normal := (middle - core).normalized()
		# Sprays lie every way, or a crown shows as flat plates from some side.
		var facing := (normal + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.6, 0.6), rng.randf_range(-1, 1))).normalized()
		var right := facing.cross(Vector3.UP if absf(facing.y) < 0.95 else Vector3.RIGHT).normalized().rotated(facing, rng.randf_range(-0.6, 0.6))
		var over := right.cross(facing)
		var light := clampf(depth * lerpf(0.62, 1.0, (normal.y + 1.0) * 0.5) * rng.randf_range(0.8, 1.1), 0.0, 1.0)
		st.set_color(Color(light, 1.0, 0.0))
		var corners := [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]
		for c: Vector2 in corners:
			var offset := (right * c.x + over * c.y) * size
			st.set_uv(Vector2(c.x * 0.5 + 0.5, 0.5 - c.y * 0.5))
			st.set_normal((normal + offset * 2.0 / size * 0.2).normalized())
			st.add_vertex(middle + offset)
	return st.commit()


static func _leafy(beyond: bool) -> ShaderMaterial:
	if _materials.is_empty():
		var spray := ImageTexture.create_from_image(_spray())
		for shader: Shader in [LEAVES, FAR_LEAVES]:
			var material := ShaderMaterial.new()
			material.shader = shader
			material.set_shader_parameter("leaves", spray)
			material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
			_materials[shader] = material
	return _materials[FAR_LEAVES if beyond else LEAVES]


## A spray of leaves, in greys: the tree gives it its colour.
static func _spray() -> Image:
	const SIZE := 128
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	image.fill(Color(0.5, 0.5, 0.5, 0.0))
	for leaf in 95:
		var spread := sqrt(rng.randf()) * SIZE * 0.44
		var turn := rng.randf() * TAU
		var middle := Vector2(cos(turn), sin(turn)) * spread + Vector2.ONE * SIZE * 0.5
		var along := Vector2.from_angle(turn + rng.randf_range(-1.1, 1.1))
		var long := rng.randf_range(5.0, 8.0)
		var grey := rng.randf_range(0.55, 0.95) * lerpf(0.75, 1.0, float(leaf) / 95.0)
		for y in range(maxi(0, int(middle.y - long)), mini(SIZE, int(middle.y + long) + 2)):
			for x in range(maxi(0, int(middle.x - long)), mini(SIZE, int(middle.x + long) + 2)):
				var off := Vector2(x, y) - middle
				var u := off.dot(along) / long
				var v := off.cross(along) / (long * 0.42)
				if absf(v) < 1.0 - u * u:
					image.set_pixel(x, y, Color(grey, grey, grey * 0.9, 1.0))
	image.generate_mipmaps()
	return image
