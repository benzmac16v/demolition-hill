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


func test_lobby_code_is_told_apart_from_an_address() -> void:
	assert_true(DHInternetLink.is_code(" bcdfg-23456 "), "a code as people type it")
	for other in ["192.168.1.20", "192.168.1.20:27015", "mycomputer", "BCDFG-2345", ""]:
		assert_true(not DHInternetLink.is_code(other), "'%s' taken for a code" % other)


func test_new_lobby_codes_are_valid_and_differ() -> void:
	var one := DHInternetLink.new_code()

	assert_true(DHInternetLink.is_code(one), "'%s' isn't a code" % one)
	assert_true(one != DHInternetLink.new_code(), "the same code twice")


func test_joining_by_code_with_no_lobby_there_says_so_and_stops() -> void:
	var net: Node = NET_SESSION.new()
	var reasons := []
	spawn(net)
	net.join_failed.connect(func(reason): reasons.append(reason))
	net._link = DHInternetLink.new()  # never started: counts as failed
	net._finding_host = true

	net._follow_link()

	assert_true(reasons.size() == 1 and "code" in reasons[0], "told: %s" % [reasons])
	assert_true(net._link == null and not net._finding_host, "still looking")


func test_losing_the_link_to_the_host_ends_the_session_at_once() -> void:
	for joining in [0.0, 5.0]:
		var net: Node = NET_SESSION.new()
		var ended := []
		var failed := []
		spawn(net)
		net.session_ended.connect(func(reason): ended.append(reason))
		net.join_failed.connect(func(reason): failed.append(reason))
		net._link = DHInternetLink.new()  # never started: counts as failed
		net._link_only = true
		net._joining = joining

		net._follow_link()
		net._follow_link()

		assert_true(ended.size() == (0 if joining else 1) and failed.size() == (1 if joining else 0), "ended %s, failed %s" % [ended, failed])
		assert_true(net._link == null and not net._link_only, "still holding on to the link")


func test_host_keeps_the_lobby_when_its_link_fails() -> void:
	var net := _host_with({})
	var ended := []
	net.session_ended.connect(func(reason): ended.append(reason))
	net._link = DHInternetLink.new()

	net._follow_link()

	assert_true(ended.is_empty() and net._link != null, "the lobby closed: friends at home could still play")


func test_leaving_a_lobby_ends_its_code() -> void:
	var net := _host_with({})
	net._link = DHInternetLink.new()
	net._invite = "BCDFG23456"
	assert_true(net.invite_code() == "BCDFG-23456", "shown as '%s'" % net.invite_code())

	net.leave()

	assert_true(net.invite_code() == "" and net._link == null, "the code outlived the lobby")
