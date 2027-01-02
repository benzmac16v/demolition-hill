# SPDX-License-Identifier: GPL-3.0-or-later
# The main menu on small screens.
extends "res://tests/test_base.gd"


func test_settings_last_row_scrolls_into_view_on_a_deck_screen() -> void:
	# Arrange: the menu at 1280x800 with the settings open.
	var screen := SubViewport.new()
	screen.size = Vector2i(1280, 800)
	spawn(screen)
	var menu: Control = load("res://scenes/menu/main_menu.tscn").instantiate()
	screen.add_child(menu)
	menu._open("settings")
	for i in 3:
		await tree.process_frame
	var boxes: Array[Node] = menu._settings_panel.find_children("*", "CheckBox", true, false)
	var last: CheckBox = boxes[-1]

	# Act: reach it the way a gamepad does.
	last.grab_focus()
	for i in 3:
		await tree.process_frame

	# Assert
	var bottom: float = last.get_global_rect().end.y
	assert_true(bottom <= 800.0 and last.get_global_rect().position.y >= 0.0, "last row ends at %d of 800" % bottom)


func test_every_page_opens_alone_with_something_in_focus() -> void:
	var menu: Control = load("res://scenes/menu/main_menu.tscn").instantiate()
	spawn(menu)
	await tree.process_frame

	for page in ["play", "host", "join", "garage", "settings", "home"]:
		menu._open(page)
		await tree.process_frame
		var shown: Array = menu._pages.keys().filter(func(key): return menu._pages[key][0].visible)
		assert_true(shown == [page], "opening %s showed %s" % [page, shown])
		var focused := menu.get_viewport().gui_get_focus_owner()
		assert_true(focused != null and focused.is_visible_in_tree(), "nothing to press on %s" % page)


func test_menu_opening_under_a_still_mouse_keeps_the_first_button_selected() -> void:
	var menu: Control = load("res://scenes/menu/main_menu.tscn").instantiate()
	spawn(menu)
	var quit: Button = menu._pages.home[0].get_children().filter(func(c): return c is Button and c.text == "Quit")[0]

	quit.mouse_entered.emit()  # the layout moved it under the pointer
	await tree.process_frame

	assert_true(menu._nav_buttons.career.has_focus(), "%s is selected" % menu.get_viewport().gui_get_focus_owner())


func test_moving_the_mouse_over_a_menu_button_selects_it() -> void:
	var menu: Control = load("res://scenes/menu/main_menu.tscn").instantiate()
	spawn(menu)
	await tree.process_frame
	var moved := InputEventMouseMotion.new()
	moved.relative = Vector2(3.0, 0.0)

	menu._nav_buttons.garage.gui_input.emit(moved)

	assert_true(menu._nav_buttons.garage.has_focus(), "hovering didn't select it")


func test_choosing_a_channel_changes_what_is_offered() -> void:
	# Arrange
	var before := Settings.update_channel
	var updater := Updater.new()
	updater.stable = {"version": "0.0.1"}
	updater.beta = {"version": "99.0.0-beta.1"}
	var offered: Array[String] = []
	updater.update_found.connect(func(version, _newer): offered.append(version))
	updater.up_to_date.connect(func(): offered.append("nothing"))
	var page := SettingsPage.new()
	spawn(page)
	Settings.update_channel = "stable"
	page.offer_channels(updater)
	var channel: OptionButton = page.find_child("Channel", true, false)

	# Act: what a player's click does, without writing their settings file.
	for index in [1, 0]:
		Settings.update_channel = ["stable", "beta"][index]
		updater.choose(Settings.wants_betas())

	# Assert
	assert_true(channel.selected == 0 and channel.get_item_text(1).contains("99.0.0-beta.1"), "shows %s" % channel.get_item_text(1))
	assert_true(offered[0] == "99.0.0-beta.1" and offered[1] != "99.0.0-beta.1", "offered %s" % [offered])
	Settings.update_channel = before
	updater.free()


func test_installed_update_from_steam_leaves_only_quit_to_press() -> void:
	# Arrange
	var menu: Control = load("res://scenes/menu/main_menu.tscn").instantiate()
	spawn(menu)
	await tree.process_frame

	# Act
	menu._show_installed()
	await tree.process_frame

	# Assert
	var focused := menu.get_viewport().gui_get_focus_owner()
	assert_true(focused is Button and focused.text == "Quit" and menu.get_node("Installed").is_ancestor_of(focused), "focus on %s" % focused)
	assert_true(not menu.get_node("Scroll").is_visible_in_tree(), "the old menu can still be used")
	assert_true(menu.get_node("Installed").find_children("*", "Label", true, false)[0].text.contains("from Steam"), "not told what to do")


func test_long_tracks_are_on_offer_for_races_and_the_hill() -> void:
	var before := [Game.contest, Game.layout]
	var menu: Control = load("res://scenes/menu/main_menu.tscn").instantiate()
	spawn(menu)

	for contest in [0, 1]:
		Game.contest = contest
		menu.refresh_round_options()
		var tracks: Array[int] = menu._tracks()
		assert_true(tracks.slice(0, 3) == ([0, 1, 2] as Array[int]), "event %d starts with %s" % [contest, tracks])
		for layout in TrackCatalog.our_long_ones():
			assert_true(tracks.count(layout) == 1, "event %d has %s %d times" % [contest, TrackCatalog.name_of(layout), tracks.count(layout)])

	Game.contest = before[0]
	Game.layout = before[1]


func test_arcade_mode_has_its_own_page_and_tracks() -> void:
	var before := [Game.contest, Game.layout]
	Game.contest = 1
	Game.layout = 1
	var menu: Control = load("res://scenes/menu/main_menu.tscn").instantiate()
	spawn(menu)

	menu._open("arcade")
	assert_true(Game.contest == 3 and Game.layout in TrackCatalog.arcade_choices(), "arcade picks event %d, track %d" % [Game.contest, Game.layout])
	menu._open("home")
	menu._open("play")
	assert_true(Game.contest == 1 and Game.layout in TrackCatalog.choices_for(false), "quick play is left with event %d, track %d" % [Game.contest, Game.layout])

	Game.contest = before[0]
	Game.layout = before[1]
