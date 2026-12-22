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
	var me: int = _round.player_id
	var riders := PackedStringArray()
	for id in _round.cars.size():
		if _round.is_holding(id):
			riders.append("%s %d%%" % [_round.car_name(id), roundi(_round.hold_progress(id) * 100.0)])
	_riders.text = "On the trailer: " + (", ".join(riders) if not riders.is_empty() else "nobody")

	if not _round.player.is_alive():
		_status.text = "WRECKED: spectating"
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
		var again := "Press Enter / X to race again" if _round.mode != _round.Mode.CLIENT else "Waiting for the host to start the next round"
		_banner.text = text + "\n\n" + again
