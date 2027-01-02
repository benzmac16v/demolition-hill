# SPDX-License-Identifier: GPL-3.0-or-later
# Telling whether Steam started the game, from the environment it left.
extends "res://tests/test_base.gd"

## What a shortcut to a program of the player's own gets: too big for an int.
const SHORTCUT := "12430985532214673408"
const OVERLAY := ":/home/me/.local/share/Steam/ubuntu12_32/gameoverlayrenderer.so:/home/me/.local/share/Steam/ubuntu12_64/gameoverlayrenderer.so"


func test_from_steam_each_sign_alone_is_enough() -> void:
	for sign in [{"SteamClientLaunch": "1"}, {"SteamGameId": SHORTCUT}, {"SteamOverlayGameId": SHORTCUT},
			{"FLATPAK_ID": "com.valvesoftware.Steam"},
			{"XDG_DATA_HOME": "/home/me/.var/app/com.valvesoftware.Steam/.local/share"}, {"LD_PRELOAD": OVERLAY}]:
		assert_true(SteamLaunch.from_steam(sign), "missed %s" % sign)


func test_from_steam_inside_the_steam_flatpak_without_variables_is_true() -> void:
	assert_true(SteamLaunch.from_steam({}, "[Application]\nname=com.valvesoftware.Steam\nruntime=x\n"), "sandbox not recognised")


func test_from_steam_all_signs_together_is_true() -> void:
	assert_true(SteamLaunch.from_steam({"SteamClientLaunch": "1", "SteamGameId": SHORTCUT, "SteamOverlayGameId": SHORTCUT,
		"FLATPAK_ID": "com.valvesoftware.Steam", "LD_PRELOAD": OVERLAY}), "a full Steam launch missed")


func test_from_steam_outside_steam_is_false() -> void:
	assert_true(not SteamLaunch.from_steam({}), "nothing set")
	assert_true(not SteamLaunch.from_steam({"SteamClientLaunch": "", "SteamGameId": "", "SteamOverlayGameId": "", "FLATPAK_ID": "", "LD_PRELOAD": ""}), "all empty")
	assert_true(not SteamLaunch.from_steam({"SteamClientLaunch": "0", "SteamGameId": "0", "SteamOverlayGameId": "0"}), "zeros")
	assert_true(not SteamLaunch.from_steam({"SteamGameId": "default"}), "another launcher's placeholder")


func test_from_steam_other_launchers_and_sandboxes_are_false() -> void:
	assert_true(not SteamLaunch.from_steam({"STEAM_COMPAT_CLIENT_INSTALL_PATH": "/home/me/.steam"}), "a launcher that borrows Proton")
	assert_true(not SteamLaunch.from_steam({"FLATPAK_ID": "net.lutris.Lutris", "XDG_DATA_HOME": "/home/me/.var/app/net.lutris.Lutris/data"}, "[Application]\nname=net.lutris.Lutris\n"), "another Flatpak")
	assert_true(not SteamLaunch.from_steam({"LD_PRELOAD": "/usr/lib/libgamemodeauto.so.0"}), "another preloaded library")
