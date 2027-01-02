# SPDX-License-Identifier: GPL-3.0-or-later
# Closing the game while it's busy.
extends "res://tests/test_base.gd"

const BUSY := preload("res://tests/quit_while_busy.gd")
const TIMEOUT_MS := 20_000


func test_quit_with_background_tasks_waiting_ends_with_its_exit_code() -> void:
	# Arrange
	var arguments := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "res://tests/quit_while_busy.gd"]

	# Act
	var process := OS.create_process(OS.get_executable_path(), arguments)
	var began := Time.get_ticks_msec()
	while OS.is_process_running(process) and Time.get_ticks_msec() - began < TIMEOUT_MS:
		OS.delay_msec(50)

	# Assert
	var hangs := OS.is_process_running(process)
	if hangs:
		OS.kill(process)
	assert_true(not hangs, "still running after %d s" % (TIMEOUT_MS / 1000))
	assert_true(hangs or OS.get_process_exit_code(process) == BUSY.EXIT_CODE, "exit code %d" % OS.get_process_exit_code(process))


func test_closing_the_window_stops_compiling_before_the_end() -> void:
	# Arrange
	var told: Array[float] = []
	var parent := Node.new()
	spawn(parent)

	# Act
	Game.closing = true
	await ShaderPrep.at_launch(parent, func(done: float): told.append(done))
	Game.closing = false

	# Assert
	assert_true(told.size() == 1, "went on to %s" % [told])


func test_closing_the_window_draws_no_last_picture() -> void:
	# Act
	Game.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)

	# Assert
	var drawing := RenderingServer.render_loop_enabled
	RenderingServer.render_loop_enabled = true
	Game.closing = false
	assert_true(not drawing, "the window stays up for another picture")
