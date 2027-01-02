# SPDX-License-Identifier: GPL-3.0-or-later
# Everything one vehicle sounds like.
#
#   * Engine: synthesized live (DHEngineSound) from this car's own cylinders,
#     pipes, muffler and cam, so a pack is made of distinct cars.
#   * Tyres: loops for each surface. Rolling gets louder with speed the way
#     measured road noise does; sliding follows how fast the rubber is
#     dragged and how hard it is pressed down.
#   * Machinery: suspension clunks, loose panels, gear changes and gear whine,
#     steam from a holed radiator, wind.
#   * Impacts: recorded crashes chosen by how hard the hit was, layered with
#     loose metal and glass, on several players so hits overlap. Contact that
#     keeps going becomes a scrape instead of a string of bangs.
#
# Works for simulated cars and for network clients' kinematic copies, which
# don't simulate wheels (their revs and slides are estimated from motion).
class_name CarAudio
extends Node3D

## Surface ids below this are soft ground; from here up, concrete and the
## trailer's steel and wood (dh::vehicle::Surface).
const FIRST_HARD_SURFACE := 4
const SURFACE_ASPHALT := 7
const SURFACE_WET_ASPHALT := 11
const SNOWS := [8, 9]  # soft too, whatever their numbers say
## Road noise gains 30 dB for ten times the speed (docs/AUDIO.md); this is the
## speed, m/s, at which a rolling loop reaches its full level.
const ROLL_SPEED := 22.0
const ROLL_POWER := 1.5
## Dragging the rubber this fast, m/s, is a slide at full voice.
const SLIDE_SPEED := 9.0
## Rubber squeals once it's dragged faster than this.
const SQUEAL_FROM := 1.2
## Impulses (N s) where a hit starts to sound like a knock, a crash and a wreck.
const KNOCK := 1200.0
const CRASH := 3500.0
const WRECK := 9000.0
const IMPACT_VOICES := 6
## Beyond this a hit can't sound any bigger.
const BIGGEST := 22000.0
## A reported hit this soon after another, and no harder, is the same contact.
const RUB_SECONDS := 0.3
## The followed car's engine leads; the others sit behind it on their own,
## softer bus. Many engines at one level blur into a buzz, so past the
## nearest couple each is turned down further (dB by nearness rank).
const OWN_ENGINE_DB := 3.0
const PACK_RANK_DB: Array[float] = [0.0, -3.0, -8.0, -14.0]
## Only this many of the nearest cars run an engine, tyres and machinery; the
## rest would be masked, and cost the audio thread the same.
const ENGINES_HEARD := 9
const TYRES_HEARD := 6
const MACHINERY_HEARD := 3
## Load swinging by this share of a wheel's usual load in a tick is a clunk.
const CLUNK_SWING := 0.9
const CLUNK_GAP := 0.16
## Below this much engine health the radiator is holed.
const STEAM_HEALTH := 45.0
## Teeth meeting per engine turn: reverse and low gears are cut straight, and
## sing.
## Two rotors of three lobes, turned 1.3 times as fast as the crank.
const BLOWER_MESH := 7.8
const WHINE_TEETH := {-1: 17.0, 1: 21.0, 2: 24.0, 3: 27.0}
const WHINE_LEVEL := {-1: 0.8, 1: 0.2, 2: 0.1, 3: 0.05}
const CRANK_SECONDS := 0.75
const FLARE_SECONDS := 0.9
const RANK_SECONDS := 0.2

## Engines and exhausts, as [low, high] ranges: pipe lengths in metres, the
## muffler's width over the pipe's (1 = none), the treble its packing passes
## in Hz, and 0 to 1 for rust holes, cam and clatter. `diesel` burns fuel sprayed
## into hot air: it knocks, most of all at idle, and has no throttle.
const VOICES := {
	"stock_v8": {"cylinders": 8, "header": [0.5, 0.6], "pipe": [1.5, 1.9], "muffler": [4, 6], "packing": [500, 700], "tail": [1.0, 1.4], "leak": [0.02, 0.06], "lope": [0.1, 0.25], "clatter": [0.1, 0.3], "gearing": [0.9, 1.0]},
	"open_header_v8": {"cylinders": 8, "header": [0.6, 0.85], "pipe": [0.7, 1.1], "muffler": [1, 1.2], "packing": [5000, 7000], "tail": [0.25, 0.4], "leak": [0.1, 0.2], "lope": [0.5, 0.8], "clatter": [0.1, 0.3], "gearing": [0.95, 1.08]},
	"cammed_v8": {"cylinders": 8, "header": [0.5, 0.65], "pipe": [1.2, 1.6], "muffler": [2.4, 3.4], "packing": [1500, 2100], "tail": [0.5, 0.9], "leak": [0.05, 0.15], "lope": [0.85, 1.0], "clatter": [0.1, 0.3], "gearing": [0.82, 0.9]},
	"glasspack_v8": {"cylinders": 8, "header": [0.5, 0.6], "pipe": [1.8, 2.2], "muffler": [1.4, 1.8], "packing": [800, 1100], "tail": [1.4, 1.9], "leak": [0.02, 0.08], "lope": [0.25, 0.45], "clatter": [0.05, 0.15], "gearing": [1.05, 1.15]},
	"straight_six": {"cylinders": 6, "header": [0.6, 0.8], "pipe": [1.8, 2.3], "muffler": [3.5, 5], "packing": [600, 800], "tail": [1.0, 1.4], "leak": [0.03, 0.08], "lope": [0, 0.2], "clatter": [0.25, 0.45], "gearing": [1.02, 1.15]},
	"holed_six": {"cylinders": 6, "header": [0.5, 0.7], "pipe": [1.3, 1.7], "muffler": [2, 3], "packing": [1300, 1800], "tail": [0.5, 0.8], "leak": [0.4, 0.6], "lope": [0.3, 0.5], "clatter": [0.3, 0.5], "gearing": [0.88, 1.0]},
	"buzzy_four": {"cylinders": 4, "header": [0.4, 0.5], "pipe": [1.1, 1.5], "muffler": [1.5, 2.1], "packing": [1900, 2500], "tail": [0.4, 0.7], "leak": [0.1, 0.2], "lope": [0.05, 0.25], "clatter": [0.2, 0.4], "gearing": [1.18, 1.32]},
	"worn_four": {"cylinders": 4, "header": [0.4, 0.55], "pipe": [1.5, 1.9], "muffler": [3.5, 4.5], "packing": [800, 1100], "tail": [0.9, 1.3], "leak": [0.15, 0.3], "lope": [0.4, 0.6], "clatter": [0.7, 0.9], "gearing": [1.0, 1.12]},
	"diesel_five": {"cylinders": 5, "diesel": 1.0, "header": [0.4, 0.5], "pipe": [2.0, 2.4], "muffler": [4.5, 6], "packing": [450, 650], "tail": [1.2, 1.6], "leak": [0.02, 0.08], "lope": [0.0, 0.1], "clatter": [0.8, 1.0], "gearing": [0.97, 1.03]},
	"diesel_six": {"cylinders": 6, "diesel": 1.0, "header": [0.45, 0.6], "pipe": [2.1, 2.6], "muffler": [4, 5.5], "packing": [400, 580], "tail": [1.3, 1.7], "leak": [0.02, 0.08], "lope": [0.0, 0.08], "clatter": [0.7, 0.9], "gearing": [0.97, 1.03]},
}

## Volume trim in dB.
@export var volume_db := 0.0

## Engine sound; set before _ready to choose the voice (see voice_for).
var engine_sound: DHEngineSound

var _vehicle: DHVehicle
var _engine: AudioStreamPlayer3D
var _loops := {}  # sound -> its player
var _squeal := ""
var _impacts: Array[AudioStreamPlayer3D] = []
var _next_impact := 0
var _scraping := 0.0
var _last_hit_msec := -10000
var _last_hit_impulse := 0.0
var _glass_left := 3
var _pack_db := 0.0
## 0 is the nearest car after the followed one, which is -1.
var _rank := -1
var _since_update := 0.0
var _skip := get_instance_id() % 4 < 2  # half the cars on each frame
var _snapped: Array[bool] = [false, false, false, false]
var _loads := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])
var _shake := 0.0  # how hard the wheels are being jolted, 0..1
var _since_clunk := 0.0
var _gear := 0
var _blown := false
## Seconds since the starter was turned; negative before, INF once running.
var _started := INF

static var _all: Array[CarAudio] = []
static var _ranked_msec := -10000


## The set-ups a body style comes with, likeliest first.
static func voices_for_style(style: int) -> Array:
	var made := CarCatalog.recipe(style)
	if not made.is_empty():
		return voices_for_style(made.base) if made.engine == "" else [made.engine]
	match style:
		CarBodyBuilder.Style.HATCH:
			return ["buzzy_four", "worn_four"]
		CarBodyBuilder.Style.COMPACT, CarBodyBuilder.Style.MIDSIZE, CarBodyBuilder.Style.ECONOBOX:
			return ["worn_four", "buzzy_four"]
		CarBodyBuilder.Style.MINIVAN:
			return ["straight_six", "holed_six"]
		CarBodyBuilder.Style.CRUISER, CarBodyBuilder.Style.SUV, CarBodyBuilder.Style.FLEET:
			return ["stock_v8", "glasspack_v8"]
		CarBodyBuilder.Style.MUSCLE:
			return ["open_header_v8", "cammed_v8"]
		CarBodyBuilder.Style.VAN:
			return ["straight_six", "worn_four", "stock_v8"]
		CarBodyBuilder.Style.OFFROADER:
			return ["diesel_five"]
		CarBodyBuilder.Style.BACKWOODS:
			return ["diesel_six"]
	return ["stock_v8", "glasspack_v8", "holed_six", "straight_six", "cammed_v8"]


## How many cylinders voice_for() gives a car. What's under its hood goes by this.
static func cylinders_for(style: int, seed_value: int) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	rng.randi()  # the voice's own seed comes first
	return _choose(style, rng).cylinders


static func _choose(style: int, rng: RandomNumberGenerator) -> Dictionary:
	var choices := voices_for_style(style)
	return VOICES[choices[rng.randi() % choices.size()]]


## An engine for a body style. The same seed always gives the same engine.
static func voice_for(style: int, truck: bool, seed_value: int) -> DHEngineSound:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var sound := DHEngineSound.new()
	sound.voice_seed = rng.randi() & 0x7fffffff
	if truck:
		# A big, slow-turning diesel-ish V8: deep, muffled, knocking.
		sound.cylinders = 8
		sound.header_length = 0.8
		sound.pipe_length = 2.6
		sound.muffler_ratio = 6.0
		sound.muffler_hz = 450.0
		sound.tail_length = 1.6
		sound.lope = 0.2
		sound.clatter = 1.0
		sound.gearing = 0.8
		return sound
	if CarCatalog.is_monster(style):
		return _blown_big_block(rng, sound)
	var voice := _choose(style, rng)
	sound.cylinders = voice.cylinders
	sound.header_length = _pick(rng, voice.header)
	sound.pipe_length = _pick(rng, voice.pipe)
	sound.muffler_ratio = _pick(rng, voice.muffler)
	sound.muffler_hz = _pick(rng, voice.packing)
	sound.tail_length = _pick(rng, voice.tail)
	sound.leak = _pick(rng, voice.leak)
	sound.intake = rng.randf_range(0.2, 0.5)
	sound.lope = _pick(rng, voice.lope)
	sound.clatter = _pick(rng, voice.clatter)
	sound.diesel = voice.get("diesel", 0.0)
	# The revs are the car's own; this only sets two of a kind apart.
	sound.gearing = _pick(rng, voice.gearing) * 2.0 / (voice.gearing[0] + voice.gearing[1])
	var spec := CarSpecs.of(style)
	sound.idle_rpm = spec.idle
	sound.redline_rpm = spec.redline * maxf(sound.gearing, 1.0)
	return sound


## A monster truck's: a pipe the length of an arm to each cylinder and nothing
## after it, high compression, and a blower's open mouth on top.
static func _blown_big_block(rng: RandomNumberGenerator, sound: DHEngineSound) -> DHEngineSound:
	sound.cylinders = 8
	sound.header_length = rng.randf_range(0.60, 0.72)
	sound.pipe_length = 0.15
	sound.muffler_ratio = 1.0
	sound.muffler_hz = 9000.0
	sound.tail_length = 0.12
	sound.leak = 0.2
	sound.intake = 1.0
	sound.lope = rng.randf_range(0.75, 0.95)
	sound.clatter = 0.45
	sound.idle_rpm = 1200.0
	sound.redline_rpm = 8000.0
	return sound


static func _pick(rng: RandomNumberGenerator, span: Array) -> float:
	return rng.randf_range(span[0], span[1])


## Which set of recordings a hit of this impulse calls for ("" = too soft).
static func impact_kind(impulse: float) -> String:
	if impulse >= WRECK:
		return "crash_heavy"
	if impulse >= CRASH:
		return "crash_medium"
	return "crash_light" if impulse >= KNOCK else ""


## How loud a hit is, dB. In step with the impulse (doubling it adds
## about 6 dB), so a nudge stays a nudge and a wreck is a shock.
static func impact_db(impulse: float) -> float:
	return clampf(19.0 * log(maxf(impulse, 1.0) / WRECK) / log(10.0) + 6.0, -14.0, 13.5)


## Bigger hits sound deeper: about 1.2 for a knock, 0.8 for the worst.
static func impact_pitch(impulse: float) -> float:
	return remap(clampf(log(impulse / KNOCK) / log(BIGGEST / KNOCK), 0.0, 1.0), 0.0, 1.0, 1.2, 0.8)


func _ready() -> void:
	_vehicle = get_parent() as DHVehicle
	if engine_sound == null:
		engine_sound = voice_for(CarBodyBuilder.Style.SEDAN, false, hash(get_parent().name))
	_blown = CarCatalog.is_monster((get_parent() as Car).body_style) if get_parent() is Car else false
	_engine = _player(engine_sound, &"Pack", 9.0, 200.0)
	# Passing cars rise and fall in pitch; the synth turns this into revs.
	_engine.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	_engine.play()
	_squeal = "squeal_%d" % (1 + posmod(engine_sound.voice_seed, 3))
	for sound: String in ["roll_dirt", "roll_asphalt", "roll_snow", "roll_steel", "slide_dirt", "gravel_spray", _squeal, "scrape_metal"]:
		_loops[sound] = _player(SoundBank.loop(sound), &"Effects", 8.0, 100.0)
	for sound: String in ["rattle", "steam", "wind"]:
		_loops[sound] = _player(SoundBank.loop(sound), &"Mechanical", 6.0, 60.0)
	for i in IMPACT_VOICES:
		_impacts.append(_player(null, &"Impacts", 10.0, 260.0))
	_vehicle.impacted.connect(_on_impacted)


func _enter_tree() -> void:
	_all.append(self)


func _exit_tree() -> void:
	_all.erase(self)


## Turns the pack down by nearness to the listener, a few times a second for
## all cars at once.
static func _rank_pack(listener: Vector3) -> void:
	var now := Time.get_ticks_msec()
	if now - _ranked_msec < RANK_SECONDS * 1000.0:
		return
	_ranked_msec = now
	var others := _all.filter(func(audio: CarAudio) -> bool:
		return audio._vehicle != null and audio._vehicle.is_alive() and not audio._is_followed())
	others.sort_custom(func(a: CarAudio, b: CarAudio) -> bool:
		return a.global_position.distance_squared_to(listener) < b.global_position.distance_squared_to(listener))
	for i in others.size():
		others[i]._rank = i
		others[i]._pack_db = PACK_RANK_DB[mini(i, PACK_RANK_DB.size() - 1)]


## The locally watched car sits a little above the rest.
func _is_followed() -> bool:
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	return camera != null and camera.get("target") == _vehicle


## Turns the starter after `delay` seconds: it cranks, catches and flares.
func start_up(delay: float) -> void:
	_started = -delay
	engine_sound.set_rpm(0.0)


func _process(frame: float) -> void:
	var followed := _is_followed()
	# Everyone else's sound changes slowly enough for every other frame.
	_since_update += frame
	_skip = not followed and not _skip
	if _skip:
		return
	var delta := _since_update
	_since_update = 0.0
	if followed:
		_rank = -1
	_update_engine(delta, followed)
	_update_tyres(delta)
	_update_machinery(delta, followed)
	_scraping = move_toward(_scraping, 0.0, delta * 3.0)
	_drive("scrape_metal", _scraping, 0.0, delta)
	_loops.scrape_metal.pitch_scale = clampf(0.75 + _vehicle.linear_velocity.length() * 0.025, 0.75, 1.35)


func _update_engine(delta: float, followed: bool) -> void:
	if not _vehicle.is_alive():
		engine_sound.set_rpm(0.0)  # the synth winds it down
		engine_sound.set_whine(0.0, 0.0)
		_engine.volume_db = move_toward(_engine.volume_db, -80.0, 18.0 * delta)
		if _engine.volume_db < -70.0:
			_engine.stop()
		return
	var camera := get_viewport().get_camera_3d()
	if camera != null:
		_rank_pack(camera.global_position)
	var bus := &"Engines" if followed else &"Pack"
	if _engine.bus != bus:
		_engine.bus = bus
	var heard := _rank < ENGINES_HEARD
	var trim := volume_db + (OWN_ENGINE_DB if followed else _pack_db) if heard else -80.0
	_engine.volume_db = move_toward(_engine.volume_db, trim, 40.0 * delta)
	if heard and not _engine.playing:
		_engine.play()
	elif not heard and _engine.playing and _engine.volume_db < -50.0:
		_engine.stop()
	var rpm := _vehicle.get_engine_rpm()
	var throttle: float = _vehicle.get_driver_input()[0]
	if _vehicle.freeze:
		rpm = 800.0 + absf(_vehicle.get_forward_speed()) * 140.0
		throttle = 0.5
	if _started < CRANK_SECONDS + FLARE_SECONDS:
		var before := _started
		_started += delta
		if before < 0.0 and _started >= 0.0:
			_hit("starter", Vector3.ZERO, -8.0, 1.0, &"Mechanical")
		rpm = _starting_rpm(_started, rpm)
		throttle = 0.35 if _started > CRANK_SECONDS and _started < CRANK_SECONDS + 0.2 else 0.0
	engine_sound.set_rpm(rpm)
	engine_sound.set_throttle(throttle)
	# A battered engine misfires, then loses cylinders.
	engine_sound.set_roughness(1.0 - clampf(_vehicle.get_zone_health(4) / 100.0, 0.0, 1.0))
	var gear := _vehicle.get_gear()
	if _blown:
		# The blower drowns the gears: lobes meshing, harder the more it's asked for.
		engine_sound.set_whine(rpm / 60.0 * BLOWER_MESH, lerpf(0.35, 1.0, throttle) * clampf(rpm / 5000.0, 0.15, 1.2))
	elif followed and not _vehicle.freeze:
		engine_sound.set_whine(rpm / 60.0 * WHINE_TEETH.get(gear, 27.0),
			WHINE_LEVEL.get(gear, 0.0) * clampf(absf(_vehicle.get_forward_speed()) / 6.0, 0.0, 1.0))
	else:
		engine_sound.set_whine(0.0, 0.0)
	if gear != _gear:
		_gear = gear
		if _rank < MACHINERY_HEARD and _started > CRANK_SECONDS + FLARE_SECONDS:
			_hit("clunk", Vector3.ZERO, -13.0, 1.35, &"Mechanical")


## Revs while starting: still, cranking unevenly, a flare, then `idle`.
static func _starting_rpm(since: float, idle: float) -> float:
	if since < 0.0:
		return 0.0
	if since < CRANK_SECONDS:
		return 170.0 + 40.0 * sin(since * 40.0)
	return lerpf(1700.0, idle, smoothstep(0.1, FLARE_SECONDS, since - CRANK_SECONDS))


func _update_tyres(delta: float) -> void:
	if _rank >= TYRES_HEARD:
		for sound: String in ["roll_dirt", "roll_asphalt", "roll_snow", "roll_steel", "slide_dirt", "gravel_spray", _squeal]:
			_drive(sound, 0.0, 0.0, delta)
		return
	var speed := _vehicle.linear_velocity.length()
	# Share of the car's weight on each kind of ground, and how fast the
	# rubber pressed on it is being dragged, m/s.
	var on := {"dirt": 0.0, "snow": 0.0, "asphalt": 0.0, "deck": 0.0}
	var drag_soft := 0.0
	var drag_hard := 0.0
	var spin := 0.0
	if _vehicle.freeze:
		# A network copy: no wheel data, but sideways motion is a slide.
		var ground := _ground(_vehicle.get_wheel_surface(0))
		on[ground] = 1.0
		var sideways := absf(_vehicle.global_basis.x.dot(_vehicle.linear_velocity))
		if ground in ["dirt", "snow"]:
			drag_soft = sideways
		else:
			drag_hard = sideways
	else:
		var usual := _vehicle.mass * 9.8 * 0.25
		for wheel in 4:
			if not _vehicle.is_wheel_in_contact(wheel):
				continue
			var ground := _ground(_vehicle.get_wheel_surface(wheel))
			var pressed := clampf(_vehicle.get_wheel_load(wheel) / usual, 0.0, 2.0)
			var slip := _vehicle.get_wheel_slip(wheel)
			var spun := absf(slip.x) * maxf(speed, 4.0)
			var dragged := Vector2(spun, sin(clampf(absf(slip.y), 0.0, PI * 0.5)) * speed).length() * pressed
			on[ground] += 0.25 * pressed
			if ground in ["dirt", "snow"]:
				drag_soft = maxf(drag_soft, dragged)
				spin = maxf(spin, spun)
			else:
				drag_hard = maxf(drag_hard, dragged)
	var rolling := pow(clampf(speed / ROLL_SPEED, 0.0, 1.3), ROLL_POWER)
	var pitch := 0.8 + 0.4 * clampf(speed / ROLL_SPEED, 0.0, 1.0)
	_drive("roll_dirt", on.dirt * rolling, -7.0, delta, pitch)
	_drive("roll_snow", on.snow * rolling, -7.0, delta, pitch)
	_drive("roll_asphalt", on.asphalt * rolling, -10.0, delta, pitch)
	_drive("roll_steel", on.deck * clampf(speed / 8.0, 0.0, 1.0), -3.0, delta)
	var soft := slide_level(drag_soft)
	var loose := 0.4 if on.snow > on.dirt else 1.0  # snow has no stones to throw
	_drive("slide_dirt", soft, 3.0 if loose == 1.0 else -6.0, delta, 0.8 + 0.35 * soft)
	_drive("gravel_spray", loose * clampf((spin + drag_soft * 0.5 - 2.0) / 10.0, 0.0, 1.0), 1.0, delta)
	# Dragged faster, the tread sticks and lets go more often: up it goes.
	_drive(_squeal, slide_level(drag_hard - SQUEAL_FROM), -3.0, delta, 0.86 + 0.02 * clampf(drag_hard, 0.0, 14.0))


## How loud a slide is, 0..1, for rubber dragged at `speed` m/s.
static func slide_level(speed: float) -> float:
	return pow(clampf(speed / SLIDE_SPEED, 0.0, 1.0), 0.8)


static func _ground(surface: int) -> String:
	if surface in SNOWS:
		return "snow"
	if surface in [SURFACE_ASPHALT, SURFACE_WET_ASPHALT]:
		return "asphalt"
	return "dirt" if surface < FIRST_HARD_SURFACE else "deck"


func _update_machinery(delta: float, followed: bool) -> void:
	var speed := _vehicle.linear_velocity.length()
	_drive("wind", pow(clampf(speed / 30.0, 0.0, 1.0), 2.0) if followed else 0.0, 0.0, delta)
	var close := _rank < MACHINERY_HEARD
	var engine_health := _vehicle.get_zone_health(4)
	var steaming := clampf(1.0 - engine_health / STEAM_HEALTH, 0.0, 1.0) if _vehicle.is_alive() else 0.0
	_drive("steam", 0.3 + 0.7 * steaming if close and steaming > 0.0 else 0.0, -8.0, delta)
	_since_clunk += delta
	_shake = move_toward(_shake, 0.0, delta * 2.5)
	if not _vehicle.freeze:
		var usual := _vehicle.mass * 9.8 * 0.25
		var worst := 0.0
		for wheel in 4:
			var load_now := _vehicle.get_wheel_load(wheel) / usual
			worst = maxf(worst, load_now - _loads[wheel])
			_loads[wheel] = load_now
		_shake = maxf(_shake, clampf(worst - 0.1, 0.0, 1.0))
		if close and worst > CLUNK_SWING and _since_clunk > CLUNK_GAP:
			_since_clunk = 0.0
			_hit("clunk", Vector3.ZERO, clampf(-9.0 + 5.0 * (worst - CLUNK_SWING), -9.0, 0.0), 1.0, &"Mechanical")
	for wheel in 4:
		var snapped_now := _vehicle.is_spring_broken(wheel)
		if snapped_now and not _snapped[wheel] and close:
			# A spring lets go: a sharp crack, and the car comes down on it.
			var corner := _vehicle.get_wheel_transform(wheel).origin
			_hit("clunk", corner, 4.0, 1.5, &"Mechanical")
			_hit("creak", corner, -4.0, 0.8, &"Mechanical")
		_snapped[wheel] = snapped_now
	# Every derby car rattles a little; a beaten one sounds like a toolbox.
	_drive("rattle", _shake * (0.25 + 0.75 * _battered()) if close else 0.0, 1.0, delta)


## How beaten up the bodywork is, 0..1.
func _battered() -> float:
	var health := 0.0
	for zone in 4:
		health += _vehicle.get_zone_health(zone)
	return 1.0 - clampf(health / 400.0, 0.0, 1.0)


## Eases a loop towards `level` (0..1 amplitude) and stops it when silent, so
## a parked car costs nothing to mix.
func _drive(sound: String, level: float, trim_db: float, delta: float, pitch := 0.0) -> void:
	var player: AudioStreamPlayer3D = _loops[sound]
	if pitch > 0.0:
		player.pitch_scale = pitch
	var target := linear_to_db(maxf(level, 0.0001)) + trim_db + volume_db
	if level < 0.02:
		target = -60.0
	# Quick to start, slower to die away.
	var rate := 260.0 if target > player.volume_db else 90.0
	player.volume_db = move_toward(player.volume_db, target, rate * delta)
	if player.volume_db > -50.0:
		if not player.playing:
			player.play(randf() * player.stream.get_length())
	elif player.playing:
		player.stop()


func _on_impacted(point: Vector3, _normal: Vector3, impulse: float, damage: float) -> void:
	var now := Time.get_ticks_msec()
	var same_contact := now - _last_hit_msec < RUB_SECONDS * 1000.0 and impulse < _last_hit_impulse * 1.3
	_last_hit_msec = now
	_last_hit_impulse = maxf(impulse, _last_hit_impulse * 0.7) if same_contact else impulse
	# Grinding along a wall or another car.
	if _vehicle.linear_velocity.length() > 2.0:
		_scraping = maxf(_scraping, clampf(impulse / 5000.0, 0.15, 1.0))
	if same_contact:
		return
	var kind := impact_kind(impulse)
	if kind == "":
		return
	var db := impact_db(impulse)
	var pitch := impact_pitch(impulse)
	_hit(kind, point, db, pitch)
	# Harder hits are made of more: panels crumpling under the bang, then
	# loose metal coming down.
	if impulse >= WRECK:
		_hit("crash_medium", point, db - 5.0, pitch)
	if impulse >= WRECK * 1.6:
		_hit("debris", point, db - 7.0, pitch)
		_hit("creak", point, db - 12.0, pitch, &"Mechanical")
	if damage > 8.0 and _glass_left > 0 and impulse > CRASH and randf() < 0.6:
		_glass_left -= 1
		_hit("glass", point, db - 3.0, 1.0)


## A panel or bumper just came off.
func piece_lost() -> void:
	_hit("debris", Vector3.ZERO, 0.0, 1.0)


## Something hanging is dragging on the ground.
func drag() -> void:
	_scraping = maxf(_scraping, 0.4)


func _hit(kind: String, local_point: Vector3, db: float, pitch: float, bus := &"Impacts") -> void:
	var player := _impacts[_next_impact]
	_next_impact = (_next_impact + 1) % _impacts.size()
	player.stream = SoundBank.any(kind) if SoundBank.TAKES.has(kind) else SoundBank.single(kind)
	player.bus = bus
	player.position = local_point
	player.volume_db = db + volume_db
	player.pitch_scale = pitch * randf_range(0.94, 1.06)
	player.play()


func _player(stream: AudioStream, bus: StringName, reach: float, max_distance: float) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.bus = bus
	player.volume_db = volume_db if stream == engine_sound else -60.0
	player.unit_size = reach
	player.max_distance = max_distance
	# Above the loudest hit at chase distance, or the cap would flatten the
	# difference between big and biggest.
	player.max_db = 20.0
	# Distance still dulls the top, but close cars keep their bite.
	player.attenuation_filter_cutoff_hz = 9000.0
	player.attenuation_filter_db = -18.0
	add_child(player)
	return player
