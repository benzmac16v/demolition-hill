# SPDX-License-Identifier: GPL-3.0-or-later
# Which of the host's addresses are offered to friends, and in what order.
extends "res://tests/test_base.gd"


func _interface(name: String, addresses: Array, friendly := "") -> Dictionary:
	return {"name": name, "friendly": friendly if friendly != "" else name, "index": "1", "addresses": addresses}


func _addresses(interfaces: Array) -> Array:
	return JoinAddress.pick(interfaces).map(func(entry): return entry.address)


func test_vpn_address_comes_before_the_home_network() -> void:
	# Arrange / Act
	var found := JoinAddress.pick([
		_interface("enp5s0", ["192.168.1.20"]), _interface("tailscale0", ["100.101.102.103"])])

	# Assert
	assert_true(found[0].address == "100.101.102.103" and found[0].vpn, "VPN first, got %s" % [found])
	assert_true(found[1].address == "192.168.1.20" and not found[1].vpn, "then home, got %s" % [found])


func test_addresses_nobody_else_can_reach_are_left_out() -> void:
	var found := _addresses([
		_interface("lo", ["127.0.0.1", "0:0:0:0:0:0:0:1"]), _interface("docker0", ["172.17.0.1"]),
		_interface("eth0", ["169.254.3.4", "fe80:0:0:0:1:2:3:4", "10.0.0.5"])])
	assert_true(found == ["10.0.0.5"], "got %s" % [found])


func test_windows_vpn_is_recognised_by_its_friendly_name() -> void:
	var found := JoinAddress.pick([
		_interface("{1B2C}", ["192.168.0.9"], "Ethernet"), _interface("{9F00}", ["10.147.20.4"], "ZeroTier One [abc]"),
		_interface("{77AA}", ["172.28.0.1"], "vEthernet (WSL)")])
	assert_true(found.size() == 2 and found[0].address == "10.147.20.4" and found[0].vpn, "got %s" % [found])


func test_offline_machine_offers_nothing() -> void:
	assert_true(JoinAddress.pick([_interface("lo", ["127.0.0.1"])]).is_empty(), "nothing to share")


func test_port_is_only_shown_when_it_is_not_the_default() -> void:
	assert_true(JoinAddress.to_type("10.0.0.5", 27015, 27015) == "10.0.0.5", "default port")
	assert_true(JoinAddress.to_type("10.0.0.5", 27100, 27015) == "10.0.0.5:27100", "other port")
