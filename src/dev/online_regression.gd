extends "res://src/dev/regression.gd"
## Online play, tested with real connections on one machine: this process
## hosts, and starts more copies of itself that join over the loopback
## address and report back what they saw.
##
## Run in real time (no --fixed-fps): the copies have to keep the same clock.
##   godot --headless --path . --script src/dev/online_regression.gd

var role := "host"
var port := NetSession.PORT
var out := ""
var report := {}


func _initialize() -> void:
	Engine.max_fps = 60
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--online-role="):
			role = arg.trim_prefix("--online-role=")
		elif arg.begins_with("--port="):
			port = int(arg.trim_prefix("--port="))
		elif arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
	super._initialize()


func seconds(time: float) -> void:
	var until := Time.get_ticks_msec() + int(time * 1000.0)
	while Time.get_ticks_msec() < until:
		await process_frame


## Wait for something to become true. False if it didn't in time.
func until(what: Callable, time := 10.0) -> bool:
	var deadline := Time.get_ticks_msec() + int(time * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if what.call():
			return true
		await process_frame
	return what.call()


func file_for(name: String) -> String:
	return OS.get_user_data_dir().path_join("online_test_%s.json" % name)


func start_copy(name: String, extra: Array = []) -> int:
	var path := file_for(name)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--script", "src/dev/online_regression.gd",
		"--", "--online-role=" + name, "--port=%d" % port, "--out=" + path]
	args.append_array(extra)
	return OS.create_process(OS.get_executable_path(), args)


func read_report(name: String) -> Dictionary:
	var path := file_for(name)
	var text := FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""
	var data: Variant = JSON.parse_string(text) if text != "" else null
	return data if data is Dictionary else {}


## A file one copy leaves for another to find: "go on with the next part".
func signal_copy(name: String) -> void:
	var file := FileAccess.open(file_for(name), FileAccess.WRITE)
	if file != null:
		file.store_string("{}")
		file.close()


func write_report() -> void:
	var file := FileAccess.open(out, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(report))
		file.close()


func run() -> void:
	while current_scene == null:
		await process_frame
	game = current_scene
	await seconds(0.4)
	if role == "host":
		await host()
	else:
		await guest()
		write_report()
		await seconds(0.2)
		quit(0)


# ------------------------------------------------------------------------ pieces --

func pieces() -> void:
	var code := JoinCode.encode("203.0.113.7", NetSession.PORT + 3, NetSession.PORT)
	var back := JoinCode.decode(code.to_lower().replace("-", " "), NetSession.PORT)
	check(code.length() == 9 and back.get("address") == "203.0.113.7" and back.get("port") == NetSession.PORT + 3, "a join code leads back to its address and port")
	var slips := 0
	for i in 8:
		var at := i if i < 4 else i + 1
		var wrong := code.substr(0, at) + ("7" if code[at] != "7" else "8") + code.substr(at + 1)
		slips += int(JoinCode.decode(wrong, NetSession.PORT).is_empty())
	check(slips >= 6, "a mistyped code is nearly always caught (%d of 8)" % slips)
	check(JoinCode.decode("192.168.1.20", NetSession.PORT) == {"address": "192.168.1.20", "port": NetSession.PORT}
		and JoinCode.decode("pond.example.net:24650", NetSession.PORT).get("port") == 24650
		and JoinCode.decode("not a code", NetSession.PORT).is_empty() and JoinCode.decode("", NetSession.PORT).is_empty(), "typed addresses work, nonsense doesn't")
	check(JoinCode.private("192.168.1.2") and JoinCode.private("10.0.0.9") and JoinCode.private("100.72.1.1")
		and not JoinCode.private("203.0.113.7"), "home and carrier addresses are told from public ones")
	check(JoinCode.encode("fe80::1", NetSession.PORT, NetSession.PORT) == "" and JoinCode.encode("1.2.3.4", 80, NetSession.PORT) == "", "what can't go in a code gives none")

	var pad := NetPad.new()
	pad.receive(1, NetPad.bit("shoot"), Vector2.RIGHT, Vector2.ZERO)
	pad.receive(1, 0, Vector2.ZERO, Vector2.ZERO)
	pad.receive(2, NetPad.bit("shoot") | NetPad.bit("hustle"), Vector2.RIGHT, Vector2.ZERO)
	pad.advance()
	var first := pad.hit("shoot") and pad.held("shoot") and not pad.held("hustle") and pad.ack == 1
	pad.advance()
	var second := not pad.hit("shoot") and pad.held("shoot") and pad.hit("hustle") and pad.ack == 2
	pad.advance()
	check(first and second and pad.held("hustle") and pad.ack == 2 and pad.move == Vector2.RIGHT, "controls play back a tick at a time, and hold when a packet is late")
	pad.receive(3, 0, Vector2.ZERO, Vector2.ZERO)
	pad.advance()
	var held_back := pad.held("shoot") and pad.cushion == 2
	pad.advance()
	check(held_back and pad.released("shoot") and not pad.held("hustle"), "after a late packet the next is held a tick, then a button let go is let go")
	for i in 70:
		pad.advance()
	pad.receive(9, NetPad.bit("pass"), Vector2.UP, Vector2.ZERO)
	for i in 70:
		pad.advance()
	check(not pad.held("pass") and pad.move == Vector2.ZERO, "a dead connection lets go of everything")

	var s: Skater = Skater.all[0]
	var buffer := StreamPeerBuffer.new()
	NetState.write_skater(buffer, s)
	var size := buffer.get_size()
	buffer.seek(0)
	var st := NetState.read_skater(buffer)
	check(size == 45 and st.pos.distance_to(Vector3(s.global_position.x, 0.0, s.global_position.z)) < 0.002
		and absf(angle_difference(st.yaw, s.yaw)) < 0.001 and st.vel.distance_to(Vector3(s.velocity.x, 0.0, s.velocity.z)) < 0.01
		and st.move == int(s.skills.move), "a skater crosses the wire in 45 bytes to the millimetre")
	check(NetState.num("7", 3) == 3 and NetState.num(7.9, 3) == 7 and NetState.num(INF, 2.0) == 2.0 and NetState.num([], 1) == 1, "numbers off the wire are checked")

	# Who lines up where, when people come and go during a game.
	var seats := LocalRoster.new()
	seats.online = true
	var one := LocalPlayer.new(0, LocalPlayer.REMOTE, false)
	var two := LocalPlayer.new(1, LocalPlayer.REMOTE, false)
	var three := LocalPlayer.new(2, LocalPlayer.REMOTE, true)
	for player: LocalPlayer in [one, two, three]:
		seats.players.append(player)
	seats.line_up(game.home, game.away)
	check(one.seat == 0 and two.seat == 1 and three.seat == 0 and two.skater == game.home.skaters[1]
		and three.skater == game.away.skaters[0], "the first face-off hands the skaters out in order")
	two.control(null)
	seats.players.erase(two)
	var newcomer := LocalPlayer.new(1, LocalPlayer.REMOTE, false)
	newcomer.seat = seats.free_place(false, 4, [1])
	seats.players.insert(1, newcomer)
	seats.line_up(game.home, game.away)
	check(newcomer.seat == 2 and newcomer.skater == game.home.skaters[2] and one.skater == game.home.skaters[0]
		and not game.home.skaters[1].is_human, "somebody new takes a skater nobody has, and not the one kept for the player who left")
	check(seats.free_place(false, 2, [1]) == 1 and seats.free_place(false, 1) == -1 and seats.place_taken(false, 2) and not seats.place_taken(true, 2),
		"a kept skater is given out only when it is the last one")
	two.seat = 1
	seats.players.append(two)
	seats.line_up(game.home, game.away)
	check(two.skater == game.home.skaters[1] and newcomer.skater == game.home.skaters[2] and one.skater == game.home.skaters[0],
		"and somebody who comes back lines up where they did, without moving anybody along")
	seats.release_skaters()

	# The host's side of letting people into a game that is under way.
	var session := NetSession.new()
	session.role = NetSession.Role.HOST
	session.seats = [session._seat(0, 1, false, {}), session._seat(1, 7, true, {"role": 2})]
	session._tickets = {1: 4242}
	session.in_game = true
	var let_in := []
	session.player_joined.connect(func(slot: int, place: int) -> void: let_in.append([slot, place]))
	session._on_peer_disconnected(7)
	session.keep_place(1, 3)
	check(session.seats.size() == 1 and session.places_kept(true) == [3] and session.places_kept(false).is_empty(),
		"a host keeps the place of somebody who drops out of the game")
	session._welcome(8, {"v": NetSession.VERSION, "who": 9})
	session._welcome(9, {"v": NetSession.VERSION, "who": 4242})
	check(let_in == [[1, -1], [2, 3]] and session.seat(1).away and session.seat(2).away and session.seat(2).role == 2
		and session.places_kept(true).is_empty(), "lets a newcomer in, and gives the one who left their side, role and skater back")
	session._on_peer_disconnected(9)
	session.keep_place(2, 3)
	session._welcome(10, {"v": NetSession.VERSION, "who": 4242})
	check(let_in.back() == [2, 3] and session.seat(2).peer == 10, "and their own seat too when nobody has taken it")
	session._welcome(11, {"v": NetSession.VERSION + 1, "who": 5})
	check(session.seats.size() == 3, "a different version is still turned away")
	session._welcome(12, {"v": NetSession.VERSION})
	session._welcome(13, {"v": NetSession.VERSION})
	check(session.seats.size() == NetSession.SEATS and let_in.size() == 4, "and so is anybody once the four seats are taken")
	session.prepare()
	session._on_peer_disconnected(12)
	session.in_game = false
	session._welcome(14, {"v": NetSession.VERSION})
	check(let_in.size() == 4 and session.seats.size() == NetSession.SEATS, "in the lobby people simply take a seat")
	session.free()


# -------------------------------------------------------------------------- host --

func host() -> void:
	pieces()
	var net: NetSession = game.net
	var before: Dictionary = game.locker.records.duplicate()

	# Through the menus to a LAN lobby.
	await tap(KEY_ENTER)
	for i in 4:
		await tap(KEY_DOWN)
	check(str(game.menu.rows[game.menu.index]) == "LAN PLAY", "lan play is on the play hub")
	await tap(KEY_ENTER)
	check(game.menu.page == Clubhouse.Page.ONLINE and game.menu.rows[0] == "HOST LAN GAME", "the lan play page")
	await snap("online_hub")
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	check(game.menu.naming(), "the join page takes a typed code")
	for letter in "12ab":
		game.menu.typed.emit(letter)
	await process_frame
	check(game._join_text == "12AB" and str(game.menu.rows[0]) == "CODE|12AB", "typing fills in the code")
	await snap("online_join")
	await tap(KEY_ENTER)
	check(game.menu.page == Clubhouse.Page.ONLINE and "isn't a code" in game.menu.subtitle and not net.active(), "a bad code is turned down before connecting")
	await tap(KEY_ESCAPE)
	check(game._online_view == "hub", "back to the online page")
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	port = net.port
	check(net.hosting() and game.menu.page == Clubhouse.Page.NET_LOBBY and net.seats.size() == 1, "hosting opens a lobby")
	var where := JoinCode.decode(net.code, NetSession.PORT)
	check(where.get("port") == net.port and where.get("address") == net.address and net.reach == "lan", "the lobby's code is for this machine")
	check("DROP THE PUCK" in game.menu.rows and str(game.menu.rows[0]).begins_with("SIDE|"), "the host's lobby rows")

	# Two friends join.
	start_copy("friend")
	start_copy("quitter")
	check(await until(func() -> bool: return net.seats.size() == 3, 25.0), "two other machines join the lobby")
	# The friend swaps sides and plays sniper; the other guest touches nothing.
	var put := {1: net.seat(1).away, 2: net.seat(2).away}
	check(put[1] != put[2], "guests are shared out between the sides")
	var sniper := func() -> bool: return net.seat(1).role == SkateSkills.Role.SNIPER or net.seat(2).role == SkateSkills.Role.SNIPER
	check(await until(sniper, 8.0), "a player picks their role from their own machine")
	var over: Dictionary = net.seat(1) if net.seat(1).role == SkateSkills.Role.SNIPER else net.seat(2)
	check(over.away != put[over.slot] and net.seat(3 - over.slot).away == put[3 - over.slot], "and changes sides")
	await snap("online_lobby")
	for flag: String in ["comeback", "late_go"]:
		if FileAccess.file_exists(file_for(flag)):
			DirAccess.remove_absolute(file_for(flag))

	# Arcade rules, so the effects are tested too.
	while game._rules != 1:
		game._net_adjust("RULES", 1)
	game.match_seconds = 90.0
	game._choose(game.menu.rows.find("DROP THE PUCK"))
	var roster: LocalRoster = game.roster
	check(game.mode == game.Mode.GAME and roster.online and roster.players.size() == 3 and net.in_game, "the puck drops for three")
	var far: LocalPlayer = roster.in_slot(over.slot)
	var gone: LocalPlayer = roster.in_slot(3 - over.slot)
	check(far.device == LocalPlayer.REMOTE and far.pad != null and far.skater != null
		and far.skater.team == (game.away if over.away else game.home)
		and far.skater.skills.role == SkateSkills.Role.SNIPER, "a remote player is on the side and role they picked")
	check(roster.me().device == LocalPlayer.SOLO and game.human.team == game.home and game.camera.subject == game.human, "the host plays their own skater")
	check(not game._counts(), "online games don't count towards trophies")
	check(await until(func() -> bool: return game.phase == game.Phase.PLAY, 6.0), "face-off")

	# The friend skates up the ice as soon as the puck drops.
	var from: Vector3 = far.skater.global_position
	check(await until(func() -> bool: return far.skater != null and absf(far.skater.global_position.x - from.x) > 3.0, 5.0), "a friend's controls move their skater on the host")
	check(far.pad.ack > 100 and far.pad.queue.size() <= 6, "controls arrive a tick at a time (%d played, %d waiting)" % [far.pad.ack, far.pad.queue.size()])

	# The quitter goes home.
	var quit := {"slot": gone.slot, "away": gone.away, "place": gone.seat, "role": int(gone.role)}
	check(await until(func() -> bool: return net.seats.size() == 2, 12.0), "somebody leaves in the middle of the game")
	check(roster.players.size() == 2 and gone not in roster.players and gone.skater == null
		and game.human != null and roster.me().slot == 0, "the computer takes their skater and the game goes on")
	check(quit.place >= 0 and net.places_kept(quit.away) == [quit.place], "and the host keeps it for them in case they come back")

	# Somebody new turns up with the game under way, and is let in.
	start_copy("late")
	check(await until(func() -> bool: return net.seats.size() == 3 and roster.players.size() == 3, 25.0), "somebody joins a game that is under way")
	var fresh: LocalPlayer = roster.in_slot(quit.slot)
	var fresh_team: Team = game.away if fresh != null and fresh.away else game.home
	check(fresh != null and fresh.device == LocalPlayer.REMOTE and fresh.pad != null and fresh.skater != null
		and fresh.skater.team == fresh_team and roster.me().slot == 0 and game.human != null,
		"they take over one of the computer's skaters, in the first empty seat")
	check(fresh != null and fresh.seat >= 0 and (fresh.away != quit.away or fresh.seat != quit.place)
		and fresh_team.skaters[fresh.seat].number == 77 and fresh_team.skaters[fresh.seat].look.number == 77,
		"which is not the one being kept, and wears what they brought from their own locker room")
	check(await until(func() -> bool: return not read_report("late").is_empty(), 25.0), "the newcomer reports back")
	var came := read_report("late")
	print("late: ", came)
	check(came.get("joined") == true and came.get("skaters") == 8.0 and came.get("players") == 3.0 and came.get("dressed") == true,
		"newcomer: was sent the game as it stood, with everybody in it")
	check(float(came.get("moved", 0.0)) > 2.0 and float(came.get("snaps", 0.0)) > 60.0 and came.get("away") == (fresh != null and fresh.away),
		"newcomer: skated their own skater at once (%s m)" % came.get("moved"))

	# The one who left comes back, and gets their side, role and skater again.
	signal_copy("comeback")
	check(await until(func() -> bool: return net.seats.size() == 4 and roster.players.size() == 4, 25.0), "the player who left comes back to the same game")
	var returned: LocalPlayer = roster.in_slot(3)
	check(returned != null and returned.away == quit.away and returned.seat == quit.place and int(returned.role) == quit.role
		and returned.skater != null and returned.skater.team == (game.away if quit.away else game.home)
		and net.places_kept(quit.away).is_empty(), "and is given their side, their role and their own skater back")
	check(await until(func() -> bool: return not read_report("quitter").is_empty(), 25.0), "and reports back")
	var again := read_report("quitter")
	print("quitter: ", again)
	check(again.get("back") == true and again.get("same_side") == true and again.get("same_role") == true
		and again.get("team_right") == true and again.get("players") == 4.0, "returning player: is back in the game on their own team")
	signal_copy("late_go")
	check(await until(func() -> bool: return net.seats.size() == 2 and roster.players.size() == 2, 20.0), "both go home again and the game carries on")
	# Put back the time that took, so the clock calls below come when they should.
	game.clock = 86.0

	# A goal, its replay, and a friend skipping it.
	await until(func() -> bool: return game.phase == game.Phase.PLAY, 5.0)
	# The computer's skaters have been playing all this while and may have
	# scored. Start level, so the goal below is the one that decides the game:
	# a tie at full time would go to overtime and never reach the result.
	game.home.score = 0
	game.away.score = 0
	game.puck.place(Vector3(4.0, 0.0, 0.0))
	await seconds(0.3)
	game._on_goal(game.home.target_goal)
	check(game.home.score == 1 and game.phase == game.Phase.GOAL, "a goal")
	check(await until(func() -> bool: return game.phase == game.Phase.REPLAY, 4.0), "the replay runs on the host")
	var began := Time.get_ticks_msec()
	check(await until(func() -> bool: return game.phase == game.Phase.DROP, 3.0) and Time.get_ticks_msec() - began < 2600, "a friend skips the replay for everybody")

	# The host pauses for everybody.
	await until(func() -> bool: return game.phase == game.Phase.PLAY, 5.0)
	await tap(KEY_ESCAPE)
	check(paused and "BACK TO LOBBY" in game.menu.rows and "RESTART GAME" not in game.menu.rows, "the host's pause menu")
	await seconds(1.0)
	await tap(KEY_ESCAPE)
	check(not paused and not game.menu.visible, "and resumes")

	# Full time, by way of the last minute so the booth's clock call is heard.
	await seconds(0.5)
	game.clock = 59.5
	await seconds(0.8)
	check(game._called_one_min and not game._called_halfway, "the booth calls the last minute of a 90-second game")
	game.clock = 0.2
	check(await until(func() -> bool: return game.menu.page == Clubhouse.Page.RESULTS, 4.0)
		and game.menu.rows == ["REMATCH", "BACK TO LOBBY"] and not net.in_game, "full time: rematch or lobby")
	check(game.locker.records == before, "and the records are left alone")
	await snap("online_results")
	await seconds(0.6)
	await tap(KEY_ENTER)
	check(game.mode == game.Mode.GAME and net.in_game and roster.players.size() == 2 and game.home.score == 0, "rematch")
	await until(func() -> bool: return game.phase == game.Phase.PLAY, 6.0)
	await seconds(1.0)
	await tap(KEY_ESCAPE)
	game._choose(game.menu.rows.find("BACK TO LOBBY"))
	check(not paused and game.menu.page == Clubhouse.Page.NET_LOBBY and game.mode == game.Mode.ATTRACT and net.hosting() and not net.in_game, "back to the lobby from the pause menu")
	await seconds(1.2)
	check(net.seats.size() == 2, "with the friend still in it")
	await tap(KEY_ESCAPE)
	check(not net.active() and game.menu.page == Clubhouse.Page.ONLINE, "the host leaves")

	check(await until(func() -> bool: return not read_report("friend").is_empty(), 15.0), "the friend reports back")
	var seen := read_report("friend")
	print("friend: ", seen)
	check(seen.get("lobby") == true and seen.get("seats") == 3.0, "friend: saw the lobby with three in it")
	check(seen.get("home") == "LOONS" and seen.get("skaters") == 8.0 and seen.get("arcade") == true, "friend: built the host's game")
	check(seen.get("mine") == true and seen.get("away") == over.away and seen.get("role") == 1.0, "friend: was given their own skater")
	check(seen.get("up") == true, "friend sees the ice from behind their own team")
	check(float(seen.get("moved", 0.0)) > 3.0 and float(seen.get("lag_ms", 999.0)) < 70.0, "friend: their skater moved at once (%s ms)" % seen.get("lag_ms"))
	check(float(seen.get("snaps", 0.0)) > 300.0 and float(seen.get("events", 0.0)) > 5.0, "friend: snapshots and events kept coming")
	check(float(seen.get("worst_step", 9.0)) < 0.5 and seen.get("jumps") == 0.0, "friend: nobody jumped about (worst step %s m)" % seen.get("worst_step"))
	check(seen.get("score") == 1.0 and seen.get("banner") == true and seen.get("replay") == true, "friend: saw the goal, the banner and the replay")
	check(seen.get("one_min") == true and seen.get("halfway") == false, "friend: heard the last-minute call from their own booth, and no halfway call")
	check(seen.get("bursts") == true and seen.get("heat") == true, "friend: saw the fireworks and the heat meters")
	check(seen.get("paused") == true, "friend: was told the host paused")
	check(seen.get("held_done") == true and float(seen.get("held_moved", 9.0)) < 0.02, "friend: and could not skate off while it was (%s m)" % seen.get("held_moved"))
	check(seen.get("results") == "LOONS WIN" and seen.get("final") == 1.0 and seen.get("rows") == "LEAVE GAME", "friend: got the result")
	check(seen.get("starts") == 2.0 and seen.get("lobby_again") == true, "friend: played the rematch and went back to the lobby")
	check(seen.get("most") == 4.0 and seen.get("dressed") == true, "friend: saw the others come and go, and the newcomer in their own sweater")
	check("host left" in str(seen.get("note")), "friend: was told the host left")

	# A bad connection: 70 ms each way, 25 ms of wobble, one packet in twenty lost.
	check(str(game.menu.rows[game.menu.index]) == "HOST LAN GAME", "host again")
	await tap(KEY_ENTER)
	port = net.port
	start_copy("laggy", ["--net-lag=70", "--net-jitter=25", "--net-loss=0.05"])
	check(await until(func() -> bool: return net.seats.size() == 2, 25.0), "a friend on a bad connection joins")
	game._choose(game.menu.rows.find("DROP THE PUCK"))
	check(await until(func() -> bool: return not read_report("laggy").is_empty(), 30.0), "and reports back")
	var rough := read_report("laggy")
	print("laggy: ", rough)
	check(float(rough.get("ping", 0.0)) > 120.0, "the connection really was slow (%s ms round trip)" % rough.get("ping"))
	check(float(rough.get("lag_ms", 999.0)) < 70.0 and float(rough.get("moved", 0.0)) > 3.0, "their own skater still moved at once (%s ms)" % rough.get("lag_ms"))
	check(rough.get("jumps") == 0.0 and float(rough.get("worst_step", 9.0)) < 0.5, "and nothing jumped (worst step %s m, %s corrections)" % [rough.get("worst_step"), rough.get("corrections")])
	check(float(rough.get("miss", 9.0)) < 0.05 and float(rough.get("worst_guess", 9.0)) < 0.6, "and its guesses stayed close to the host (%s m at the end, %s m at worst)" % [rough.get("miss"), rough.get("worst_guess")])
	game._net_leave()
	await seconds(0.3)
	# Leave nothing of the test behind in the game's save folder.
	for name: String in ["friend", "quitter", "late", "laggy", "comeback", "late_go"]:
		if FileAccess.file_exists(file_for(name)):
			DirAccess.remove_absolute(file_for(name))
	print("ONLINE failures=", failed)
	quit(int(failed > 0))


# ------------------------------------------------------------------------- guest --

## A copy of the game that joins the host and writes down what it sees.
func guest() -> void:
	var net: NetSession = game.net
	var began := Time.get_ticks_msec()
	# A sweater number to be known by on the other machines.
	if role == "late":
		game.locker.look(0).number = 77
	game._join_text = "127.0.0.1:%d" % port
	game._net_connect()
	if role == "late":
		await late()
		return
	report["lobby"] = await until(func() -> bool: return game.menu.page == Clubhouse.Page.NET_LOBBY, 12.0)
	if role == "quitter":
		await until(func() -> bool: return net.in_game and game.phase == game.Phase.PLAY, 40.0)
		var was := net.seat(net.my_slot).duplicate()
		await seconds(3.0)
		game._net_leave()
		# Called back by the host: in again, with the game still going.
		await until(func() -> bool: return FileAccess.file_exists(file_for("comeback")), 90.0)
		game._join_text = "127.0.0.1:%d" % port
		game._net_connect()
		report["back"] = await until(func() -> bool: return net.in_game and game.human != null, 15.0)
		var now := net.seat(net.my_slot)
		report["slot"] = net.my_slot
		report["same_side"] = now.get("away") == was.get("away")
		report["same_role"] = now.get("role") == was.get("role")
		report["team_right"] = game.human != null and (game.human.team == game.away) == (was.get("away") == true)
		report["players"] = game.roster.players.size()
		write_report()
		await seconds(1.5)
		game._net_leave()
		return
	await until(func() -> bool: return net.seats.size() == (2 if role == "laggy" else 3), 15.0)
	report["seats"] = net.seats.size()
	if role == "friend":
		# Swap sides, and play sniper.
		await seconds(0.4)
		var was: bool = net.seat(net.my_slot).away
		game._net_adjust("SIDE", 1)
		await until(func() -> bool: return net.seat(net.my_slot).away != was, 4.0)
		game._net_adjust("ROLE", 1)
	await until(func() -> bool: return net.in_game, 40.0)
	report["starts"] = 1
	report["home"] = game.home.name
	report["skaters"] = Skater.all.size()
	report["arcade"] = game.arcade != null
	await until(func() -> bool: return game.phase == game.Phase.PLAY and game.human != null, 10.0)
	var me: Skater = game.human
	report["mine"] = me != null
	if me == null:
		return
	report["away"] = me.team == game.away
	report["role"] = int(me.skills.role)

	# Skate up the ice, and time how long the skater takes to answer.
	var from := me.global_position
	var facing := me.yaw
	var ahead := "move_left" if me.team == game.away else "move_right"
	# The host stays on the sideline. The friend uses the other camera.
	if role == "friend":
		game.camera.view = BroadcastCamera.View.ALWAYS_UP
		report["up"] = game.camera.orientation() == int(me.team.attack_dir)
		ahead = "move_up"
	var pressed := Time.get_ticks_msec()
	Input.action_press(ahead)
	Input.action_press("hustle")
	var answered := -1
	var last := {}
	var worst := 0.0
	var until_ms := pressed + 2600
	while Time.get_ticks_msec() < until_ms:
		await process_frame
		if answered < 0 and is_instance_valid(me) and (me.velocity.length() > 0.15 or absf(angle_difference(me.yaw, facing)) > 0.03):
			answered = Time.get_ticks_msec() - pressed
		worst = maxf(worst, biggest_step(last))
	Input.action_release(ahead)
	Input.action_release("hustle")
	report["lag_ms"] = answered
	report["moved"] = absf(me.global_position.x - from.x) if is_instance_valid(me) else 0.0
	report["ping"] = net.rtt

	if role == "laggy":
		# Turn about for a while, stop, and see where the host has the skater.
		for way: String in ["move_down", "move_right", "move_up"]:
			Input.action_press(way)
			var turn_until := Time.get_ticks_msec() + 900
			while Time.get_ticks_msec() < turn_until:
				await process_frame
				worst = maxf(worst, biggest_step(last))
			Input.action_release(way)
		# Dig in and stop, so that where the skater is doesn't depend on when
		# it is asked.
		Input.action_press("brake")
		await seconds(1.6)
		Input.action_release("brake")
		await seconds(1.0)
		report["miss"] = net.stats.miss
		var mine := game.human as Skater
		var index: int = net.index_of(mine)
		var newest: NetSession.Snap = net._snaps.back() if not net._snaps.is_empty() else null
		report["apart"] = mine.global_position.distance_to(newest.skaters[index].pos) if newest != null and index >= 0 else 99.0
		report["speed"] = mine.velocity.length()
		report["worst_step"] = worst
		report["worst_guess"] = net.stats.worst
		report["jumps"] = net.stats.jumps
		report["corrections"] = net.stats.corrections
		report["snaps"] = net.stats.snaps
		write_report()
		await seconds(0.3)
		game._net_leave()
		return

	# Watch the rest of the game go by.
	var seen := {"banner": false, "replay": false, "paused": false, "bursts": false, "heat": false, "lobby_again": false,
		"most": 0, "dressed": false}
	var asked := false
	var replay_at := 0
	var held_from := Vector3.INF
	while Time.get_ticks_msec() - began < 90000:
		await process_frame
		if net.watching():
			worst = maxf(worst, biggest_step(last))
			seen.most = maxi(seen.most, game.roster.players.size())
			if not seen.dressed:
				for s in Skater.all:
					seen.dressed = seen.dressed or (is_instance_valid(s) and s.number == 77)
			seen.banner = seen.banner or game.hud._banner.text == "GOAL!"
			seen.paused = seen.paused or game.hud._banner.text == "PAUSED"
			# Lean on the stick while the host has the game stopped.
			var mine: Skater = game.human
			if net.held and is_instance_valid(mine) and not report.has("held_done"):
				if held_from == Vector3.INF:
					held_from = mine.global_position
					Input.action_press("move_up")
				report["held_moved"] = maxf(float(report.get("held_moved", 0.0)), mine.global_position.distance_to(held_from))
			elif held_from != Vector3.INF and not report.has("held_done"):
				report["held_done"] = true
				Input.action_release("move_up")
			seen.heat = seen.heat or (game.arcade != null and game.arcade.heat(game.away) > 20.0)
			if game.arcade != null:
				for child in game.arcade.get_children():
					seen.bursts = seen.bursts or child is CPUParticles3D
			if game.home.score > 0 and not report.has("score"):
				report["score"] = game.home.score
			if game.phase == game.Phase.REPLAY:
				if not seen.replay:
					seen.replay = game._replay.playing
					replay_at = Time.get_ticks_msec()
				elif not asked and Time.get_ticks_msec() - replay_at > 600:
					asked = true
					await tap(KEY_ENTER)
		if game.menu.page == Clubhouse.Page.RESULTS and not report.has("results"):
			report["results"] = game.menu.heading
			report["one_min"] = game._called_one_min
			report["halfway"] = game._called_halfway
			report["final"] = game.home.score
			report["rows"] = "/".join(game.menu.rows)
			report["snaps"] = net.stats.snaps
			report["events"] = net.stats.events
			report["jumps"] = net.stats.jumps
			report["corrections"] = net.stats.corrections
			report["worst_step"] = worst
		if report.has("results") and net.in_game and report["starts"] == 1:
			report["starts"] = 2
		if report["starts"] == 2 and game.menu.page == Clubhouse.Page.NET_LOBBY:
			seen.lobby_again = true
		if not net.active():
			break
	report.merge(seen)
	report["note"] = game._online_note


## A copy that turns up after the puck has dropped.
func late() -> void:
	var net: NetSession = game.net
	report["joined"] = await until(func() -> bool: return net.in_game and game.human != null, 25.0)
	var me: Skater = game.human
	if me == null:
		report["note"] = game._online_note
		return
	report["away"] = me.team == game.away
	report["players"] = game.roster.players.size()
	report["skaters"] = Skater.all.size()
	report["dressed"] = false
	for s in Skater.all:
		report["dressed"] = report["dressed"] or s.number == 77
	# A goal just before they arrived holds everybody still for the face-off.
	await until(func() -> bool: return game.phase == game.Phase.PLAY and not me.frozen, 12.0)
	# Skate for the middle of the ice from wherever the skater happens to be.
	# Up the ice would stop at the end boards whenever the newcomer is handed
	# a skater who is already deep in the other end.
	var from := me.global_position
	var inward := "move_left" if from.x > 0.0 else "move_right"
	Input.action_press(inward)
	Input.action_press("hustle")
	await seconds(2.2)
	Input.action_release(inward)
	Input.action_release("hustle")
	report["moved"] = me.global_position.distance_to(from) if is_instance_valid(me) else 0.0
	report["snaps"] = net.stats.snaps
	write_report()
	await until(func() -> bool: return FileAccess.file_exists(file_for("late_go")) or not net.active(), 60.0)
	game._net_leave()


## The furthest anything on the ice moved since this was last called, in
## metres. A skater doing 11 m/s covers under 0.2 m a frame.
func biggest_step(last: Dictionary) -> float:
	var worst := 0.0
	for s in Skater.all:
		if not is_instance_valid(s) or s.frozen:
			last.erase(s)
			continue
		var at := s.render_position()
		if last.has(s):
			worst = maxf(worst, at.distance_to(last[s]))
		last[s] = at
	return worst
