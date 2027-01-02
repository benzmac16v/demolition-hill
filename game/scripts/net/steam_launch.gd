# SPDX-License-Identifier: GPL-3.0-or-later
# Whether Steam started this copy of the game, as a shortcut to a program that
# isn't from its shop too. Steam streams, and gives its controller layout to,
# only the program it started, so a copy the game starts itself loses both.
class_name SteamLaunch

## Steam from Flathub, which starts its games inside its own sandbox.
const FLATPAK := "com.valvesoftware.Steam"
const SANDBOX_INFO := "/.flatpak-info"
## All that from_steam() looks at.
const VARIABLES := ["SteamClientLaunch", "SteamGameId", "SteamOverlayGameId", "FLATPAK_ID", "XDG_DATA_HOME", "LD_PRELOAD"]


## Whether this copy was started from Steam.
static func here() -> bool:
	var environment := {}
	for variable in VARIABLES:
		environment[variable] = OS.get_environment(variable)
	var sandbox := FileAccess.get_file_as_string(SANDBOX_INFO) if FileAccess.file_exists(SANDBOX_INFO) else ""
	return from_steam(environment, sandbox)


## `sandbox` is what /.flatpak-info says, or "". Any one sign is enough:
## players can switch the overlay off, and Valve documents none of the rest.
## STEAM_COMPAT_CLIENT_INSTALL_PATH and SteamAppId aren't signs: other
## launchers set those for Proton, and a shortcut may have no app number.
static func from_steam(environment: Dictionary, sandbox := "") -> bool:
	return str(environment.get("SteamClientLaunch", "")) == "1" \
		or _is_game(str(environment.get("SteamGameId", ""))) \
		or _is_game(str(environment.get("SteamOverlayGameId", ""))) \
		or str(environment.get("FLATPAK_ID", "")) == FLATPAK \
		or str(environment.get("XDG_DATA_HOME", "")).contains("/.var/app/%s/" % FLATPAK) \
		or ("name=" + FLATPAK) in sandbox.split("\n") \
		or str(environment.get("LD_PRELOAD", "")).contains("gameoverlayrenderer")


## A shortcut's number doesn't fit in 63 bits, so it's only looked at as text.
static func _is_game(number: String) -> bool:
	return number.lstrip("0123456789").is_empty() and not number.lstrip("0").is_empty()
