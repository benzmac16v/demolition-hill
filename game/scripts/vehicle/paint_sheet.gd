# SPDX-License-Identifier: GPL-3.0-or-later
# Draws paint jobs (PaintCatalog) onto a flat sheet once, off screen, for the
# paint shader to wrap round a car: its left side, right side and top, one
# above the other, nose to the left. Cars with the same job and number share a
# sheet.
class_name PaintSheet
extends SubViewport

const SIZE := 1024
## Where the bands lie, in shares of the sheet; as in car_paint.gdshaderinc.
const RIGHT_FROM := 0.31
const TOP_FROM := 0.62
## The sedan that recipes are drawn for, metres.
const LENGTH := 5.4
const HEIGHT := 1.7
const WIDTH := 2.0
const LOWEST := -0.55
## Sheets kept for cars that may come back; the menu tries on plenty.
const KEEP := 40

static var _sheets := {}  # "job number" -> ImageTexture
static var _pictures := {}

var _job: Dictionary
var _number := 0
var _into: ImageTexture


## Puts `car`'s job on its painted panels. Call once they're all there.
static func apply(car: Car) -> void:
	var job := PaintCatalog.recipe(car.job)
	var body := car.get_node_or_null(^"Body") as MeshInstance3D
	if job.is_empty() or car.body_style < 0 or body == null or not body.mesh is ArrayMesh:
		return
	var sheet := _sheet_for(car, car.job, car.number)
	var cabin := car.get_node_or_null(^"Cabin") as MeshInstance3D
	var bounds := body.mesh.get_aabb()
	var top := bounds.end.y
	if cabin != null and cabin.visible:
		top = (cabin.transform * cabin.mesh.get_aabb()).end.y
	var panels: Array[MeshInstance3D] = [body]
	if cabin != null:
		panels.append(cabin)
	panels.append_array(CarBodyBuilder.panels_of(car))
	panels.append_array(PhotorealCar.covers_of(car))
	var half := CarCatalog.length_of(car.body_style) * 0.5
	var wide: float = CarBodyBuilder.profile(car.body_style).half_width
	for panel in panels:
		panel.set_meta("art", sheet)
		# Lids lie in the car's own space; the cabin has its own.
		var off := cabin.position if panel == cabin else Vector3.ZERO
		panel.set_instance_shader_parameter("art_place", Vector4(half, minf(LOWEST, bounds.position.y) - off.y, top - off.y, roundf(wide * 100.0) + (off.z + 10.0) / 20.0))
		# Its own stripes, wood or vinyl roof would lie on top.
		var shape = panel.get_instance_shader_parameter("style_shape")
		if shape is Vector4 and fmod(shape.w, 8.0) in [1.0, 2.0, 3.0]:
			shape.w = floorf(shape.w / 8.0) * 8.0
			panel.set_instance_shader_parameter("style_shape", shape)
		# They did the odd doors from the junkyard as well.
		if panel != cabin:
			panel.set_instance_shader_parameter("side_panels", Vector4.ZERO)
			var fittings = panel.get_instance_shader_parameter("panel")
			if fittings is Vector4:
				panel.set_instance_shader_parameter("panel", Vector4(fittings.x, fittings.y, 0.0, 0.0))
		if job.numbered:
			panel.set_instance_shader_parameter("number", Vector4(0.0, 0.0, -1.0, -1.0))


## Empty at first; drawn within a frame or two.
static func _sheet_for(car: Car, number: int, race_number: int) -> ImageTexture:
	var job := PaintCatalog.recipe(number)
	var key := "%d %d" % [number, race_number if job.numbered else 0]
	if _sheets.has(key):
		var known: ImageTexture = _sheets[key]
		_sheets.erase(key)  # to the back of the queue
		_sheets[key] = known
		return known
	while _sheets.size() >= KEEP:
		var oldest: String = _sheets.keys()[0]
		CarBodyBuilder.forget_art(_sheets[oldest])
		_sheets.erase(oldest)
	var blank := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	var texture := ImageTexture.create_from_image(blank)
	_sheets[key] = texture
	if DisplayServer.get_name() == "headless":
		return texture
	var sheet := PaintSheet.new()
	sheet._job = job
	sheet._number = race_number
	sheet._into = texture
	sheet.size = Vector2i(SIZE, SIZE)
	sheet.transparent_bg = true
	sheet.disable_3d = true
	sheet.msaa_2d = Viewport.MSAA_4X
	sheet.render_target_update_mode = SubViewport.UPDATE_ONCE
	for band in ["left", "right", "top"]:
		var area := Control.new()
		area.clip_contents = true
		var from: float = {"left": 0.0, "right": RIGHT_FROM, "top": TOP_FROM}[band]
		var to: float = {"left": RIGHT_FROM, "right": TOP_FROM, "top": 1.0}[band]
		area.position = Vector2(0.0, from * SIZE)
		area.size = Vector2(SIZE, (to - from) * SIZE)
		area.draw.connect(sheet._draw_band.bind(area, band))
		sheet.add_child(area)
	# Not under the car: it may be gone before the paint is dry.
	car.get_tree().root.add_child.call_deferred(sheet)
	return texture


## Forgets every sheet and picture, after the mods have changed.
static func clear() -> void:
	for sheet in _sheets.values():
		CarBodyBuilder.forget_art(sheet)
	_sheets.clear()
	_pictures.clear()


func _ready() -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var image := get_texture().get_image()
	if image != null and not image.is_empty():
		image.convert(Image.FORMAT_RGBA8)
		_spread(image)
		image.generate_mipmaps()
		_into.set_image(image)
	queue_free()


## Where nothing is drawn the sheet is black: see-through, but it would darken
## the edges of what is.
static func _spread(image: Image) -> void:
	image.fix_alpha_edges()


# --- Drawing --------------------------------------------------------------------

## From the way somebody reading it sees that side (metres, y down) to the band.
static func to_band(band: String, size: Vector2) -> Transform2D:
	match band:
		"left":
			return Transform2D(Vector2(size.x / LENGTH, 0.0), Vector2(0.0, size.y / HEIGHT), Vector2(0.0, size.y))
		"right":
			# The nose is on the reader's right.
			return Transform2D(Vector2(-size.x / LENGTH, 0.0), Vector2(0.0, size.y / HEIGHT), Vector2(size.x, size.y))
	# From behind, looking down: across the sheet is along the car.
	return Transform2D(Vector2(0.0, size.y / WIDTH), Vector2(size.x / LENGTH, 0.0), Vector2(0.0, size.y * 0.5))


## A recipe's [along, up] or [across, along] as the reader sees it.
static func seen(band: String, at: Vector2) -> Vector2:
	match band:
		"left":
			return Vector2(at.x, -at.y)
		"right":
			return Vector2(LENGTH - at.x, -at.y)
	return at


func _draw_band(area: Control, band: String) -> void:
	var to_sheet := to_band(band, area.size)
	for part: Dictionary in _job.parts:
		if not (part.on == band or (part.on == "sides" and band != "top")):
			continue
		_draw_part(area, band, to_sheet, part, false)
		if part.mirror and band == "top":
			_draw_part(area, band, to_sheet, part, true)


func _draw_part(area: Control, band: String, to_sheet: Transform2D, part: Dictionary, other: bool) -> void:
	var place := func(at: Vector2) -> Vector2: return seen(band, at * Vector2(-1.0, 1.0) if other else at)
	area.draw_set_transform_matrix(to_sheet)
	match part.is:
		"shape":
			var points := PackedVector2Array()
			for point: Vector2 in part.points:
				points.append(place.call(point))
			area.draw_colored_polygon(points, part.color)
		"line":
			var points := PackedVector2Array()
			for point: Vector2 in part.points:
				points.append(place.call(point))
			area.draw_polyline(points, part.color, part.width)
			for point in points:
				area.draw_circle(point, part.width * 0.5, part.color)
		"disc":
			area.draw_circle(place.call(part.at), part.radius, part.color)
		"checks":
			var from: Vector2 = part.from.min(part.to)
			var over: Vector2 = part.from.max(part.to) - from
			for i in mini(ceili(over.x / part.step), 256):
				for k in mini(ceili(over.y / part.step), 64):
					if (i + k) % 2 == 0:
						var a: Vector2 = from + Vector2(i, k) * part.step
						var b: Vector2 = (a + Vector2.ONE * part.step).min(from + over)
						area.draw_rect(Rect2(place.call(a), Vector2.ZERO).expand(place.call(b)), part.color)
		"text", "number":
			var words: String = str(_number) if part.is == "number" else str(part.say).replace("{number}", str(_number))
			var font: Font = FairTheme.SLAB if part.font == "slab" else FairTheme.BOLD
			const POINTS := 128
			var size := font.get_string_size(words, HORIZONTAL_ALIGNMENT_LEFT, -1, POINTS)
			# Letters fill about 0.72 of their size.
			var scale: float = part.height / (POINTS * 0.72)
			area.draw_set_transform_matrix(to_sheet * Transform2D(part.turn, Vector2.ONE * scale, 0.0, place.call(part.at)))
			var start := Vector2(-size.x * 0.5, POINTS * 0.36)
			if part.has("edge"):
				area.draw_string_outline(font, start, words, HORIZONTAL_ALIGNMENT_LEFT, -1, POINTS, 26, part.edge)
			area.draw_string(font, start, words, HORIZONTAL_ALIGNMENT_LEFT, -1, POINTS, part.color)
		"picture":
			var picture := _picture(part.file)
			if picture != null:
				area.draw_set_transform_matrix(to_sheet * Transform2D(part.turn, place.call(part.at)))
				area.draw_texture_rect(picture, Rect2(-part.size * 0.5, part.size), false, part.color)


func _picture(file: String) -> Texture2D:
	var key := ModModels.key_of("paint", _job.id, file)
	if not _pictures.has(key):
		var image := ModModels.picture(key)
		_pictures[key] = ImageTexture.create_from_image(image) if image != null else null
	return _pictures[key]
