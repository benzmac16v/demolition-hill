# SPDX-License-Identifier: GPL-3.0-or-later
# Grass blades over the infield, in square patches that only draw near the
# camera. Thins out and dries up toward the track, like the ground texture.
class_name InfieldGrass
extends Node3D

const PATCH := 10.0       # metres
const CLUMPS_PER_M2 := 7.0
const DRAW_DISTANCE := 55.0
const SHADER := preload("res://shaders/grass_blades.gdshader")


func build(track: OvalTrack) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var noise := SurfaceMaterials.macro_noise_image()
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	var clump := _clump_mesh()
	var half := Vector2(track.turn_radius, track.straight_length * 0.5 + track.turn_radius)
	var columns := ceili(half.x * 2.0 / PATCH)
	var rows := ceili(half.y * 2.0 / PATCH)
	var edge := track.track_width * 0.5 + 0.7
	for column in columns:
		for row in rows:
			var corner := Vector2(column, row) * PATCH - Vector2(columns, rows) * PATCH * 0.5
			var transforms: Array[Transform3D] = []
			var colors: Array[Color] = []
			var centre := Vector3(corner.x + PATCH * 0.5, 0.0, corner.y + PATCH * 0.5)
			for i in int(PATCH * PATCH * CLUMPS_PER_M2):
				var at := Vector3(corner.x + rng.randf() * PATCH, 0.02, corner.y + rng.randf() * PATCH)
				var inside := -track.track_coords(at).y - edge  # metres in from the wall
				if inside < 0.0:
					continue
				var patchy := noise.get_pixel(posmod(int(at.x * 9.0), 512), posmod(int(at.z * 9.0), 512)).r
				if rng.randf() > smoothstep(0.0, 7.0, inside + (patchy - 0.5) * 8.0) * 0.9 + 0.06:
					continue
				var height := rng.randf_range(0.55, 1.15) * lerpf(0.6, 1.1, patchy)
				var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3(1.0, height, 1.0))
				transforms.append(Transform3D(basis, at - centre))
				var dry := clampf(1.15 - inside / 9.0 + (0.5 - patchy) * 1.4, 0.05, 0.95) * rng.randf_range(0.6, 1.0)
				colors.append(Color(rng.randf_range(0.75, 1.15), 1.0, 1.0, dry))
			if transforms.is_empty():
				continue
			var multimesh := MultiMesh.new()
			multimesh.transform_format = MultiMesh.TRANSFORM_3D
			multimesh.use_colors = true
			multimesh.mesh = clump
			multimesh.instance_count = transforms.size()
			for i in transforms.size():
				multimesh.set_instance_transform(i, transforms[i])
				multimesh.set_instance_color(i, colors[i])
			var patch := MultiMeshInstance3D.new()
			patch.multimesh = multimesh
			patch.material_override = material
			patch.position = centre
			patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			patch.visibility_range_end = DRAW_DISTANCE
			add_child(patch)


## Nine bent blades leaning out from one root.
static func _clump_mesh() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for blade in 9:
		var out := Vector3.RIGHT.rotated(Vector3.UP, rng.randf() * TAU)
		var across := out.cross(Vector3.UP) * rng.randf_range(0.005, 0.009)
		var root := out.rotated(Vector3.UP, 1.3) * rng.randf_range(0.0, 0.14)
		var tall := rng.randf_range(0.1, 0.22)
		var lean := rng.randf_range(0.03, 0.13)
		var middle := root + Vector3.UP * tall * 0.6 + out * lean * 0.35
		var tip := root + Vector3.UP * tall + out * lean
		var normal := (out + Vector3.UP * 0.5).normalized()
		for v in [[root - across, 0.0], [root + across, 0.0], [middle + across * 0.8, 0.6],
				[root - across, 0.0], [middle + across * 0.8, 0.6], [middle - across * 0.8, 0.6],
				[middle - across * 0.8, 0.6], [middle + across * 0.8, 0.6], [tip, 1.0]]:
			st.set_normal(normal)
			st.set_uv(Vector2(0.5, v[1]))
			st.add_vertex(v[0])
	return st.commit()
