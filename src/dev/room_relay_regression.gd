extends "res://src/dev/regression.gd"
## End-to-end test of the Cloudflare room protocol (server/dev_relay.mjs):
## - 6-character room codes & RFC 5389 STUN reply parser
## - Host room registration without UPnP / open ports
## - Non-existent room code error message
## - Direct UDP hole punching via room signaling (net.via == "direct")
## - WebSocket relay fallback (net.via == "relay")
## - Mixed 3-player game: Host + Direct ENet Guest + WS-Relayed Guest together
## - Refusing a late relayed guest cleanly ("under way")
## - Automatic punch-timeout -> WebSocket relay fallback on blocked UDP
##
## Run in real time (no --fixed-fps):
##   godot --headless --path . --script src/dev/room_relay_regression.gd -- --no-audio

var role := "host"
var relay := ""
var live_stun := false
var room_code := ""
var out := ""
var report := {}
var _relay_pid := -1


func _initialize() -> void:
	Engine.max_fps = 60
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--rr-role="):
			role = arg.trim_prefix("--rr-role=")
		elif arg.begins_with("--rr-code="):
			room_code = arg.trim_prefix("--rr-code=")
		elif arg.begins_with("--relay="):
			relay = arg.trim_prefix("--relay=")
		elif arg == "--stun":
			live_stun = true
		elif arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
	super._initialize()


func seconds(time: float) -> void:
	var until_ms := Time.get_ticks_msec() + int(time * 1000.0)
	while Time.get_ticks_msec() < until_ms:
		await process_frame


func until(what: Callable, time := 10.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(time * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if what.call():
			return true
		await process_frame
	return what.call()


func file_for(name: String) -> String:
	return OS.get_user_data_dir().path_join("rr_test_%s.json" % name)


func read_report(name: String) -> Dictionary:
	var path := file_for(name)
	var text := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	var data: Variant = JSON.parse_string(text) if text != "" else null
	return data if data is Dictionary else {}


func write_report() -> void:
	var file := FileAccess.open(out, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report))
		file.close()


func start_guest(name: String, code: String, extra: Array = []) -> int:
	var path := file_for(name)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	var args := [
		"--headless", "--path", ProjectSettings.globalize_path("res://"),
		"--script", "src/dev/room_relay_regression.gd",
		"--", "--no-audio", "--stun" if live_stun else "--no-stun",
		"--relay=" + relay,
		"--rr-role=" + name,
		"--rr-code=" + code,
		"--out=" + path,
	]
	args.append_array(extra)
	return OS.create_process(OS.get_executable_path(), args)


func _stop_relay() -> void:
	if _relay_pid > 0:
		OS.kill(_relay_pid)
		_relay_pid = -1


func run() -> void:
	while current_scene == null:
		await process_frame
	game = current_scene
	await seconds(0.3)
	if role == "host":
		await run_host()
		_stop_relay()
		print("ROOM RELAY REGRESSION failures=", failed)
		quit(int(failed > 0))
	else:
		await run_guest()
		write_report()
		await seconds(0.2)
		quit(0)


func unit_checks() -> void:
	# 6-character room codes.
	var r := JoinCode.random_room()
	check(r.length() == 7 and r[3] == "-" and JoinCode.parse_room(r) == r, "random_room generates valid XXX-XXX room code")
	check(JoinCode.parse_room("k7m 4np") == "K7M-4NP" and JoinCode.parse_room("ilou23") == "110-V23",
		"parse_room normalizes case, spacing and lookalike letters")
	check(JoinCode.decode("K7M-4NP", NetSession.PORT) == {"room": "K7M-4NP"},
		"decode recognizes 6-character room codes")
	check(JoinCode.parse_room("192.168.1.2") == "" and JoinCode.parse_room("7KQ2-M9XA") == "",
		"parse_room leaves IP addresses and 8-character codes alone")

	# RFC 5389 STUN XOR-MAPPED-ADDRESS decoding (203.0.113.7:24642).
	var pkt := PackedByteArray()
	pkt.resize(32)
	pkt[0] = 0x01; pkt[1] = 0x01; pkt[2] = 0x00; pkt[3] = 0x0C
	pkt[4] = 0x21; pkt[5] = 0x12; pkt[6] = 0xA4; pkt[7] = 0x42
	for i in 12:
		pkt[8 + i] = i + 1
	# Attr 0x0020 (XOR-MAPPED-ADDRESS), len 8, family IPv4 (0x01)
	pkt[20] = 0x00; pkt[21] = 0x20; pkt[22] = 0x00; pkt[23] = 0x08
	pkt[24] = 0x00; pkt[25] = 0x01
	var xport := 24642 ^ 0x2112
	pkt[26] = (xport >> 8) & 0xFF; pkt[27] = xport & 0xFF
	pkt[28] = 203 ^ 0x21; pkt[29] = 0 ^ 0x12; pkt[30] = 113 ^ 0xA4; pkt[31] = 7 ^ 0x42
	var parsed := StunProbe._parse_reply(pkt)
	check(parsed.get("ip") == "203.0.113.7" and parsed.get("port") == 24642,
		"StunProbe decodes RFC 5389 XOR-MAPPED-ADDRESS")
	pkt[4] = 0x00
	check(StunProbe._parse_reply(pkt).is_empty(), "StunProbe rejects invalid magic cookie")

	# Endpoint security validation: reject privileged ports (<1024), multicast, 0.x, and loopback (when public).
	check(NetSession._split_ep("203.0.113.7:24642", false) == ["203.0.113.7", 24642],
		"_split_ep accepts valid high-port IPv4 endpoint")
	check(NetSession._split_ep("203.0.113.7:53", false).is_empty()
		and NetSession._split_ep("224.0.0.1:24642", false).is_empty()
		and NetSession._split_ep("0.0.0.0:24642", false).is_empty()
		and NetSession._split_ep("127.0.0.1:24642", false).is_empty(),
		"_split_ep rejects privileged ports, multicast, 0.0.0.0 and loopback on public relays")
	check(NetSession._split_ep("127.0.0.1:24642", true) == ["127.0.0.1", 24642],
		"_split_ep allows loopback only when explicitly testing locally")


func run_host() -> void:
	unit_checks()

	# Start local zero-dependency test relay unless a live --relay= URL was given.
	if relay == "":
		var relay_port := 18787 + (Time.get_ticks_msec() % 500)
		var script_path := ProjectSettings.globalize_path("res://server/dev_relay.mjs")
		_relay_pid = OS.create_process("node", [script_path, str(relay_port)])
		check(_relay_pid > 0, "local dev_relay server starts cleanly")
		if _relay_pid <= 0:
			return
		relay = "ws://127.0.0.1:%d" % relay_port
		await seconds(0.45)
	else:
		check(relay.begins_with("ws://") or relay.begins_with("wss://"), "using live relay " + relay)

	var net: NetSession = game.net
	net.relay_url = relay
	net.stun_allowed = live_stun

	# 1. Host opens a room and gets a 6-character room code.
	game._net_host()
	check(await until(func() -> bool: return net.reach == "open" and JoinCode.parse_room(net.code) == net.code, 6.0),
		"host registers a 6-character online room code with no UPnP")
	room_code = net.code
	check(game.menu.page == Clubhouse.Page.NET_LOBBY and net.seats.size() == 1, "host opens online lobby")

	# 2. Missing room code fails with a clear message.
	start_guest("missing", "ZZZ-999")
	check(await until(func() -> bool: return not read_report("missing").is_empty(), 8.0)
		and "No game found" in str(read_report("missing").get("note", "")),
		"joining a non-existent room code reports 'No game found'")

	# 3. Mixed room: Guest A punches directly over ENet, Guest B joins over WS Relay!
	start_guest("direct", room_code)
	start_guest("relayed", room_code, ["--force-relay"])
	check(await until(func() -> bool: return net.seats.size() == 3, 15.0),
		"both a direct guest and a WebSocket-relayed guest join the same room")
	var has_direct := false
	var has_relay := false
	for entry: Dictionary in net.seats:
		if entry.slot > 0 and int(entry.peer) > 1:
			has_direct = true
		elif entry.slot > 0 and int(entry.peer) < 0:
			has_relay = true
	check(has_direct and has_relay, "host tracks direct ENet peer (>1) and relayed WS peer (<0) together")
	await seconds(0.35)

	# 4. Drop the puck for a 3-player mixed match!
	game.match_seconds = 60.0
	game._choose(game.menu.rows.find("DROP THE PUCK"))
	check(game.mode == game.Mode.GAME and net.in_game and game.roster.players.size() == 3,
		"mixed direct + relayed match starts with 3 players")
	check(await until(func() -> bool: return game.phase == game.Phase.PLAY, 6.0), "mixed match reaches live play")

	# Verify BOTH remote skaters move on the host from their remote inputs.
	var starts := {}
	for p: LocalPlayer in game.roster.players:
		if p.slot > 0 and p.skater != null:
			starts[p.slot] = p.skater.global_position
	var both_moved := func() -> bool:
		var count := 0
		for p: LocalPlayer in game.roster.players:
			if p.slot > 0 and p.skater != null and starts.has(p.slot):
				if absf(p.skater.global_position.x - (starts[p.slot] as Vector3).x) > 2.5:
					count += 1
		return count == 2
	check(await until(both_moved, 6.0), "both direct and relayed guests move their skaters on the host")

	# 5. Late relayed guest is refused cleanly mid-game.
	start_guest("late_relay", room_code, ["--force-relay"])
	var got_late := await until(func() -> bool: return not read_report("late_relay").is_empty(), 10.0)
	var late_rep := read_report("late_relay")
	print("late_relay: ", late_rep)
	check(got_late and "under way" in str(late_rep.get("note", "")),
		"late relayed guest receives 'under way' refusal before disconnect")

	# 6. Score a goal so both guests receive goal events + snapshots, then pause & resume.
	game.puck.place(Vector3(4.0, 0.0, 0.0))
	await seconds(0.25)
	game._on_goal(game.home.target_goal)
	check(game.home.score == 1, "host scores a goal in mixed match")
	await seconds(0.6)
	await tap(KEY_ESCAPE)
	check(paused, "host pauses mixed match")
	await seconds(0.6)
	await tap(KEY_ESCAPE)
	check(not paused, "host resumes mixed match")

	# 7. Relayed guest leaves mid-game; direct guest keeps playing smoothly.
	check(await until(func() -> bool: return net.seats.size() == 2, 12.0),
		"relayed guest disconnects cleanly while direct guest stays")
	check(await until(func() -> bool: return not read_report("relayed").is_empty(), 8.0),
		"relayed guest reports back")
	var rel := read_report("relayed")
	print("relayed: ", rel)
	check(rel.get("via") == "relay" and rel.get("lobby") == true and rel.get("score") == 1.0
		and float(rel.get("moved", 0.0)) > 2.5 and float(rel.get("snaps", 0.0)) > 40.0
		and rel.get("jumps") == 0.0 and rel.get("paused") == true,
		"relayed guest: full gameplay via WS relay (snaps=%s, moved=%s, via=%s)" % [rel.get("snaps"), rel.get("moved"), rel.get("via")])

	# 8. Host leaves -> direct guest gets host-left notice.
	game._net_leave()
	check(await until(func() -> bool: return not read_report("direct").is_empty(), 10.0),
		"direct guest reports back")
	var dir := read_report("direct")
	print("direct: ", dir)
	check(dir.get("via") == "direct" and dir.get("lobby") == true and dir.get("score") == 1.0
		and float(dir.get("moved", 0.0)) > 2.5 and float(dir.get("snaps", 0.0)) > 40.0
		and dir.get("jumps") == 0.0 and "host left" in str(dir.get("note", "")),
		"direct guest: punched over ENet via room code (snaps=%s, moved=%s, via=%s)" % [dir.get("snaps"), dir.get("moved"), dir.get("via")])

	# 9. Automatic punch-timeout -> relay fallback when direct UDP is blocked!
	await seconds(0.3)
	game._net_host()
	check(await until(func() -> bool: return net.reach == "open" and JoinCode.parse_room(net.code) == net.code, 6.0),
		"host opens second room for fallback test")
	# Wait briefly for host STUN to finish, then announce an unlistening high port (29999)
	# on the host's own IP (so Worker's CF-Connecting-IP & >=1024 port checks still pass!),
	# forcing the guest's UDP punch to time out after ~2.4s and fall back to WebSocket relay.
	await until(func() -> bool: return net._stun == null, 2.0)
	var dead_pub := ""
	if net._stun_pub_ep != "":
		dead_pub = "%s:29999" % net._stun_pub_ep.substr(0, net._stun_pub_ep.rfind(":"))
	var dead_lan := "%s:29999" % net.address
	if net._room != null:
		net._room.send_endpoints(dead_pub, dead_lan, true)
	await seconds(0.2)
	start_guest("fallback", net.code)
	check(await until(func() -> bool: return net.seats.size() == 2, 12.0),
		"guest with blocked UDP automatically falls back to WebSocket relay and joins lobby")
	check(await until(func() -> bool: return not read_report("fallback").is_empty(), 8.0),
		"fallback guest reports back")
	var fb := read_report("fallback")
	print("fallback: ", fb)
	check(fb.get("lobby") == true and fb.get("via") == "relay" and float(fb.get("elapsed_ms", 0.0)) >= 2000.0,
		"fallback guest punched first then switched to WS relay (%s ms)" % fb.get("elapsed_ms"))

	game._net_leave()
	await seconds(0.2)
	for name: String in ["missing", "direct", "relayed", "late_relay", "fallback"]:
		if FileAccess.file_exists(file_for(name)):
			DirAccess.remove_absolute(file_for(name))


func run_guest() -> void:
	var net: NetSession = game.net
	var began := Time.get_ticks_msec()
	game._join_text = room_code
	game._net_connect()

	if role in ["missing", "late_relay"]:
		await until(func() -> bool: return game._online_view != "wait", 10.0)
		report["note"] = game._online_note
		return

	if role == "fallback":
		report["lobby"] = await until(func() -> bool: return game.menu.page == Clubhouse.Page.NET_LOBBY, 10.0)
		report["via"] = net.via
		report["elapsed_ms"] = Time.get_ticks_msec() - began
		await seconds(0.3)
		game._net_leave()
		return

	report["lobby"] = await until(func() -> bool: return game.menu.page == Clubhouse.Page.NET_LOBBY or net.in_game, 12.0)
	report["via"] = net.via
	if not report["lobby"]:
		report["note"] = game._online_note
		return

	await until(func() -> bool: return net.in_game, 25.0)
	await until(func() -> bool: return game.phase == game.Phase.PLAY and game.human != null, 10.0)
	var me: Skater = game.human
	if me == null:
		return

	var from := me.global_position
	var ahead := "move_left" if me.team == game.away else "move_right"
	Input.action_press(ahead)
	Input.action_press("hustle")
	await seconds(2.2)
	Input.action_release(ahead)
	Input.action_release("hustle")
	report["moved"] = absf(me.global_position.x - from.x) if is_instance_valid(me) else 0.0

	var saw_pause := false
	var saw_score := 0
	var left_at := Time.get_ticks_msec() + (3800 if role == "relayed" else 15000)
	while Time.get_ticks_msec() < left_at and net.active():
		await process_frame
		if game.home.score > saw_score:
			saw_score = game.home.score
		if game.hud._banner.text == "PAUSED" or net.held:
			saw_pause = true
		if role == "relayed" and saw_score >= 1 and saw_pause and not net.held:
			await seconds(0.25)
			break
	report["score"] = saw_score
	report["paused"] = saw_pause
	report["snaps"] = net.stats.snaps
	report["jumps"] = net.stats.jumps
	if role == "relayed":
		game._net_leave()
		await seconds(0.2)
		return
	await until(func() -> bool: return not net.active(), 10.0)
	report["note"] = game._online_note
