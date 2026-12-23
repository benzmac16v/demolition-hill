// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/string.hpp>

#include "dh/link/link.h"

namespace dh {

// Script-facing wrapper for the internet link: friends join by a short code,
// with no VPN and no port to open. See native/link/src/lib.rs.
class DHInternetLink : public godot::RefCounted {
    GDCLASS(DHInternetLink, godot::RefCounted)

public:
    enum State { STARTING = DH_LINK_STARTING, READY = DH_LINK_READY, FAILED = DH_LINK_FAILED };
    enum Route { UNKNOWN = DH_LINK_ROUTE_UNKNOWN, DIRECT = DH_LINK_ROUTE_DIRECT, RELAY = DH_LINK_ROUTE_RELAY };

    ~DHInternetLink() override;

    static godot::String new_code();
    static bool is_code(const godot::String &typed);

    bool host(const godot::String &code, int game_port);
    bool join(const godot::String &code);
    void close();

    int get_state() const;
    // Joining: the port on this machine that leads to the host.
    int get_port() const;
    int get_route() const;

    // Waits for links still saying goodbye. Before the library is unloaded.
    static void finish_closing();

protected:
    static void _bind_methods();

private:
    dh_link *link_ = nullptr;
};

}  // namespace dh
