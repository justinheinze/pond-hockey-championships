extends "res://src/dev/regression.gd"
## Outdoor Foley pools, audio volume persistence, Pause -> Sound UI, and new
## gameplay sound/animation signals.
## godot --headless --fixed-fps 60 --path . --script src/dev/audio_regression.gd --quit-after 6000

const SAVE := "user://audio_test.cfg"


func frames(n: int = 3) -> void:
	for i in n:
		await process_frame


func run() -> void:
	while current_scene == null:
		await process_frame
	game = current_scene
	seed(612)
	await frames(10)

	var sound: PondAudio = game.sound
	var locker: Locker = game.locker

	# ------------------------------------------------- pools & loop modes --
	var pools_ok := PondAudio.FX.size() >= 20
	var no_repeat_ok := true
	for key: String in PondAudio.FX:
		var variants: Array = PondAudio.FX[key]
		pools_ok = pools_ok and not variants.is_empty()
		for stream in variants:
			pools_ok = pools_ok and stream is AudioStreamWAV and stream.data.size() > 0
		if variants.size() > 1:
			var prev: AudioStreamWAV = null
			for i in 20:
				var picked := sound._pick(key)
				if picked == prev:
					no_repeat_ok = false
				prev = picked
	check(pools_ok, "every outdoor foley pool loads valid wav variants")
	check(no_repeat_ok, "round-robin variant picker never repeats back-to-back")

	var loops_ok := true
	for path: String in ["res://audio/organ.wav", "res://audio/wind.wav", "res://audio/edge.wav", "res://audio/puck_slide.wav"]:
		var wav := load(path) as AudioStreamWAV
		loops_ok = loops_ok and wav != null and wav.loop_mode == AudioStreamWAV.LOOP_FORWARD
	check(loops_ok, "all continuous ambient and ice loops import with forward looping")

	# --------------------------------------------- pause -> sound & saving --
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	locker.path = SAVE
	game._start(game.Mode.FREE_SKATE)
	await frames(6)
	check(sound.puck == game.puck and sound.on_ice, "audio tracks active puck and on-ice state")

	await tap(KEY_ESCAPE)
	check(paused and game.menu.page == Clubhouse.Page.PAUSE and game.menu.rows.size() == 5 and game.menu.rows[3] == "SETTINGS",
		"pause menu offers settings before main menu")
	for i in 3:
		await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	check(game.menu.page == Clubhouse.Page.SETTINGS and game.menu.tabs == ["GAME", "PICTURE", "SOUND", "CONTROLS"]
		and game.menu.tab_index == 0, "settings opens on its first tab")
	await tap(KEY_E)
	await tap(KEY_E)
	check(game.menu.tab_index == 2 and game.menu.rows.size() == 5 and game.menu.rows[0] == "ON-ICE SFX|100%"
		and not sound.preview_music, "the sound tab opens on on-ice sfx at 100%")

	await tap(KEY_LEFT)
	await tap(KEY_LEFT)
	check(is_equal_approx(locker.sfx_volume, 0.8) and is_equal_approx(sound.sfx_volume, 0.8)
		and game.menu.rows[0] == "ON-ICE SFX|80%", "left lowers sfx in 10% steps and updates live")

	await tap(KEY_DOWN)
	await tap(KEY_LEFT)
	await tap(KEY_LEFT)
	await tap(KEY_LEFT)
	check(is_equal_approx(locker.ambience_volume, 0.7) and is_equal_approx(sound.ambience_volume, 0.7)
		and game.menu.rows[1] == "LAKE AMBIENCE|70%", "ambience volume adjusts live")

	await tap(KEY_DOWN)
	check(sound.preview_music, "highlighting clubhouse music enables live music preview")
	await tap(KEY_LEFT)
	check(is_equal_approx(locker.music_volume, 0.9) and is_equal_approx(sound.music_volume, 0.9)
		and game.menu.rows[2] == "CLUBHOUSE MUSIC|90%", "music volume adjusts live")

	await tap(KEY_DOWN)
	await tap(KEY_LEFT)
	await tap(KEY_LEFT)
	check(is_equal_approx(locker.announcer_volume, 0.8) and is_equal_approx(game.announcer.volume, 0.8)
		and game.menu.rows[3] == "ANNOUNCERS|80%", "announcer volume adjusts live and auditions")

	# Save/load persistence & clamping.
	var kept := Locker.new()
	kept.path = SAVE
	check(kept.load_file() and is_equal_approx(kept.sfx_volume, 0.8)
		and is_equal_approx(kept.ambience_volume, 0.7) and is_equal_approx(kept.music_volume, 0.9)
		and is_equal_approx(kept.announcer_volume, 0.8),
		"volume settings including announcers persist in locker.cfg")

	var cfg := ConfigFile.new()
	cfg.load(SAVE)
	cfg.set_value("audio", "sfx", 9.0)
	cfg.set_value("audio", "ambience", -2.0)
	cfg.save(SAVE)
	check(kept.load_file() and is_equal_approx(kept.sfx_volume, 1.0) and is_equal_approx(kept.ambience_volume, 0.0),
		"out-of-range saved volumes clamp cleanly")

	cfg.erase_section("audio")
	cfg.save(SAVE)
	check(kept.load_file() and is_equal_approx(kept.sfx_volume, 1.0) and is_equal_approx(kept.ambience_volume, 1.0)
		and is_equal_approx(kept.music_volume, 1.0) and is_equal_approx(kept.announcer_volume, 1.0),
		"older save without audio section defaults to 100%")

	await tap(KEY_M)
	check(sound.muted and "MUTED" in game.menu.subtitle, "pressing M while paused mutes sound and updates subtitle")
	await tap(KEY_M)
	check(not sound.muted and "MUTED" not in game.menu.subtitle, "pressing M again unmutes cleanly while paused")

	await tap(KEY_ESCAPE)
	check(game.menu.page == Clubhouse.Page.PAUSE and not sound.preview_music, "backing out of sound returns to pause and stops music preview")
	await tap(KEY_ESCAPE)
	check(not paused and not sound.preview_music, "resuming returns to the ice")

	# Window focus loss auto-pauses during live play.
	game.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await frames(2)
	check(paused and game.menu.page == Clubhouse.Page.PAUSE, "losing window focus during live play auto-pauses cleanly")
	await tap(KEY_ESCAPE)
	check(not paused, "resuming after focus-loss pause returns to play")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	locker.path = ""
	locker.sfx_volume = 1.0
	locker.ambience_volume = 1.0
	locker.music_volume = 1.0
	locker.announcer_volume = 1.0
	sound.apply_volumes(1.0, 1.0, 1.0)
	game.announcer.apply_volume(1.0)

	# ------------------------------------ gameplay signals & shot profiles --
	var h: Skater = game.human
	var p: Puck = game.puck
	var got := {"bounce": 0, "stride": 0, "poke": 0, "catch": 0, "bump": 0, "lift": 0, "block": 0}
	p.bounced_ice.connect(func(_sp: float) -> void: got["bounce"] += 1)
	h.stride_pushed.connect(func(_pw: float) -> void: got["stride"] += 1)
	h.poked.connect(func() -> void: got["poke"] += 1)
	h.caught_puck.connect(func(_sp: float, _wp: bool) -> void: got["catch"] += 1)

	# Puck airborne saucer/flip bounce on ice.
	p.place(Vector3.ZERO)
	p.velocity = Vector3(2.0, 5.5, 0.0)
	await frames(75)
	check(got["bounce"] > 0, "airborne puck emits bounced_ice on ice impact")

	# Skating strides & poke check.
	h.get_node("Controller").set_physics_process(false)
	h.teleport(Vector3(-6.0, 0.0, 0.0), PI * 0.5)
	h.intent_move = Vector2(1.0, 0.0)
	await frames(45)
	h.intent_move = Vector2.ZERO
	check(got["stride"] > 0, "skating strides emit stride_pushed")

	h.poke()
	check(got["poke"] == 1, "poke emits poked signal")

	# Catch, flip follow-through, and backhand shot side.
	p.place(h.get_blade_position() + Vector3(0.15, 0.0, 0.0))
	p.velocity = Vector3(-1.5, 0.0, 0.0)
	await frames(10)
	check(got["catch"] > 0 and h.puck == p, "picking up puck emits caught_puck")

	h.flip_puck()
	check(h.skills.shot == "FLIP" and h.skills.shot_follow > 0.5 and h.skills.shot_side > 0.0,
		"flip shot sets flip profile and follow-through")

	p.place(h.get_blade_position())
	p.attach(h)
	h.stick_input = -h.stick_side
	await frames(8)
	h.begin_charge()
	await frames(12)
	h.release_shot()
	check(h.skills.shot == "BACKHAND" and h.skills.shot_side < 0.0,
		"backhand shot records negative shot_side for follow-through")

	# Body bump, stick lift, and shot block in 4-on-4.
	game._start(game.Mode.GAME)
	await frames(10)
	game._drop_puck()
	await frames(4)
	var a: Skater = game.home.skaters[0]
	var b: Skater = game.away.skaters[0]
	a.body_bumped.connect(func(_v: Skater, _imp: float) -> void: got["bump"] += 1)
	a.stick_lifted.connect(func(_v: Skater) -> void: got["lift"] += 1)
	b.shot_blocked.connect(func(_sp: float) -> void: got["block"] += 1)
	for s in Skater.all:
		s.get_node("Controller").set_physics_process(false)
	for br in game._brains:
		br.active = false

	# Body bump
	a.teleport(Vector3(-2.0, 0.0, 0.0), PI * 0.5)
	b.teleport(Vector3(-1.1, 0.0, 0.0), -PI * 0.5)
	a.velocity = Vector3(6.0, 0.0, 0.0)
	b.velocity = Vector3(-1.0, 0.0, 0.0)
	a.skills.contact(a, false)
	check(got["bump"] == 1 and b.skills.bump_dir.length() > 0.5, "body bump emits body_bumped and sets bump_dir")

	# Stick lift (lifting an opponent's stick from behind/beside)
	a.skills.cooldown = 0.0
	a.skills.bump = 0.0
	a.teleport(Vector3(-1.6, 0.0, 0.0), PI * 0.5)
	b.teleport(Vector3(-0.8, 0.0, 0.0), PI * 0.5)
	b.stick_side = a.stick_side
	a.skills.contact(a, true)
	check(got["lift"] == 1, "stick lift emits stick_lifted")

	# Shot block (fast puck straight into opponent's pads)
	b.teleport(Vector3(3.0, 0.0, 0.0), -PI * 0.5)
	b.velocity = Vector3.ZERO
	p.place(Vector3(2.4, Puck.REST_Y, 0.0))
	p.velocity = Vector3(26.0, 0.0, 0.0)
	p.last_touch = a
	await frames(8)
	check(got["block"] > 0, "fast puck into skates emits shot_blocked")

	# ----------------------------- arcade gamepad LT+RT trigger mechanics --
	# Classic layout: holding RT (Hustle) then squeezing LT fires the special cleanly.
	game._rules = 1
	game.roster.pro = false
	game._start(game.Mode.GAME)
	await frames(10)
	game._drop_puck()
	await frames(6)
	var fired := [0]
	game.arcade.special_used.connect(func(_s: Skater, _t: String) -> void: fired[0] += 1)
	game.arcade.add_heat(game.home, Arcade.FULL)
	Input.action_press("pad_rt", 1.0)
	await frames(24)
	Input.action_press("pad_lt", 1.0)
	await frames(4)
	Input.action_release("pad_lt")
	Input.action_release("pad_rt")
	check(fired[0] == 1 and not game.human.intent_brake, "classic pad: squeezing LT while holding RT fires special without braking")

	# Skill Stick layout: holding LT (Vision) for >0.3s then tapping RT (Pass) must NOT misfire.
	game.roster.pro = true
	game._start(game.Mode.GAME)
	await frames(10)
	game._drop_puck()
	await frames(6)
	fired[0] = 0
	game.arcade.special_used.connect(func(_s: Skater, _t: String) -> void: fired[0] += 1)
	game.arcade.add_heat(game.home, Arcade.FULL)
	var pfx: String = game.human.player.prefix
	Input.action_press(pfx + "pad_lt", 1.0)
	await frames(24)
	Input.action_press(pfx + "pad_rt", 1.0)
	await frames(4)
	Input.action_release(pfx + "pad_rt")
	Input.action_release(pfx + "pad_lt")
	await frames(6)
	check(fired[0] == 0, "skill stick pad: holding LT vision then tapping RT pass never misfires special")

	# Skill Stick layout: squeezing LT + RT together within 0.22s fires the special.
	game.arcade.add_heat(game.home, Arcade.FULL)
	Input.action_press(pfx + "pad_lt", 1.0)
	await frames(3)
	Input.action_press(pfx + "pad_rt", 1.0)
	await frames(4)
	Input.action_release(pfx + "pad_rt")
	Input.action_release(pfx + "pad_lt")
	check(fired[0] == 1, "skill stick pad: squeezing LT + RT together fires special")
	game.roster.pro = false
	game._rules = 0

	# ------------------------------------ Pass 5 broadcast audio & filtering --
	var has_new_pools := PondAudio.FX.has("gasp") and PondAudio.FX.has("organ_sting") \
		and PondAudio.FX.has("countdown") and PondAudio.FX.has("buzzer")
	check(has_new_pools, "reactive broadcast audio pools (gasp, organ_sting, countdown, buzzer) are registered")
	var limiter_ok := false
	for i in AudioServer.get_bus_effect_count(0):
		var fx := AudioServer.get_bus_effect(0, i)
		if fx is AudioEffectHardLimiter and (fx as AudioEffectHardLimiter).ceiling_db <= -0.5:
			limiter_ok = true
	check(limiter_ok, "master bus enforces hard limiter headroom below -0.5 dBTP")
	var ice_bus := AudioServer.get_bus_index(PondAudio.ICE_BUS)
	check(ice_bus > 0 and sound._ice_filter != null, "dedicated Ice sub-bus attaches pause/replay low-pass filter")

	# Pause muffles the Ice bus cleanly, resuming opens it back up.
	game._start(game.Mode.FREE_SKATE)
	await frames(6)
	await tap(KEY_ESCAPE)
	await frames(24)
	check(paused and sound._ice_filter.cutoff_hz < 3000.0 and AudioServer.is_bus_effect_enabled(ice_bus, sound._ice_filter_idx),
		"pausing on ice engages warm low-pass filter on the Ice bus")
	await tap(KEY_ESCAPE)
	await frames(36)
	check(not paused and sound._ice_filter.cutoff_hz > 18000.0,
		"resuming smoothly re-opens the Ice bus filter")

	# Slow-mo instant replay muffles Ice bus live and restores when skipped.
	game._start(game.Mode.GAME)
	await frames(8)
	game._drop_puck()
	for s in Skater.all:
		s.frozen = true
	await frames(16)
	var goal: Goal = game.home.target_goal
	p.place(goal.to_global(Vector3(0.05, 0.0, Goal.MOUTH_OFFSET)))
	p.shoot(-goal.front_normal() * 25.0, game.home.skaters[0])
	var wait_r := 0
	while game.phase != game.Phase.REPLAY and wait_r < 170:
		await process_frame
		wait_r += 1
	await frames(32)
	check(game.phase == game.Phase.REPLAY and sound.replay_speed < 0.95
		and sound._ice_filter.cutoff_hz < 8000.0 and AudioServer.is_bus_effect_enabled(ice_bus, sound._ice_filter_idx),
		"slow-mo instant replay muffles Ice bus proportionally to replay speed")
	await tap(KEY_ENTER)
	await frames(40)
	check(sound.replay_speed == 1.0 and sound._ice_filter.cutoff_hz > 18000.0,
		"ending replay restores open Ice bus bandwidth")

	# Reactive goal organ sting schedules cleanly and countdown ticks fire in final 10s.
	sound.goal(Vector3.ZERO)
	check(sound._sting_in > 0.2, "scoring a goal schedules delayed arena organ sting")
	game._start(game.Mode.GAME)
	await frames(8)
	game._drop_puck()
	game.clock = 5.05
	game._last_countdown = 11
	await frames(6)
	check(game._last_countdown == 5, "final-10s clock fires reactive countdown ticks once per second")

	# The puck is heard landing at a face-off, and a finished drill rep rings.
	var heard: Array[String] = []
	var relay_was := sound.relay
	sound.relay = func(key: String, _gain: float, _pitch: float, _at: Vector3) -> void: heard.append(key)
	game._start(game.Mode.GAME)
	await frames(8)
	heard.clear()
	game._drop_puck()
	check(heard == ["bounce"], "the puck landing on the dot at a face-off is heard")
	check(PondAudio.FX.has("chime") and "chime" in PondAudio.TUNED_FX, "the drill chime is registered and plays in tune")
	heard.clear()
	sound.drill_rep(false)
	var quiet := heard.is_empty()
	sound.drill_rep(true)
	check(quiet and heard == ["chime"], "a rep that counted rings the chime and a miss does not")
	sound.relay = relay_was

	print("AUDIO REGRESSION failures=", failed)
	quit(1 if failed else 0)
