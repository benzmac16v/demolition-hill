// SPDX-License-Identifier: GPL-3.0-or-later
#include "internet_link.hpp"

#include <algorithm>
#include <chrono>
#include <future>
#include <vector>

#include <godot_cpp/core/class_db.hpp>

using namespace godot;

namespace dh {

namespace {

// Closing takes most of a second, so it happens off the game's thread. Only
// ever touched from the main thread.
std::vector<std::future<void>> &closing() {
    static std::vector<std::future<void>> list;
    return list;
}

}  // namespace

DHInternetLink::~DHInternetLink() {
    close();
}

String DHInternetLink::new_code() {
    char code[DH_LINK_CODE_SIZE];
    return dh_link_new_code(code) ? String(code) : String();
}

bool DHInternetLink::is_code(const String &typed) {
    return dh_link_is_code(typed.utf8().get_data());
}

bool DHInternetLink::host(const String &code, int game_port) {
    close();
    if (game_port < 1 || game_port > 65535) {
        return false;
    }
    link_ = dh_link_host(code.utf8().get_data(), static_cast<uint16_t>(game_port));
    return link_ != nullptr;
}

bool DHInternetLink::join(const String &code) {
    close();
    link_ = dh_link_join(code.utf8().get_data());
    return link_ != nullptr;
}

void DHInternetLink::close() {
    if (link_ == nullptr) {
        return;
    }
    auto &list = closing();
    list.erase(std::remove_if(list.begin(), list.end(),
                              [](const std::future<void> &f) {
                                  return f.wait_for(std::chrono::seconds(0)) == std::future_status::ready;
                              }),
               list.end());
    list.push_back(std::async(std::launch::async, dh_link_close, link_));
    link_ = nullptr;
}

void DHInternetLink::finish_closing() {
    closing().clear();  // a future from std::async waits for its thread
}

int DHInternetLink::get_state() const {
    return link_ != nullptr ? dh_link_state(link_) : static_cast<int>(FAILED);
}

int DHInternetLink::get_port() const {
    return link_ != nullptr ? dh_link_port(link_) : 0;
}

int DHInternetLink::get_route() const {
    return link_ != nullptr ? dh_link_route(link_) : static_cast<int>(UNKNOWN);
}

void DHInternetLink::_bind_methods() {
    ClassDB::bind_static_method("DHInternetLink", D_METHOD("new_code"), &DHInternetLink::new_code);
    ClassDB::bind_static_method("DHInternetLink", D_METHOD("is_code", "typed"), &DHInternetLink::is_code);
    ClassDB::bind_method(D_METHOD("host", "code", "game_port"), &DHInternetLink::host);
    ClassDB::bind_method(D_METHOD("join", "code"), &DHInternetLink::join);
    ClassDB::bind_method(D_METHOD("close"), &DHInternetLink::close);
    ClassDB::bind_method(D_METHOD("get_state"), &DHInternetLink::get_state);
    ClassDB::bind_method(D_METHOD("get_port"), &DHInternetLink::get_port);
    ClassDB::bind_method(D_METHOD("get_route"), &DHInternetLink::get_route);
    ClassDB::bind_integer_constant(get_class_static(), "State", "STARTING", STARTING);
    ClassDB::bind_integer_constant(get_class_static(), "State", "READY", READY);
    ClassDB::bind_integer_constant(get_class_static(), "State", "FAILED", FAILED);
    ClassDB::bind_integer_constant(get_class_static(), "Route", "UNKNOWN", UNKNOWN);
    ClassDB::bind_integer_constant(get_class_static(), "Route", "DIRECT", DIRECT);
    ClassDB::bind_integer_constant(get_class_static(), "Route", "RELAY", RELAY);
}

}  // namespace dh
