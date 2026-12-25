extends SceneTree
## Headless Steam integration regression suite.
## Verifies GodotSteam GDExtension classes, SteamBridge offline safety,
## lobby/invite helpers, room-code handling, NetSession Steam-to-LAN fallback,
## 1-to-1 Steam Achievement mapping for all 14 Trophies, and, against a pretend
## Steam, hosted lobbies and the list of open games.
##
##   godot --headless --path . --script src/dev/steam_regression.gd

var failed := 0


## A pretend Steam: the calls SteamBridge makes, answered from a table of
## lobbies in memory. Like Steam it answers later, when run_callbacks is
## called, and can be told not to answer at all. Other suites borrow it.
class Stand extends RefCounted:
	signal lobby_created(result: int, lobby: int)
	signal lobby_match_list(lobbies: Array)
	signal lobby_joined(lobby: int, permissions: int, locked: bool, response: int)
	signal lobby_chat_update(lobby: int, user: int, by: int, state: int)
	signal join_requested(lobby: int, friend: int)

	var me := 76561198000000001
	var persona := "Tester"
	var deck := false
	## Steam never answers while this is set.
	var silent := false
	## id -> {owner, limit, members, joinable, data}
	var lobbies := {}
	var presence := {}
	var achieved := {}
	var keyboard_up := false
	## The filters of the last search, [key, value] each.
	var asked := []
	var _filters := []
	var _count := 50
	var _due := []
	var _next := 1000


	## A lobby somebody else is hosting, or with `owner` as `me`, this player's.
	func add(owner: int, members: int, limit: int, data: Dictionary) -> int:
		_next += 1
		lobbies[_next] = {"owner": owner, "limit": limit, "members": members, "joinable": true, "data": data.duplicate()}
		return _next


	func getSteamID() -> int:
		return me


	func getPersonaName() -> String:
		return persona


	func getFriendPersonaName(_id: int) -> String:
		return "Friend"


	func isSteamRunningOnSteamDeck() -> bool:
		return deck


	func showFloatingGamepadTextInput(_mode: int, _x: int, _y: int, _w: int, _h: int) -> bool:
		keyboard_up = true
		return true


	func dismissFloatingGamepadTextInput() -> bool:
		keyboard_up = false
		return true


	func run_callbacks() -> void:
		if silent:
			return
		var due := _due
		_due = []
		for answer: Callable in due:
			answer.call()


	func createLobby(_type: int, limit: int) -> void:
		var id := add(me, 1, limit, {})
		_due.append(func() -> void:
			lobby_created.emit(1, id)
			lobby_joined.emit(id, 0, false, 1))


	func addRequestLobbyListDistanceFilter(_distance: int) -> void:
		pass


	func addRequestLobbyListStringFilter(key: String, value: String, _comparison: int) -> void:
		_filters.append([key, value])


	func addRequestLobbyListResultCountFilter(count: int) -> void:
		_count = count


	func requestLobbyList() -> void:
		asked = _filters
		var want := _filters
		var count := _count
		_filters = []
		_count = 50
		_due.append(func() -> void:
			var found := []
			for id: int in lobbies:
				var fits := found.size() < count
				for filter: Array in want:
					fits = fits and str(lobbies[id].data.get(filter[0], "")) == filter[1]
				if fits:
					found.append(id)
			lobby_match_list.emit(found))


	func setLobbyData(id: int, key: String, value: String) -> bool:
		if not lobbies.has(id):
			return false
		lobbies[id].data[key] = value
		return true


	func getLobbyData(id: int, key: String) -> String:
		return str(lobbies[id].data.get(key, "")) if lobbies.has(id) else ""


	func setLobbyJoinable(id: int, on: bool) -> bool:
		if not lobbies.has(id):
			return false
		lobbies[id].joinable = on
		return true


	func getLobbyOwner(id: int) -> int:
		return lobbies[id].owner if lobbies.has(id) else 0


	func getNumLobbyMembers(id: int) -> int:
		return lobbies[id].members if lobbies.has(id) else 0


	func getLobbyMemberLimit(id: int) -> int:
		return lobbies[id].limit if lobbies.has(id) else 0


	func joinLobby(id: int) -> void:
		_due.append(func() -> void:
			if not lobbies.has(id):
				lobby_joined.emit(id, 0, false, 2)
			elif not lobbies[id].joinable:
				lobby_joined.emit(id, 0, false, 3)
			elif lobbies[id].members >= lobbies[id].limit:
				lobby_joined.emit(id, 0, false, 4)
			else:
				lobbies[id].members += 1
				lobby_joined.emit(id, 0, false, 1))


	func leaveLobby(id: int) -> void:
		if not lobbies.has(id):
			return
		lobbies[id].members -= 1
		if lobbies[id].owner == me or lobbies[id].members <= 0:
			lobbies.erase(id)


	func activateGameOverlayInviteDialog(_id: int) -> void:
		pass


	func setRichPresence(key: String, value: String) -> bool:
		presence[key] = value
		return true


	func clearRichPresence() -> void:
		presence.clear()


	func getAchievement(id: String) -> Dictionary:
		return {"ret": true, "achieved": achieved.has(id)}


	func setAchievement(id: String) -> bool:
		achieved[id] = true
		return true


	func storeStats() -> bool:
		return true


func check(ok: bool, label: String) -> void:
	if ok:
		print("  PASS  ", label)
	else:
		print("  FAIL  ", label)
		failed += 1


func _init() -> void:
	# 1. GodotSteam GDExtension registration on Godot 4.8.
	check(Engine.has_singleton(&"Steam"), "GodotSteam singleton is registered")
	check(ClassDB.class_exists(&"SteamMultiplayerPeer"), "SteamMultiplayerPeer class is registered")
	check(ClassDB.class_exists(&"SteamPacketPeer"), "SteamPacketPeer class is registered")

	# 2. SteamBridge skips Steam init cleanly in headless/script runs and fails safely.
	var bridge := SteamBridge.new()
	check(bridge.has_plugin(), "SteamBridge detects GodotSteam plugin")
	check(not bridge.startup(), "SteamBridge stays inactive in headless/script runs")
	check(not bridge.active(), "SteamBridge.active() is false when inactive")
	check(bridge.steam_id() == 0 and bridge.persona_name() == "", "SteamBridge returns safe defaults when inactive")
	check(bridge.create_lobby("K7M-4NP", 4) == ERR_UNAVAILABLE, "create_lobby returns ERR_UNAVAILABLE when Steam is inactive")
	check(bridge.find_lobby_by_code("K7M-4NP") == ERR_UNAVAILABLE, "find_lobby_by_code returns ERR_UNAVAILABLE when Steam is inactive")
	check(bridge.join_lobby(123456789) == ERR_UNAVAILABLE, "join_lobby returns ERR_UNAVAILABLE when Steam is inactive")
	check(not bridge.open_invite_overlay(), "open_invite_overlay returns false when inactive")
	bridge.set_presence("Test", 123, 2, 4, true)
	bridge.clear_presence()
	bridge.sync_achievements({"wins": 100})
	check(true, "Rich Presence and achievement sync are safe no-ops when Steam is inactive")

	# 3. Name sanitization and room codes.
	check(SteamBridge.clean_name("  Gretzky\n\t99  ") == "Gretzky99", "clean_name strips control chars and outer whitespace")
	check(SteamBridge.clean_name("A".repeat(40)).length() == 18, "clean_name caps length to 18 chars")
	var room := JoinCode.random_room()
	check(JoinCode.parse_room(room) == room and JoinCode.decode(room, NetSession.PORT) == {"room": room},
		"6-character room codes generate and decode cleanly (%s)" % room)
	check(JoinCode.parse_room("ilo-u23") == "110-V23", "room code normalizes ambiguous letters I/L/O/U")

	# 4. NetSession falls back to ENet LAN cleanly when Steam isn't active.
	var session := NetSession.new()
	session.bind_steam(bridge)
	check(session.join_room("K7M-4NP", {}) == ERR_UNAVAILABLE, "join_room returns ERR_UNAVAILABLE without Steam")
	check(session.join_steam_lobby(999999, {}) == ERR_UNAVAILABLE, "join_steam_lobby returns ERR_UNAVAILABLE without Steam")
	check(session.host_lan({"role": 0, "look": {}, "pro": false, "name": "Host"}) == OK, "host_lan() opens ENet LAN directly")
	check(session.hosting() and session.reach == "lan" and session.via == "direct" and session.seats.size() == 1
		and session.seats[0].get("name") == "Host", "LAN host populates reach/via/seat name cleanly")
	session.leave()
	check(session.host({"role": 0, "look": {}, "pro": false, "name": "Host"}) == OK, "host() falls back to ENet LAN cleanly without Steam")
	session.leave()
	check(not session.active(), "leave() cleans up cleanly")
	session.free()
	bridge.free()

	# 5. All 14 Trophies have unique, well-formed Steam Achievement IDs.
	var seen_ids := {}
	var all_valid := Trophies.LIST.size() == 14
	for entry: Dictionary in Trophies.LIST:
		var aid := str(entry.get("id", ""))
		if not aid.begins_with("ACH_") or seen_ids.has(aid):
			all_valid = false
		seen_ids[aid] = true
	check(all_valid and seen_ids.size() == 14, "all 14 Trophies have unique ACH_* Steam Achievement IDs")

	lobbies()
	print("STEAM REGRESSION failures=", failed)
	quit(int(failed > 0))


## 6. Hosted lobbies and the list of open games, against a pretend Steam.
func lobbies() -> void:
	var steam := Stand.new()
	var link := SteamBridge.new()
	link.stand_in(steam)
	check(link.active() and link.steam_id() == steam.me and link.persona_name() == "Tester" and link.make_multiplayer_peer() == null,
		"a pretend Steam answers for the real one, and no connection is ever made through it")

	# Hosting.
	var made := []
	link.lobby_ready.connect(func(id: int, room: String) -> void: made.append([id, room]))
	check(link.create_lobby("K7M-4NP", 4) == OK and made.is_empty(), "a lobby is asked for, and Steam answers in its own time")
	link.poll()
	var mine := link.lobby_id
	var data: Dictionary = steam.lobbies[mine].data if steam.lobbies.has(mine) else {}
	check(made == [[mine, "K7M-4NP"]] and link.is_lobby_host and link.lobby_host_id == steam.me, "the lobby is made and this player hosts it")
	check(data.get("whh_game") == SteamBridge.LOBBY_VALUE_GAME and data.get("whh_v") == str(NetSession.VERSION)
		and data.get("whh_code") == "K7M-4NP" and data.get("whh_state") == "lobby" and not data.has("whh_open"),
		"it says which game, version and room code it is, and is in no list until its host opens it")
	link.describe_lobby(true, "Gordie", "Lake Nokomis")
	check(data.get("whh_open") == "1" and data.get("whh_title") == "Gordie" and data.get("whh_pond") == "Lake Nokomis",
		"opening it lists it under its host's name and pond")
	data["whh_title"] = "untouched"
	link.describe_lobby(true, "Gordie", "Lake Nokomis")
	check(data.get("whh_title") == "untouched", "and the listing is only sent to Steam again when it changes")
	link.describe_lobby(false, "Gordie", "Lake Nokomis")
	check(data.get("whh_open") == "0", "closing it takes it out of the list")
	steam.lobbies[mine].joinable = false
	link.set_lobby_playing(true)
	check(data.get("whh_state") == "playing" and steam.lobbies[mine].joinable == true, "a game under way says so and can still be joined")
	link.set_lobby_playing(false)
	check(data.get("whh_state") == "lobby", "and says when it is back in the lobby")
	link.describe_lobby(true, "Gordie", "Lake Nokomis")

	# Looking for a game.
	var open_game := {"whh_game": SteamBridge.LOBBY_VALUE_GAME, "whh_v": str(NetSession.VERSION), "whh_open": "1",
		"whh_state": "lobby", "whh_code": "AAA-111"}
	var waiting := steam.add(2, 1, 4, open_game.merged({"whh_title": "  bob|by\n orr the great defenceman  ", "whh_pond": "mud|lake"}, true))
	var under_way := steam.add(3, 3, 4, open_game.merged({"whh_state": "playing"}, true))
	var full := steam.add(4, 4, 4, open_game.merged({"whh_title": "Full"}, true))
	steam.add(5, 1, 4, open_game.merged({"whh_open": "0", "whh_title": "Closed"}, true))
	var old := steam.add(6, 1, 4, open_game.merged({"whh_v": "0", "whh_title": "Old"}, true))
	steam.add(7, 1, 4, {"whh_open": "1", "whh_title": "Another game on the same Steam app"})
	var lists := []
	link.lobbies_found.connect(func(list: Array, note: String) -> void: lists.append([list, note]))
	check(link.find_open_lobbies() == OK and link.find_open_lobbies() == ERR_BUSY and link.lobby_id == mine,
		"one search at a time, and looking does not leave the lobby this player is in")
	link.poll()
	check(steam.asked == [["whh_game", SteamBridge.LOBBY_VALUE_GAME], ["whh_v", str(NetSession.VERSION)], ["whh_open", "1"]],
		"Steam is asked for this game, this version, opened to anyone")
	var list: Array = lists[0][0] if lists.size() == 1 else []
	var ids := list.map(func(entry: Dictionary) -> int: return entry.id)
	check(lists.size() == 1 and lists[0][1] == "" and ids == [waiting, under_way],
		"the list leaves out this player's own game, full games, closed ones, other versions and other games (%s)" % [ids])
	var first: Dictionary = list[0] if list.size() == 2 else {"title": "|", "pond": "|"}
	var second: Dictionary = list[1] if list.size() == 2 else {}
	check(first.title == "BOB BY ORR THE GRE" and first.pond == "MUD LAKE" and first.get("players") == 1 and first.get("capacity") == 4
		and first.get("playing") == false, "what a stranger's lobby says is cut to size and cleaned before it is shown (%s)" % first.title)
	check(second.get("title") == "A GAME" and second.get("pond") == "" and second.get("players") == 3 and second.get("playing") == true,
		"a game with no name still gets a row, and one being played says so")
	for i in 12:
		steam.add(20 + i, 1, 4, open_game.merged({"whh_title": "Game %d" % i}, true))
	link.find_open_lobbies()
	link.poll()
	check(lists.size() == 2 and (lists[1][0] as Array).size() == SteamBridge.LISTED, "the list stops at eight games")
	steam.silent = true
	link.find_open_lobbies()
	link._process(SteamBridge.LOBBY_TIMEOUT + 1.0)
	check(lists.size() == 3 and (lists[2][0] as Array).is_empty() and "did not answer" in str(lists[2][1]),
		"when Steam does not answer, the search gives up and says so")
	steam.silent = false
	steam._due.clear()
	check(link.find_open_lobbies() == OK, "and another can be made")
	link.poll()

	link.leave_lobby()
	check(not steam.lobbies.has(mine) and link.lobby_id == 0, "leaving closes the host's own lobby")
	link.stand_in(null)
	check(not link.active() and link.find_open_lobbies() == ERR_UNAVAILABLE, "with the pretend Steam put away the bridge is quiet again")

	# Joining one of them, from another computer.
	var guest := SteamBridge.new()
	guest.stand_in(steam)
	var joined := []
	var refused := []
	guest.lobby_joined.connect(func(id: int, host: int, room: String) -> void: joined.append([id, host, room]))
	guest.lobby_failed.connect(func(why: String) -> void: refused.append(why))
	guest.join_lobby(under_way)
	guest.poll()
	check(joined == [[under_way, 3, "AAA-111"]] and refused.is_empty() and guest.lobby_id == under_way and not guest.is_lobby_host
		and steam.lobbies[under_way].members == 4, "a game that is being played can be joined")
	guest.join_lobby(full)
	guest.poll()
	check(refused == ["That game is full"] and steam.lobbies[under_way].members == 3 and guest.lobby_id == 0,
		"a full one cannot, and asking leaves the lobby this player was in")
	guest.join_lobby(old)
	guest.poll()
	check(refused.size() == 2 and "different version" in refused[1] and steam.lobbies[old].members == 1,
		"nor one on another version, which is left again at once")
	guest.join_lobby(999)
	guest.poll()
	check(refused.size() == 3 and "no longer open" in refused[2], "and one that has gone says so")
	# Changing one's mind while Steam is still answering.
	guest.leave_lobby()
	joined.clear()
	guest.join_lobby(waiting)
	guest.leave_lobby()
	guest.join_lobby(under_way)
	guest.poll()
	check(joined == [[under_way, 3, "AAA-111"]] and steam.lobbies[waiting].members == 1 and steam.lobbies[under_way].members == 4,
		"backing out of one game and joining another lands in the second, and takes no place in the first")
	guest.leave_lobby()
	guest.join_lobby(waiting)
	guest.leave_lobby()
	guest.poll()
	check(joined.size() == 1 and steam.lobbies[waiting].members == 1 and guest.lobby_id == 0,
		"and backing out altogether leaves no one sitting unseen in a stranger's lobby")
	guest.stand_in(null)
	guest.free()
	link.free()

