# SPDX-License-Identifier: GPL-3.0-or-later
# The hay bales of the photoreal trial.
extends "res://tests/test_base.gd"


## Singles, and every third with another on top.
func _row(count: int) -> Array[Transform3D]:
	var places: Array[Transform3D] = []
	for i in count:
		places.append(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.25, i * 1.35)))
		if i % 3 == 0:
			places.append(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.74, i * 1.35)))
	return places


func test_bales_laid_out_come_in_every_state() -> void:
	var laid := PhotorealBales.lay(_row(60))
	for title: String in laid:
		assert_true(not laid[title].is_empty(), "no %s in sixty" % title)


func test_bales_laid_out_stay_where_the_plain_ones_were() -> void:
	var laid := PhotorealBales.lay(_row(60))
	for title: String in laid:
		for place: Transform3D in laid[title]:
			var nearest := Vector2(0.0, roundf(place.origin.z / 1.35) * 1.35)
			assert_true(Vector2(place.origin.x, place.origin.z).distance_to(nearest) < 0.3, "a %s strayed to %s" % [title, place.origin])


func test_bales_on_top_always_have_one_beneath() -> void:
	var laid := PhotorealBales.lay(_row(60))
	var ground: Array[Vector3] = []
	var high: Array[Vector3] = []
	for title: String in ["bale", "bale_loose", "bale_open"]:
		for place: Transform3D in laid[title]:
			(high if place.origin.y > 0.5 else ground).append(place.origin)
	assert_true(not high.is_empty(), "nothing is stacked")
	for place in high:
		assert_true(ground.any(func(low: Vector3) -> bool: return Vector2(low.x - place.x, low.z - place.z).length() < 0.5), "a bale hangs in the air at %s" % place)
