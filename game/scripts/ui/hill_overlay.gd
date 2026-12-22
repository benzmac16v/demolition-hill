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
			_center.text = "Waiting for players..."
			_center.add_theme_font_size_override("font_size", 48)
		_round.Phase.COUNTDOWN:
			_center.text = str(ceili(_round.countdown))
			_center.add_theme_font_size_override("font_size", 96)
		_:
			_center.text = "GO!" if _go_time > 0.0 else ""
	if _round.leave_armed > 0.0:
		_center.text = "Press Esc again to leave"
		_center.add_theme_font_size_override("font_size", 48)


func _process(delta: float) -> void:
	if _round == null:
		return
	_update_center(delta)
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
