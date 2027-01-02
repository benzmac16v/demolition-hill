# SPDX-License-Identifier: GPL-3.0-or-later
# Main menu and lobby: play offline with bots, host a game (optionally
# opening the port with UPnP), join by code, address or the LAN list, and
# wait in the lobby until the host starts the round.
#
# Headless/test flags (after `--`): --host, --internet (host with a code),
# --join=ADDRESS or CODE, --port=N,
# --name=NAME, --bots=N, --seed=N, --layout="figure 8", --paving=paved,
# --daytime=sunset, --weather=rain,
# --ai-cars=wagon (every bot's car) or wagon,sedan (one each), --ai-drivers=bully
# likewise, --ai-skill=hard,
# --autostart=PLAYERS (host starts once that many are in), --offline,
# --career (open the career page).
# --net-lag/--net-loss are read by Net.
extends Control

const DISCOVERY_PORT := 27016
## How long a horn sounds when it's picked.
const HORN_SAMPLE_SECONDS := 1.4
const DISCOVERY_MAGIC := "DEMOHILL1"
const MAX_LAN_ENTRIES := 16

## What the host picks for a round: a Game property, and its choices.
const HILL_ROUND := preload("res://scenes/hill/hill_round.gd")
const ROUND_OPTIONS := [
	{"setting": "contest", "label": "Event", "names": HILL_ROUND.CONTEST_NAMES},
	{"setting": "layout", "label": "Track", "names": RaceTrack.CIRCUIT_NAMES},
	{"setting": "paving", "label": "Surface", "names": RaceTrack.PAVING_NAMES},
	{"setting": "daytime", "label": "Time", "names": Conditions.DAYTIME_NAMES},
	{"setting": "weather", "label": "Weather", "names": Conditions.WEATHER_NAMES},
	{"setting": "trucks", "label": "Monster trucks", "names": HILL_ROUND.TRUCK_RULES},
]

const PANEL_WIDTH := 640.0
## A parked car needs no more, and the fans can rest.
const MENU_FPS := 60
## The page is laid out for a screen this big and scaled to fit others.
const DESIGN := Vector2(1600.0, 1000.0)

var _name_edit: LineEdit
var _paint_button: ColorPickerButton
var _style_option: OptionButton
## [list, the line about the chosen set] wherever tires can be picked.
var _tire_lists: Array[Array] = []
var _car_about: Label
var _car_bars := {}
var _number_spin: SpinBox
var _bots_spin: SpinBox
## [list, Game property] for every list of ROUND_OPTIONS on the page.
var _round_lists: Array = []
var _fields: Array[FieldOptions] = []
var _port_spin: SpinBox
var _address_edit: LineEdit
var _code_check: CheckBox
var _upnp_check: CheckBox
var _status: Label
var _lan_list: ItemList
var _lobby: LobbyPanel
var _settings_panel: SettingsPage
var _career_page: CareerPage
var _accessories: AccessoriesPage
var _horn_option: OptionButton
var _horn_sample: AudioStreamPlayer
var _horn_timer: Timer
var _job_option: OptionButton
var _library: LibraryPage
var _stage: MenuStage
var _title: Control
var _version_row: Control
## Page name -> [panel to show, control that gets the focus].
var _pages := {}
var _page := ""
var _nav_buttons := {}
var _pad: MenuPad
var _pad_help: Label

var _autostart_players := 0
var _broadcaster: PacketPeerUDP
var _listener: PacketPeerUDP
var _broadcast_timer := 0.0
var _lan_hosts := {}  # "ip:port" -> {"name", "players", "seen"}
var _upnp_thread: Thread


func _ready() -> void:
	theme = FairTheme.get_theme()
	Mods.refresh(Settings.mods_off)
	_keep_up_with_mods()
	_build_ui()
	_pad = MenuPad.new()
	_pad.fallback = func() -> Control: return _pages[_page][1]
	_pad.tab_turned.connect(func(step):
		if _page == "career":
			_career_page.open_tab(posmod(_career_page._tab + step, CareerPage.TABS.size())))
	add_child(_pad)
	Net.roster_changed.connect(_refresh_stage)
	Net.joined_session.connect(_show_lobby)
	Net.join_failed.connect(func(reason): _set_status("Couldn't join: %s" % reason))
	_start_lan_listener()
	if Net.is_online():
		_show_lobby()  # back from a round
	else:
		_open(Game.open_page if _pages.has(Game.open_page) else "home")
	Game.open_page = ""
	_set_status(Settings.hdr_news())
	if not Game.notice.is_empty():
		_set_status(Game.notice)
		Game.notice = ""
	if DisplayServer.get_name() != "headless":
		Engine.max_fps = MENU_FPS
		get_window().size_changed.connect(_fit_window)
		_fit_window()
		# The words first, then the fairground behind them.
		get_tree().process_frame.connect(_build_stage, CONNECT_ONE_SHOT)
	_handle_command_line.call_deferred()


func _exit_tree() -> void:
	if _upnp_thread != null and _upnp_thread.is_started():
		_upnp_thread.wait_to_finish()
	if _listener != null:
		_listener.close()
	if _broadcaster != null:
		_broadcaster.close()
	if DisplayServer.get_name() != "headless":
		get_window().content_scale_factor = 1.0
		Engine.max_fps = Settings.max_fps


func _fit_window() -> void:
	var size := Vector2(get_window().size)
	get_window().content_scale_factor = clampf(minf(size.x / DESIGN.x, size.y / DESIGN.y), 0.5, 4.0)


func _build_stage() -> void:
	if Game.compiling:
		await Game.compiled
	if not is_inside_tree():
		return
	_stage = MenuStage.new()
	add_child(_stage)
	_refresh_stage()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _page != "home" and _page != "lobby":
		_open(_parent(_page))
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_poll_lan()
	_show_pad_help()
	if Net.is_host():
		_broadcast_timer -= delta
		if _broadcast_timer <= 0.0:
			_broadcast_timer = 1.0
			_broadcast_presence()
		if _autostart_players > 0 and Net.roster.size() >= _autostart_players:
			_autostart_players = 0
			Game.start_network_round()


## What the buttons do here, for whoever's on a gamepad.
func _show_pad_help() -> void:
	if _pad_help == null:
		_pad_help = Label.new()
		_pad_help.theme_type_variation = &"Small"
		_pad_help.add_theme_color_override("font_outline_color", Color.BLACK)
		_pad_help.add_theme_constant_override("outline_size", 8)
		_pad_help.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		_pad_help.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_pad_help.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_pad_help.offset_right = -28.0
		_pad_help.offset_bottom = -20.0
		add_child(_pad_help)
	_pad_help.visible = InputSetup.using_pad
	var button := func(index: JoyButton) -> String:
		var event := InputEventJoypadButton.new()
		event.button_index = index
		return InputSetup.event_name(event)
	var help := "%s  Choose" % button.call(JOY_BUTTON_A)
	if _page != "home":
		help += "      Left / right  Change"
		if _page != "lobby":
			help += "      %s  Back" % button.call(JOY_BUTTON_B)
	if _page == "career":
		help += "      %s / %s  Tabs" % [button.call(JOY_BUTTON_LEFT_SHOULDER), button.call(JOY_BUTTON_RIGHT_SHOULDER)]
	_pad_help.text = help


# --- Actions ------------------------------------------------------------------

func _on_offline() -> void:
	Game.bot_count = int(_bots_spin.value)
	Game.start_offline(Game.bot_count)


func _on_host() -> void:
	Game.bot_count = int(_bots_spin.value)
	var port := int(_port_spin.value)
	var err := Net.host(port, _name_edit.text)
	if err != OK:
		_set_status("Couldn't host on port %d (%s)" % [port, error_string(err)])
		return
	_set_status("Hosting on port %d." % port)
	if _code_check.button_pressed:
		Net.open_to_internet()
	if _upnp_check.button_pressed:
		_upnp_thread = Thread.new()
		_upnp_thread.start(_open_port_with_upnp.bind(port))
	_show_lobby()


func _on_join(address := "") -> void:
	var target := address if not address.is_empty() else _address_edit.text.strip_edges()
	if DHInternetLink.is_code(target):
		if Net.join_by_code(target, _name_edit.text) == OK:
			_set_status("Looking for that lobby...")
		else:
			_set_status("Couldn't connect to the internet")
		return
	var port := int(_port_spin.value)
	if target.contains(":"):
		port = clampi(int(target.get_slice(":", 1)), 1, 65535)
		target = target.get_slice(":", 0)
	if target.is_empty() or not (target.is_valid_ip_address() or _looks_like_hostname(target)):
		_set_status("That isn't a lobby code (ten letters and numbers) or an address")
		return
	var err := Net.join(target, port, _name_edit.text)
	if err != OK:
		_set_status("Couldn't connect (%s)" % error_string(err))
		return
	if DisplayServer.get_name() != "headless":
		Net.remember_address(JoinAddress.to_type(target, port, Net.DEFAULT_PORT))
	_set_status("Connecting to %s:%d..." % [target, port])


func _on_leave() -> void:
	Net.leave()
	_open("home")
	_set_status("")


func _open_port_with_upnp(port: int) -> void:
	var upnp := UPNP.new()
	var result := upnp.discover(2000, 2)
	var message := "UPnP: no router found; forward UDP port %d manually" % port
	if result == UPNP.UPNP_RESULT_SUCCESS and upnp.get_gateway() != null and upnp.get_gateway().is_valid_gateway():
		var mapped := upnp.add_port_mapping(port, port, "Demo Hill", "UDP")
		if mapped == UPNP.UPNP_RESULT_SUCCESS:
			message = "UPnP: port %d open. Public address: %s" % [port, upnp.query_external_address()]
	_set_status.call_deferred(message)


# --- LAN discovery ----------------------------------------------------------

func _start_lan_listener() -> void:
	_listener = PacketPeerUDP.new()
	if _listener.bind(DISCOVERY_PORT) != OK:
		_listener = null  # another game on this machine holds the port; LAN list off


func _broadcast_presence() -> void:
	if _broadcaster == null:
		_broadcaster = PacketPeerUDP.new()
		_broadcaster.set_broadcast_enabled(true)
		_broadcaster.set_dest_address("255.255.255.255", DISCOVERY_PORT)
	var message := "%s|%s|%d|%d" % [DISCOVERY_MAGIC, Net.local_name, int(_port_spin.value), Net.roster.size()]
	_broadcaster.put_packet(message.to_utf8_buffer())


func _poll_lan() -> void:
	if _listener == null:
		return
	var now := Time.get_ticks_msec()
	while _listener.get_available_packet_count() > 0:
		var bytes := _listener.get_packet()
		var ip := _listener.get_packet_ip()
		if bytes.size() > 128:
			continue
		var parts := bytes.get_string_from_utf8().split("|")
		if parts.size() != 4 or parts[0] != DISCOVERY_MAGIC:
			continue
		var port := clampi(int(parts[2]), 1, 65535)
		var key := "%s:%d" % [ip, port]
		if not _lan_hosts.has(key) and _lan_hosts.size() >= MAX_LAN_ENTRIES:
			continue
		_lan_hosts[key] = {"name": Net.sanitize_name(parts[1]), "players": clampi(int(parts[3]), 0, 99), "seen": now}
	for key in _lan_hosts.keys():
		if now - int(_lan_hosts[key].seen) > 4000:
			_lan_hosts.erase(key)
	if _lan_list.item_count != _lan_hosts.size():
		_lan_list.clear()
		for key in _lan_hosts:
			var entry: Dictionary = _lan_hosts[key]
			var index := _lan_list.add_item("%s  (%d players)  %s" % [entry.name, entry.players, key])
			_lan_list.set_item_metadata(index, key)


# --- UI -----------------------------------------------------------------------

func _build_ui() -> void:
	var bg := TextureRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.texture = _shade()
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	# With the settings open it's taller than a Steam Deck's screen.
	var scroll := ScrollContainer.new()
	scroll.name = "Scroll"
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 56)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 30)
	scroll.add_child(margin)
	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	column.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	column.add_theme_constant_override("separation", 14)
	margin.add_child(column)
	_build_title(column)
	_build_update_row(column)
	_build_home(column)
	_build_career(column)
	_build_play(column)
	_build_arcade(column)
	_build_host(column)
	_build_join(column)
	_build_garage(column)
	_build_accessories(column)
	_build_mods(column)

	_settings_panel = SettingsPage.new()
	_settings_panel.note.connect(_set_status)
	_page_panel(column, "settings", "Settings").add_child(_settings_panel)
	_pages.settings[1] = _settings_panel.controls
	_settings_panel.controls_wanted.connect(_open.bind("controls"))
	var controls := ControlsPage.new()
	controls.note.connect(_set_status)
	_page_panel(column, "controls", "Controls").add_child(controls)
	_pages.controls[1] = controls._gearbox

	_lobby = LobbyPanel.new()
	_lobby.setup(self)
	_lobby.leave_pressed.connect(_on_leave)
	_lobby.note.connect(_set_status)
	column.add_child(_lobby)
	_pages["lobby"] = [_lobby, _lobby.first_control]

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD
	_status.add_theme_color_override("font_color", FairTheme.MUSTARD)
	_status.add_theme_color_override("font_outline_color", Color.BLACK)
	_status.add_theme_constant_override("outline_size", 6)
	column.add_child(_status)


## Dark down the left, clear on the right, so words read over the picture.
static func _shade() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.32, 0.62])
	gradient.colors = PackedColorArray([Color(0.03, 0.025, 0.02, 0.92), Color(0.03, 0.025, 0.02, 0.6), Color(0.03, 0.025, 0.02, 0.0)])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	return texture


func _build_title(column: VBoxContainer) -> void:
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", -10)
	column.add_child(block)
	_title = block
	var title := Label.new()
	title.text = "DEMO HILL"
	title.add_theme_font_override("font", FairTheme.SLAB)
	title.add_theme_font_size_override("font_size", 104)
	title.add_theme_color_override("font_color", FairTheme.CREAM)
	title.add_theme_color_override("font_shadow_color", FairTheme.RED)
	title.add_theme_constant_override("shadow_offset_x", 5)
	title.add_theme_constant_override("shadow_offset_y", 5)
	block.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "KING OF THE HILL DEMOLITION DERBY"
	subtitle.theme_type_variation = &"Strong"
	subtitle.add_theme_font_size_override("font_size", 33)
	subtitle.add_theme_color_override("font_color", FairTheme.MUSTARD)
	block.add_child(subtitle)


## The version, and a button to get the next one when there is one.
func _build_update_row(column: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	column.add_child(row)
	_version_row = row
	var label := Label.new()
	label.theme_type_variation = &"Small"
	label.text = "Version %s" % Net.version()
	row.add_child(label)
	if not Updater.can_update() or Net.is_online():
		return
	var updater := Updater.new()
	add_child(updater)
	var by_hand := Updater.by_hand(OS.get_name())
	var after := "" if updater.from_steam else " and restart"
	var button := _button(row, "Update" + after, updater.open_page if by_hand else updater.download_and_install)
	button.visible = false
	updater.releases_known.connect(func(): _settings_panel.offer_channels(updater))
	updater.update_found.connect(func(found, newer):
		label.text = ("Version %s is out (you have %s)" if newer else "Stable is %s (you have %s)") % [found, Net.version()]
		label.modulate = Color(1.0, 0.8, 0.35)
		button.text = "Open the download page" if by_hand else ("Update" if newer else "Go back") + after
		button.visible = true)
	updater.up_to_date.connect(func():
		label.text = "Version %s (newest)" % Net.version()
		label.modulate = Color.WHITE
		button.visible = false)
	updater.progress.connect(func(fraction):
		button.disabled = true
		label.text = "Downloading: %d%%" % roundi(fraction * 100.0) if fraction < 1.0 else "Installing...")
	updater.failed.connect(func(reason):
		button.disabled = false
		label.text = "Version %s: %s" % [Net.version(), reason])
	updater.installed.connect(_show_installed)
	updater.check()


## All that's left to do is quit. The game's files are the new version's by
## now, so nothing more can be loaded from them: no menu, and no round either.
func _show_installed() -> void:
	Net.leave()
	var page := ColorRect.new()
	page.name = "Installed"
	page.color = FairTheme.NIGHT
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(page)
	var middle := CenterContainer.new()
	middle.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.add_child(middle)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 20)
	middle.add_child(column)
	var words := Label.new()
	words.text = "The update is installed.\nQuit, then start the game again from Steam."
	words.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(words)
	var quit := _button(column, "Quit", func(): get_tree().quit())
	quit.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_page = "home"  # nothing to go back to
	(get_node("Scroll") as Control).visible = false  # out of reach of a gamepad too
	_pad.fallback = func() -> Control: return quit
	quit.grab_focus()


func _build_home(column: VBoxContainer) -> void:
	var home := VBoxContainer.new()
	home.add_theme_constant_override("separation", 6)
	column.add_child(home)
	for item in [["career", "Career mode"], ["play", "Quick play"], ["arcade", "Arcade mode"], ["host", "Host a game"], ["join", "Join a game"], ["garage", "Your car"], ["mods", "Mods"], ["editor", "Track editor"], ["settings", "Settings"]]:
		_nav_buttons[item[0]] = _nav(home, item[1], _open.bind(item[0]) if item[0] != "editor" else func(): get_tree().change_scene_to_file(Game.EDITOR_SCENE))
	_nav(home, "Quit", func(): get_tree().quit())
	_pages["home"] = [home, _nav_buttons.career]


func _nav(parent: Node, text: String, action: Callable) -> Button:
	var button := _button(parent, text, action)
	button.theme_type_variation = &"Nav"
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size = Vector2(430, 0)
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	# Only a mouse that moves: one lying still would pick whatever the layout
	# slides under it as the menu opens.
	button.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseMotion and event.relative != Vector2.ZERO and not button.has_focus():
			button.grab_focus())
	return button


func _build_career(column: VBoxContainer) -> void:
	var page := _page_panel(column, "career", "Career mode")
	_career_page = CareerPage.new()
	_career_page.shown_changed.connect(_refresh_stage)
	page.add_child(_career_page)
	_pages.career[1] = _career_page


func _build_play(column: VBoxContainer) -> void:
	var page := _page_panel(column, "play", "Quick play")
	_bots_spin = _labeled(page, "Bots", _spin(0, Game.MAX_BOTS, Game.bot_count))
	_bots_spin.value_changed.connect(func(value): Game.bot_count = int(value))
	_round_options(page, 150.0, ["arcade"])
	tire_option(page)
	field_options(page)
	_pages.play[1] = _go(page, "Start your engines", _on_offline)


func _build_arcade(column: VBoxContainer) -> void:
	var page := _page_panel(column, "arcade", "Arcade mode")
	_say(page, "A race on a long track with crates to smash. What's inside is yours to use on the others.")
	var bots: SpinBox = _labeled(page, "Bots", _spin(0, Game.MAX_BOTS, Game.bot_count))
	bots.value_changed.connect(func(value): _bots_spin.value = value)
	_bots_spin.value_changed.connect(func(value): bots.value = value)
	_round_options(page, 150.0, ["contest"])
	tire_option(page)
	field_options(page)
	_pages.arcade[1] = _go(page, "Start your engines", _on_offline)


func _build_host(column: VBoxContainer) -> void:
	var page := _page_panel(column, "host", "Host a game")
	_say(page, "You pick the event in the lobby, once your friends are in.")
	_port_spin = _labeled(page, "Port", _spin(1024, 65535, Net.host_port))
	_code_check = CheckBox.new()
	_code_check.text = "Let friends join over the internet with a code"
	_code_check.button_pressed = DisplayServer.get_name() != "headless"
	page.add_child(_code_check)
	_upnp_check = CheckBox.new()
	_upnp_check.text = "Also open the port on my router (UPnP), to join by address"
	page.add_child(_upnp_check)
	_pages.host[1] = _go(page, "Open the lobby", _on_host)


func _build_join(column: VBoxContainer) -> void:
	var page := _page_panel(column, "join", "Join a game")
	_say(page, "Type the code from your friend's lobby, or pick a game on your network.")
	_lan_list = ItemList.new()
	_lan_list.custom_minimum_size = Vector2(0, 150)
	_lan_list.item_activated.connect(func(index): _on_join(str(_lan_list.get_item_metadata(index))))
	_lan_list.item_clicked.connect(func(index, _at, _button_index): _address_edit.text = str(_lan_list.get_item_metadata(index)))
	page.add_child(_lan_list)
	_address_edit = _labeled(page, "Code", LineEdit.new())
	_address_edit.text = Net.last_address()
	_address_edit.select_all_on_focus = true
	_address_edit.placeholder_text = "BCDFG-23456, or an address"
	_address_edit.text_submitted.connect(func(_t): _on_join())
	_go(page, "Join", func(): _on_join())
	_pages.join[1] = _address_edit


func _build_garage(column: VBoxContainer) -> void:
	var page := _page_panel(column, "garage", "Your car")
	_name_edit = _labeled(page, "Driver", LineEdit.new())
	_name_edit.text = Net.local_name
	_name_edit.max_length = Net.MAX_NAME_LENGTH
	_name_edit.text_changed.connect(func(_t): _save_look())
	_style_option = OptionButton.new()
	list_cars(_style_option)
	_style_option.item_selected.connect(func(_i):
		_save_look()
		list_horns()
		_show_car_facts())
	_labeled(page, "Body", _style_option)
	_paint_button = ColorPickerButton.new()
	_paint_button.color = Net.local_look.paint
	_paint_button.edit_alpha = false
	_paint_button.custom_minimum_size = Vector2(80, 38)
	_paint_button.color_changed.connect(func(_c): _save_look())
	_labeled(page, "Paint", _paint_button)
	_job_option = OptionButton.new()
	list_jobs()
	_job_option.item_selected.connect(func(_i): _save_look())
	_labeled(page, "Paint job", _job_option)
	_horn_option = OptionButton.new()
	list_horns()
	_horn_option.item_selected.connect(func(_i):
		_save_look()
		_try_horn())
	_labeled(page, "Horn", _horn_option)
	_number_spin = _labeled(page, "Number", _spin(0, 99, Net.local_look.number))
	_number_spin.value_changed.connect(func(_v): _save_look())
	_labeled(page, "Gearbox", ControlsPage.gearbox_option())
	_button(page, "Accessories", _open.bind("accessories"))
	_build_car_facts(page)
	_pages.garage[1] = _style_option


func _build_accessories(column: VBoxContainer) -> void:
	var page := _page_panel(column, "accessories", "Accessories")
	_accessories = AccessoriesPage.new()
	page.add_child(_accessories)
	_accessories.changed.connect(_save_look)
	_pages.accessories[1] = _accessories.first_control


func _build_mods(column: VBoxContainer) -> void:
	var page := _page_panel(column, "mods", "Mods")
	var mods := ModsPage.new()
	page.add_child(mods)
	mods.show_mods()
	mods.changed.connect(mods_changed)
	_pages.mods[1] = mods.first_control
	mods.more_wanted.connect(func():
		_open("library")
		_library.look())
	_library = LibraryPage.new()
	_page_panel(column, "library", "Community mods").add_child(_library)
	_pages.library[1] = _library.first_control
	_library.changed.connect(func():
		mods.show_mods()
		mods_changed())


## Everything there is to pick from, after a mod came, went or was switched.
func mods_changed() -> void:
	_keep_up_with_mods()
	list_cars(_style_option)
	_accessories.show_choices()
	list_jobs()
	list_horns()
	_show_car_facts()
	refresh_round_options()
	for options in _fields:
		options.start_over()
	if _stage != null:
		_stage.start_over()
	_refresh_stage()


## The player's own car follows its mod: to a new version of it, or to a
## sedan once the mod is switched off or gone. So do the accessories and
## the track.
func _keep_up_with_mods() -> void:
	var style: int = Net.local_look.style
	if not CarCatalog.is_ours(style) and not CarCatalog.recipe(style).listed and not MonsterTruck.ours().has(style):
		Net.local_look.style = maxi(CarCatalog.find(CarCatalog.id_of(style)), 0)
	var kept := []
	for number: int in Net.local_look.accessories:
		kept.append(AccessoryCatalog.find(AccessoryCatalog.recipe(number).id))
	Net.local_look.accessories = AccessoryCatalog.clean(kept)
	Net.local_look.job = PaintCatalog.find(PaintCatalog.recipe(Net.local_look.job).get("id", ""))
	Net.local_look.horn = HornCatalog.find(HornCatalog.recipe(Net.local_look.horn).get("id", ""))
	if not Game.layout in _tracks():
		Game.layout = maxi(TrackCatalog.find(TrackCatalog.id_of(Game.layout)), 0)


## Fills a list with every car there is to pick, the player's own selected.
## Item ids are the cars' numbers.
func list_cars(list: OptionButton) -> void:
	list.clear()
	for style in CarCatalog.choices() + CarCatalog.monsters():
		list.add_item(CarBodyBuilder.style_label(style), style)
	list.select(maxi(list.get_item_index(Net.local_look.style), 0))


func list_jobs() -> void:
	_job_option.clear()
	_job_option.add_item("Plain", 0)
	for number in PaintCatalog.choices():
		_job_option.add_item(PaintCatalog.name_of(number), number + 1)
	_job_option.select(maxi(_job_option.get_item_index(Net.local_look.job + 1), 0))


## The horns there are, after the one this car came with.
func list_horns() -> void:
	_horn_option.clear()
	_horn_option.add_item("Its own (%s)" % HornCatalog.name_of(HornCatalog.default_for(Net.local_look.style)), 0)
	for number in HornCatalog.choices():
		_horn_option.add_item(HornCatalog.name_of(number), number + 1)
		_horn_option.set_item_tooltip(_horn_option.item_count - 1, HornCatalog.recipe(number).about)
	_horn_option.select(maxi(_horn_option.get_item_index(Net.local_look.horn + 1), 0))


## Lets the player hear what they picked.
func _try_horn() -> void:
	if _horn_sample == null:
		_horn_sample = AudioStreamPlayer.new()
		_horn_sample.bus = CarHorn.BUS
		add_child(_horn_sample)
		_horn_timer = Timer.new()
		_horn_timer.one_shot = true
		_horn_timer.timeout.connect(_horn_sample.stop)
		add_child(_horn_timer)
	var number := HornCatalog.heard(Net.local_look.horn, Net.local_look.style)
	_horn_sample.stream = HornCatalog.stream(number)
	_horn_sample.volume_db = CarHorn.SAMPLE_DB + CarHorn.trim_of(number)
	_horn_sample.play()
	_horn_timer.start(HORN_SAMPLE_SECONDS)


func pick_car(style: int) -> void:
	Net.local_look.style = style
	list_cars(_style_option)
	list_horns()
	_show_car_facts()
	_save_look()


## A framed page with a heading and a way back. Returns its column.
func _page_panel(column: VBoxContainer, page_name: String, heading: String) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.visible = false
	column.add_child(panel)
	var inside := VBoxContainer.new()
	inside.add_theme_constant_override("separation", 12)
	panel.add_child(inside)
	var top := HBoxContainer.new()
	inside.add_child(top)
	var label := Label.new()
	label.text = heading
	label.theme_type_variation = &"Heading"
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(label)
	var back := _button(top, "Back", _open.bind(_parent(page_name)))
	_pages[page_name] = [panel, back]
	return inside


## The page that Back goes to.
static func _parent(page: String) -> String:
	return {"controls": "settings", "accessories": "garage", "library": "mods"}.get(page, "home")


func _open(page: String) -> void:
	var from := _page
	_page = page
	for key in _pages:
		(_pages[key][0] as Control).visible = key == page
	_title.visible = not page in ["lobby", "play", "arcade"]  # those need the room
	_version_row.visible = page != "lobby"
	if page == "career":
		_career_page.enter()
	elif page == "arcade" or (page == "play" and Game.contest == HILL_ROUND.Contest.ARCADE):
		Game.contest = HILL_ROUND.Contest.ARCADE if page == "arcade" else HILL_ROUND.Contest.RACE
		refresh_round_options()
	var focus: Control = _pages[page][1]
	if page == "home" and _nav_buttons.has(from):
		focus = _nav_buttons[from]  # back where the player left off
	if focus.is_visible_in_tree():
		focus.grab_focus()
	_refresh_stage()


## The car behind the menu, or everyone's in the lobby.
func _refresh_stage() -> void:
	if _stage == null:
		return
	var entries: Array[Dictionary] = []
	if _page == "lobby":
		var ids := Net.roster.keys()
		ids.sort()
		for id in ids:
			entries.append(Net.roster[id].duplicate())
	if _page == "career" and not _career_page.shown.is_empty():
		entries.append(_career_page.shown.duplicate())
	if entries.is_empty():
		entries.append(Net.local_look.duplicate())
	_stage.show_cars(entries)


## What the chosen car is like: a line about it and four bars.
func _build_car_facts(parent: Node) -> void:
	_car_about = _say(parent, "")
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 14)
	for rating in CarSpecs.ratings(0):
		var label := Label.new()
		label.text = rating
		grid.add_child(label)
		var bar := ProgressBar.new()
		bar.max_value = 1.0
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(190, 12)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		grid.add_child(bar)
		_car_bars[rating] = bar
	parent.add_child(grid)
	_show_car_facts()


func _show_car_facts() -> void:
	_car_about.text = CarSpecs.of(_style_option.get_selected_id()).about
	var ratings := CarSpecs.ratings(_style_option.get_selected_id())
	for rating in ratings:
		_car_bars[rating].value = ratings[rating]


func _save_look() -> void:
	Net.local_name = Net.sanitize_name(_name_edit.text)
	Net.local_look = {"paint": _paint_button.color, "style": _style_option.get_selected_id(), "number": int(_number_spin.value), "tires": Net.local_look.tires, "accessories": Net.local_look.accessories,
		"job": _job_option.get_selected_id() - 1, "horn": _horn_option.get_selected_id() - 1}
	if DisplayServer.get_name() != "headless":
		Net.save_settings()
	Game.field.changed.emit()  # a bot may be in the same car
	_refresh_stage()


func _say(parent: Node, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = &"Small"
	label.autowrap_mode = TextServer.AUTOWRAP_WORD
	parent.add_child(label)
	return label


func _go(parent: Node, text: String, action: Callable) -> Button:
	var button := _button(parent, text, action)
	button.theme_type_variation = &"Go"
	return button


static func _labeled(parent: Node, text: String, control: Control, label_width := 150.0) -> Control:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(label_width, 0)
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(row)
	return control


static func _spin(min_value: int, max_value: int, value: int) -> SpinBox:
	var spin := SpinBox.new()
	spin.min_value = min_value
	spin.max_value = max_value
	spin.value = value
	spin.rounded = true
	return spin


## A list for each of ROUND_OPTIONS, but for those in `without`; "arcade"
## there leaves only that event out.
func _round_options(parent: Node, label_width := 150.0, without := []) -> void:
	for option in ROUND_OPTIONS:
		if option.setting in without:
			continue
		var list := OptionButton.new()
		for choice in option.names.size():
			if option.setting != "contest" or choice != HILL_ROUND.Contest.ARCADE or not "arcade" in without:
				list.add_item(option.names[choice], choice)
		list.item_selected.connect(func(index):
			Game.set(option.setting, list.get_item_id(index))
			refresh_round_options())
		_labeled(parent, option.label, list, label_width)
		_round_lists.append([list, option.setting])
	refresh_round_options()


## What the bots are like, and the list of them.
func field_options(parent: Node, label_width := 150.0) -> FieldOptions:
	var options := FieldOptions.new()
	options.setup(label_width)
	parent.add_child(options)
	_fields.append(options)
	return options


func _list_tracks(list: OptionButton) -> void:
	list.clear()
	for layout in _tracks():
		list.add_item(TrackCatalog.name_of(layout), layout)
		list.set_item_tooltip(list.item_count - 1, TrackCatalog.recipe(layout).get("about", ""))


## The tracks to pick from for the event that's picked.
func _tracks() -> Array[int]:
	return TrackCatalog.choices_for(Game.contest == HILL_ROUND.Contest.ARCADE)


func refresh_round_options() -> void:
	var tracks := _tracks()
	if not Game.layout in tracks:
		Game.layout = tracks[0]
	for entry in _round_lists:
		var list := entry[0] as OptionButton
		if entry[1] == "layout":
			_list_tracks(list)
		list.select(maxi(list.get_item_index(Game.get(entry[1])), 0))
		# The derby has its own arena.
		if entry[1] == "layout":
			list.disabled = Game.contest in [HILL_ROUND.Contest.DERBY, HILL_ROUND.Contest.MONSTER]
		if entry[1] == "trucks":
			list.disabled = Game.contest != HILL_ROUND.Contest.DERBY
	Game.field.changed.emit()  # the event has a say in what the bots drive
	refresh_tires()


## A list of tires, each with what it does for grip on the track that's picked.
func tire_option(parent: Node, label_width := 150.0) -> OptionButton:
	var list := OptionButton.new()
	for tires in Tires.NAMES:
		list.add_item(tires)
	list.item_selected.connect(func(index):
		Net.local_look.tires = index
		_save_look()
		refresh_tires()
		if Net.is_online():
			Net.update_look())
	_labeled(parent, "Tires", list, label_width)
	var about := _say(parent, "")
	_tire_lists.append([list, about])
	refresh_tires()
	return list


func refresh_tires() -> void:
	# A guest goes by what the host has picked.
	var track: Dictionary = Net.lobby_info if Net.is_client() else Game.picks()
	var paving: int = HILL_ROUND.clean_choice(track.get("paving"), RaceTrack.PAVING_NAMES)
	var weather: int = HILL_ROUND.clean_choice(track.get("weather"), Conditions.WEATHER_NAMES)
	var best := Tires.best(paving, weather)
	for entry in _tire_lists:
		var list: OptionButton = entry[0]
		for kind in Tires.NAMES.size():
			var note := "" if kind == 0 else "  %s grip" % Tires.percent(Tires.gain(kind, paving, weather))
			list.set_item_text(kind, Tires.NAMES[kind] + note + ("  (best here)" if kind == best else ""))
		list.select(Net.local_look.tires)
		entry[1].text = Tires.ABOUT[Net.local_look.tires]


static func _button(parent: Node, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	parent.add_child(button)
	return button


func _show_lobby() -> void:
	_lobby.enter()
	_open("lobby")


func _set_status(text: String) -> void:
	_status.text = text
	if DisplayServer.get_name() == "headless" and not text.is_empty():
		print("[menu] ", text)


static func _looks_like_hostname(text: String) -> bool:
	if text.length() > 253:
		return false
	for c in text:
		if not (c.is_valid_identifier() or c == "-" or c == "." or c.is_valid_int()):
			return false
	return true


func _handle_command_line() -> void:
	var args := OS.get_cmdline_user_args()
	for option in ROUND_OPTIONS:  # the event first: the tracks depend on it
		for arg in args:
			if arg.begins_with("--%s=" % option.setting):
				var wanted := arg.get_slice("=", 1).to_lower()
				var numbers: Array = _tracks() if option.setting == "layout" else range(option.names.size())
				var names: Array = numbers.map(TrackCatalog.name_of) if option.setting == "layout" else option.names
				var index: int = names.map(func(n): return n.to_lower().begins_with(wanted)).find(true)
				if index >= 0 and not wanted.is_empty():
					Game.set(option.setting, numbers[index])
					refresh_round_options()
	for arg in args:
		if arg.begins_with("--port="):
			_port_spin.value = clampi(int(arg.get_slice("=", 1)), 1024, 65535)
		elif arg.begins_with("--bots="):
			_bots_spin.value = clampi(int(arg.get_slice("=", 1)), 0, Game.MAX_BOTS)
		elif arg.begins_with("--ai-cars="):
			Game.field.ask_for_cars(arg.get_slice("=", 1))
		elif arg.begins_with("--ai-drivers="):
			Game.field.ask_for_drivers(arg.get_slice("=", 1))
		elif arg.begins_with("--ai-skill="):
			var level := BotPersonality.LEVEL_NAMES.find(arg.get_slice("=", 1).capitalize())
			Game.field.level = level if level >= 0 else BotPersonality.Level.NORMAL
		elif arg.begins_with("--seed="):
			Game.seed_override = absi(int(arg.get_slice("=", 1)))
			Game.field.draw_again(Game.seed_override)
		elif arg.begins_with("--autostart="):
			_autostart_players = clampi(int(arg.get_slice("=", 1)), 1, Net.MAX_PLAYERS)
		elif arg == "--internet":
			_code_check.button_pressed = true
			Net.invite_changed.connect(func(): print("INVITE %d %s" % [Net.invite_state(), Net.invite_code()]))
	for arg in args:
		if arg == "--host":
			_on_host()
		elif arg.begins_with("--join="):
			_on_join(arg.get_slice("=", 1))
		elif arg == "--offline":
			_on_offline()
		elif arg == "--career":
			_open("career")
