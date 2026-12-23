// SPDX-License-Identifier: GPL-3.0-or-later
// Finds the addresses friends can use to join a game hosted here: the VPN's
// first, then the home network's. Loopback, link-local and container or
// virtual machine networks are left out because nobody else can reach them.
#pragma once

#include <cstdint>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace dh::game {

constexpr std::uint16_t kDefaultPort = 27015;

struct NetworkInterface {
    std::string name;      // "wg0"
    std::string friendly;  // "Radmin VPN", where the system has such names
    std::vector<std::string> addresses;
};
struct JoinAddress {
    std::string address;
    std::string network;
    bool vpn = false;
};

// Best first. IPv4 only: the address box splits on ":".
std::vector<JoinAddress> pick_join_addresses(const std::vector<NetworkInterface>& interfaces);
// What a friend types: the port is only needed when it's unusual.
std::string to_type(const std::string& address, std::uint16_t port);

struct Endpoint {
    std::string host;
    std::uint16_t port = kDefaultPort;
};
// What someone typed into the address box: "host" or "host:port". Nothing if
// it can't be an address.
std::optional<Endpoint> parse_endpoint(std::string_view typed);

}  // namespace dh::game
