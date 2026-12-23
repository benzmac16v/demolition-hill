# SPDX-License-Identifier: GPL-3.0-or-later
# Minimal headless GDScript test runner. Runs every test_*.gd in res://tests/,
# calling each method named test_*. Tests may await (e.g. physics frames).
# A test fails by calling fail(), or when a script error stops it. Run with a fixed frame rate so physics tests
# run faster than real time and deterministically:
#   godot --headless --fixed-fps 120 --path game --script res://tests/run_tests.gd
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
	_run.call_deferred()


func _run() -> void:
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
			count += 1
			suite.set("failures", PackedStringArray())
			script_errors.take()
			await suite.call(name)
			if suite.has_method("cleanup"):
				suite.call("cleanup")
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
