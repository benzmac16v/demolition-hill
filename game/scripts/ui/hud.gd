# SPDX-License-Identifier: GPL-3.0-or-later
# Driving HUD (speed, gear, rpm, lap) plus an F3 debug overlay with per-wheel
# telemetry and frame/physics timings.
extends CanvasLayer

const MPS_TO_MPH := 2.23694
const WHEEL_NAMES := ["FL", "FR", "RL", "RR"]
const SURFACE_NAMES := ["loose dirt", "packed dirt", "mud", "grass", "concrete", "steel", "wood"]

@export var car: DHVehicle
@export var track: OvalTrack

var _lap := DHLapProgress.new()
var _lap_started := false
var _sim_ms := 0.0

@onready var _speed: Label = %Speed
@onready var _gear: Label = %Gear
@onready var _rpm: ProgressBar = %Rpm
@onready var _lap_label: Label = %Lap
@onready var _debug: Label = %Debug


func _physics_process(_delta: float) -> void:
	if car == null:
		return
	if track != null:
		var fraction := track.lap_fraction(car.global_position)
		if not _lap_started:
			_lap.reset(fraction)
			_lap_started = true
		_lap.update(fraction)
	var usec := DHVehicle.consume_sim_time_usec()
	_sim_ms = lerpf(_sim_ms, usec / 1000.0, 0.05)


func _process(_delta: float) -> void:
	if car == null:
		return
	_speed.text = "%d mph" % roundi(absf(car.get_forward_speed()) * MPS_TO_MPH)
	var gear := car.get_gear()
	_gear.text = "R" if gear < 0 else str(gear)
	_rpm.value = car.get_engine_rpm()
	_lap_label.text = "Lap %d  (%d%%)" % [maxi(_lap.get_completed_laps(), 0) + 1, roundi(fposmod(_lap.get_total(), 1.0) * 100.0)]
	if _debug.visible:
		_debug.text = _debug_text()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("debug_overlay"):
		_debug.visible = not _debug.visible


func _debug_text() -> String:
	var lines := PackedStringArray()
	lines.append("%d fps | frame %.2f ms | vehicle sim %.3f ms/tick" % [
		Engine.get_frames_per_second(), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, _sim_ms])
	lines.append("rpm %d | gear %d | %.1f m/s" % [car.get_engine_rpm(), car.get_gear(), car.get_forward_speed()])
	var pads := Input.get_connected_joypads()
	lines.append("controllers: %s | throttle %.2f brake %.2f steer %+.2f" % [
		", ".join(pads.map(func(id: int) -> String: return Input.get_joy_name(id))) if not pads.is_empty() else "none",
		Input.get_action_strength("throttle"), Input.get_action_strength("brake"),
		Input.get_axis("steer_left", "steer_right")])
	for i in 4:
		var slip := car.get_wheel_slip(i)
		var surface := car.get_wheel_surface(i)
		lines.append("%s %s load %5d N  slip %+.2f  angle %+5.1f°  %s" % [
			WHEEL_NAMES[i],
			"●" if car.is_wheel_in_contact(i) else "○",
			roundi(car.get_wheel_load(i)),
			slip.x,
			rad_to_deg(slip.y),
			SURFACE_NAMES[surface] if surface < SURFACE_NAMES.size() else "?",
		])
	return "\n".join(lines)
