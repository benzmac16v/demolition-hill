# SPDX-License-Identifier: GPL-3.0-or-later
# Base class for GDScript test suites (see run_tests.gd).
extends RefCounted

var failures := PackedStringArray()


func fail(message: String) -> void:
	failures.append(message)


func assert_true(condition: bool, message: String) -> void:
	if not condition:
		fail(message)


func assert_almost(actual: float, expected: float, message: String, epsilon := 1e-6) -> void:
	if absf(actual - expected) > epsilon:
		fail("%s (expected %f, got %f)" % [message, expected, actual])
