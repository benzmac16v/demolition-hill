# SPDX-License-Identifier: GPL-3.0-or-later
# Base class for GDScript test suites (see run_tests.gd).
extends RefCounted

var failures := PackedStringArray()
var tree: SceneTree
var _spawned: Array[Node] = []


func fail(message: String) -> void:
	failures.append(message)


func assert_true(condition: bool, message: String) -> void:
	if not condition:
		fail(message)


func assert_almost(actual: float, expected: float, message: String, epsilon := 1e-6) -> void:
	if absf(actual - expected) > epsilon:
		fail("%s (expected %f, got %f)" % [message, expected, actual])


## Adds a node to the scene tree; it is freed after the test.
func spawn(node: Node) -> Node:
	tree.root.add_child(node)
	_spawned.append(node)
	return node


func physics_frames(count: int) -> void:
	for i in count:
		await tree.physics_frame


func cleanup() -> void:
	for node in _spawned:
		if is_instance_valid(node):
			node.free()
	_spawned.clear()
