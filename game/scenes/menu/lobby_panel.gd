# SPDX-License-Identifier: GPL-3.0-or-later
# The lobby: who's in and who's ready, what's next, how friends join, and a
# chat. The host picks the event and starts it; everyone else sees the picks.
class_name LobbyPanel
extends PanelContainer

signal leave_pressed
signal note(text: String)

const ADDRESS_REFRESH_SECONDS := 2.0
const CHAT_LINES := 60
const LABEL_WIDTH := 86.0
const MENU := preload("res://scenes/menu/main_menu.gd")

var first_control: Control

var _menu: Control
var _heading: Label
var _players: VBoxContainer
var _invite_panel: VBoxContainer
var _invite_text: Label
var _invite_note: Label
var _invite_button: Button
var _route: Label
var _address_panel: VBoxContainer
var _shown_addresses: Array[Dictionary] = []
var _address_timer := 0.0
var _host_options: GridContainer
var _bots: SpinBox
var _field: FieldOptions
var _guest_bots: Label
var _next_up: Label
var _mods_heading: Label
var _mods_scroll: ScrollContainer
var _mods: ModOffers
var _style: OptionButton
var _chat: RichTextLabel
var _chat_edit: LineEdit
var _start: Button
var _ready_button: Button


func setup(menu: Control) -> void:
	_menu = menu
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	add_child(column)
	_heading = _label(column, "", &"Heading")
	_build_invite(column)
	_route = _label(column, "No direct way to the host was found, so this goes through a relay. Expect a little more delay.", &"Small")
	_route.autowrap_mode = TextServer.AUTOWRAP_WORD
	_route.visible = false
	_address_panel = VBoxContainer.new()
	_address_panel.add_theme_constant_override("separation", 2)
	column.add_child(_address_panel)

	_players = VBoxContainer.new()
	_players.add_theme_constant_override("separation", 4)
	column.add_child(_players)

	_mods_heading = _label(column, "", &"Strong")
	_mods_heading.autowrap_mode = TextServer.AUTOWRAP_WORD
	_mods_scroll = ScrollContainer.new()
	_mods_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_mods_scroll.follow_focus = true
	column.add_child(_mods_scroll)
	_mods = ModOffers.new()
	_mods.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mods_scroll.add_child(_mods)
	_mods.wanted.connect(Net.mod_share.fetch)

	# Up here, or setting up the bots pushes them off a small screen.
	var buttons := HBoxContainer.new()
	column.add_child(buttons)
	_start = MENU._button(buttons, "Start round", Game.start_network_round)
	_ready_button = MENU._button(buttons, "I'm ready", func(): Net.set_ready(not _am_ready()))
	for button in [_start, _ready_button]:
		button.theme_type_variation = &"Go"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	MENU._button(buttons, "Leave", func(): leave_pressed.emit())

	var car_row := HBoxContainer.new()
	column.add_child(car_row)
	_label(car_row, "Your car").custom_minimum_size.x = LABEL_WIDTH
	_style = OptionButton.new()
	menu.list_cars(_style)
	_style.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style.item_selected.connect(_on_style)
	car_row.add_child(_style)
	menu.tire_option(column, LABEL_WIDTH)

	_next_up = _label(column, "", &"Strong")
	_next_up.autowrap_mode = TextServer.AUTOWRAP_WORD
	# The host can change these between rounds without anyone leaving.
	_host_options = GridContainer.new()
	_host_options.columns = 2
	_host_options.add_theme_constant_override("h_separation", 18)
	_host_options.add_theme_constant_override("v_separation", 8)
	column.add_child(_host_options)
	_bots = MENU._labeled(_host_options, "Bots", MENU._spin(0, Game.MAX_BOTS, Game.bot_count), 74.0)
	_bots.value_changed.connect(func(value): Game.bot_count = int(value))
	menu._round_options(_host_options, 74.0)
	_field = menu.field_options(column, LABEL_WIDTH)
	_guest_bots = _label(column, "", &"Small")
	_guest_bots.autowrap_mode = TextServer.AUTOWRAP_WORD

	_chat = RichTextLabel.new()
	_chat.custom_minimum_size = Vector2(0, 110)
	_chat.scroll_following = true
	_chat.focus_mode = Control.FOCUS_NONE
	column.add_child(_chat)
	_chat_edit = LineEdit.new()
	_chat_edit.placeholder_text = "Say something..."
	_chat_edit.max_length = Net.MAX_CHAT_LENGTH
	_chat_edit.keep_editing_on_text_submit = true
	_chat_edit.text_submitted.connect(func(text):
		Net.send_chat(text)
		_chat_edit.clear())
	column.add_child(_chat_edit)

	first_control = _ready_button

	Net.roster_changed.connect(_refresh)
	Net.lobby_info_changed.connect(_refresh)
	Net.invite_changed.connect(_refresh_invite)
	Net.chat_received.connect(_on_chat)
	Net.mod_share.changed.connect(_refresh_mods)
	Net.mod_share.failed.connect(func(reason): note.emit(reason))
	Net.mod_share.arrived.connect(func(title):
		note.emit("%s is in, and on your Mods page." % title)
		_menu.mods_changed()
		_menu.list_cars(_style))


func enter() -> void:
	var hosting := Net.is_host()
	_host_options.visible = hosting
	_next_up.visible = not hosting
	_field.visible = hosting
	_guest_bots.visible = not hosting
	_address_panel.visible = hosting
	_start.visible = hosting
	_ready_button.visible = not hosting
	first_control = _start if hosting else _ready_button
	_menu._pages.lobby[1] = first_control
	_bots.set_value_no_signal(Game.bot_count)
	_menu.list_cars(_style)
	_menu.refresh_round_options()
	_address_timer = 0.0
	_refresh()
	_refresh_invite()
	_refresh_mods()


func _process(delta: float) -> void:
	if not visible:
		return
	_route.visible = Net.is_relayed()
	if not Net.is_host():
		return
	var info: Dictionary = Game.picks()
	info.bots = Game.bot_count
	info.field = BotField.describe(Game.next_bots())
	Net.share_lobby_info(info)
	# A VPN can come up after hosting starts.
	_address_timer -= delta
	if _address_timer <= 0.0:
		_address_timer = ADDRESS_REFRESH_SECONDS
		_refresh_addresses()


func _build_invite(column: VBoxContainer) -> void:
	_invite_panel = VBoxContainer.new()
	_invite_panel.add_theme_constant_override("separation", 2)
	column.add_child(_invite_panel)
	_invite_note = _label(_invite_panel, "", &"Small")
	_invite_note.autowrap_mode = TextServer.AUTOWRAP_WORD
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_invite_panel.add_child(row)
	_invite_text = _label(row, "", &"Strong")
	_invite_text.add_theme_font_size_override("font_size", 44)
	_invite_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_invite_button = MENU._button(row, "Copy", _on_invite_button)


## The code friends join with. It's only shown once it works.
func _refresh_invite() -> void:
	var code := Net.invite_code()
	_invite_panel.visible = Net.is_host() and not code.is_empty()
	var state := Net.invite_state()
	_invite_text.text = code if state == DHInternetLink.READY else ""
	_invite_button.visible = state != DHInternetLink.STARTING
	_invite_button.text = "Copy" if state == DHInternetLink.READY else "Try again"
	match state:
		DHInternetLink.STARTING:
			_invite_note.text = "Getting a code for your friends..."
		DHInternetLink.READY:
			_invite_note.text = "Friends anywhere join with this code:"
		_:
			_invite_note.text = "Couldn't get a code. Check your internet connection."


func _on_invite_button() -> void:
	if Net.invite_state() == DHInternetLink.READY:
		DisplayServer.clipboard_set(Net.invite_code())
		note.emit("Copied %s" % Net.invite_code())
	else:
		Net.open_to_internet()


## What's next, in words, from the host's picks (checked: they came over the
## network).
static func describe(info: Dictionary) -> String:
	if info.is_empty():
		return "The host is picking the next event."
	var picks := {}
	for option in MENU.ROUND_OPTIONS:
		if option.setting == "layout":
			picks.layout = TrackCatalog.name_of(TrackCatalog.unpack_layout(info))
			continue
		picks[option.setting] = option.names[MENU.HILL_ROUND.clean_choice(info.get(option.setting), option.names)]
	var raw_bots = info.get("bots")
	var bots: int = clampi(raw_bots, 0, Game.MAX_BOTS) if typeof(raw_bots) == TYPE_INT else 0
	var names: Array = MENU.HILL_ROUND.CONTEST_NAMES
	var derby: bool = picks.contest == names[MENU.HILL_ROUND.Contest.DERBY]
	var where := "" if derby or picks.contest == names[MENU.HILL_ROUND.Contest.MONSTER] else ", %s" % picks.layout
	var sky := Conditions.describe(Conditions.DAYTIME_NAMES.find(picks.daytime), Conditions.WEATHER_NAMES.find(picks.weather))
	return "Next: %s%s, %s, %s, %s" % [picks.contest, where, picks.paving, sky, "no bots" if bots == 0 else ("1 bot" if bots == 1 else "%d bots" % bots)] \
		+ (", monster trucks allowed" if derby and picks.trucks == MENU.HILL_ROUND.TRUCK_RULES[1] else "")


## The bots one by one, in the host's words (checked likewise).
static func describe_bots(info: Dictionary) -> String:
	var bots := BotField.read(info.get("field"))
	var level: String = BotPersonality.LEVEL_NAMES[MENU.HILL_ROUND.clean_choice(info.get("level", BotPersonality.Level.NORMAL), BotPersonality.LEVEL_NAMES)]
	if bots.is_empty():
		return ""
	# In freestyle they're nobody in particular, and the level is for those who are.
	var anybody := bots.all(func(bot): return bot[2] == BotField.ANYBODY)
	return ("Bots: " if anybody else "Bots (%s): " % level.to_lower()) + BotField.tell(bots)


func _am_ready() -> bool:
	return Net.roster.has(Net.local_id()) and Net.roster[Net.local_id()].ready


func _on_style(index: int) -> void:
	var style := _style.get_item_id(index)
	_menu.pick_car(style)
	Net.update_look()
	note.emit(CarSpecs.of(style).about)


func _refresh() -> void:
	if not Net.is_online():
		return
	var hosting := Net.is_host()
	_heading.text = "%s  %d/%d" % ["Your lobby" if hosting else "In the lobby", Net.roster.size(), Net.MAX_PLAYERS]
	_next_up.text = describe(Net.lobby_info)
	_guest_bots.text = describe_bots(Net.lobby_info)
	_menu.refresh_tires()
	_ready_button.text = "Not ready" if _am_ready() else "I'm ready"
	var guests := Net.roster.size() - 1
	_start.text = "Start round" if guests == 0 else "Start round (%d of %d ready)" % [Net.ready_count(), guests]
	for child in _players.get_children():
		child.free()
	var ids := Net.roster.keys()
	ids.sort()
	_field.start_over()  # somebody in, one bot fewer
	for id in ids:
		_players.add_child(_player_row(id, Net.roster[id], hosting))


func _player_row(id: int, entry: Dictionary, hosting: bool) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var plate := Label.new()
	plate.text = str(entry.number)
	plate.theme_type_variation = &"Strong"
	plate.custom_minimum_size = Vector2(44, 0)
	plate.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plate.add_theme_stylebox_override("normal", FairTheme.box(entry.paint, FairTheme.CREAM, 1, 4))
	plate.add_theme_color_override("font_color", Color.BLACK if entry.paint.get_luminance() > 0.45 else Color.WHITE)
	row.add_child(plate)
	var who := _label(row, entry.name, &"Strong")
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	who.clip_text = true
	var points := int(Game.scores.get(Game.score_key({"kind": "human", "name": entry.name}), 0))
	if points > 0:
		_label(row, "%d pts" % points, &"Small")
	_label(row, CarBodyBuilder.style_name(entry.style), &"Small")
	var state := _label(row, "Host" if id == 1 else ("Ready" if entry.ready else "Not ready"), &"Strong")
	state.custom_minimum_size = Vector2(92, 0)
	state.add_theme_color_override("font_color", FairTheme.MUSTARD if id == 1 else (FairTheme.GREEN if entry.ready else FairTheme.FADED))
	if hosting and id != 1:
		var out := MENU._button(row, "Kick", Net.kick.bind(id))
		out.tooltip_text = "Remove %s from the game" % entry.name
	return row


## A guest sees which of the host's mods they lack.
func _refresh_mods() -> void:
	var share := Net.mod_share
	var lacking := share.lacking() if Net.is_client() else []
	_mods_heading.visible = not lacking.is_empty()
	_mods_heading.text = "The host has %s you don't. You can play without; to see and use everything, get %s:" % (["a mod", "it"] if lacking.size() == 1 else ["%d mods" % lacking.size(), "them"])
	var held := _mods.is_ancestor_of(get_viewport().gui_get_focus_owner()) if is_inside_tree() and get_viewport().gui_get_focus_owner() != null else false
	_mods.show_offers(lacking, share.fetching(), share.progress())
	_mods_scroll.visible = not lacking.is_empty()
	_mods_scroll.custom_minimum_size.y = minf(lacking.size() * 64.0, 170.0)
	if held and get_viewport().gui_get_focus_owner() == null:
		first_control.grab_focus()  # its row is gone


func _on_chat(from_name: String, text: String) -> void:
	# push_* and add_text never read markup, so nobody can restyle the chat.
	if _chat.get_paragraph_count() > CHAT_LINES:
		_chat.remove_paragraph(0)
	_chat.push_color(FairTheme.MUSTARD)
	_chat.add_text(from_name + ": ")
	_chat.pop()
	_chat.add_text(text)
	_chat.newline()


## Tells the host what friends should type, with a copy button for each.
func _refresh_addresses() -> void:
	var found := JoinAddress.find()
	if found == _shown_addresses and _address_panel.get_child_count() > 0:
		return  # leave the buttons alone so focus isn't lost
	_shown_addresses = found
	for child in _address_panel.get_children():
		child.free()
	var heading := _label(_address_panel, "", &"Small")
	if found.is_empty():
		heading.text = "No network found. Connect to your network or VPN and the address to share will appear here."
		heading.autowrap_mode = TextServer.AUTOWRAP_WORD
		return
	heading.text = "On your network or VPN they can use this address:" if not Net.invite_code().is_empty() else "Friends join with this address:"
	for entry in found:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		_address_panel.add_child(row)
		var to_type := JoinAddress.to_type(entry.address, Net.host_port, Net.DEFAULT_PORT)
		var address := _label(row, to_type, &"Strong")
		address.add_theme_font_size_override("font_size", 34 if entry == found[0] and Net.invite_code().is_empty() else 24)
		var network := _label(row, ("VPN (%s)" if entry.vpn else "Home network (%s)") % entry.network, &"Small")
		network.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		MENU._button(row, "Copy", func():
			DisplayServer.clipboard_set(to_type)
			note.emit("Copied %s" % to_type))


static func _label(parent: Node, text: String, variation := &"") -> Label:
	var label := Label.new()
	label.text = text
	label.theme_type_variation = variation
	parent.add_child(label)
	return label
