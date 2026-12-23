// SPDX-License-Identifier: GPL-3.0-or-later
#include "dhsim/net/join_address.hpp"

#include <algorithm>
#include <array>

namespace dh::game {
namespace {

// Interface name fragments, matched against both names the system gives.
constexpr std::array<std::string_view, 13> kVpnNames{"tailscale", "zerotier", "zt",      "wireguard", "wg",  "hamachi", "radmin",
                                                     "netbird",   "nebula",   "openvpn", "vpn",       "tun", "tap"};
constexpr std::array<std::string_view, 14> kHiddenNames{"docker",     "podman",   "veth",      "br-", "virbr", "vmnet", "vmware",
                                                        "virtualbox", "vboxnet",  "vethernet", "wsl", "cni",   "lxc",   "waydroid"};
constexpr std::size_t kMaxHost = 253;

bool is_digit(char c) { return c >= '0' && c <= '9'; }
char lower(char c) { return c >= 'A' && c <= 'Z' ? static_cast<char>(c - 'A' + 'a') : c; }

std::string lowered(std::string text) {
    std::transform(text.begin(), text.end(), text.begin(), lower);
    return text;
}

std::optional<int> number(std::string_view text, int most) {
    if (text.empty() || text.size() > 5 || !std::all_of(text.begin(), text.end(), is_digit)) {
        return std::nullopt;
    }
    int value = 0;
    for (const char c : text) {
        value = value * 10 + (c - '0');
    }
    return value <= most ? std::optional(value) : std::nullopt;
}

using Octets = std::array<int, 4>;

std::optional<Octets> parse_ipv4(std::string_view text) {
    Octets out{};
    for (std::size_t i = 0; i < out.size(); ++i) {
        const std::size_t dot = text.find('.');
        const auto part = number(text.substr(0, dot), 255);
        if (!part || (dot == std::string_view::npos) != (i + 1 == out.size())) {
            return std::nullopt;
        }
        out[i] = *part;
        text.remove_prefix(dot == std::string_view::npos ? text.size() : dot + 1);
    }
    return out;
}

bool reachable(const Octets& ip) {
    return ip[0] != 127 && !(ip[0] == 169 && ip[1] == 254) && ip != Octets{};
}

// Tailscale hands out 100.64.0.0/10.
bool is_tailscale(const Octets& ip) {
    return ip[0] == 100 && ip[1] >= 64 && ip[1] <= 127;
}

// Short fragments only count at the start ("zt...", "wg0", "tun0").
template <std::size_t N>
bool matches(const std::string& name, const std::array<std::string_view, N>& fragments) {
    return std::any_of(fragments.begin(), fragments.end(), [&](std::string_view fragment) {
        const std::size_t at = name.find(fragment);
        return at == 0 || (fragment.size() > 3 && at != std::string::npos);
    });
}

}  // namespace

std::vector<JoinAddress> pick_join_addresses(const std::vector<NetworkInterface>& interfaces) {
    std::vector<JoinAddress> found;
    for (const NetworkInterface& interface : interfaces) {
        const std::string label = interface.friendly.empty() ? interface.name : interface.friendly;
        const std::string a = lowered(label);
        const std::string b = lowered(interface.name);
        if (matches(a, kHiddenNames) || matches(b, kHiddenNames)) {
            continue;
        }
        for (const std::string& address : interface.addresses) {
            const auto ip = parse_ipv4(address);
            if (ip && reachable(*ip)) {
                found.push_back({address, label, matches(a, kVpnNames) || matches(b, kVpnNames) || is_tailscale(*ip)});
            }
        }
    }
    std::stable_partition(found.begin(), found.end(), [](const JoinAddress& a) { return a.vpn; });
    return found;
}

std::string to_type(const std::string& address, std::uint16_t port) {
    return port == kDefaultPort ? address : address + ":" + std::to_string(port);
}

std::optional<Endpoint> parse_endpoint(std::string_view typed) {
    while (!typed.empty() && typed.front() == ' ') {
        typed.remove_prefix(1);
    }
    while (!typed.empty() && typed.back() == ' ') {
        typed.remove_suffix(1);
    }
    Endpoint out;
    const std::size_t colon = typed.find(':');
    if (colon != std::string_view::npos) {
        const auto port = number(typed.substr(colon + 1), 65535);
        if (!port || *port == 0) {
            return std::nullopt;
        }
        out.port = static_cast<std::uint16_t>(*port);
    }
    // Only what can be in a host name: this ends up in an engine URL, where
    // "?" and "/" would mean something.
    const std::string_view host = typed.substr(0, colon);
    const bool good = !host.empty() && host.size() <= kMaxHost && host.front() != '-' &&
                      std::all_of(host.begin(), host.end(), [](char c) {
                          return is_digit(c) || (lower(c) >= 'a' && lower(c) <= 'z') || c == '.' || c == '-';
                      });
    if (!good) {
        return std::nullopt;
    }
    out.host = std::string(host);
    return out;
}

}  // namespace dh::game
