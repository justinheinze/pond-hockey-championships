extends "res://src/dev/local_regression.gd"
## Input-level checks plus controlled drills for timing and puck physics.

func chord(code: Key) -> void:
	key(KEY_Z, true)
	await frames(2)
	await tap(code)
	key(KEY_Z, false)
	await frames(2)


func load_drill(type: SkillsRink.Drill) -> void:
	game.station = type
	game._start(game.Mode.TRAINING)
	await frames(6)


func run() -> void:
	while current_scene == null:
		await process_frame
	game = current_scene
	seed(68)
	await frames(15)
	await snap("title")
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	check(game.menu.page == Clubhouse.Page.PRACTICE, "practice hub opens")
	await tap(KEY_DOWN)
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	check(game.menu.page == Clubhouse.Page.GUIDE, "field guide opens from practice")
	for i in 4:
		await snap("guide%d" % i)
		await tap(KEY_RIGHT)
	await tap(KEY_ESCAPE)
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	check(game.menu.page == Clubhouse.Page.SKILLS, "skills menu opens")
	await snap("skills")
	await tap(KEY_DOWN)
	await tap(KEY_RIGHT)
	await tap(KEY_DOWN)
	await tap(KEY_RIGHT)
	check(game.roster.pro and game.roster.solo_role == SkateSkills.Role.SNIPER, "role and layout selection")
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	var h: Skater = game.human
	var p: Puck = game.puck
	check(game.training != null and h.shot_speed_max > 35, "sniper starts course")
	await snap("course")
	axis(0, JOY_AXIS_TRIGGER_LEFT, 1.0)
	axis(0, JOY_AXIS_LEFT_X, -1.0)
	await frames(25)
	check(h.skills.vision and h.velocity.x < -2 and h.facing().x > 0.9, "vision allows backwards skating")
	axis(0, JOY_AXIS_LEFT_X, 0)
	axis(0, JOY_AXIS_TRIGGER_LEFT, 0)
	await tap(KEY_R)
	h.skills.energy = 0.04
	key(KEY_SHIFT, true)
	key(KEY_D, true)
	await frames(12)
	check(h.skills.tired, "hustle exhausts the burst")
	key(KEY_SHIFT, false)
	key(KEY_D, false)
	await frames(94)
	check(not h.skills.tired and h.skills.energy > 0.42, "release to recover stamina")
	await tap(KEY_R)
	key(KEY_D, true)
	await frames(22)
	check(h.velocity.x > 4.0, "burst from standstill")
	key(KEY_S, true)
	await frames(5)
	check(absf(h.skills.crossover) > 0.2, "turn starts crossover")
	key(KEY_S, false)
	key(KEY_D, false)
	var rang := [0, 0, 0]
	var gates_left: int = SkillsRink.PATH.size() - game.training.gate
	var heard: Array[String] = []
	var relay_was: Callable = game.sound.relay
	game.sound.relay = func(key: String, _gain: float, _pitch: float, _at: Vector3) -> void: heard.append(key)
	game.training.gate_cleared.connect(func(_number: int) -> void: rang[0] += 1)
	game.training.rep_finished.connect(func(won: bool, record: bool) -> void:
		rang[1] += int(won)
		rang[2] += int(record))
	for pos in SkillsRink.PATH:
		h.teleport(pos, PI/2)
		await frames()
	check(game.training.score == 1 and game.training.best < INF, "six gates complete timed lap")
	check(rang[0] == gates_left - 1 and rang[1] == 1 and rang[2] == 0 and "chime" in heard,
		"each gate ticks and the finished lap rings the chime (%d gates, %d laps)" % [rang[0], rang[1]])
	game.sound.relay = relay_was
	await tap(KEY_ESCAPE)
	await tap(KEY_DOWN)
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	check(paused and game.menu.page == Clubhouse.Page.GUIDE, "field guide while paused")
	await tap(KEY_ESCAPE)
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	check(game.mode == game.Mode.ATTRACT and not InputMap.has_action("solo_skill_shoot"), "release pro bindings at title")
	await load_drill(SkillsRink.Drill.HANDS)
	h = game.human
	var moves := {KEY_K: SkateSkills.Move.TOE, KEY_J: SkateSkills.Move.LEGS,
		KEY_L: SkateSkills.Move.SPIN, KEY_F: SkateSkills.Move.TUCK, KEY_C: SkateSkills.Move.KICK,
		KEY_SPACE: SkateSkills.Move.FAKE_SHOT, KEY_I: SkateSkills.Move.LOOSE}
	for code in moves:
		await tap(KEY_R)
		await chord(code)
		check(h.skills.move == moves[code], SkateSkills.NAMES[moves[code]])
		if code == KEY_L:
			await frames(18)
			await snap("spin")
		await frames(45)
		if code != KEY_I:
			check(h.puck == p, "keeps puck through " + SkateSkills.NAMES[moves[code]])
		else:
			check(p.state == Puck.State.FREE, "loose deke releases puck")
	await tap(KEY_R)
	h.scrape = 1.0
	h.velocity = Vector3(10, 0, 0)
	h.skills.start(h, SkateSkills.Move.SPIN)
	check(p.carrier == null and h.skills.note == "LOST EDGE", "unstable spin loses the puck")
	await tap(KEY_R)
	await tap(KEY_Z)
	check(h.skills.move == SkateSkills.Move.FAKE, "shoulder fake")
	await tap(KEY_R)
	key(KEY_J, true)
	await frames(12)
	await tap(KEY_SPACE)
	check(h.skills.shot == "BACKHAND", "off-side shot")
	key(KEY_J, false)
	for length in [3, 16, 40]:
		await tap(KEY_R)
		key(KEY_SPACE, true)
		await frames(length)
		key(KEY_SPACE, false)
		await frames()
		check(h.skills.shot == {3:"SNAP", 16:"WRIST", 40:"SLAP"}[length], "timed " + h.skills.shot)
	await load_drill(SkillsRink.Drill.PASSING)
	h = game.human
	await snap("give")
	axis(0, JOY_AXIS_TRIGGER_RIGHT, 1.0)
	await frames(36)
	check(h.skills.pass_load > 0.9 and not h.intent_hustle, "skill stick RT charges")
	axis(0, JOY_AXIS_TRIGGER_RIGHT, 0.0)
	await frames(3)
	check(p.pass_target == game.training.partner and p.velocity.length() > 21, "power pass")
	for i in 120:
		if p.pass_target == h:
			break
		await frames(1)
	check(p.pass_target == h, "winger returns the pass")
	await tap(KEY_SPACE)
	await frames(50)
	check(h.skills.shot == "ONE-TIMER" and game.home.shots == 1, "receive and fire once")
	await tap(KEY_R)
	await hit(0, JOY_BUTTON_RIGHT_SHOULDER)
	check(p.velocity.y > 1.0 and p.pass_target != null, "saucer rises")
	await frames(41)
	check(game.training._sent, "saucer received")
	await tap(KEY_R)
	await chord(KEY_T)
	check(p.pass_bank and p.pass_target != null, "bank pass selected")
	await frames(110)
	check(game.training._sent, "bank reaches winger")
	await tap(KEY_R)
	await tap(KEY_E)
	for i in 120:
		if p.pass_target == h:
			break
		await frames(1)
	await tap(KEY_E)
	await frames(41)
	check(game.home.passes >= 2 and h.skills.note == "ONE TOUCH", "queued one-touch return")
	await load_drill(SkillsRink.Drill.TARGETS)
	await snap("target")
	h = game.human
	key(KEY_Q, true)
	key(KEY_A, true)
	await frames(18)
	await tap(KEY_SPACE)
	check(p.velocity.x > 0 and h.velocity.x < 0, "shoot toward goal while retreating")
	key(KEY_Q, false)
	key(KEY_A, false)
	await tap(KEY_R)
	var goal: Goal = game.home.target_goal
	p.place(goal.to_global(Vector3(0.05, 0, Goal.MOUTH_OFFSET)))
	p.shoot(-goal.front_normal() * 22, h)
	await frames()
	check(game.training.score == 1 and game.training.attempts == 1, "lit pocket scores once")
	await load_drill(SkillsRink.Drill.DEFENSE)
	h = game.human
	await snap("defense")
	key(KEY_G, true)
	await frames()
	p.place(h.global_position + Vector3(1.4, 0, 0))
	p.shoot(Vector3.LEFT * 23, game.training.partner)
	await frames(5)
	check(game.training.score == 1, "block stops a shot")
	key(KEY_G, false)
	await tap(KEY_R)
	var foe: Skater = game.training.partner
	foe.teleport(h.global_position + Vector3(1.35, 0, 0.1), -PI/2)
	p.place(foe.get_blade_position())
	p.attach(foe)
	h.skills.contact(h, true)
	check(foe.skills.stick_lock > 0 and p.carrier == null, "lift strips exposed puck")
	await tap(KEY_R)
	foe.teleport(h.global_position + Vector3.RIGHT, -PI/2)
	h.velocity = Vector3(9,0,0)
	h.skills.contact(h, false)
	check(foe.skills.bumped > 0 and foe.velocity.x > 0, "shoulder pressure")
	await tap(KEY_R)
	foe.teleport(h.global_position + Vector3.RIGHT, -PI/2)
	p.place(foe.global_position + Vector3.RIGHT * 0.6)
	p.attach(foe)
	foe.skills.protect = true
	h.skills.contact(h, true)
	check(foe.puck == p and foe.skills.stick_lock == 0, "shield on far side defeats a lift")
	game._title()
	await frames()
	game._lobby()
	await hit(3, JOY_BUTTON_A)
	await hit(4, JOY_BUTTON_A)
	await hit(3, JOY_BUTTON_DPAD_DOWN)
	await hit(4, JOY_BUTTON_DPAD_UP)
	await snap("lobby")
	await tap(KEY_ENTER)
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	await frames(82)
	h = game.human
	check(h.skills.role == SkateSkills.Role.PLAYMAKER and game.away.skaters[0].skills.role == SkateSkills.Role.TWO_WAY, "lobby roles apply per skater")
	for brain in game._brains:
		brain.stand_down()
	p.place(h.get_blade_position())
	p.attach(h)
	axis(3, JOY_AXIS_TRIGGER_RIGHT, 1)
	axis(4, JOY_AXIS_TRIGGER_LEFT, 1)
	await frames(11)
	check(h.skills.pass_held and not h.skills.vision and game.away.skaters[0].skills.vision and unique_controls(), "two independent Skill Stick pads")
	axis(3, JOY_AXIS_TRIGGER_RIGHT, 0)
	axis(4, JOY_AXIS_TRIGGER_LEFT, 0)
	await frames()
	check(game.home.passes == 1 and unique_controls(), "one pass across control transfer")
	# Test the gameplay give-and-go with the normal AI, without a drill helper.
	game._title()
	game.roster.pro = false
	game._start(game.Mode.GAME)
	game._drop_puck()
	h = game.human
	var mate: Skater = game.home.skaters[1]
	h.teleport(Vector3(-7, 0, 0), PI/2)
	mate.teleport(Vector3(0, 0, 0), -PI/2)
	for other in Skater.all:
		if other != h and other != mate:
			other.frozen = true
	p.place(h.get_blade_position())
	p.attach(h)
	await chord(KEY_E)
	check(game.human == h and p.pass_target == mate, "give-and-go leaves the passer in control")
	for i in 100:
		if p.pass_target == h:
			break
		await frames(1)
	check(game.human == h and p.pass_target == h and game.home.passes == 2, "CPU makes a return pass")
	p.place(h.global_position + Vector3.RIGHT * 0.2)
	p.velocity = Vector3.LEFT * 34
	p.pass_target = h
	h._pickup_cooldown = 0.0
	h._try_pickup()
	check(p.carrier == null and h.skills.note == "BOBBLE", "overpowered reception bobbles")
	var enemy: Skater = game.away.skaters[1]
	enemy.frozen = false
	p.place(enemy.get_blade_position())
	p.pass_target = h
	p.velocity = Vector3.RIGHT * 10
	enemy._try_pickup()
	check(p.carrier == enemy, "opponent can intercept intended pass")
	print("SKILLS REGRESSION failures=", failed)
	quit(int(failed > 0))
