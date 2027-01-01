# SPDX-License-Identifier: GPL-3.0-or-later
# What the fair puts out in December: a big lit tree, a wood of small ones,
# snowmen, snow on everything that has a top, and more of it coming down.
# Visual only, like the rest of the fair.
class_name ChristmasDressing
extends Node3D

const SNOW := Color(0.8, 0.85, 0.92)
const PINE := Color(0.018, 0.05, 0.026)
const LIGHTS: Array[Color] = [Color(1.0, 0.08, 0.05), Color(0.1, 0.9, 0.2), Color(1.0, 0.72, 0.28), Color(0.95, 0.95, 1.0)]
const BIG_TREE := 15.0  # m tall
const FLAKES := 5000
const BALLS := [[0.42, 0.36], [0.31, 0.95], [0.22, 1.4]]  # a snowman's: radius, height
const FLAKE_BOX := Vector3(26.0, 9.0, 26.0)

## Whether the fair's own lamps are on: then nothing that sways throws shadows.
var lit_by_lamps := true

var _track: RaceTrack
var _bulbs: Material
var _flakes: GPUParticles3D
var _rng := RandomNumberGenerator.new()


## `bulbs` lights up a MultiMesh by its instance colours.
func build(track: RaceTrack, bulbs: Material, lit: bool, blizzard := false) -> void:
	_track = track
	_bulbs = bulbs
	_rng.seed = 25
	_build_big_tree(lit)
	if not Photoreal.on("ground"):  # there Countryside plants scanned ones
		_build_wood()
	_build_snowmen()
	_build_wall_snow()
	_build_flakes(blizzard)


func _process(_delta: float) -> void:
	# It snows wherever you're looking from.
	var camera := get_viewport().get_camera_3d()
	if camera != null and _flakes != null:
		_flakes.global_position = camera.global_position + Vector3.UP * 5.0


## A box of snow lying on something, `size` across.
func add_slab(parent: Node3D, size: Vector3, at: Transform3D) -> void:
	var slab := MeshInstance3D.new()
	slab.name = "Snow"
	if Photoreal.on("ground"):
		slab.mesh = PhotoChristmas.slab(size)
		slab.material_override = PhotoGround.snow_cap(0.12)
	else:
		var box := BoxMesh.new()
		box.size = size
		slab.mesh = box
		slab.material_override = SurfaceMaterials.fresh_snow()
	if Photoreal.on("ground"):
		# The roof under it is enough for the rays and throws the shadow.
		slab.set_meta(RayScene.APART, true)
		slab.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	slab.transform = at
	parent.add_child(slab)


## Antlers and a red nose for whoever pulls the trailer.
static func dress_truck(truck: Node3D) -> void:
	var nose := MeshInstance3D.new()
	nose.name = "RedNose"
	var ball := SphereMesh.new()
	ball.radius = 0.17
	ball.height = 0.34
	nose.mesh = ball
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(0.8, 0.02, 0.02)
	glow.roughness = 0.3
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.03, 0.02)
	glow.emission_energy_multiplier = 1.6
	nose.material_override = glow
	nose.position = Vector3(0.0, 0.12, -2.72)
	truck.add_child(nose)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var tine := CylinderMesh.new()
	tine.top_radius = 0.02
	tine.bottom_radius = 0.035
	tine.height = 1.0
	tine.radial_segments = 6
	tine.rings = 1
	for side in [-1.0, 1.0]:
		var root := Vector3(side * 0.62, 1.05, -0.35)
		var top := root + Vector3(side * 0.28, 0.72, 0.0)
		for limb in [[root, top], [root.lerp(top, 0.4), root.lerp(top, 0.4) + Vector3(-side * 0.16, 0.3, 0.0)],
				[root.lerp(top, 0.65), root.lerp(top, 0.65) + Vector3(side * 0.3, 0.2, 0.0)]]:
			var way: Vector3 = limb[1] - limb[0]
			var basis := Basis(Quaternion(Vector3.UP, way.normalized())) * Basis.from_scale(Vector3(1.0, way.length(), 1.0))
			st.append_from(tine, 0, Transform3D(basis, (limb[0] + limb[1]) * 0.5))
	var antlers := MeshInstance3D.new()
	antlers.name = "Antlers"
	antlers.mesh = st.commit()
	var hide := StandardMaterial3D.new()
	hide.albedo_color = Color(0.2, 0.11, 0.05)
	hide.roughness = 0.9
	antlers.material_override = hide
	truck.add_child(antlers)


# --- Trees --------------------------------------------------------------------

## Where the big tree has most room: the middle of the widest bit of infield,
## or outside an arena.
static func tree_place(track: RaceTrack) -> Vector3:
	var bounds := track.bounds()
	var best := Vector3.ZERO
	var most := 0.0
	for x in range(int(bounds.position.x), int(bounds.end.x), 3):
		for z in range(int(bounds.position.y), int(bounds.end.y), 3):
			var depth := track.infield_depth(Vector3(x, 0.0, z))
			if depth > most:
				most = depth
				best = Vector3(x, 0.0, z)
	if most > 5.0:
		return best
	return Vector3(bounds.get_center().x, 0.0, bounds.end.y + track.track_width * 0.5 + 24.0)


func _build_big_tree(lit: bool) -> void:
	var tree := Node3D.new()
	tree.name = "ChristmasTree"
	tree.position = tree_place(_track)
	add_child(tree)
	var photo := Photoreal.on("ground")
	if photo:
		PhotoChristmas.grow(tree, BIG_TREE, not lit_by_lamps)
	else:
		var branches := MeshInstance3D.new()
		branches.mesh = _conifer(9, 26)
		branches.scale = Vector3.ONE * BIG_TREE
		branches.material_override = _branches()
		tree.add_child(branches)
	var sphere := SphereMesh.new()
	sphere.radius = 0.045 if photo else 0.09
	sphere.height = sphere.radius * 2.0
	sphere.radial_segments = 6
	sphere.rings = 3
	var bulbs := MultiMesh.new()
	bulbs.transform_format = MultiMesh.TRANSFORM_3D
	bulbs.use_colors = true
	bulbs.mesh = sphere
	var strand := PhotoChristmas.strand(BIG_TREE) if photo else PackedVector3Array()
	bulbs.instance_count = strand.size() if photo else 320
	for i in bulbs.instance_count:
		if photo:
			bulbs.set_instance_transform(i, Transform3D(Basis.IDENTITY, strand[i]))
			bulbs.set_instance_color(i, PhotoChristmas.LIGHTS[i % PhotoChristmas.LIGHTS.size()])
			continue
		# Wound round it from the bottom up.
		var up := pow((i + 0.5) / bulbs.instance_count, 0.75)
		var turn := i * 0.37
		var out := (1.0 - up) * 0.31 * BIG_TREE + 0.1
		bulbs.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(cos(turn) * out, lerpf(0.13, 0.97, up) * BIG_TREE, sin(turn) * out)))
		bulbs.set_instance_color(i, LIGHTS[i % LIGHTS.size()])
	_add_multimesh("TreeLights", bulbs, _bulbs, tree)
	var star := MultiMesh.new()
	star.transform_format = MultiMesh.TRANSFORM_3D
	star.use_colors = true
	star.mesh = _star()
	star.instance_count = 1
	star.set_instance_transform(0, Transform3D(Basis.IDENTITY, Vector3.UP * (BIG_TREE + 0.5)))
	star.set_instance_color(0, Color(1.0, 0.75, 0.25))
	_add_multimesh("Star", star, _bulbs, tree)
	if lit:
		var glow := OmniLight3D.new()
		glow.light_color = Color(1.0, 0.72, 0.45)
		glow.light_energy = 4.0
		glow.omni_range = 24.0
		glow.position = Vector3(0.0, BIG_TREE * 0.45, 0.0)
		tree.add_child(glow)


## A wood round the fairground, thinning out where people park.
func _build_wood() -> void:
	var bounds := _track.bounds().grow(_track.track_width * 0.5)
	var places: Array[Transform3D] = []
	for attempt in 900:
		if places.size() >= 150:
			break
		var at := Vector3(_rng.randf_range(bounds.position.x - 75.0, bounds.end.x + 95.0), -0.1,
			_rng.randf_range(bounds.position.y - 75.0, bounds.end.y + 75.0))
		var gap := _track.track_coords(at)
		if _track.path.encloses(at) or absf(gap.y) < _track.track_width * 0.5 + 24.0:
			continue
		var parking := at.x > bounds.end.x and at.x < bounds.end.x + 55.0 and absf(at.z - bounds.get_center().y) < 52.0
		var wheel := absf(at.x - bounds.get_center().x) < 24.0 and at.z < bounds.position.y - 15.0 and at.z > bounds.position.y - 60.0
		if parking or wheel:
			continue
		var tall := _rng.randf_range(4.0, 10.0)
		places.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(tall * _rng.randf_range(0.8, 1.1), tall, tall)), at))
	var wood := MultiMesh.new()
	wood.transform_format = MultiMesh.TRANSFORM_3D
	wood.mesh = _conifer(6, 14)
	wood.instance_count = places.size()
	for i in places.size():
		wood.set_instance_transform(i, places[i])
	_add_multimesh("Wood", wood, _branches())


## A snow-laden conifer one metre tall: skirts of branches, white on top and
## dark underneath, over a trunk. `snow` can be some other colour for the top.
static func _conifer(skirts: int, points: int, snow := SNOW) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	for i in skirts:
		var low := lerpf(0.1, 0.84, float(i) / (skirts - 1))
		var top := minf(low + 0.95 / skirts + 0.09, 1.0)
		var reach := lerpf(0.31, 0.055, float(i) / (skirts - 1))
		var rim: Array[Vector3] = []
		for k in points * 2:
			var turn := TAU * (k + rng.randf_range(-0.2, 0.2)) / (points * 2)
			# Alternate tips and the gaps between them.
			var out := reach * (rng.randf_range(0.92, 1.1) if k % 2 == 0 else rng.randf_range(0.66, 0.78))
			rim.append(Vector3(cos(turn) * out, low - (0.022 if k % 2 == 0 else 0.0), sin(turn) * out))
		var under := Vector3(0.0, low + 0.03, 0.0)
		for k in rim.size():
			var a := rim[k]
			var b := rim[(k + 1) % rim.size()]
			var peak := Vector3(0.0, top, 0.0)
			var white := rng.randf_range(0.25, 1.0)
			for corner in [[peak, snow.lerp(PINE, 0.35)], [b, PINE.lerp(snow, white * 0.55)], [a, PINE.lerp(snow, white)]]:
				st.set_color(corner[1])
				st.add_vertex(corner[0])
			for corner in [under, a, b]:
				st.set_color(PINE * 0.5)
				st.add_vertex(corner)
	var trunk: Array[Vector3] = []
	for k in 6:
		trunk.append(Vector3(cos(TAU * k / 6.0), 0.0, sin(TAU * k / 6.0)) * 0.022)
	for k in 6:
		var a := trunk[k]
		var b := trunk[(k + 1) % 6]
		for corner in [a, a + Vector3.UP * 0.14, b, b, a + Vector3.UP * 0.14, b + Vector3.UP * 0.14]:
			st.set_color(Color(0.06, 0.035, 0.02))
			st.add_vertex(corner)
	st.generate_normals()
	return st.commit()


static func _branches() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.95
	material.metallic_specular = 0.2
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


## A five-pointed star standing up, seen from both sides.
static func _star() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for face in 2:
		for k in 10:
			var corners := [Vector3(0.0, 0.0, 0.16 * (1 - face * 2))]
			for n in [k, k + 1]:
				var out := 0.85 if n % 2 == 0 else 0.36
				corners.append(Vector3(sin(TAU * n / 10.0) * out, cos(TAU * n / 10.0) * out, 0.0))
			for corner in corners:
				st.set_color(Color.WHITE)
				st.set_normal(Vector3.BACK)
				st.add_vertex(corner)
	return st.commit()


# --- Snowmen and snow ---------------------------------------------------------

## Snowmen on the infield, watching the turns.
func _build_snowmen() -> void:
	var places: Array[Transform3D] = []
	for stretch in _track.stretches():
		if stretch[2] == 0.0:
			continue
		var side := -1.0 if stretch[2] > 0.0 else 1.0
		for t in [0.2, 0.5, 0.8]:
			var d: float = stretch[0] + stretch[1] * t + _rng.randf_range(-3.0, 3.0)
			if _track.faces_out(d, side) or not _track.has_wall(d, side):
				continue
			var xf := _track.upright_at(d, side * (_track.track_width * 0.5 + 3.4))
			var toward := _track.point_at(d, 0.0) - xf.origin
			toward.y = 0.0
			xf.basis = Basis.looking_at(toward, Vector3.UP).rotated(Vector3.UP, _rng.randf_range(-0.5, 0.5))
			places.append(xf.scaled_local(Vector3.ONE * _rng.randf_range(0.85, 1.35)))
	var men := MultiMesh.new()
	men.transform_format = MultiMesh.TRANSFORM_3D
	men.mesh = _snowman()
	men.instance_count = places.size()
	for i in places.size():
		men.set_instance_transform(i, places[i])
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.9
	_add_multimesh("Snowmen", men, material)
	if Photoreal.on("ground"):
		men.mesh = PhotoChristmas.snowman(_snowman(false))
		var made := get_child(-1) as MultiMeshInstance3D
		made.material_override = null
		men.mesh.surface_set_material(0, material)
		men.mesh.surface_set_material(1, PhotoGround.snow_cap(0.03))


## About 1.7 m, facing -Z: hat, carrot, coal and stick arms.
static func _snowman(balls := true) -> ArrayMesh:
	var parts := CarParts.new()
	var st := parts.paint
	var coal := Color(0.02, 0.02, 0.02)
	var stick := Color(0.09, 0.05, 0.03)
	var red := Color(0.45, 0.02, 0.02)
	for ball in BALLS if balls else []:
		_sphere(parts, Vector3(0.0, ball[1], 0.0), ball[0], SNOW)
	for side in [-1.0, 1.0]:
		_sphere(parts, Vector3(side * 0.08, 1.46, -0.195), 0.026, coal)
		_rod(parts, Vector3(side * 0.27, 1.02, 0.0), Vector3(side * 0.75, 1.32, -0.12), 0.02, 0.012, stick)
	for y in [0.82, 0.96, 1.1]:
		_sphere(parts, Vector3(0.0, y, -0.29 if y < 1.0 else -0.265), 0.028, coal)
	_rod(parts, Vector3(0.0, 1.4, -0.2), Vector3(0.0, 1.38, -0.44), 0.035, 0.004, Color(0.75, 0.2, 0.02))
	_rod(parts, Vector3(0.0, 1.2, 0.0), Vector3(0.0, 1.27, 0.0), 0.235, 0.225, red)
	parts.box(st, Vector3(0.1, 0.34, 0.03), Vector3(0.13, 1.06, -0.27), red)
	_rod(parts, Vector3(0.0, 1.56, 0.0), Vector3(0.0, 1.59, 0.0), 0.27, 0.27, coal)
	_rod(parts, Vector3(0.0, 1.59, 0.0), Vector3(0.0, 1.86, 0.0), 0.17, 0.18, coal)
	return st.commit()


static func _sphere(parts: CarParts, at: Vector3, radius: float, color: Color) -> void:
	var ball := SphereMesh.new()
	ball.radius = radius
	ball.height = radius * 1.9
	ball.radial_segments = 14
	ball.rings = 7
	parts.add_mesh(parts.paint, ball, Transform3D(Basis.IDENTITY, at), color)


static func _rod(parts: CarParts, from: Vector3, to: Vector3, start: float, end: float, color: Color) -> void:
	var rod := CylinderMesh.new()
	rod.bottom_radius = start
	rod.top_radius = end
	rod.height = from.distance_to(to)
	rod.radial_segments = 10
	rod.rings = 1
	parts.add_mesh(parts.paint, rod, Transform3D(Basis(Quaternion(Vector3.UP, (to - from).normalized())), (from + to) * 0.5), color)


## A rounded cap of snow along the top of every wall.
func _build_wall_snow() -> void:
	if Photoreal.on("ground"):
		_cap_walls(PhotoChristmas.wall_cap(_track.wall_thickness), PhotoGround.snow_cap())
		return
	var half := _track.wall_thickness * 0.5 + 0.03
	var profile: Array[Vector2] = []
	for i in 7:
		var turn := PI * i / 6.0
		profile.append(Vector2(cos(turn) * half, sin(turn) * 0.13 - 0.02))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(0)
	for i in profile.size() - 1:
		var a := Vector3(profile[i].x, profile[i].y, 0.5)
		var b := Vector3(profile[i + 1].x, profile[i + 1].y, 0.5)
		var away := Vector3(0.0, 0.0, -1.0)
		for corner in [a, b, a + away, b, b + away, a + away]:
			st.add_vertex(corner)
	st.generate_normals()
	_cap_walls(st.commit(), SurfaceMaterials.fresh_snow())


## One `piece`, a metre long, on each piece of wall.
func _cap_walls(piece: Mesh, material: Material) -> void:
	var caps := MultiMesh.new()
	caps.transform_format = MultiMesh.TRANSFORM_3D
	caps.mesh = piece
	caps.instance_count = _track.wall_places.size()
	var top := (_track.wall_height + RaceTrack.WALL_FOOTING) * 0.5
	for i in caps.instance_count:
		caps.set_instance_transform(i, _track.wall_places[i].translated_local(Vector3.UP * top))
	_add_multimesh("WallSnow", caps, material)


## `blizzard`: what rain turns into this cold.
func _build_flakes(blizzard: bool) -> void:
	_flakes = GPUParticles3D.new()
	_flakes.name = "Flakes"
	_flakes.amount = maxi(200, int(FLAKES * CarEffects.density * (2.0 if blizzard else 1.0)))
	_flakes.lifetime = 7.0
	_flakes.preprocess = 7.0
	_flakes.local_coords = false
	_flakes.visibility_aabb = AABB(-FLAKE_BOX * 1.5, FLAKE_BOX * 3.0)
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = FLAKE_BOX
	process.direction = Vector3(0.25, -1.0, 0.1)
	process.spread = 14.0
	process.initial_velocity_min = 1.0
	process.initial_velocity_max = 2.0
	if blizzard:
		process.direction = Vector3(1.0, -0.8, 0.4)
		process.initial_velocity_min = 3.0
		process.initial_velocity_max = 5.0
		_flakes.lifetime = 4.0
	process.gravity = Vector3.ZERO
	process.scale_min = 0.5
	process.scale_max = 1.3
	_flakes.process_material = process
	var flake := QuadMesh.new()
	flake.size = Vector2(0.06, 0.06)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.albedo_texture = CarEffects.puff_texture()
	material.albedo_color = Color(0.8, 0.83, 0.88, 0.95)
	# One in the driver's eye would fill the view.
	material.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	material.distance_fade_min_distance = 0.6
	material.distance_fade_max_distance = 2.0
	flake.material = material
	_flakes.draw_pass_1 = flake
	_flakes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_flakes)


func _add_multimesh(node_name: String, multimesh: MultiMesh, material: Material, parent: Node = self) -> void:
	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = multimesh
	if Photoreal.on("ground"):
		# Hundreds of small things: each would cost the rays more than it shows.
		instance.set_meta(RayScene.APART, true)
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
