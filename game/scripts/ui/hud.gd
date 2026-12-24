# SPDX-License-Identifier: GPL-3.0-or-later
# Driving HUD (speed, gear, rpm, lap) plus an F3 debug overlay with per-wheel
# telemetry and frame/physics timings.
extends CanvasLayer

const MPS_TO_MPH := 2.23694
const SHIFT_LIGHT_RPM := 4300.0
const WHEEL_NAMES := ["FL", "FR", "RL", "RR"]
const SURFACE_NAMES := ["loose dirt", "packed dirt", "mud", "grass", "concrete", "steel", "wood", "asphalt",
	"packed snow", "loose snow", "ice", "wet asphalt"]

@export var car: DHVehicle
@export var track: RaceTrack

## Laps in the race; 0 when they aren't counted down, -1 to show none.
var _laps := 0
var _lap := DHLapProgress.new()
var _lap_started := false
var _sim_ms := 0.0

@onready var _speed: Label = %Speed
@onready var _gear: Label = %Gear
var _gearbox: Label
var _was_manual := false
var _gearbox_time := 0.0
@onready var _rpm: ProgressBar = %Rpm
@onready var _lap_label: Label = %Lap
@onready var _debug: Label = %Debug

const DAMAGE_ROWS := [["ENGINE", 4], ["RADIATOR", 5], ["FRONT", 0], ["REAR", 1], ["LEFT", 2], ["RIGHT", 3]]
var _damage_bars: Array[ProgressBar] = []
var _damage_panel: VBoxContainer


func _ready() -> void:
	_damage_panel = VBoxContainer.new()
	_damage_panel.name = "DamagePanel"
	_damage_panel.anchor_top = 1.0
	_damage_panel.anchor_bottom = 1.0
	_damage_panel.offset_left = 24.0
	_damage_panel.offset_top = -230.0
	_damage_panel.offset_right = 220.0
	_damage_panel.offset_bottom = -60.0
	_damage_panel.add_theme_constant_override("separation", 2)
	for row in DAMAGE_ROWS:
		var line := HBoxContainer.new()
		var label := Label.new()
		label.text = row[0]
		label.custom_minimum_size = Vector2(90, 0)
		label.add_theme_font_size_override("font_size", 14)
		label.add_theme_color_override("font_outline_color", Color.BLACK)
		label.add_theme_constant_override("outline_size", 4)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(100, 14)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bar.show_percentage = false
		bar.max_value = 100.0
		line.add_child(label)
		line.add_child(bar)
		_damage_panel.add_child(line)
		_damage_bars.append(bar)
	add_child(_damage_panel)


func set_laps(laps: int) -> void:
	_laps = laps
	_lap_label.visible = laps >= 0


func _physics_process(_delta: float) -> void:
	if car == null:
		return
	if track != null:
		var fraction := track.lap_fraction(car.global_position, car)
		if not _lap_started:
			# Lined up behind the start line.
			_lap.reset(fraction - 1.0 if _laps > 0 and fraction > 0.5 else fraction)
			_lap_started = true
		_lap.update(fraction)
	var usec := DHVehicle.consume_sim_time_usec()
	_sim_ms = lerpf(_sim_ms, usec / 1000.0, 0.05)


func _process(_delta: float) -> void:
	if car == null:
		return
	_speed.text = "%d mph" % roundi(absf(car.get_forward_speed()) * MPS_TO_MPH)
	var gear := car.get_gear()
	_gear.text = "R" if gear < 0 else ("N" if gear == 0 else str(gear))
	_show_gearbox(_delta)
	_rpm.value = car.get_engine_rpm()
	# Driving a manual: the bar goes red when it's time to shift up.
	var manual := car.get_gear_request() != DHVehicle.GEAR_AUTOMATIC
	_rpm.modulate = Color(1.0, 0.35, 0.25) if manual and _rpm.value > SHIFT_LIGHT_RPM else Color.WHITE
	if _laps > 0:
		_lap_label.text = "Lap %d / %d" % [clampi(_lap.get_completed_laps() + 1, 1, _laps), _laps]
	else:
		_lap_label.text = "Lap %d  (%d%%)" % [maxi(_lap.get_completed_laps(), 0) + 1, roundi(fposmod(_lap.get_total(), 1.0) * 100.0)]
	_damage_panel.visible = car.damage_enabled
	for i in _damage_bars.size():
		var health := car.get_zone_health(DAMAGE_ROWS[i][1])
		_damage_bars[i].value = health
		_damage_bars[i].modulate = Color(1.0, 0.25, 0.2) if health < 30.0 else (Color(1.0, 0.8, 0.3) if health < 65.0 else Color(0.6, 1.0, 0.6))
	if _debug.visible:
		_debug.text = _debug_text()


## A line by the gear when the gearbox changes, and at the start on a manual.
func _show_gearbox(delta: float) -> void:
	if _gearbox == null:
		_gearbox = Label.new()
		_gearbox.add_theme_font_size_override("font_size", 22)
		_gearbox.add_theme_color_override("font_outline_color", Color.BLACK)
		_gearbox.add_theme_constant_override("outline_size", 6)
		_gearbox.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
		_gearbox.grow_horizontal = Control.GROW_DIRECTION_BOTH
		_gearbox.offset_top = -90.0
		_gearbox.offset_bottom = -60.0
		add_child(_gearbox)
	if Settings.manual_gearbox != _was_manual:
		_was_manual = Settings.manual_gearbox
		_gearbox_time = 5.0
	_gearbox_time = maxf(_gearbox_time - delta, 0.0)
	_gearbox.visible = _gearbox_time > 0.0
	_gearbox.text = "Manual: %s up, %s down" % [InputSetup.hint("shift_up"), InputSetup.hint("shift_down")] if _was_manual else "Automatic"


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
