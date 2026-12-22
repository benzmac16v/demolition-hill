# SPDX-License-Identifier: GPL-3.0-or-later
# Round status: truck personality, who's on the trailer, the player's hold
# progress or lapped warning, and the result banner.
extends CanvasLayer

var _round: Node
var _center: Label
var _go_time := 0.0
var _was_racing := false

@onready var _truck_label: Label = %TruckLabel
@onready var _status: Label = %Status
@onready var _hold: ProgressBar = %Hold
@onready var _riders: Label = %Riders
@onready var _banner: Label = %Banner


func setup(round_node: Node) -> void:
	_round = round_node
	_truck_label.text = "Truck driver: %s" % _round.personality_name()
	_center = Label.new()
	_center.set_anchors_preset(Control.PRESET_CENTER)
	_center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_center.grow_vertical = Control.GROW_DIRECTION_BOTH
	_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_center.add_theme_font_size_override("font_size", 96)
	_center.add_theme_color_override("font_outline_color", Color.BLACK)
	_center.add_theme_constant_override("outline_size", 12)
	add_child(_center)


## Big centre text: waiting, 3-2-1, GO!
func _update_center(delta: float) -> void:
	var racing: bool = _round.phase == _round.Phase.RACING
	if racing and not _was_racing:
		_go_time = 1.0
	_was_racing = racing
	_go_time = maxf(_go_time - delta, 0.0)
	match _round.phase:
		_round.Phase.WAITING:
			var loading: PackedStringArray = _round.net.still_loading() if _round.mode == _round.Mode.HOST else PackedStringArray()
			_center.text = "Waiting for %s..." % (", ".join(loading) if not loading.is_empty() else "players")
			_center.add_theme_font_size_override("font_size", 48)
		_round.Phase.COUNTDOWN:
			_center.text = str(ceili(_round.countdown))
			_center.add_theme_font_size_override("font_size", 96)
		_:
			_center.text = "GO!" if _go_time > 0.0 else ""
	var prompt := ""
	if _round.net != null and _round.net.is_quiet():
		prompt = "Connection trouble: waiting for the host..."
	if _round.leave_armed > 0.0:
		prompt = "Press Esc again to take everyone to the lobby" if _round.mode == _round.Mode.HOST else "Press Esc again to leave"
	elif _round.restart_armed > 0.0:
		prompt = "Press Enter again to restart the round"
	if not prompt.is_empty():
		_center.text = prompt
		_center.add_theme_font_size_override("font_size", 48)


## Ping for a client; for the host, who is waiting to get into a round.
func _update_connection() -> void:
	var text := "Truck driver: %s" % _round.personality_name()
	if _round.mode == _round.Mode.CLIENT:
		text += "\nPing: %d ms" % roundi(_round.net.ping_ms())
	elif _round.mode == _round.Mode.HOST:
		var waiting := PackedStringArray()
		for id in Net.roster:
			if not _round.car_specs.any(func(spec): return spec.kind == "human" and spec.peer == id):
				waiting.append(Net.roster[id].name)
		if not waiting.is_empty():
			text += "\n%s waiting to join: press Enter twice to start a new round" % ", ".join(waiting)
	_truck_label.text = text


func _process(delta: float) -> void:
	if _round == null:
		return
	_update_center(delta)
	_update_connection()
	var me: int = _round.player_id
	var riders := PackedStringArray()
	for id in _round.cars.size():
		if _round.is_holding(id):
			riders.append("%s %d%%" % [_round.car_name(id), roundi(_round.hold_progress(id) * 100.0)])
	_riders.text = "On the trailer: " + (", ".join(riders) if not riders.is_empty() else "nobody")

	if not _round.player.is_alive():
		_status.text = "WRECKED: watching %s (left/right to switch)" % _round.spectate_name()
		_hold.visible = false
	elif _round.is_holding(me):
		_status.text = "ON THE TRAILER! Hold on!"
		_hold.visible = true
		_hold.value = _round.hold_progress(me) * 100.0
	elif _round.is_lapped(me):
		_status.text = "LAPPED: pass the truck to get back on the lead lap"
		_hold.visible = false
	else:
		_status.text = "Get on the trailer!"
		_hold.visible = false

	_banner.visible = _round.is_finished()
	if _banner.visible:
		var winner: int = _round.winner()
		var text := "No winner" if winner < 0 else ("YOU WIN!" if winner == me else "%s wins" % _round.car_name(winner))
		var second: int = _round.second()
		if second >= 0:
			text += "\n2nd: %s" % _round.car_name(second)
		text += "\n\n" + _scoreboard()
		var again := "Press Enter / X to race again" if _round.mode != _round.Mode.CLIENT else "Waiting for the host to start the next round"
		_banner.text = text + "\n\n" + again


## Session standings including this round, best first.
func _scoreboard() -> String:
	var totals: Dictionary = Game.with_result(_round.scores_before, _round)
	var rows: Array = []
	for id in _round.car_specs.size():
		var key: String = Game.score_key(_round.car_specs[id])
		rows.append([int(totals.get(key, 0)), _round.car_name(id)])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	var lines := PackedStringArray(["Standings"])
	for row in rows.slice(0, 8):
		lines.append("%s  %d" % [row[1], row[0]])
	return "\n".join(lines)
