// SPDX-License-Identifier: GPL-3.0-or-later
// C interface of the Rust internet link (native/link/src/lib.rs).
#pragma once

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct dh_link dh_link;

enum { DH_LINK_CODE_SIZE = 11 };  // ten letters and the terminating zero
enum { DH_LINK_STARTING = 0, DH_LINK_READY = 1, DH_LINK_FAILED = 2 };
enum { DH_LINK_ROUTE_UNKNOWN = 0, DH_LINK_ROUTE_DIRECT = 1, DH_LINK_ROUTE_RELAY = 2 };

// Writes a new random code to `out` (DH_LINK_CODE_SIZE bytes).
bool dh_link_new_code(char *out);
bool dh_link_is_code(const char *typed);
// Both return null if the code isn't one or the link can't start.
dh_link *dh_link_host(const char *code, uint16_t game_port);
dh_link *dh_link_join(const char *code);
int32_t dh_link_state(const dh_link *link);
// Joining: the UDP port on this machine that leads to the host, once ready.
uint16_t dh_link_port(const dh_link *link);
int32_t dh_link_route(const dh_link *link);
// Can take up to about a second. Null is allowed.
void dh_link_close(dh_link *link);

#ifdef __cplusplus
}
#endif
