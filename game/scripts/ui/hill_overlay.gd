# SPDX-License-Identifier: GPL-3.0-or-later
# Round status: what the player should be doing and how it's going, whatever
# the event is, and the result banner.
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
		prompt = ("Press %s again to take everyone to the lobby" if _round.mode == _round.Mode.HOST else "Press %s again to leave") % InputSetup.hint("pause")
		if not _round.career_event.is_empty():
			prompt += " without a prize"
	elif _round.restart_armed > 0.0:
		prompt = "Press %s again to restart the round" % InputSetup.hint("restart_round")
	if not prompt.is_empty():
		_center.text = prompt
		_center.add_theme_font_size_override("font_size", 48)


## Ping for a client; for the host, who is waiting to get into a round.
func _update_connection() -> void:
	var text: String = _round.CONTEST_NAMES[_round.contest]
	if _round.contest == _round.Contest.HILL:
		text = "Truck driver: %s" % _round.personality_name()
	if _round.mode == _round.Mode.CLIENT:
		text += "\nPing: %d ms" % roundi(_round.net.ping_ms())
	elif _round.mode == _round.Mode.HOST:
		var waiting := PackedStringArray()
		for id in Net.roster:
			if not _round.car_specs.any(func(spec): return spec.kind == "human" and spec.peer == id):
				waiting.append(Net.roster[id].name)
		if not waiting.is_empty():
			text += "\n%s waiting to join: press %s twice to start a new round" % [", ".join(waiting), InputSetup.hint("restart_round")]
	_truck_label.text = text


func _process(delta: float) -> void:
	if _round == null:
		return
	_update_center(delta)
	_update_connection()
	match _round.contest:
		_round.Contest.RACE, _round.Contest.ARCADE:
			_show_race()
		_round.Contest.DERBY:
			_show_derby()
		_round.Contest.MONSTER:
			_show_freestyle()
		_:
			_show_hill()
	if _round.is_closing():
		_riders.text = "%s\n%s" % [closing_text(_round.contest, _round.elapsed, _round.ride_laps()), _riders.text]
	if not _round.player.is_alive():
		_status.text = "WRECKED"
		var watching: String = _round.spectate_name()
		if not watching.is_empty():
			_status.text += ": watching %s (left/right to switch)" % watching
		_hold.visible = false
	_show_result()


static func _ordinal(place: int) -> String:
	return ["1st", "2nd", "3rd"][place] if place < 3 else "%dth" % (place + 1)


## The first few in the running order.
func _leaders() -> String:
	var names := PackedStringArray()
	var order: Array = _round.order()
	for place in mini(order.size(), 4):
		names.append("%d. %s" % [place + 1, _round.car_name(order[place])])
	return "   ".join(names)


func _show_race() -> void:
	var me: int = _round.player_id
	var place: int = _round.order().find(me)
	_riders.text = _leaders()
	_hold.visible = false
	if place < 0:
		_status.text = "%d laps" % _round.race.laps
	elif _round.is_done(me):
		_status.text = "Finished %s!" % _ordinal(place)
	else:
		_status.text = "%s of %d" % [_ordinal(place), _round.cars.size()]
		if not _round.placed().is_empty():
			_status.text += ": the winner is home, finish quickly!"


func _show_derby() -> void:
	var me: int = _round.player_id
	var running: int = _round.cars.filter(func(car): return car.is_alive()).size()
	_riders.text = "%d of %d still running" % [running, _round.cars.size()]
	var left: float = _round.hold_progress(me) * RoundClock.hit_seconds(_round.elapsed)
	_hold.visible = _round.phase == _round.Phase.RACING and left <= DerbyRules.WARNING_SECONDS and not _round.is_finished()
	if _hold.visible:
		_status.text = "HIT SOMEBODY! Out in %d s" % ceili(left)
		_hold.value = left / DerbyRules.WARNING_SECONDS * 100.0
	else:
		_status.text = "Last car running wins!"


func _show_freestyle() -> void:
	var me: int = _round.player_id
	var left := ceili(maxf(FreestyleRules.LIMIT - _round.elapsed, 0.0))
	var names := PackedStringArray()
	var order: Array = _round.order()
	for place in mini(order.size(), 4):
		names.append("%d. %s %d" % [place + 1, _round.car_name(order[place]), _round.points(order[place])])
	_riders.text = "   ".join(names)
	var shout: String = _round.freestyle.call_for(me)
	_status.text = "%d:%02d   %d points%s" % [left / 60, left % 60, _round.points(me), "   %s" % shout if shout != "" else ""]
	_hold.visible = false


func _show_hill() -> void:
	var me: int = _round.player_id
	var riders := PackedStringArray()
	for id in _round.cars.size():
		if _round.is_holding(id):
			riders.append("%s %d%%" % [_round.car_name(id), roundi(_round.hold_progress(id) * 100.0)])
	_riders.text = "On the trailer: " + (", ".join(riders) if not riders.is_empty() else "nobody")

	if _round.is_holding(me):
		_status.text = "ON THE TRAILER! Hold on!"
		_hold.visible = true
		_hold.value = _round.hold_progress(me) * 100.0
	elif _round.is_lapped(me):
		_status.text = "LAPPED: pass the truck!"
		_hold.visible = false
	else:
		_status.text = "Get on the trailer!"
		_hold.visible = false


## What the officials are doing about a round that drags on.
static func closing_text(contest: int, elapsed: float, ride := RoundClock.FULL_RIDE) -> String:
	var left := ceili(RoundClock.seconds_left(elapsed))
	var clock := "Closing time, %d:%02d left" % [left / 60, left % 60]
	match contest:
		0:
			return "%s: %d%% of a lap wins" % [clock, roundi(RoundClock.ride_needed(elapsed) * ride * 100.0)]
		2:
			return "%s: a hit every %d s" % [clock, roundi(RoundClock.hit_seconds(elapsed))]
	return clock


func _show_result() -> void:
	var me: int = _round.player_id
	_banner.visible = _round.is_finished()
	if _banner.visible:
		var winner: int = _round.winner()
		var text := "No winner" if winner < 0 else ("YOU WIN!" if winner == me else "%s wins" % _round.car_title(winner))
		var places: Array = _round.placed()
		for place in range(1, mini(places.size(), 3)):
			text += "\n%s: %s" % [_ordinal(place), _round.car_title(places[place])]
		if not _round.career_event.is_empty():
			_banner.text = "%s\n\n%s\n\nPress %s for the garage" % [text, prize_text(_round.career_event, places.find(me)), InputSetup.hint("restart_round")]
			return
		text += "\n\n" + _scoreboard()
		var again := "Press %s to go again" % InputSetup.hint("restart_round") if _round.mode != _round.Mode.CLIENT else "Waiting for the host to start the next round"
		_banner.text = text + "\n\n" + again


## Career mode: what the player's place is worth.
static func prize_text(event: Dictionary, place: int) -> String:
	var prize := Career.purse(event, place)
	return "You won $%s" % Career.commas(prize) if prize > 0 else "No prize this time"


## Session standings including this round, best first.
func _scoreboard() -> String:
	var totals: Dictionary = Game.with_result(_round.scores_before, _round)
	var rows: Array = []
	for id in _round.car_specs.size():
		if _round.car_specs[id].kind == "junk":
			continue
		var key: String = Game.score_key(_round.car_specs[id])
		rows.append([int(totals.get(key, 0)), _round.car_title(id)])
	rows.sort_custom(func(a, b): return a[0] > b[0])
	var lines := PackedStringArray(["Standings"])
	for row in rows.slice(0, 8):
		lines.append("%s  %d" % [row[1], row[0]])
	return "\n".join(lines)
