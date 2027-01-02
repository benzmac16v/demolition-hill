# SPDX-License-Identifier: GPL-3.0-or-later
# Salvage Speedway's S-bends: where the banking changes sides the road dips and
# rises again, and with too little straight between the turns the nose dug in.
extends "res://tests/test_base.gd"

const SEDAN := preload("res://scenes/vehicles/sedan.tscn")
const RACER := preload("res://scripts/vehicle/racer_driver.gd")
const FROM := 600.0  # m along the lap: a run-up from rest, before the S-bends
const TO := 1120.0  # clear of the last of them
## m/s the car must still be doing at its slowest: crawling through proves nothing.
const PACE := 12.0


func test_salvage_s_bends_bot_alone_takes_no_damage() -> void:
	var track := RaceTrack.new()
	track.layout = TrackCatalog.our_long_ones()[TrackCatalog.ARCADE.find("salvage_speedway")]
	spawn(track)
	# A heavy sedan, a van and a compact, the last of which came off worst.
	for style: int in [0, 4, 10]:
		var car: Car = SEDAN.instantiate()
		car.body_style = style
		car.audio_enabled = false
		car.transform = track.transform_at(FROM).translated(Vector3.UP * 0.9)
		spawn(car)
		track.place(car, FROM)
		var bot := RACER.new()
		bot.track = track
		bot.skill = 0.95
		car.add_child(bot)
		var along := FROM
		var slowest := INF
		var quickest := 0.0

		for tick in 40 * 120:
			await tree.physics_frame
			along = track.where(car).x
			if along >= 760.0:
				slowest = minf(slowest, car.get_forward_speed())
				quickest = maxf(quickest, car.get_forward_speed())
			if along >= TO:
				break

		var lost := 0.0
		for zone in Car.Zone.size():
			lost += 100.0 - car.get_zone_health(zone)
		assert_true(along >= TO, "style %d: only got to %.0f m" % [style, along])
		assert_true(slowest > PACE and quickest > 20.0, "style %d: %.1f to %.1f m/s is no racing pace" % [style, slowest, quickest])
		assert_almost(lost, 0.0, "style %d: damage from the road itself" % style, 0.01)
		car.free()
