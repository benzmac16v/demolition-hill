# SPDX-License-Identifier: GPL-3.0-or-later
# The lobby's rules: what players may send and what the page makes of it.
extends "res://tests/test_base.gd"

const NET_SESSION := preload("res://scripts/net/net_session.gd")


func _host_with(guest: Dictionary) -> Node:
	var net: Node = tree.root.get_node("Net")
	net.host(27931, "Host")
	net.roster[7] = NET_SESSION._entry("Guest", guest)
	return net


func test_chat_text_loses_control_and_direction_marks() -> void:
	var clean := NET_SESSION.sanitize_chat("  hi\n\u202Ethere\u200B\t" + "x".repeat(500))

	assert_true(clean.begins_with("hithere"), "got '%s'" % clean.substr(0, 20))
	assert_true(clean.length() <= NET_SESSION.MAX_CHAT_LENGTH, "%d characters got through" % clean.length())


func test_chat_flood_is_cut_off_and_let_in_again_later() -> void:
	var net: Node = NET_SESSION.new()

	var passed := range(20).filter(func(i): return net._may_chat(3, 1000 + i)).size()

	assert_true(passed == NET_SESSION.CHAT_BURST, "%d of 20 messages passed" % passed)
	assert_true(net._may_chat(4, 1000), "one player's flood silenced another")
	assert_true(net._may_chat(3, 1100 + NET_SESSION.CHAT_WINDOW_MS), "still silenced after the window")
	net.free()


func test_ready_from_the_network_only_counts_as_a_real_yes() -> void:
	assert_true(NET_SESSION._entry("x", {"ready": true}).ready, "true should count")
	for junk in [1, "yes", null, [true]]:
		assert_true(not NET_SESSION._entry("x", {"ready": junk}).ready, "%s counted as ready" % str(junk))


func test_changing_cars_keeps_name_and_ready() -> void:
	var net := _host_with({"style": 0, "ready": true})
	net._change_entry(7, NET_SESSION._entry("Guest", {"style": 4, "ready": false}))

	assert_true(net.roster[7].style == 4, "the car didn't change")
	assert_true(net.roster[7].ready and net.roster[7].name == "Guest", "changing cars lost %s" % net.roster[7])
	net.leave()


func test_ready_count_leaves_out_the_host() -> void:
	var net := _host_with({"ready": true})
	net.roster[1].ready = true

	assert_true(net.ready_count() == 1, "counted %d" % net.ready_count())
	net.leave()


func test_next_event_is_described_and_bad_picks_are_harmless() -> void:
	assert_true(LobbyPanel.describe({"contest": 2, "layout": 1, "paving": 1, "bots": 3}).ends_with("3 bots"), "bots missing")
	for info in [{"contest": 99, "layout": "x", "paving": null, "bots": -5}, {"bots": "many"}]:
		var text := LobbyPanel.describe(info)
		assert_true(text.begins_with("Next: ") and text.ends_with("no bots"), "got '%s'" % text)
