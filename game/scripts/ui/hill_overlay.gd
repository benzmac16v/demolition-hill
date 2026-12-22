# SPDX-License-Identifier: GPL-3.0-or-later
# Round status: truck personality, who's on the trailer, the player's hold
# progress or lapped warning, and the result banner.
extends CanvasLayer

var _round: Node

@onready var _truck_label: Label = %TruckLabel
@onready var _status: Label = %Status
@onready var _hold: ProgressBar = %Hold
@onready var _riders: Label = %Riders
@onready var _banner: Label = %Banner


func setup(round_node: Node) -> void:
	_round = round_node
	_truck_label.text = "Truck driver: %s" % _round.personality_name()


func _process(_delta: float) -> void:
	if _round == null:
		return
	var rules: DHHillRules = _round.rules
	var riders := PackedStringArray()
	for id in _round.cars.size():
		if rules.is_holding(id):
			riders.append("%s %d%%" % [_round.car_name(id), roundi(rules.get_hold_progress(id) * 100.0)])
	_riders.text = "On the trailer: " + (", ".join(riders) if not riders.is_empty() else "nobody")

	if not _round.player.is_alive():
		_status.text = "WRECKED: spectating"
		_hold.visible = false
	elif rules.is_holding(0):
		_status.text = "ON THE TRAILER! Hold on!"
		_hold.visible = true
		_hold.value = rules.get_hold_progress(0) * 100.0
	elif _round.is_lapped(0):
		_status.text = "LAPPED: pass the truck to get back on the lead lap"
		_hold.visible = false
	else:
		_status.text = "Get on the trailer!"
		_hold.visible = false

	if rules.is_finished():
		_banner.visible = true
		var winner: int = rules.get_winner()
		var text := "No winner" if winner < 0 else ("YOU WIN!" if winner == 0 else "%s wins" % _round.car_name(winner))
		var second: int = rules.get_second()
		if second >= 0:
			text += "\n2nd: %s" % _round.car_name(second)
		_banner.text = text + "\n\nPress Enter / X to race again"
