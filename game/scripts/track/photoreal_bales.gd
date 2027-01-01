# SPDX-License-Identifier: GPL-3.0-or-later
# The hay bales behind the inner wall after a few hard weekends, for the
# photoreal trial: shoved about, some come apart or broken open, a few stacks
# under a tarpaulin, and straw where others lay. TrackDetails says where the
# plain ones go; nothing is put where it had none.
class_name PhotorealBales
extends RefCounted

const HALF_HIGH := 0.25  # a bale's middle above what it lies on
## How often a bale that carries none is each of these instead, or gone.
const SHARES := {"bale": 0.52, "bale_loose": 0.2, "bale_open": 0.12, "straw_litter": 0.16}
## One group in so many is covered, with this much room on either side.
const TARPED_EVERY := 9
const LITTER_SEEN := 45.0  # metres


## `places`: bales in a row; one with another on top is followed by that.
static func stack(root: Node3D, places: Array[Transform3D]) -> void:
	var laid := lay(places)
	for title: String in laid:
		if laid[title].is_empty():
			continue
		var many := PhotorealFairground.many("Straw_" + title, PhotorealFair.model(title), laid[title])
		many.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if title == "straw_litter":
			many.visibility_range_end = LITTER_SEEN + many.get_aabb().size.length() * 0.5
		root.add_child(many)


## Model to transforms.
static func lay(places: Array[Transform3D]) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = 83
	var laid := {"bales_tarped": [] as Array[Transform3D]}
	for title: String in SHARES:
		laid[title] = [] as Array[Transform3D]
	var group := 0
	var i := 0
	while i < places.size():
		var under := places[i]
		var above := i + 1 < places.size() and places[i + 1].origin.y - under.origin.y > HALF_HIGH
		i += 2 if above else 1
		group += 1
		var shoved := under.translated_local(Vector3(rng.randf_range(-0.07, 0.07), 0.0, rng.randf_range(-0.1, 0.1)))
		shoved = shoved.rotated_local(Vector3.UP, rng.randf_range(-0.3, 0.3))
		if group % TARPED_EVERY == 4:
			laid.bales_tarped.append(shoved.rotated_local(Vector3.UP, PI * float(rng.randf() < 0.5)))
			continue
		var title := "bale"
		if not above:
			var left := rng.randf()
			for kind: String in SHARES:
				left -= SHARES[kind]
				if left < 0.0:
					title = kind
					break
		if title == "straw_litter":
			laid.straw_litter.append(under.translated(Vector3.DOWN * (HALF_HIGH - 0.02)).rotated_local(Vector3.UP, rng.randf() * TAU))
			continue
		laid[title].append(_settled(shoved, rng, title == "bale"))
		if above:
			laid["bale" if rng.randf() < 0.7 else "bale_loose"].append(_settled(places[i - 1].translated_local(Vector3(rng.randf_range(-0.07, 0.07), 0.0, rng.randf_range(-0.12, 0.12))), rng, true))
		if rng.randf() < 0.4:
			laid.straw_litter.append(shoved.translated(Vector3.DOWN * (HALF_HIGH - 0.02)).rotated_local(Vector3.UP, rng.randf() * TAU))
	return laid


## Sunk in a little, not quite level and no two the same size.
static func _settled(place: Transform3D, rng: RandomNumberGenerator, rolls: bool) -> Transform3D:
	var turned := place.rotated_local(Vector3.BACK, rng.randf_range(-0.05, 0.05)).rotated_local(Vector3.RIGHT, rng.randf_range(-0.025, 0.025))
	if rolls:
		# The same bale any way up and either way round.
		turned = turned.rotated_local(Vector3.BACK, PI * rng.randi_range(0, 1)).rotated_local(Vector3.UP, PI * rng.randi_range(0, 1))
	return turned.translated(Vector3.DOWN * rng.randf_range(0.0, 0.025)).scaled_local(Vector3(rng.randf_range(0.93, 1.05), rng.randf_range(0.92, 1.03), rng.randf_range(0.9, 1.04)))
