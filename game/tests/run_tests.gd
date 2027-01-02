# SPDX-License-Identifier: GPL-3.0-or-later
# Minimal headless GDScript test runner. Runs every test_*.gd in res://tests/,
# calling each method named test_*. Tests may await (e.g. physics frames).
# A test fails by calling fail(), or when a script error stops it. Run with a fixed frame rate so physics tests
# run faster than real time and deterministically:
#   godot --headless --fixed-fps 120 --path game --script res://tests/run_tests.gd
# With `-- --part=2/8` it runs every eighth test, from the second; see
# scripts/run-tests.sh, which runs them all that way side by side.
extends SceneTree

const TEST_DIR := "res://tests/"


## Collects script errors, which end a function without anyone being told.
class ScriptErrors:
	extends Logger
	var _seen := PackedStringArray()
	var _lock := Mutex.new()  # errors can come from any thread

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_SCRIPT:
			return
		_lock.lock()
		_seen.append("script error: %s (%s:%d)" % [rationale if not rationale.is_empty() else code, file, line])
		_lock.unlock()

	## What came in since the last call, each message once.
	func take() -> PackedStringArray:
		_lock.lock()
		var fresh := PackedStringArray()
		for message in _seen:
			if not message in fresh:
				fresh.append(message)
		_seen.clear()
		_lock.unlock()
		return fresh


func _initialize() -> void:
	process_frame.connect(_wait_for_audio)
	_run.call_deferred()


## The engine throws away what a sound was mixed with two frames after it
## changed, trusting the audio thread to be done with it. Tests run frames far
## faster than that, and on a busy computer the thread was still reading and
## crashed (#105). Once a frame, let it finish.
func _wait_for_audio() -> void:
	AudioServer.lock()
	AudioServer.unlock()


func _run() -> void:
	var part := 1
	var parts := 1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--part="):
			var words := arg.get_slice("=", 1).split("/")
			part = int(words[0])
			parts = int(words[1]) if words.size() == 2 else 0
	if parts < 1 or part < 1 or part > parts:
		printerr("--part wants a number out of a total, like 2/8")
		quit(1)
		return
	var nth := 0
	var failures := 0
	var count := 0
	var script_errors := ScriptErrors.new()
	OS.add_logger(script_errors)
	for file in DirAccess.get_files_at(TEST_DIR):
		if not (file.begins_with("test_") and file.ends_with(".gd")):
			continue
		var script := load(TEST_DIR + file) as GDScript
		if script == null or not script.can_instantiate():
			# A suite that doesn't parse must fail the run, not hang it.
			failures += 1
			count += 1
			print("  FAIL %s (script failed to load)" % file)
			continue
		var suite: Object = script.new()
		suite.set("tree", self)
		for method in suite.get_method_list():
			var name: String = method["name"]
			if not name.begins_with("test_"):
				continue
			nth += 1
			if nth % parts != part % parts:
				continue
			count += 1
			suite.set("failures", PackedStringArray())
			script_errors.take()
			await suite.call(name)
			if suite.has_method("cleanup"):
				suite.call("cleanup")
			# What cars lost lands beside the scene, not in it: the next test mustn't trip over it.
			for node in root.get_children():
				if node is RigidBody3D and node.name.begins_with("Debris"):
					node.free()
			var errors: PackedStringArray = suite.get("failures")
			errors.append_array(script_errors.take())
			if errors.is_empty():
				print("  PASS %s::%s" % [file, name])
			else:
				failures += 1
				print("  FAIL %s::%s\n      %s" % [file, name, "\n      ".join(errors)])
	OS.remove_logger(script_errors)
	print("%d tests, %d failed" % [count, failures])
	quit(1 if failures > 0 or count == 0 else 0)
