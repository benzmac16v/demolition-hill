# SPDX-License-Identifier: GPL-3.0-or-later
# Finds the addresses friends can use to join a game hosted here: the VPN's
# first, then the home network's. Loopback, link-local and container or
# virtual machine networks are left out because nobody else can reach them.
class_name JoinAddress
extends RefCounted

## Interface name fragments, matched against both names the OS gives.
const VPN_NAMES := ["tailscale", "zerotier", "zt", "wireguard", "wg", "hamachi", "radmin", "netbird", "nebula", "openvpn", "vpn", "tun", "tap"]
const HIDDEN_NAMES := ["docker", "podman", "veth", "br-", "virbr", "vmnet", "vmware", "virtualbox", "vboxnet", "vethernet", "wsl", "cni", "lxc", "waydroid"]


## This machine's usable addresses, best first:
## [{"address": String, "network": String, "vpn": bool}, ...]
static func find() -> Array[Dictionary]:
	return pick(IP.get_local_interfaces())


## The choice behind find(), from IP.get_local_interfaces()-style data.
static func pick(interfaces: Array) -> Array[Dictionary]:
	var vpn: Array[Dictionary] = []
	var home: Array[Dictionary] = []
	for interface: Dictionary in interfaces:
		var label := str(interface.get("friendly", ""))
		if label.is_empty():
			label = str(interface.get("name", ""))
		var names := [label.to_lower(), str(interface.get("name", "")).to_lower()]
		if _matches(names, HIDDEN_NAMES):
			continue
		for address: String in interface.get("addresses", []):
			if not _reachable(address):
				continue
			var is_vpn := _matches(names, VPN_NAMES) or _is_tailscale(address)
			(vpn if is_vpn else home).append({"address": address, "network": label, "vpn": is_vpn})
	return vpn + home


## What a friend types to join: the port is only needed when it's unusual.
static func to_type(address: String, port: int, default_port: int) -> String:
	return address if port == default_port else "%s:%d" % [address, port]


static func _matches(names: Array, fragments: Array) -> bool:
	for name: String in names:
		for fragment: String in fragments:
			# Short fragments only count at the start ("zt...", "wg0", "tun0").
			if name.begins_with(fragment) or (fragment.length() > 3 and name.contains(fragment)):
				return true
	return false


## IPv4 that another machine could reach (the address box splits on ":").
static func _reachable(address: String) -> bool:
	return address.count(".") == 3 and not address.contains(":") and address.is_valid_ip_address() \
		and not address.begins_with("127.") and not address.begins_with("169.254.") and address != "0.0.0.0"


## Tailscale hands out 100.64.0.0/10.
static func _is_tailscale(address: String) -> bool:
	var second := int(address.get_slice(".", 1))
	return address.begins_with("100.") and second >= 64 and second <= 127
