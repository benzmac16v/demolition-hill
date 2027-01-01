# SPDX-License-Identifier: GPL-3.0-or-later
# Nettles, docks and sorrel in the grass of the photoreal trial.
extends "res://tests/test_base.gd"


## How many of each come up over a field of a hundred metres square.
func _count(worn: float, beyond: float, wild: float) -> Dictionary:
	var counts := {"Nettles": 0, "Dock": 0, "Sorrel": 0, "": 0}
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	for i in 20000:
		counts[PhotoCover.herb_at(Vector2(rng.randf(), rng.randf()) * 100.0, worn, beyond, wild, rng.randf())] += 1
	return counts


func test_herbs_by_a_wall_include_nettles() -> void:
	assert_true(_count(0.3, 0.8, 1.0).Nettles > 100, "no nettles where nobody mows")


func test_herbs_in_mown_turf_leave_out_nettles() -> void:
	var counts := _count(0.35, 20.0, 0.0)
	assert_true(counts.Nettles == 0, "%d nettles in the lawn" % counts.Nettles)
	assert_true(counts.Sorrel > 100, "no sorrel in the lawn")


func test_herbs_never_crowd_out_the_grass() -> void:
	for worn: float in [0.0, 0.4, 0.8]:
		for wild: float in [0.0, 1.0]:
			var counts := _count(worn, 1.0, wild)
			assert_true(counts[""] > 15000, "only %d of 20000 tufts without a weed" % counts[""])


func test_herbs_all_have_a_model_and_a_picture() -> void:
	for title: String in PhotoCover.HERBS:
		assert_true(PhotoCover.model(title) != null, "no model of %s" % title)
		assert_true(ResourceLoader.exists(PhotoCover.PLANTS + PhotoCover.HERBS[title][0] + ".webp"), "no picture of %s" % title)


func test_herbs_keep_off_the_bales() -> void:
	var bale := Transform3D(Basis(Vector3.UP, 0.4), Vector3(3.0, 0.25, -7.0))
	var squares := PhotoCover.covered_by([bale])
	for corner: Vector3 in [Vector3.ZERO, Vector3(0.25, 0.0, 0.52), Vector3(-0.25, 0.0, -0.52)]:
		var at := bale * corner
		assert_true(squares.has(Vector2i((Vector2(at.x, at.z) * 2.0).floor())), "room for a weed in the bale at %s" % at)
	assert_true(not squares.has(Vector2i(20, 20)), "nothing may grow where no bale is")
