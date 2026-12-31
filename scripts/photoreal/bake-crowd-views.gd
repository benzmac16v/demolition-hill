# SPDX-License-Identifier: GPL-3.0-or-later
# Takes the pictures of the photoreal trial's crowd that stand in for them far
# off (shaders/photoreal/person_far.gdshader). Run it again after
# build-crowd.py, then pack-crowd-views.py:
#   godot --path game --script <this file> -- --out=<folder>
# It writes four PNGs: colour, lean, dye and jeans, each a sheet of 32 x 20
# cells: person by person, nine poses each, five sides each.
extends SceneTree

const CELL := Vector2i(64, 104)
const CELLS := Vector2i(32, 20)
const SIDES := 5
const APART := 0.6981317
# The clip and how far through it; the last is the other half of the cheer.
const POSES := [[0, 0.1], [1, 0.12], [2, 0.3], [3, 0.1], [4, 0.12], [5, 0.2], [6, 0.35], [7, 0.4], [3, 0.6]]
const PIVOT := Vector3(0.0, 0.69, -0.2)
# The picture is sRGB, and read back as such, so any number survives it.
const PASSES := {
	"colour": "ALBEDO = max(ALBEDO, vec3(0.0));",
	"lean": "ALBEDO = clamp(normalize(NORMAL) * 0.5 + 0.5, 0.0, 1.0);",
	"dye": "ALBEDO = vec3(cap ? 1.0 : detail.b);",
	"jeans": "ALBEDO = vec3(denim);",
}


var _fair: GDScript


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			out = argument.trim_prefix("--out=")
	# Not by its name: that would load it before the autoloads it needs.
	_fair = load("res://scripts/track/photoreal_fair.gd")
	var view := SubViewport.new()
	view.size = CELL * 4
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = _fair.FAR_CARD.y
	view.add_child(camera)
	camera.make_current()
	var stage := WorldEnvironment.new()
	stage.environment = Environment.new()
	stage.environment.background_mode = Environment.BG_CLEAR_COLOR
	view.add_child(stage)
	var cast: Array[Dictionary] = _fair.people()
	for title: String in PASSES:
		var shader := Shader.new()
		shader.code = _posed(_fair.PERSON_SHADER.code, PASSES[title])
		var sheet := Image.create(CELL.x * CELLS.x, CELL.y * CELLS.y, false, Image.FORMAT_RGBA8)
		for person in cast.size():
			var from := cast[person].material as ShaderMaterial
			var material := ShaderMaterial.new()
			material.shader = shader
			for uniform in from.shader.get_shader_uniform_list():
				material.set_shader_parameter(uniform.name, from.get_shader_parameter(uniform.name))
			# Dyed mid grey, which leaves the cloth as it is painted.
			var node: MultiMeshInstance3D = _fair._people_mesh(cast[person].meshes[0], [[Transform3D.IDENTITY, Color(0.5, 0.5, 0.5, 0.37)]])
			node.material_override = material
			view.add_child(node)
			for pose in POSES.size():
				material.set_shader_parameter("held", Vector2(POSES[pose][0], POSES[pose][1]))
				for side in SIDES:
					var angle := (side - 2) * APART
					camera.look_at_from_position(PIVOT + Vector3(sin(angle), 0.0, -cos(angle)) * 6.0, PIVOT)
					for i in 2:
						await process_frame
						RenderingServer.force_draw(false)
					var picture := view.get_texture().get_image()
					picture.convert(Image.FORMAT_RGBA8)
					picture.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
					var index := (person * POSES.size() + pose) * SIDES + side
					sheet.blit_rect(picture, Rect2i(Vector2i.ZERO, CELL), Vector2i(index % CELLS.x, index / CELLS.x) * CELL)
			node.free()
		sheet.save_png("%s/far_%s.png" % [out, title])
		print("BAKED ", title)
	quit()


## The crowd's own shader, held in a pose, unlit, showing one thing.
static func _posed(code: String, shown: String) -> String:
	code = code.replace("render_mode ", "render_mode unshaded, ").replace(", alpha_to_coverage", "")
	code = code.replace("uniform float person = 0.0;", "uniform float person = 0.0;\nuniform vec2 held;")
	code = code.replace("	//POSED", "	up = 0.0;\n	idle = row_of(held.x, held.y);\n	h.mirrored = false;")
	code = code.replace("person_gaze(TIME, seed, MODEL_MATRIX)", "0.0")
	for line in ["	ALPHA_ANTIALIASING_EDGE", "	ALPHA_TEXTURE_COORDINATE"]:
		code = code.replace(line, "	//" + line)
	# Nobody's own skin tone, fading, hair or cap: person_far.gdshader adds
	# those, as it does the shade they sit in.
	for own: Array in [["5.0", "0.9"], ["6.0", "1.0"], ["7.0", "0.4"], ["12.0", "0.0"], ["13.0", "0.4"]]:
		code = code.replace("pick(who.a, %s)" % own[0], own[1])
	code = code.replace("albedo = trousers_of(albedo, denim, who.a);", "").replace("shirt_of(who.rgb, at_rest, who.a)", "who.rgb")
	code = code.replace("vec3(1.0), open_sky)", "vec3(1.0), 1.0)")
	return code.replace("	//BAKED", "	" + shown)
