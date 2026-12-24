extends "res://src/dev/regression.gd"
## Exercise the real lobby and controls without requiring plugged-in pads.
## godot --headless --fixed-fps 60 --path . --script src/dev/local_regression.gd

func frames(n: int = 3) -> void:
	for i in n:
		await process_frame


func pad(device: int, code: JoyButton, down := true) -> void:
	var event := InputEventJoypadButton.new()
	event.device = device
	event.button_index = code
	event.pressed = down
	Input.parse_input_event(event)


func hit(device: int, code: JoyButton) -> void:
	pad(device, code)
	await frames()
	pad(device, code, false)
	await frames()


func axis(device: int, which: JoyAxis, value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.device = device
	event.axis = which
	event.axis_value = value
	Input.parse_input_event(event)


func key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = code
	event.keycode = code
	event.pressed = down
	Input.parse_input_event(event)


func unique_controls() -> bool:
	var seen := []
	for player in game.roster.players:
		if player.skater == null or player.skater in seen or player.skater.player != player:
			return false
		seen.append(player.skater)
	for s in Skater.all:
		if s.is_human != (s in seen):
			return false
	return true


func run() -> void:
	while current_scene == null:
		await process_frame
	game = current_scene
	var roster: LocalRoster = game.roster
	var p: Puck = game.puck
	seed(612)
	await frames(12)
	await tap(KEY_ENTER)
	await tap(KEY_UP)
	await tap(KEY_UP)
	check(game.menu.rows[game.menu.index] == "ONLINE PLAY|STEAM ONLY", "play hub wraps up past back to steam-only online play")
	await tap(KEY_UP)
	check(game.menu.rows[game.menu.index] == "LAN PLAY", "lan play sits above online play")
	await tap(KEY_UP)
	check(game.menu.rows[game.menu.index] == "LOCAL PLAY", "and local play is above it")
	await snap("local_title")
	await tap(KEY_ENTER)
	await tap(KEY_1)
	await tap(KEY_ENTER)
	check(game.menu.page == Clubhouse.Page.LOBBY and roster.players.size() == 1, "two players required")
	await tap(KEY_2)
	await hit(3, JOY_BUTTON_A)
	await hit(3, JOY_BUTTON_A)
	await hit(6, JOY_BUTTON_A)
	await hit(1, JOY_BUTTON_A)
	check(roster.players.size() == 4 and roster.find_device(1) == null, "unique devices and four-player cap")
	await hit(3, JOY_BUTTON_B)
	check(roster.players.size() == 3 and roster.find_device(6).slot == 3, "leave keeps other player numbers")
	await hit(3, JOY_BUTTON_A)
	await hit(6, JOY_BUTTON_DPAD_LEFT)
	check(roster.count_side(false) == 3, "pad changes sides")
	await hit(6, JOY_BUTTON_DPAD_RIGHT)
	await tap(KEY_LEFT)
	check(roster.count_side(false) == 3, "keyboard changes sides")
	await tap(KEY_RIGHT)
	await snap("local_lobby")
	await hit(6, JOY_BUTTON_START)
	check(game.menu.page == Clubhouse.Page.SETUP and game.menu.rows.size() == 6, "opposing sides start setup")
	await snap("local_setup")
	await hit(3, JOY_BUTTON_DPAD_UP)
	await hit(3, JOY_BUTTON_A)
	check(game.mode == game.Mode.GAME and unique_controls(), "all four seats assigned")
	if game.mode != game.Mode.GAME or not unique_controls():
		quit(1)
		return
	await frames(81)
	await snap("local_game")
	for brain in game._brains:
		brain.stand_down()
	var a := roster.find_device(LocalPlayer.WASD)
	var b := roster.find_device(LocalPlayer.ARROWS)
	var c := roster.find_device(3)
	var d := roster.find_device(6)
	key(KEY_S, true)
	key(KEY_UP, true)
	axis(3, JOY_AXIS_LEFT_X, 0.8)
	axis(6, JOY_AXIS_LEFT_X, -1.0)
	pad(3, JOY_BUTTON_RIGHT_SHOULDER)
	pad(6, JOY_BUTTON_B)
	await frames(5)
	check(a.skater.intent_move == Vector2.DOWN and b.skater.intent_move == Vector2.UP, "two independent keyboard layouts")
	check(c.skater.intent_move.x > 0.6 and d.skater.intent_move.x < -0.9, "independent nonzero pad axes")
	check(c.skater.intent_hustle and not c.skater.intent_brake and d.skater.intent_brake and not d.skater.intent_hustle, "independent brake and hustle")
	key(KEY_S, false)
	key(KEY_UP, false)
	axis(3, JOY_AXIS_LEFT_X, 0.0)
	axis(6, JOY_AXIS_LEFT_X, 0.0)
	pad(3, JOY_BUTTON_RIGHT_SHOULDER, false)
	pad(6, JOY_BUTTON_B, false)
	await frames()
	p.place(c.skater.get_blade_position())
	p.attach(c.skater)
	axis(3, JOY_AXIS_RIGHT_X, 1.0)
	pad(3, JOY_BUTTON_X)
	await frames(12)
	check(c.skater.charge > 0.1 and c.skater.deke > 0.6 and not d.skater.is_charging() and d.skater._poke_cooldown == 0, "one pad winds up and dekes alone")
	axis(3, JOY_AXIS_RIGHT_X, 0.0)
	pad(3, JOY_BUTTON_X, false)
	await frames()
	check(game.home.shots == 1 and game.away.shots == 0, "pad shoots for correct team")
	var a_before := a.skater
	var c_before := c.skater
	p.attach(a_before)
	a_before.pass_to(c_before)
	check(a.skater == a_before and c.skater == c_before and unique_controls(), "pass to a friend keeps both seats")
	p.attach(c_before)
	var open: Skater = game.home.skaters[3]
	c.skater.pass_to(open)
	check(c.skater == open and a.skater == a_before and unique_controls(), "pass to CPU transfers passer only")
	p.attach(open)
	p.place(Vector3.ZERO)
	await hit(3, JOY_BUTTON_A)
	check(c.skater != open and a.skater == a_before and unique_controls(), "switch skips human teammates")
	var away_cpu: Skater = game.away.skaters[3]
	p.place(away_cpu.get_blade_position())
	p.attach(away_cpu)
	check(away_cpu.is_human and unique_controls() and away_cpu.player.away, "away CPU pickup transfers to away player")
	p.place(Vector3.ZERO)
	var previous := b.skater
	await tap(KEY_M)
	check(b.skater != previous and not game.sound.muted and unique_controls(), "second keyboard switch does not mute")
	await hit(1, JOY_BUTTON_START)
	check(not paused, "unjoined controller cannot pause")
	await hit(6, JOY_BUTTON_START)
	check(paused, "away controller pauses")
	await hit(6, JOY_BUTTON_A)
	check(not paused, "away controller resumes")
	game._connection_changed(3, false)
	check(paused and c.missing, "disconnect pauses play")
	await snap("disconnected")
	await hit(6, JOY_BUTTON_A)
	check(c.missing and paused, "occupied controller cannot take another seat")
	await hit(5, JOY_BUTTON_A)
	check(not c.missing and c.device == 5 and paused, "replacement pad reclaims slot")
	await hit(5, JOY_BUTTON_A)
	axis(5, JOY_AXIS_LEFT_X, 1.0)
	await frames()
	check(c.skater.intent_move.x > 0.9 and not paused, "replacement pad has live input")
	axis(5, JOY_AXIS_LEFT_X, 0.0)
	for i in 4:
		var s: Skater = roster.players[i].skater
		s.teleport(Vector3(21 if i % 2 else -21, 0, 10 if i >= 2 else -10), 0)
	p.place(Vector3.ZERO)
	await frames(64)
	var visible: bool = game.camera.is_position_in_frustum(p.global_position)
	for player in roster.players:
		visible = visible and game.camera.is_position_in_frustum(player.skater.global_position)
	check(visible, "shared camera covers four corners and puck")
	await snap("corners")
	game.camera.view = BroadcastCamera.View.ALWAYS_UP
	await frames(4)
	visible = game.camera.is_position_in_frustum(p.global_position)
	for player in roster.players:
		visible = visible and game.camera.is_position_in_frustum(player.skater.global_position)
	check(visible, "end camera covers four corners and puck")
	var local_subject: Skater = game.camera.subject
	for side: Team in [game.home, game.away]:
		game.camera.subject = side.skaters[0]
		await frames(3)
		var north: Vector2 = game.camera.unproject_position(Vector3.RIGHT * side.attack_dir)
		var south: Vector2 = game.camera.unproject_position(Vector3.LEFT * side.attack_dir)
		check(north.y < south.y and game.camera.orientation() == int(side.attack_dir),
			"Always Up puts the attacking goal above the defending goal for " + side.name)
	game.camera.subject = local_subject
	game.camera.view = BroadcastCamera.View.BROADCAST
	game._on_goal(game.away.target_goal)
	await frames(126)
	check(game._replay.playing, "multiplayer replay")
	await hit(5, JOY_BUTTON_A)
	check(game.phase == game.Phase.DROP and unique_controls(), "four players restored at faceoff")
	game._drop_puck()
	game.clock = 0.001
	await frames()
	check(game.menu.page == Clubhouse.Page.RESULTS, "local match results")
	await tap(KEY_ENTER)
	check(unique_controls() and roster.players.size() == 4, "rematch retains seats")
	await tap(KEY_ESCAPE)
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	check(game.mode == game.Mode.ATTRACT and roster.players.is_empty() and not InputMap.has_action("seat0_shoot"), "return to title releases controls")
	await tap(KEY_ENTER)
	await tap(KEY_ENTER)
	for id in [0, 1, 2, 3]:
		await hit(id, JOY_BUTTON_A)
		await hit(id, JOY_BUTTON_DPAD_LEFT)
	await hit(0, JOY_BUTTON_START)
	check(game.menu.rows.size() == 7, "co-op cup available")
	await snap("coop_setup")
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	check(game.menu.page == Clubhouse.Page.DRAW, "co-op bracket")
	for i in 3:
		await tap(KEY_ENTER)
		check(unique_controls() and roster.count_side(false) == 4, "four-pad cup round " + str(i + 1))
		game._drop_puck()
		game.home.score = 1
		game.clock = 0.001
		await frames()
		await tap(KEY_ENTER)
	check(game._cup != null and game._cup.champion == game._club, "co-op championship")
	await tap(KEY_ENTER)
	check(not roster.local and roster.players.is_empty(), "cup exit resets roster")
	await tap(KEY_ENTER)
	await tap(KEY_ENTER)
	await hit(0, JOY_BUTTON_A)
	await hit(1, JOY_BUTTON_A)
	await tap(KEY_ENTER)
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	await frames(84)
	var host := roster.find_device(0)
	var visitor := roster.find_device(1)
	Input.joy_connection_changed.emit(1, false)
	await snap("pad_lost")
	await tap(KEY_2)
	check(paused and roster.find_device(LocalPlayer.ARROWS) == visitor and roster.missing_player() == null, "arrow keys reclaim away player")
	await tap(KEY_ENTER)
	key(KEY_RIGHT, true)
	axis(0, JOY_AXIS_LEFT_X, -1.0)
	await frames()
	check(not paused and host.skater.intent_move == Vector2.LEFT and visitor.skater.intent_move == Vector2.RIGHT, "pad and replacement keyboard skate independently")
	key(KEY_RIGHT, false)
	axis(0, JOY_AXIS_LEFT_X, 0.0)
	Input.joy_connection_changed.emit(0, false)
	await tap(KEY_2)
	check(host.missing and paused, "occupied keyboard cannot reclaim another player")
	await tap(KEY_1)
	await tap(KEY_ENTER)
	key(KEY_W, true)
	key(KEY_DOWN, true)
	await frames()
	check(not paused and host.skater.intent_move == Vector2.UP and visitor.skater.intent_move == Vector2.DOWN and unique_controls(), "both keyboard replacements skate independently")
	key(KEY_W, false)
	key(KEY_DOWN, false)
	await tap(KEY_V)
	check(game.sound.muted, "V mutes with arrow keys in use")
	await tap(KEY_V)
	await tap(KEY_ESCAPE)
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	check(not paused and unique_controls() and roster.find_device(LocalPlayer.WASD) == host and roster.find_device(LocalPlayer.ARROWS) == visitor, "restart retains replacement controls")
	print("LOCAL REGRESSION failures=", failed)
	quit(int(failed > 0))
