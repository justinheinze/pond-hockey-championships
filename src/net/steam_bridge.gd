class_name SteamBridge
extends Node
## Optional Steamworks bridge built on GodotSteam (GDExtension).
## Handles Steam initialization, Lobbies + room-code search, the list of open
## games anybody can join, overlay invites,
## SteamNetworkingSockets / SDR peer creation, Rich Presence, and Achievements.
##
## Safe to leave in the tree when Steam is not running, during headless tests,
## or in a source build without the GDExtension binaries: every call becomes a
## quiet no-op and the game falls back cleanly to Local Play and ENet LAN.

signal lobby_ready(lobby_id: int, room_code: String)
signal lobby_joined(lobby_id: int, host_steam_id: int, room_code: String)
signal lobby_failed(reason: String)
signal host_left_lobby
signal invite_accepted(lobby_id: int)
## The open games Steam knows of, as asked for with find_open_lobbies(): each
## {id, title, pond, players, capacity, playing}. `note` says why there are
## none when the search itself failed.
signal lobbies_found(list: Array, note: String)

## Replace with your Steamworks App ID once registered (480 is Valve's Spacewar test ID).
const DEFAULT_APP_ID := 480

const LOBBY_KEY_GAME := "whh_game"
const LOBBY_VALUE_GAME := "warming_house_hockey"
const LOBBY_KEY_VERSION := "whh_v"
const LOBBY_KEY_CODE := "whh_code"
const LOBBY_KEY_STATE := "whh_state"
## "1" on a lobby its host has opened to anybody: it is in the list of games.
const LOBBY_KEY_OPEN := "whh_open"
const LOBBY_KEY_TITLE := "whh_title"
const LOBBY_KEY_POND := "whh_pond"
## How many open games are asked for and shown.
const LISTED := 8

const RESULT_OK := 1
const INIT_OK := 0
const LOBBY_TYPE_PUBLIC := 2
const LOBBY_COMPARISON_EQUAL := 0
const LOBBY_DISTANCE_WORLDWIDE := 3
const ENTER_SUCCESS := 1
const ENTER_DOESNT_EXIST := 2
const ENTER_NOT_ALLOWED := 3
const ENTER_FULL := 4
const LOBBY_TIMEOUT := 10.0
const KEYBOARD_ONE_LINE := 0

var app_id := DEFAULT_APP_ID
var lobby_id := 0
var lobby_code := ""
var lobby_host_id := 0
var is_lobby_host := false
var pending_lobby_id := 0
var init_note := ""

var _steam: Object
var _active := false
## True while a pretend Steam answers for the real one, in the test suites.
var _pretend := false
var _pending_op := ""       # "", "create", "search", "join", "browse"
## What the lobby's listing last said, so it is only sent again when it changes.
var _listing := ""
var _pending_code := ""
## The lobby a join is waiting on Steam's answer about.
var _pending_lobby := 0
var _pending_timer := 0.0
var _unlocked := {}         # achievement_id -> true
var _last_presence := ""


func _init() -> void:
	name = "SteamBridge"
	process_mode = Node.PROCESS_MODE_ALWAYS


func has_plugin() -> bool:
	return Engine.has_singleton(&"Steam")


## For the test suites: `double` answers the calls Steam would, so lobbies and
## the list of games can be tried with no Steam running. Nothing is ever sent
## over Steam's network this way: no connection is made for a pretend lobby.
func stand_in(double: Object) -> void:
	leave_lobby()
	if _pretend and _steam != null:
		for wired: Array in [[&"lobby_created", _on_lobby_created], [&"lobby_match_list", _on_lobby_match_list],
				[&"lobby_joined", _on_lobby_joined], [&"lobby_chat_update", _on_lobby_chat_update], [&"join_requested", _on_join_requested]]:
			if _steam.is_connected(wired[0], wired[1]):
				_steam.disconnect(wired[0], wired[1])
	_steam = double
	_active = double != null
	_pretend = double != null
	_last_presence = ""
	if double != null:
		_connect_signals()


func active() -> bool:
	return _active and _steam != null


func steam_id() -> int:
	return int(_steam.call("getSteamID")) if active() else 0


func persona_name() -> String:
	if not active():
		return ""
	return clean_name(str(_steam.call("getPersonaName")))


func friend_name(id: int) -> String:
	if not active() or id <= 0:
		return ""
	return clean_name(str(_steam.call("getFriendPersonaName", id)))


## True on a Steam Deck, by Steam's own word.
func on_deck() -> bool:
	return active() and _steam.has_method("isSteamRunningOnSteamDeck") \
		and _steam.call("isSteamRunningOnSteamDeck") == true


## Brings up Steam's own keyboard over the game for a row that is typed in,
## which is the only keyboard a Deck has. Steam shows it on a Deck and in Big
## Picture, and what is typed arrives as ordinary key presses. `field` is
## where the text is on the screen, so the keyboard stays clear of it.
func show_keyboard(field: Rect2i) -> bool:
	if not active() or not _steam.has_method("showFloatingGamepadTextInput"):
		return false
	return _steam.call("showFloatingGamepadTextInput", KEYBOARD_ONE_LINE,
		field.position.x, field.position.y, field.size.x, field.size.y) == true


func hide_keyboard() -> void:
	if active() and _steam.has_method("dismissFloatingGamepadTextInput"):
		_steam.call("dismissFloatingGamepadTextInput")


static func clean_name(raw: String) -> String:
	var out := ""
	for ch in raw.strip_edges():
		var code := ch.unicode_at(0)
		if code >= 32 and code != 127:
			out += ch
		if out.length() >= 18:
			break
	return out.strip_edges()


## Initialize Steamworks if the GDExtension is present and Steam is running.
## Skips automatically in standalone zips, headless/script runs unless `force` is true.
func startup(override_app_id := 0, disabled := false, force := false) -> bool:
	_active = false
	init_note = ""
	if disabled or not has_plugin():
		return false
	if not force and (OS.has_feature("standalone") or DisplayServer.get_name() == "headless" or "--script" in OS.get_cmdline_args()):
		return false
	_steam = Engine.get_singleton(&"Steam")
	if _steam == null:
		return false
	var chosen_id := _resolve_app_id(override_app_id)
	app_id = chosen_id
	var res: Variant = _steam.call("steamInitEx", chosen_id, false)
	if not (res is Dictionary):
		init_note = "Steam initialization returned unexpected data"
		return false
	var status := int(res.get("status", 1))
	init_note = str(res.get("verbal", ""))
	if status != INIT_OK:
		return false
	_active = true
	_connect_signals()
	# Pre-warm Valve's Steam Datagram Relay (SDR) network so pings are measured
	# before the player enters Online Play.
	_steam.call("initRelayNetworkAccess")
	pending_lobby_id = _parse_connect_lobby_arg()
	return true


func _resolve_app_id(override_app_id: int) -> int:
	if override_app_id > 0:
		return override_app_id
	var env_id := OS.get_environment("SteamAppId").strip_edges()
	if env_id.is_valid_int() and int(env_id) > 0:
		return int(env_id)
	var local_file := ProjectSettings.globalize_path("res://steam_appid.txt")
	if FileAccess.file_exists(local_file):
		var text := FileAccess.get_file_as_string(local_file).strip_edges()
		if text.is_valid_int() and int(text) > 0:
			return int(text)
	return DEFAULT_APP_ID


static func _parse_connect_lobby_arg() -> int:
	var all_args := PackedStringArray()
	all_args.append_array(OS.get_cmdline_args())
	all_args.append_array(OS.get_cmdline_user_args())
	for i in all_args.size():
		var arg := all_args[i]
		if arg == "+connect_lobby" and i + 1 < all_args.size():
			var next := all_args[i + 1].strip_edges()
			if next.is_valid_int() and int(next) > 0:
				return int(next)
		elif arg.begins_with("+connect_lobby="):
			var val := arg.trim_prefix("+connect_lobby=").strip_edges()
			if val.is_valid_int() and int(val) > 0:
				return int(val)
	return 0


func take_pending_lobby() -> int:
	var found := pending_lobby_id
	pending_lobby_id = 0
	return found


func _connect_signals() -> void:
	_bind(&"lobby_created", _on_lobby_created)
	_bind(&"lobby_match_list", _on_lobby_match_list)
	_bind(&"lobby_joined", _on_lobby_joined)
	_bind(&"lobby_chat_update", _on_lobby_chat_update)
	_bind(&"join_requested", _on_join_requested)


func _bind(sig: StringName, handler: Callable) -> void:
	if _steam != null and _steam.has_signal(sig) and not _steam.is_connected(sig, handler):
		_steam.connect(sig, handler)


func _process(dt: float) -> void:
	poll()
	if _pending_op != "":
		_pending_timer -= dt
		if _pending_timer <= 0.0:
			var op := _pending_op
			_clear_pending()
			if op == "create":
				lobby_failed.emit("Couldn't reach Steam lobbies")
			elif op == "browse":
				lobbies_found.emit([], "Steam did not answer. Try again in a moment")
			elif op == "search":
				lobby_failed.emit("Steam lobby search timed out")
			else:
				lobby_failed.emit("Couldn't join the Steam lobby")


func poll() -> void:
	if active():
		_steam.call("run_callbacks")


## Instantiate a fresh SteamMultiplayerPeer configured for low-latency star topology.
func make_multiplayer_peer() -> MultiplayerPeer:
	if not active() or _pretend or not ClassDB.class_exists(&"SteamMultiplayerPeer"):
		return null
	var peer: Variant = ClassDB.instantiate(&"SteamMultiplayerPeer")
	if not (peer is MultiplayerPeer):
		return null
	peer.set("no_nagle", true)
	peer.set("server_relay", false)
	return peer


# ---------------------------------------------------------------------- lobbies --

func create_lobby(room_code: String, max_members: int) -> Error:
	if not active():
		return ERR_UNAVAILABLE
	leave_lobby()
	_pending_op = "create"
	_pending_code = room_code
	_pending_timer = LOBBY_TIMEOUT
	_steam.call("createLobby", LOBBY_TYPE_PUBLIC, clampi(max_members, 2, 8))
	return OK


func find_lobby_by_code(room_code: String) -> Error:
	if not active():
		return ERR_UNAVAILABLE
	leave_lobby()
	_pending_op = "search"
	_pending_code = room_code
	_pending_timer = LOBBY_TIMEOUT
	_steam.call("addRequestLobbyListDistanceFilter", LOBBY_DISTANCE_WORLDWIDE)
	_steam.call("addRequestLobbyListStringFilter", LOBBY_KEY_GAME, LOBBY_VALUE_GAME, LOBBY_COMPARISON_EQUAL)
	_steam.call("addRequestLobbyListStringFilter", LOBBY_KEY_CODE, room_code, LOBBY_COMPARISON_EQUAL)
	_steam.call("addRequestLobbyListResultCountFilter", 8)
	_steam.call("requestLobbyList")
	return OK


## Ask Steam for the games their hosts have opened to anybody. The answer
## comes as lobbies_found. Leaves a lobby this player is in alone.
func find_open_lobbies() -> Error:
	if not active():
		return ERR_UNAVAILABLE
	if _pending_op != "":
		return ERR_BUSY
	_pending_op = "browse"
	_pending_timer = LOBBY_TIMEOUT
	_steam.call("addRequestLobbyListDistanceFilter", LOBBY_DISTANCE_WORLDWIDE)
	_steam.call("addRequestLobbyListStringFilter", LOBBY_KEY_GAME, LOBBY_VALUE_GAME, LOBBY_COMPARISON_EQUAL)
	_steam.call("addRequestLobbyListStringFilter", LOBBY_KEY_VERSION, str(NetSession.VERSION), LOBBY_COMPARISON_EQUAL)
	_steam.call("addRequestLobbyListStringFilter", LOBBY_KEY_OPEN, "1", LOBBY_COMPARISON_EQUAL)
	_steam.call("addRequestLobbyListResultCountFilter", LISTED * 2)
	_steam.call("requestLobbyList")
	return OK


## Host: say what the list of open games shows for this one, and whether it
## is in that list at all. Only sent to Steam when something has changed.
func describe_lobby(open: bool, title: String, pond: String) -> void:
	if not active() or lobby_id <= 0 or not is_lobby_host:
		return
	var listing := "%d|%s|%s" % [int(open), title, pond]
	if listing == _listing:
		return
	_listing = listing
	_steam.call("setLobbyData", lobby_id, LOBBY_KEY_OPEN, "1" if open else "0")
	_steam.call("setLobbyData", lobby_id, LOBBY_KEY_TITLE, title)
	_steam.call("setLobbyData", lobby_id, LOBBY_KEY_POND, pond)


func join_lobby(target_lobby_id: int) -> Error:
	if not active() or target_lobby_id <= 0:
		return ERR_UNAVAILABLE
	leave_lobby()
	_pending_op = "join"
	_pending_code = ""
	_pending_lobby = target_lobby_id
	_pending_timer = LOBBY_TIMEOUT
	_steam.call("joinLobby", target_lobby_id)
	return OK


func set_lobby_playing(playing: bool) -> void:
	if not active() or lobby_id <= 0 or not is_lobby_host:
		return
	# Still joinable while the game is played: an empty seat can be taken, or
	# taken back, at any time. Steam itself turns people away from a full one.
	_steam.call("setLobbyData", lobby_id, LOBBY_KEY_STATE, "playing" if playing else "lobby")
	_steam.call("setLobbyJoinable", lobby_id, true)


func leave_lobby() -> void:
	_clear_pending()
	if active() and lobby_id > 0:
		_steam.call("leaveLobby", lobby_id)
	lobby_id = 0
	lobby_code = ""
	lobby_host_id = 0
	is_lobby_host = false
	_listing = ""


func open_invite_overlay() -> bool:
	if not active() or lobby_id <= 0:
		return false
	_steam.call("activateGameOverlayInviteDialog", lobby_id)
	return true


func _clear_pending() -> void:
	_pending_op = ""
	_pending_code = ""
	_pending_lobby = 0
	_pending_timer = 0.0


func _on_lobby_created(result: int, new_lobby_id: int) -> void:
	if _pending_op != "create":
		return
	var want_code := _pending_code
	_clear_pending()
	if result != RESULT_OK or new_lobby_id <= 0:
		lobby_failed.emit("Couldn't create a Steam lobby")
		return
	lobby_id = new_lobby_id
	lobby_code = want_code
	lobby_host_id = steam_id()
	is_lobby_host = true
	_steam.call("setLobbyData", lobby_id, LOBBY_KEY_GAME, LOBBY_VALUE_GAME)
	_steam.call("setLobbyData", lobby_id, LOBBY_KEY_VERSION, str(NetSession.VERSION))
	_steam.call("setLobbyData", lobby_id, LOBBY_KEY_CODE, want_code)
	_steam.call("setLobbyData", lobby_id, LOBBY_KEY_STATE, "lobby")
	_steam.call("setLobbyJoinable", lobby_id, true)
	lobby_ready.emit(lobby_id, want_code)


func _on_lobby_match_list(lobbies: Array) -> void:
	if _pending_op == "browse":
		_clear_pending()
		lobbies_found.emit(_read_listings(lobbies), "")
		return
	if _pending_op != "search":
		return
	var searched_code := _pending_code
	if lobbies.is_empty():
		_clear_pending()
		lobby_failed.emit("No Steam game found with code " + searched_code)
		return
	var target_id := int(lobbies[0])
	if target_id <= 0:
		_clear_pending()
		lobby_failed.emit("No Steam game found with code " + searched_code)
		return
	_pending_op = "join"
	_pending_lobby = target_id
	_pending_timer = LOBBY_TIMEOUT
	_steam.call("joinLobby", target_id)


func _on_lobby_joined(joined_id: int, _permissions: int, _locked: bool, response: int) -> void:
	# Steam also fires lobby_joined right after createLobby; ignore when we're already the host.
	if is_lobby_host and joined_id == lobby_id:
		return
	if _pending_op != "join" or joined_id != _pending_lobby:
		# Steam's answer about a lobby this player has since backed out of
		# joining. Do not sit in it unseen, taking up one of its four places.
		if response == ENTER_SUCCESS and joined_id > 0 and joined_id != lobby_id and _pending_op != "create" \
				and int(_steam.call("getLobbyOwner", joined_id)) != steam_id():
			_steam.call("leaveLobby", joined_id)
		return
	var want_code := _pending_code
	_clear_pending()
	if response != ENTER_SUCCESS or joined_id <= 0:
		var why := "Couldn't join that Steam lobby"
		if response == ENTER_DOESNT_EXIST:
			why = "That game lobby is no longer open"
		elif response == ENTER_FULL:
			why = "That game is full"
		elif response == ENTER_NOT_ALLOWED:
			why = "That game is not taking players"
		lobby_failed.emit(why)
		return
	var owner_id := int(_steam.call("getLobbyOwner", joined_id))
	if owner_id <= 0 or owner_id == steam_id():
		_steam.call("leaveLobby", joined_id)
		lobby_failed.emit("That game lobby has no active host")
		return
	var ver := str(_steam.call("getLobbyData", joined_id, LOBBY_KEY_VERSION))
	if ver != "" and ver != str(NetSession.VERSION):
		_steam.call("leaveLobby", joined_id)
		lobby_failed.emit("That game is on a different version of Warming House Hockey")
		return
	var code_data := str(_steam.call("getLobbyData", joined_id, LOBBY_KEY_CODE))
	lobby_id = joined_id
	lobby_code = code_data if code_data != "" else want_code
	lobby_host_id = owner_id
	is_lobby_host = false
	lobby_joined.emit(lobby_id, owner_id, lobby_code)


## What each lobby in a search says about itself. Everything here was written
## by somebody else's computer, so it is cut to size and cleaned before it is
## shown, and a lobby that is full or is this player's own is left out.
func _read_listings(lobbies: Array) -> Array:
	var list := []
	for item: Variant in lobbies:
		var id := int(item) if item is int or item is float else 0
		if id <= 0 or id == lobby_id or list.size() >= LISTED:
			continue
		var players := int(_steam.call("getNumLobbyMembers", id))
		var capacity := clampi(int(_steam.call("getLobbyMemberLimit", id)), 2, 8)
		if players <= 0 or players >= capacity:
			continue
		var title := clean_name(str(_steam.call("getLobbyData", id, LOBBY_KEY_TITLE)).replace("|", " ")).to_upper()
		var pond := clean_name(str(_steam.call("getLobbyData", id, LOBBY_KEY_POND)).replace("|", " ")).to_upper()
		list.append({"id": id, "title": title if title != "" else "A GAME", "pond": pond, "players": players, "capacity": capacity,
			"playing": str(_steam.call("getLobbyData", id, LOBBY_KEY_STATE)) == "playing"})
	return list


func _on_lobby_chat_update(changed_lobby: int, changed_user: int, _making_change: int, chat_state: int) -> void:
	if changed_lobby != lobby_id or lobby_id <= 0 or is_lobby_host:
		return
	# If the original host left the Steam lobby, end the session cleanly instead of migrating ownership.
	var current_owner := int(_steam.call("getLobbyOwner", lobby_id))
	var host_left := changed_user == lobby_host_id and (chat_state & 1) == 0
	if host_left or (lobby_host_id > 0 and current_owner != lobby_host_id):
		leave_lobby()
		host_left_lobby.emit()


func _on_join_requested(requested_lobby_id: int, _friend_id: int) -> void:
	if requested_lobby_id > 0:
		invite_accepted.emit(requested_lobby_id)


# ---------------------------------------------------------------- Rich Presence --

func set_presence(status_text: String, group_lobby := 0, players := 0, capacity := 0, joinable := false) -> void:
	if not active():
		return
	var signature := "%s|%d|%d|%d|%d" % [status_text, group_lobby, players, capacity, int(joinable)]
	if signature == _last_presence:
		return
	_last_presence = signature
	_steam.call("setRichPresence", "status", status_text)
	if group_lobby > 0:
		_steam.call("setRichPresence", "steam_player_group", str(group_lobby))
		_steam.call("setRichPresence", "steam_player_group_size", str(maxi(1, players)))
		if joinable and players < capacity:
			_steam.call("setRichPresence", "connect", "+connect_lobby %d" % group_lobby)
		else:
			_steam.call("setRichPresence", "connect", "")
	else:
		_steam.call("setRichPresence", "steam_player_group", "")
		_steam.call("setRichPresence", "steam_player_group_size", "")
		_steam.call("setRichPresence", "connect", "")


func clear_presence() -> void:
	_last_presence = ""
	if active():
		_steam.call("clearRichPresence")


# ----------------------------------------------------------------- Achievements --

## Sync all earned Trophies from Locker.records to Steam Achievements.
## Safe to call at startup and after every match; only stores when new ones unlock.
func sync_achievements(records: Dictionary) -> void:
	if not active():
		return
	var dirty := false
	for index in Trophies.won(records):
		var ach_id := str(Trophies.LIST[index].get("id", ""))
		if ach_id == "" or _unlocked.has(ach_id):
			continue
		var info: Variant = _steam.call("getAchievement", ach_id)
		if info is Dictionary and info.get("ret", false) == true and info.get("achieved", false) == true:
			_unlocked[ach_id] = true
			continue
		if _steam.call("setAchievement", ach_id) == true:
			_unlocked[ach_id] = true
			dirty = true
	if dirty:
		_steam.call("storeStats")
