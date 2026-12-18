extends "res://src/dev/locker_regression.gd"
## Procedural animations: dekes, passing & catching, shot profiles, pokes,
## directional hits, stick lifts, multi-stage knockdowns/get-up, and varied
## goal celebrations.
## godot --headless --fixed-fps 60 --path . --script src/dev/animation_regression.gd --quit-after 9000


func limbs_healthy(skater: Skater) -> bool:
	var v := visual(skater)
	for n: Node3D in v.pose_nodes():
		if not n.transform.is_finite():
			return false
	for i in 2:
		if v._thighs[i].scale.y < 0.75 or v._thighs[i].scale.y > 1.25:
			return false
		if v._shins[i].scale.y < 0.75 or v._shins[i].scale.y > 1.25:
			return false
		if v._upper_arms[i].scale.y < 0.75 or v._upper_arms[i].scale.y > 1.25:
			return false
		if v._forearms[i].scale.y < 0.75 or v._forearms[i].scale.y > 1.25:
			return false
	return true


func run() -> void:
	while current_scene == null:
		await process_frame
	game = current_scene
	seed(612)
	await frames(10)

	game._start(game.Mode.FREE_SKATE)
	await frames(8)
	var me: Skater = game.human
	var p: Puck = game.puck
	var v := visual(me)
	me.get_node("Controller").set_physics_process(false)
	me.teleport(Vector3.ZERO, 0.0)
	p.place(me.get_blade_position())
	p.attach(me)
	await frames(12)
	var rest_hip_y := v._lean.position.y
	var rest_skate_span := absf(v._skates[0].position.x - v._skates[1].position.x)
	check(grip_fits(me, true) and limbs_healthy(me), "resting stance keeps natural grip and healthy limbs")

	# --------------------------------------------- dekes & puck protect --
	var dekes_ok := true
	var legs_wide := false
	var tuck_released := false
	var kick_lifted := false
	var fake_shot_aborted := false
	for trick in [
		SkateSkills.Move.FAKE, SkateSkills.Move.TOE, SkateSkills.Move.LEGS,
		SkateSkills.Move.SPIN, SkateSkills.Move.TUCK, SkateSkills.Move.KICK,
		SkateSkills.Move.FAKE_SHOT, SkateSkills.Move.LOOSE,
	]:
		me.teleport(Vector3.ZERO, 0.0)
		me.skills.reset()
		p.place(me.get_blade_position())
		p.attach(me)
		await frames(6)
		me.skills.start(me, trick)
		var peak_load := 0.0
		var late_load := 1.0
		for f in 36:
			await process_frame
			dekes_ok = dekes_ok and limbs_healthy(me)
			if trick == SkateSkills.Move.LEGS:
				if absf(v._skates[0].position.x - v._skates[1].position.x) > rest_skate_span + 0.12:
					legs_wide = true
			elif trick == SkateSkills.Move.TUCK:
				var bottom := v._shaft.transform.inverse() * v._gloves[1].transform
				if Vector2(bottom.origin.x, bottom.origin.z).length() > 0.12:
					tuck_released = true
			elif trick == SkateSkills.Move.KICK:
				if maxf(v._skates[0].position.y, v._skates[1].position.y) > 0.05:
					kick_lifted = true
			elif trick == SkateSkills.Move.FAKE_SHOT:
				if f < 16:
					peak_load = maxf(peak_load, v._load)
				elif f > 22:
					late_load = minf(late_load, v._load)
		if trick == SkateSkills.Move.FAKE_SHOT and peak_load > 0.45 and late_load < peak_load * 0.5:
			fake_shot_aborted = true
	check(dekes_ok, "all eight dekes animate with healthy limbs")
	check(legs_wide, "through-the-legs deke widens stance cleanly")
	check(tuck_released, "one-hand tuck releases the lower hand for balance")
	check(kick_lifted, "skate kick lifts and turns the kicking boot")
	check(fake_shot_aborted, "fake shot winds up early then aborts back down")

	# Puck protect lowers hips and widens stance.
	me.teleport(Vector3.ZERO, 0.0)
	me.skills.reset()
	p.place(me.get_blade_position())
	p.attach(me)
	me.skills.protect = true
	await frames(16)
	check(v._lean.position.y < rest_hip_y - 0.05 and limbs_healthy(me), "puck protect drops into a low shielded crouch")
	me.skills.protect = false
	await frames(12)

	# ------------------------------------------- passing & catch recoil --
	me.skills.pass_held = true
	me.skills.pass_load = 0.85
	await frames(14)
	var pass_load_z := v._blade_pos.z
	check(v._pass_load > 0.6 and grip_fits(me), "charged pass visibly loads while keeping both hands glued")
	me.skills.pass_held = false
	me.skills.pass_load = 0.0
	me.pass_puck(0.5, Skater.Pass.FLAT)
	await frames(4)
	var flat_y := v._blade_pos.y
	var flat_z := v._blade_pos.z
	check(flat_z > pass_load_z + 0.15 and flat_y < 0.24 and grip_fits(me), "flat pass sweeps low and forward with glued grip")

	me.teleport(Vector3.ZERO, 0.0)
	me.skills.reset()
	p.place(me.get_blade_position())
	p.attach(me)
	await frames(8)
	me.pass_puck(0.5, Skater.Pass.SAUCER)
	await frames(5)
	var saucer_y := v._blade_pos.y
	check(saucer_y > flat_y + 0.08 and grip_fits(me), "saucer pass scoops higher than a flat pass")

	# Catch recoil.
	me.teleport(Vector3.ZERO, 0.0)
	me.skills.reset()
	await frames(6)
	var pre_catch_z := v._blade_pos.z
	me.skills.catch_recoil = 1.0
	await frames(4)
	check(v._catch > 0.4 and v._blade_pos.z < pre_catch_z - 0.04, "catching a pass visibly cushions the blade back")

	# --------------------------------------------- distinct shot profiles --
	var shot_heights := {}
	var shot_twists := {}
	var shot_grips_ok := true
	for label: String in ["SNAP", "WRIST", "SLAP", "BACKHAND", "FLIP"]:
		me.teleport(Vector3.ZERO, 0.0)
		me.skills.reset()
		p.place(me.get_blade_position())
		p.attach(me)
		if label == "BACKHAND":
			me.stick_input = -me.stick_side
			await frames(14)
		else:
			me.stick_input = me.stick_side
			await frames(10)
		if label == "FLIP":
			me.flip_puck()
		else:
			me.begin_charge()
			var wait_f := 3 if label == "SNAP" else (18 if label == "WRIST" else (34 if label == "SLAP" else 14))
			for f in wait_f:
				await process_frame
				shot_grips_ok = shot_grips_ok and grip_fits(me)
			me.release_shot()
		var max_y := 0.0
		var peak_twist := 0.0
		for f in 18:
			await process_frame
			shot_grips_ok = shot_grips_ok and grip_fits(me) and limbs_healthy(me)
			max_y = maxf(max_y, v._blade_pos.y)
			if absf(v._upper.rotation.y) > absf(peak_twist):
				peak_twist = v._upper.rotation.y
		shot_heights[label] = max_y
		shot_twists[label] = peak_twist
	check(shot_grips_ok, "snap, wrist, slap, backhand and flip shots preserve stick grip and healthy limbs")
	check(shot_heights["SLAP"] > shot_heights["SNAP"] + 0.08, "slapshot follows through higher than a quick snap shot")
	check(shot_twists["BACKHAND"] * shot_twists["WRIST"] < 0.0, "backhand follow-through twists opposite to forehand wrist shot")

	# ------------------------------------- poke lunge, hits & stick lifts --
	me.teleport(Vector3.ZERO, 0.0)
	me.skills.reset()
	p.place(Vector3(10.0, 0.0, 0.0))
	await frames(8)
	var pre_poke_pitch := v._upper.rotation.x
	me.poke()
	await frames(5)
	var poke_bottom := v._shaft.transform.inverse() * v._gloves[1].transform
	check(v._upper.rotation.x > pre_poke_pitch + 0.08 and Vector2(poke_bottom.origin.x, poke_bottom.origin.z).length() > 0.12
		and limbs_healthy(me), "poke check lunges forward one-handed with healthy limbs")

	# Directional body bump recoil (hit from front pushes chest back; hit from behind pitches chest forward).
	me.teleport(Vector3.ZERO, 0.0)
	me.skills.reset()
	await frames(8)
	me.skills.bump_dir = Vector2(0.0, -1.0)
	me.skills.bumped = 0.28
	await frames(4)
	var front_hit_pitch := v._upper.rotation.x
	me.teleport(Vector3.ZERO, 0.0)
	me.skills.reset()
	await frames(8)
	me.skills.bump_dir = Vector2(0.0, 1.0)
	me.skills.bumped = 0.28
	await frames(4)
	var rear_hit_pitch := v._upper.rotation.x
	check(rear_hit_pitch > front_hit_pitch + 0.25, "body bump stagger responds directionally to front vs rear impact")

	# Stick lift vs stick lock.
	me.teleport(Vector3.ZERO, 0.0)
	me.skills.reset()
	await frames(8)
	me.skills.stick_lock = 0.36
	await frames(4)
	check(v._blade_pos.y > 0.45 and limbs_healthy(me), "stick lock visibly pops victim stick high")

	# ------------------------------------ multi-stage fall & get-up --
	me.teleport(Vector3.ZERO, 0.0)
	me.skills.reset()
	me.fall = Vector2(0.0, -1.0)
	me.down_length = 1.2
	me.down = 1.2
	var fall_healthy := true
	var head_above_ice := true
	var saw_sprawl_release := false
	var saw_impact_spray := false
	var saw_pushup_knee := false
	for f in 76:
		me.down = maxf(0.0, me.down - 1.0 / 60.0)
		await process_frame
		fall_healthy = fall_healthy and limbs_healthy(me)
		head_above_ice = head_above_ice and v._head.global_position.y > 0.05
		if v._fall_sprawl > 0.7:
			var bot := v._shaft.transform.inverse() * v._gloves[1].transform
			if Vector2(bot.origin.x, bot.origin.z).length() > 0.15:
				saw_sprawl_release = true
		if v._spray.emitting:
			saw_impact_spray = true
		if v._fall_pushup > 0.65 and v._skates[0].position.z > v._skates[1].position.z + 0.35:
			saw_pushup_knee = true
	check(fall_healthy and head_above_ice, "multi-stage fall, slide and get-up keep healthy limbs and head above ice")
	check(saw_sprawl_release, "knocked-down skater releases lower hand and sprawls on the ice")
	check(saw_impact_spray, "ice knockdown impact emits a snow puff")
	check(saw_pushup_knee, "get-up phase plants lead skate and tucks back knee to push up")

	# ---------------------------------------- varied goal celebrations --
	var celly_ok := true
	var celly_hips := []
	var celly_free_release := []
	for style in 4:
		me.teleport(Vector3.ZERO, 0.0)
		me.skills.reset()
		me.celebrating = true
		me.celebrate_style = style
		var min_hip := 9.0
		var max_rel := 0.0
		for f in 36:
			await process_frame
			celly_ok = celly_ok and limbs_healthy(me)
			min_hip = minf(min_hip, v._lean.position.y)
			var bot := v._shaft.transform.inverse() * v._gloves[1].transform
			max_rel = maxf(max_rel, Vector2(bot.origin.x, bot.origin.z).length())
		celly_hips.append(min_hip)
		celly_free_release.append(max_rel)
		me.celebrating = false
	check(celly_ok, "all four goal celebration styles animate with healthy limbs")
	check(celly_hips[1] < celly_hips[0] - 0.18, "one-knee fist pump drops markedly lower than jump celly")
	check(celly_free_release[1] > 0.25 and celly_free_release[3] > 0.25, "knee fist pump and airplane celly free the bottom hand")

	# Teammates in a 4-on-4 goal pick distinct celebration styles.
	game._start(game.Mode.GAME)
	await frames(8)
	game._drop_puck()
	await frames(4)
	game.puck.last_touch = game.home.skaters[0]
	game._on_goal(game.home.target_goal)
	var styles := {}
	for s in game.home.skaters:
		styles[s.celebrate_style] = true
	check(styles.size() == 4, "all four celebrating teammates perform distinct celebration styles")
	check(game.impact_fx._chips.size() >= 40 and game.impact_fx._active.size() >= 2,
		"scoring a goal pops snow chips, frost ring and flash through ImpactFx")
	check(is_equal_approx(Engine.time_scale, 1.0), "visual hitstop never alters Engine.time_scale during scripted tests")

	# ------------------------------------ Pass 1 impact FX & camera punch --
	game.impact_fx.clear()
	seed(4242)
	var expected_rand := randi()
	seed(4242)
	game.impact_fx.snow_burst(Vector3(0.0, 0.0, 12.0), Vector3(0.0, 0.0, -1.0), 1.0)
	game.impact_fx.wood_clang(Vector3(16.0, 0.15, 0.0), Vector3(-1.0, 0.0, 0.0), 1.1)
	game.impact_fx.shot_burst(Vector3.ZERO, Vector3(1.0, 0.0, 0.0), 1.0, true)
	game.impact_fx.check_burst(Vector3(2.0, 0.0, 1.0), 0.9)
	check(randi() == expected_rand, "ImpactFx never perturbs Godot global RNG")
	check(game.impact_fx._chips.size() >= 80 and game.impact_fx._active.size() >= 4,
		"ImpactFx spawns chips, rings and flashes for snow, wood, shots and checks")
	# Flood beyond MAX_CHIPS / MAX_ACTIVE and verify caps hold and decay cleanly to zero.
	for i in 30:
		game.impact_fx.snow_burst(Vector3.ZERO, Vector3.UP, 0.8)
	check(game.impact_fx._chips.size() <= ImpactFx.MAX_CHIPS and game.impact_fx._active.size() <= ImpactFx.MAX_ACTIVE,
		"ImpactFx enforces MAX_CHIPS and MAX_ACTIVE budgets")
	await frames(70)
	check(game.impact_fx.active_count() == 0, "ImpactFx auto-cleans expired chips, rings and flashes")

	# Pond Rules online net_event fallback routes BURST / RING / FLASH to ImpactFx.
	game.arcade = null
	game.net_event(NetSession.Fx.BURST, [Vector3.ZERO, Color.WHITE, 12, 3.0, 0.3, 0.06, 9.5])
	game.net_event(NetSession.Fx.RING, [Vector3.ZERO, Color.GOLD, 1.4, 0.2])
	game.net_event(NetSession.Fx.FLASH, [Vector3.ZERO, Color.GOLD, 1.5])
	check(game.impact_fx._chips.size() == 12 and game.impact_fx._active.size() == 2,
		"online Pond Rules net_event routes BURST, RING and FLASH to ImpactFx")
	game.impact_fx.clear()

	# Directional camera spring recoil punches and settles smoothly back to zero.
	game.camera.shake(0.0)
	game.camera._shake = 0.0
	game.camera.punch(Vector3(1.0, 0.0, 0.0), 0.35)
	await frames(3)
	var peak_offset := Vector2(game.camera.h_offset, game.camera.v_offset).length()
	await frames(40)
	var rest_offset := Vector2(game.camera.h_offset, game.camera.v_offset).length()
	check(peak_offset > 0.015 and rest_offset < 0.005, "camera punch produces crisp directional recoil and settles to rest")

	# ------------------------------------ Pass 2 diegetic readability --
	game._start(game.Mode.GAME)
	await frames(8)
	game._drop_puck()
	for b in game._brains:
		b.stand_down()
	await frames(2)
	var h: Skater = game.human
	var mate: Skater = game.home.skaters[1] if game.home.skaters[0] == h else game.home.skaters[0]
	var hv: SkaterVisual = h.get_node("Visual") as SkaterVisual
	var mv: SkaterVisual = mate.get_node("Visual") as SkaterVisual
	var puck: Puck = game.puck
	h.teleport(Vector3(-2.0, 0.0, 0.0), PI * 0.5)
	mate.teleport(Vector3(4.0, 0.0, 0.2), PI * 0.5)
	for s in game.home.skaters:
		if s != h and s != mate:
			s.teleport(Vector3(-12.0, 0.0, -7.0), PI * 0.5)
	puck.place(h.get_blade_position())
	puck.attach(h)
	await frames(3)
	var m_mat := mv._ring.material_override as ShaderMaterial
	check(mv._ring.visible and int(m_mat.get_shader_parameter(&"mode")) == 3,
		"WYSIWYG pass target shows segmented floor lock brackets on intended teammate")
	# Charging a shot switches player ring to mode 2 (shot charge) and lights tapered sightline.
	h.begin_charge()
	await frames(16)
	var h_mat := hv._ring.material_override as ShaderMaterial
	check(hv._ring.visible and int(h_mat.get_shader_parameter(&"mode")) == 2
		and float(h_mat.get_shader_parameter(&"meter")) > 0.2 and hv._aim_line.visible,
		"charging a shot switches player ring to shot-charge arc and shows tapered sightline")
	h.cancel_charge()
	# Airborne puck shows grounded contact shadow and continuous tapered ribbon trail.
	puck.shoot(Vector3(24.0, 4.2, 0.0), h, false)
	await frames(6)
	check(puck._shadow.visible and is_equal_approx(puck._shadow.global_position.y, 0.012)
		and puck._shadow.scale.x > 1.15,
		"airborne puck projects grounded contact shadow that softens and scales with height")
	check(puck._trail_node.visible and puck._trail_mesh.get_surface_count() == 1,
		"fast shot renders a continuous tapered ribbon trail")
	# Buried puck switches halo into snowbank beacon mode 4.
	puck.place(Vector3(25.0, Puck.REST_Y, 0.0))
	await frames(3)
	var p_mat := puck._halo.material_override as ShaderMaterial
	check(puck.state == Puck.State.BURIED and puck._halo.visible and int(p_mat.get_shader_parameter(&"mode")) == 4,
		"buried puck activates pulsing snowbank beacon ring")

	print("ANIMATION REGRESSION failures=", failed)
	quit(1 if failed else 0)
