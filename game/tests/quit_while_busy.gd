# SPDX-License-Identifier: GPL-3.0-or-later
# For test_quit.gd: leaves more background tasks than there are threads for
# them, as the first load does with the shaders it compiles, and quits.
extends SceneTree

const EXIT_CODE := 7


func _initialize() -> void:
	for i in OS.get_processor_count() * 2:
		WorkerThreadPool.add_task(func(): OS.delay_msec(100))
	quit(EXIT_CODE)
