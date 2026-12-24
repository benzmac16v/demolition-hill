# SPDX-License-Identifier: GPL-3.0-or-later
# Drawing tracks: the draft and its undo, the map with a gamepad, saving, and
# getting to a round and back.
extends "res://tests/test_base.gd"

const EDITOR := preload("res://scenes/editor/track_editor.tscn")
const FOLDER := "user://test_editor"
const DRAFT := "user://test_draft.json"

var _was := []


func _open_editor() -> TrackEditor:
	if _was.is_empty():
		_was = [Mods.folder, MyTracks.draft_path, Settings.tracks_folder, Game.layout, Game.round_config]
	Mods.folder = FOLDER
	MyTracks.draft_path = DRAFT
	Settings.tracks_folder = "test-tracks"
	var editor: TrackEditor = EDITOR.instantiate()
	spawn(editor)
	editor.map.size = Vector2(1100, 900)
	editor.map.fit()
	return editor


func cleanup() -> void:
	super()
	if _was.is_empty():
		return
	_wipe(FOLDER)
	DirAccess.remove_absolute(DRAFT)
	Mods.folder = _was[0]
	MyTracks.draft_path = _was[1]
	Settings.tracks_folder = _was[2]
	Game.layout = _was[3]
	Game.round_config = _was[4]
	Game.testing = -1
	_was = []
	Mods.refresh([])


func _wipe(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.include_hidden = true
	for sub in dir.get_directories():
		_wipe(path.path_join(sub))
	for file in dir.get_files():
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)


func _pad(editor: TrackEditor, button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = true
	editor._input(event)
	if editor.map.active:
		editor.map._input(event)


func test_a_new_track_can_be_raced() -> void:
	var draft := TrackDraft.fresh("New")
	assert_true(draft.check().problems.is_empty(), "says %s" % draft.check().problems)
	var number := TrackCatalog.admit("test/new", draft.text())
	assert_true(number >= 0, "the game won't have it")
	var path := DHTrackPath.new()
	var recipe := TrackCatalog.recipe(number)
	path.set_path(recipe.start, recipe.heading, recipe.segments, recipe.width, 0.0)
	assert_almost(draft.lap_length(), path.get_lap_length(), "the lap on the map", 3.0)


func test_files_survive_the_editor() -> void:
	for file in ["quarry_bend", "lone_star", "thunder_bowl"]:
		var paths := Array(DirAccess.get_files_at("res://assets/mods/example/tracks"))
		assert_true(paths.has(file + ".json"), "examples are %s" % [paths])
		var text := FileAccess.get_file_as_string("res://assets/mods/example/tracks/%s.json" % file)
		var draft := TrackDraft.parse(text)
		var before: Dictionary = JSON.parse_string(text)
		var after: Dictionary = JSON.parse_string(draft.text())
		assert_true(before == after, "%s came back as %s" % [file, draft.text()])
	for bad in ["", "[]", "{}", '{"corners": [[0, 0]]}', '{"corners": "x"}', '{"corners": [[0,0,"a"],[1,1,1],[2,2,2]]}']:
		assert_true(TrackDraft.parse(bad) == null, "opened %s" % bad)
	var odd := TrackDraft.parse('{"corners": [[-60,60,20],[60,60,20],[0,-60,20]], "width": "wide", "banking": [], "start": {}, "props": [5, {"is": "tree", "at": [0, 0]}, {"is": "ufo", "at": [0, 0]}], "name": 7}')
	assert_true(odd != null and odd.track.props.size() == 1 and odd.track.width == 16.0, "opened as %s" % (odd.track if odd != null else null))


func test_radii_give_way_where_corners_are_close() -> void:
	var draft := TrackDraft.fresh("Tight")
	for i in 4:
		draft.track.corners[i][2] = 200.0
	var corners := draft.fitted()
	assert_true(corners.all(func(c): return c[2] < 80.0 and c[2] > 50.0), "fitted %s" % [corners])
	draft.track.corners = [[65, -75, 34], [0, -75, 30], [-65, -75, 34], [0, 75, 34]]
	var found := draft.check()
	assert_true(found.problems.size() > 0 and found.corners.has(1), "a corner on a straight line: %s" % found)


func test_undo_goes_back_step_by_step() -> void:
	var draft := TrackDraft.fresh("Undo")
	var first := draft.text()
	draft.remember()
	draft.add_corner(Vector2(0, -100))
	var second := draft.text()
	for i in 5:
		draft.remember("radius 1")
		draft.change_radius(1, -1)
	assert_true(draft.undo() and draft.text() == second, "five presses should be one step")
	assert_true(draft.undo() and draft.text() == first and not draft.undo(), "not back to the start")
	assert_true(draft.redo() and draft.text() == second, "redo")


func test_the_start_follows_its_corner() -> void:
	var draft := TrackDraft.fresh("Start")
	draft.track.start = 3
	draft.track.stand = {"after": 3}
	draft.add_corner(Vector2(0, -90))  # between 1 and 2
	assert_true(draft.track.start == 4 and draft.track.stand.after == 4, "start %s, stand %s" % [draft.track.start, draft.track.stand])
	draft.remove_corner(0)
	assert_true(draft.track.start == 3, "start %s" % draft.track.start)
	draft.remove_corner(2)
	assert_true(not draft.track.has("start") and not draft.track.stand.has("after"), "its corner is gone, yet %s" % draft.track)


func test_drawing_with_a_gamepad() -> void:
	# Arrange
	var editor := _open_editor()
	var map := editor.map

	# A corner in the top straight, pulled down.
	map.move_cursor(Vector2(0, -75))
	_pad(editor, JOY_BUTTON_A)
	assert_true(map.held == ["corner", 1] and editor.draft.track.corners.size() == 5, "holds %s" % [map.held])
	map.move_cursor(Vector2(0, -25))
	_pad(editor, JOY_BUTTON_A)
	assert_true(map.held.is_empty() and editor.draft.corner(1) == Vector2(0, -25), "put at %s" % editor.draft.corner(1))

	# Rounder, then picked up and thought better of.
	var radius: float = editor.draft.fitted()[1][2]
	_pad(editor, JOY_BUTTON_DPAD_LEFT)
	assert_true(editor.draft.fitted()[1][2] < radius, "still %s" % editor.draft.fitted()[1][2])
	var before := editor.draft.text()
	_pad(editor, JOY_BUTTON_A)
	map.move_cursor(Vector2(40, 40))
	_pad(editor, JOY_BUTTON_B)
	assert_true(editor.draft.text() == before and map.active, "cancelling left it changed")

	# A tree: down the list of tools and into the middle.
	for i in TrackMap.TOOLS.find("tree"):
		_pad(editor, JOY_BUTTON_RIGHT_SHOULDER)
	map.move_cursor(Vector2(0, 25))
	_pad(editor, JOY_BUTTON_A)
	_pad(editor, JOY_BUTTON_A)
	assert_true(editor.draft.track.props.size() == 1 and editor.draft.track.props[0]["is"] == "tree", "scenery is %s" % [editor.draft.track.props])
	editor.check()
	assert_true(map.checked.problems.is_empty(), "says %s" % map.checked.problems)
	_pad(editor, JOY_BUTTON_Y)
	assert_true(editor.draft.track.props.is_empty(), "still there")
	_pad(editor, JOY_BUTTON_DPAD_DOWN)
	assert_true(editor.draft.track.props.size() == 1, "undo didn't bring it back")

	# Over to the page and back.
	_pad(editor, JOY_BUTTON_START)
	assert_true(not map.active and editor._pad.process_mode == Node.PROCESS_MODE_INHERIT, "still on the map")
	_pad(editor, JOY_BUTTON_START)
	assert_true(map.active, "stuck on the page")


func test_saved_tracks_join_the_others() -> void:
	var editor := _open_editor()
	editor._name_edit.text = "Cow Pasture 500"
	editor._name_edit.text_changed.emit("Cow Pasture 500")
	assert_true(not editor.is_saved() and editor.save() and editor.is_saved(), "not saved: %s" % editor._note.text)
	var number := TrackCatalog.find("test-tracks/cow-pasture-500")
	assert_true(number >= 0 and Game.layout == number, "track %d, picked %d" % [number, Game.layout])
	assert_true(Mods.found.size() == 1 and Mods.found[0].problems.is_empty(), "found %s" % [Mods.found])

	# Another one can't take its place, and one that doesn't work isn't saved.
	editor._take(TrackDraft.fresh("Cow pasture 500"), "")
	assert_true(not editor.save(), "wrote over the first")
	editor.draft.track.name = "Broken"
	editor.draft.move_corner(0, editor.draft.corner(1))
	assert_true(not editor.save() and not MyTracks.exists("Broken"), "saved a track nobody can race")

	# Dropping it takes two presses; opening brings the file.
	editor.open(number)
	assert_true(editor.draft.track.name == "Cow Pasture 500" and editor.is_saved(), "opened %s" % editor.draft.track.name)
	editor._remove()
	assert_true(MyTracks.exists("Cow Pasture 500"), "gone at once")
	editor._remove()
	assert_true(not MyTracks.exists("Cow Pasture 500") and Game.layout == 0, "still there")


func test_an_unsaved_track_waits_for_next_time() -> void:
	var editor := _open_editor()
	editor.map.move_cursor(Vector2(0, -75))
	editor.map.press()
	editor.map.move_cursor(Vector2(0, -30))
	editor.map.press()
	var text := editor.draft.text()
	editor.free()
	var again := _open_editor()
	assert_true(again.draft.text() == text and not again.is_saved(), "came back as %s" % again.draft.text())


func test_a_test_drive_is_a_race_on_it() -> void:
	_open_editor()
	var number := TrackCatalog.admit("test/drive", TrackDraft.fresh("Drive").text())
	Game.round_config = {"mode": 0, "cars": Game._cars_for({1: Net._entry("You", {})}, Game.TEST_BOTS)}
	Game.round_config = TrackCatalog.pack(Game.round_config.merged({"contest": 1, "layout": number}, true))
	var round_node = spawn(preload("res://scenes/hill/hill_round.tscn").instantiate())
	await physics_frames(30)
	assert_true(round_node.contest == 1 and round_node._track.layout == number and round_node.cars.size() == 4, "raced on %d with %d cars" % [round_node._track.layout, round_node.cars.size()])
