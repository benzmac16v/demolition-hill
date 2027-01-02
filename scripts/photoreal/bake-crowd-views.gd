# SPDX-License-Identifier: GPL-3.0-or-later
# Takes the pictures of the photorealistic crowd that stand in for them far
# off (shaders/photoreal/person_far.gdshader). Run it again after
# build-crowd.py, then pack-crowd-views.py:
#   godot --path game --script <this file> -- --out=<folder>
# For each cast it writes four PNGs: colour, lean, dye and kind, each a sheet
# of cells: person by person, PhotorealCrowd.FAR_POSES each, five sides each.
extends SceneTree

# Every pose from every side is there at once, this many abreast.
const ABREAST := 15
# Taken larger, then shrunk, which smooths hair as no multisampling does.
const LARGER := 3
const APART := 0.6981317
const PIVOT := Vector3(0.0, 0.69, -0.2)
# The picture is sRGB; pack-crowd-views.py undoes that where it must.
const PASSES := {
	# What light gets in between arms and laps goes in the colour.
	"colour": "ALBEDO = max(ALBEDO, vec3(0.0)) * pow(clamp(open_sky, 0.02, 1.0), 0.6);",
	"lean": "ALBEDO = clamp(normalize(NORMAL) * 0.5 + 0.5, 0.0, 1.0);",
	"dye": "ALBEDO = vec3(detail.b);",
	# Trousers, skin, hair, the rest.
	"kind": "ALBEDO = vec3(trousers ? 1.0 : (face ? 0.66 : (hair ? 0.33 : 0.0)));",
}

var _crowd: GDScript


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var out := ""
	var only := -1
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--out="):
			out = argument.trim_prefix("--out=")
		elif argument.begins_with("--cast="):
			only = int(argument.trim_prefix("--cast="))
	# Not by its name: that would load it before the autoloads it needs.
	_crowd = load("res://scripts/track/photoreal_crowd.gd")
	var cell: Vector2i = _crowd.FAR_CELL
	var card: Vector2 = _crowd.FAR_CARD
	var sides: int = _crowd.FAR_SIDES
	var poses: Array = _crowd.FAR_POSES
	var shots := poses.size() * sides
	var down := ceili(shots / float(ABREAST))
	var view := SubViewport.new()
	view.size = Vector2i(ABREAST, down) * cell * LARGER
	view.own_world_3d = true
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = card.y * down
	view.add_child(camera)
	camera.look_at_from_position(Vector3(0.0, 0.0, -6.0), Vector3.ZERO)
	camera.make_current()
	var stage := WorldEnvironment.new()
	stage.environment = Environment.new()
	stage.environment.background_mode = Environment.BG_CLEAR_COLOR
	view.add_child(stage)
	# One of them for each pose and side, turned under a camera that stays.
	var here: Array = []
	for shot in shots:
		var at := Vector3(-(shot % ABREAST - (ABREAST - 1) * 0.5) * card.x, ((down - 1) * 0.5 - floorf(shot / float(ABREAST))) * card.y, 0.0)
		var turn := Basis(Vector3.UP, (shot % sides - (sides - 1) * 0.5) * APART)
		# Dyed mid grey, which leaves the cloth as it is painted.
		here.append([Transform3D(turn, at - turn * PIVOT), Color(0.5, 0.5, 0.5, 0.37)])
	var held := PackedVector2Array()
	var clips: Array = _crowd.told(0).clips
	for clip in poses.size():
		var move: Dictionary = _crowd.moves()[clips[clip]]
		held.append(Vector2(move.first + poses[clip] * (move.rows - 1.0), clip))
	for which: int in _crowd.CASTS.size():
		if only >= 0 and which != only:
			continue
		var cast: Array[Dictionary] = _crowd.cast(which)
		var cells: Vector2i = _crowd.far_cells(cast.size())
		for title: String in PASSES:
			var shader := Shader.new()
			shader.code = _posed(_crowd.PERSON_SHADER.code, PASSES[title], poses.size(), sides)
			var sheet := Image.create(cell.x * cells.x, cell.y * cells.y, false, Image.FORMAT_RGBA8)
			for person in cast.size():
				var from := cast[person].material as ShaderMaterial
				var material := ShaderMaterial.new()
				material.shader = shader
				for uniform in from.shader.get_shader_uniform_list():
					material.set_shader_parameter(uniform.name, from.get_shader_parameter(uniform.name))
				material.set_shader_parameter("held", held)
				var node: MultiMeshInstance3D = _crowd._many(cast[person].meshes[0], here)
				node.material_override = material
				view.add_child(node)
				for i in 3:
					await process_frame
					RenderingServer.force_draw(false)
				var picture := view.get_texture().get_image()
				picture.convert(Image.FORMAT_RGBA8)
				# Not the clear parts' black with it.
				picture.premultiply_alpha()
				picture.resize(ABREAST * cell.x, down * cell.y, Image.INTERPOLATE_TRILINEAR)
				for shot in shots:
					var index := person * shots + shot
					sheet.blit_rect(picture, Rect2i(Vector2i(shot % ABREAST, shot / ABREAST) * cell, cell), Vector2i(index % cells.x, index / cells.x) * cell)
				node.free()
			sheet.save_png("%s/far_%s_%s.png" % [out, _crowd.CASTS[which], title])
			print("BAKED ", _crowd.CASTS[which], " ", title)
	quit()


## The crowd's own shader, held in a pose, unlit, showing one thing.
static func _posed(code: String, shown: String, poses: int, sides: int) -> String:
	code = code.replace("render_mode ", "render_mode unshaded, ").replace(", alpha_to_coverage", "")
	code = code.replace("uniform float person = 0.0;", "uniform float person = 0.0;\nuniform vec2 held[%d];" % poses)
	code = code.replace("	//POSED", "	vec2 pose = held[INSTANCE_ID / %d];\n	rows = vec2(row_of(pose.x));\n	over = 0.0;\n	d.lit = vec4(pose.y);\n	mirrored = false;" % sides)
	code = code.replace("crowd_gaze(TIME, seed, MODEL_MATRIX)", "0.0").replace("crowd_nod(TIME, seed)", "0.0").replace("crowd_sky(MODEL_MATRIX[3].y, about)", "1.0")
	for line in ["	ALPHA_ANTIALIASING_EDGE", "	ALPHA_TEXTURE_COORDINATE"]:
		code = code.replace(line, "	//" + line)
	# Nobody's own skin, hair or fading: person_far.gdshader adds those.
	for own: String in ["skin_of(albedo, who.a)", "hair_of(albedo, who.a)", "trousers_of(albedo, 1.0, who.a)"]:
		code = code.replace(own, "albedo")
	code = code.replace("pick(who.a, 5.0)", "0.7778").replace("step(0.5, pick(who.a, 12.0))", "0.0")
	return code.replace("	//BAKED", "	" + shown)
