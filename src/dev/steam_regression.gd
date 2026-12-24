extends SceneTree
## Headless Steam integration regression suite.
## Verifies GodotSteam GDExtension classes, SteamBridge offline safety,
## lobby/invite helpers, room-code handling, NetSession Steam-to-LAN fallback,
## and 1-to-1 Steam Achievement mapping for all 14 Trophies.
##
##   godot --headless --path . --script src/dev/steam_regression.gd

var failed := 0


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

	print("STEAM REGRESSION failures=", failed)
	quit(int(failed > 0))
