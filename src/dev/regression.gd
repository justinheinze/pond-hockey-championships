extends SceneTree
## Run with godot --headless --fixed-fps 60 --path . --script src/dev/regression.gd
## Add -- --pictures=/existing/folder on a windowed run to inspect key screens.
var game
var failed := 0
var pictures := ""


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--pictures="):
			pictures = arg.trim_prefix("--pictures=")
	change_scene_to_file("res://scenes/main.tscn")
	call_deferred("run")


func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		failed += 1


func snap(label: String) -> void:
	if pictures != "":
		for i in 3:
			await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(pictures.path_join(label + ".png"))


func tap(code: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = pressed
		Input.parse_input_event(event)
		for i in 3:
			await process_frame


func button(code: JoyButton) -> void:
	for pressed in [true, false]:
		var event := InputEventJoypadButton.new()
		event.button_index = code
		event.device = 0
		event.pressed = pressed
		Input.parse_input_event(event)
		for i in 3:
			await process_frame


func run() -> void:
	while current_scene == null:
		await process_frame
	game = current_scene
	seed(612)
	for i in 100:
		await process_frame
	await snap("title")
	await button(JOY_BUTTON_A)
	check(game.menu.page == Clubhouse.Page.PLAY, "gamepad opens play hub")
	await button(JOY_BUTTON_A)
	check(game.menu.page == Clubhouse.Page.SETUP, "gamepad opens setup")
	await button(JOY_BUTTON_B)
	check(game.menu.page == Clubhouse.Page.PLAY, "gamepad back to play hub")
	await button(JOY_BUTTON_B)
	check(game.menu.page == Clubhouse.Page.TITLE, "gamepad back")
	await tap(KEY_ENTER)
	await tap(KEY_ENTER)
	await tap(KEY_RIGHT)
	await snap("setup")
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	check(game.mode == game.Mode.GAME and game.home.name == "WALLEYES", "team setup and menu transition")
	for i in 88:
		await process_frame
	await snap("game")
	await tap(KEY_ESCAPE)
	var clock_before: float = game.clock
	await snap("pause")
	for i in 5:
		await process_frame
	check(paused and game.clock == clock_before, "pause stops time")
	await tap(KEY_ESCAPE)
	check(not paused, "resume")
	await button(JOY_BUTTON_START)
	check(paused, "gamepad pause")
	await button(JOY_BUTTON_A)
	check(not paused, "gamepad resume")
	var p: Puck = game.puck
	for b in game._brains:
		b.stand_down()
	var h: Skater = game.human
	h.teleport(Vector3(-6, 0, 0), PI/2)
	p.place(h.get_blade_position())
	p.attach(h)
	Input.action_press("stick_left")
	for i in 22:
		await physics_frame
	check(h.deke < -0.8, "deke")
	Input.action_release("stick_left")
	Input.action_press("stick_down")
	for i in 78:
		await physics_frame
	Input.action_release("stick_down")
	for i in 4:
		await physics_frame
	check(h.charge > 0.95, "full windup survives crossing neutral")
	await tap(KEY_I)
	check(game.home.shots == 1 and p.carrier == null, "skill shot")
	p.place(h.get_blade_position())
	p.attach(h)
	h.begin_charge()
	await tap(KEY_E)
	check(game.home.passes == 1 and game.home.shots == 1 and not h.is_charging() and game.human != h, "pass cancels windup, transfers control and preserves shots")
	p.attach(game.human)
	check(game.home.completed == 1, "completed pass")
	p.shoot(Vector3.RIGHT * 15, game.human)
	p.attach(h)
	check(game.home.completed == 1, "rebound does not count as a pass")
	p._bury()
	clock_before = game.clock
	for i in 100:
		await physics_frame
	check(game.clock == clock_before, "no clock loss while buried")
	for i in 55:
		await physics_frame
	check(game.clock < clock_before and p.reserved_team == game.away, "restart and turnover")
	for s in Skater.all:
		s.frozen = true
	game.away.score = 1
	var goal: Goal = game.home.target_goal
	await physics_frame
	p.place(goal.to_global(Vector3(0.05, 0, Goal.MOUTH_OFFSET)))
	p.shoot(-goal.front_normal() * 25, h)
	game.clock = 0.012
	for i in 3:
		await physics_frame
	check(game.home.score == 1 and game.phase == game.Phase.GOAL, "tying goal before buzzer")
	check(game.hud._goal_card.visible and not game.hud._readout_box.visible and game.camera._goal_left > 0.5,
		"goal opens lower-third card, hides corner telemetry, and punches camera in")
	for i in 40:
		await process_frame
	await snap("goal")
	for i in 86:
		await process_frame
	check(game.phase == game.Phase.REPLAY and game._replay.playing, "slow motion replay")
	check(game.hud._letter_top.visible and game.hud._replay_bug.visible and game.hud._goal_card.visible,
		"instant replay displays letterbox bars, corner bug, and goal lower-third")
	check(game._replay._speed_at(game._replay._time - 1.2) > game._replay._speed_at(game._replay._time - 0.25) + 0.3,
		"replay speed-ramps from brisk setup into dramatic impact slow-mo")
	await snap("replay")
	await button(JOY_BUTTON_A)
	check(game.phase == game.Phase.DROP and game.camera.is_processing(), "replay skip restores camera")
	check(not game.hud._letter_top.visible and not game.hud._replay_bug.visible and not game.hud._goal_card.visible,
		"leaving replay cleanly dismisses letterbox, corner bug, and goal card")
	game.hud.set_clock(7.4, false)
	check("." in game.hud._clock.text, "clutch final-10s scorebug displays tenths of a second")
	game.hud.set_clock(0.0, true)
	check(game.hud._clock.text == "OT", "overtime scorebug displays OT indicator")
	for i in 92:
		await process_frame
	check(game.overtime, "next goal wins")
	game._on_goal(goal)
	for i in 320:
		await process_frame
	check(game.menu.page == Clubhouse.Page.RESULTS and game.home.score == 2, "overtime finish")
	await snap("results")
	await tap(KEY_ESCAPE)
	await tap(KEY_ENTER)
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	check(game.menu.page == Clubhouse.Page.DRAW, "cup draw")
	await snap("draw")
	for r in 3:
		await tap(KEY_ENTER)
		check(game.mode == game.Mode.GAME and game._cup.stage == r and game.home != game.away, "round " + str(r + 1))
		game.home.score = 2
		game.away.score = 1
		game.clock = 0.001
		game._drop_puck()
		for i in 4:
			await process_frame
		await tap(KEY_ENTER)
	check(game._cup.champion == game._club and game._cup.totals.goals == 6, "champion and cumulative stats")
	await snap("cup")
	await tap(KEY_ENTER)
	var cup := Championship.new(0)
	var loser := Team.loons()
	var winner := Team.walleyes()
	winner.score = 1
	cup.record(loser, winner, false)
	check(cup.eliminated and cup.champion > 0 and cup.rounds.size() == 3, "elimination completes the bracket")
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	await tap(KEY_ENTER)
	check(game.mode == game.Mode.FREE_SKATE, "free skate")
	for target in game.rink.goals:
		var direction: Vector3 = -target.front_normal()
		p.place(target.global_position - direction * 7.0)
		game.human.intent_move = Vector2(direction.x, direction.z)
		check(game.human.aim_direction().angle_to(direction) > 0.01, "practice aim assist " + str(target.name))
	p._bury()
	await tap(KEY_R)
	p.velocity = Vector3.RIGHT * 4
	Input.action_press("move_right")
	Input.action_press("hustle")
	for i in 92:
		await process_frame
	check(p.global_position.x > 2.0, "manual reset cancels pending reset")
	p.place(Vector3.ZERO)
	for i in 180:
		await process_frame
	check(game.camera.is_position_in_frustum(game.human.global_position) and game.camera.is_position_in_frustum(p.global_position), "camera fits skater and puck")
	await snap("wide")
	print("REGRESSION failures=", failed)
	quit(int(failed > 0))
