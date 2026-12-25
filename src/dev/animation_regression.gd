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


## How far the forearm leaves the top glove from the way its cuff opens, in degrees.
func top_wrist_bend(v: SkaterVisual, top: int) -> float:
	var elbow := v._gloves[top].transform.affine_inverse() * v._forearms[top].position
	elbow.x *= 1.0 if top == 0 else -1.0
	return rad_to_deg((elbow - SkaterVisual.TOP_WRIST).angle_to(SkaterVisual.TOP_CUFF))


## Skating hard through a tight turn each way, one hand on the stick, for the
## usual, the narrowest and the broadest build.
func check_one_hand_turns() -> void:
	game._start(game.Mode.FREE_SKATE)
	await frames(8)
	var me: Skater = game.human
	var v := visual(me)
	me.get_node("Controller").set_physics_process(false)
	var top := 0 if me.stick_side > 0.0 else 1
	var usual := me.look.build
	var worst := 0.0
	var seen := 0
	for build: int in [0, 1, 4]:
		me.look.build = build
		v.apply_look()
		for way: float in [-1.0, 1.0]:
			me.teleport(Vector3(-8, 0, 0), PI * 0.5)
			game.puck.place(Vector3(12, 0, -8.0 * way))
			for f in 170:
				me.intent_move = Vector2.RIGHT.rotated(maxf(0.0, f - 70) * 0.037 * way)
				me.intent_hustle = true
				await process_frame
				if f >= 90 and v._one_hand > 0.999:
					worst = maxf(worst, top_wrist_bend(v, top))
					seen += 1
	me.look.build = usual
	v.apply_look()
	me.intent_move = Vector2.ZERO
	me.intent_hustle = false
	check(seen > 300 and worst < 35.0,
		"leaning through a tight turn either way leaves the top wrist straight (worst %.0f degrees over %d frames)" % [worst, seen])


## The top wrist while the lower hand comes off the stick: as the puck moves
## out of reach at different points in the stride, on a right and a left shot
## and two builds, and straight after a shot.
func check_hand_comes_off() -> void:
	var worst_two := 0.0    # both hands on, striding hard with the puck close by
	var worst_off := 0.0    # from just before the lower hand leaves until it is off
	var worst_shot := 0.0   # the same, when it leaves after a shot
	var striding := 0
	var changing := 0
	var after_shot := 0
	# Which way they shoot, their build, and how many frames late the puck leaves.
	# The last one carries the puck and shoots it instead.
	var runs := [[1.0, 0, 0], [1.0, 0, 16], [1.0, 3, 32], [-1.0, 3, 8], [-1.0, 0, 24], [1.0, 0, -1]]
	for chosen: Array in runs:
		game._start(game.Mode.FREE_SKATE)
		await frames(8)
		var me: Skater = game.human
		var v := visual(me)
		me.get_node("Controller").set_physics_process(false)
		var usual_side := me.stick_side
		var usual_build := me.look.build
		me.stick_side = chosen[0]
		me.look.build = chosen[1]
		v.apply_look()
		me.teleport(Vector3(-13, 0, 0), PI * 0.5)
		game.puck.place(Vector3(12, 0, 8))
		var top := 0 if me.stick_side > 0.0 else 1
		var shooting: bool = chosen[2] < 0
		var leaves: int = 90 + chosen[2]
		var recent: Array[float] = []
		for f in (200 if shooting else leaves + 45):
			me.intent_move = Vector2.RIGHT
			me.intent_hustle = true
			if shooting:
				if f == 40:
					game.puck.place(me.get_blade_position())
					game.puck.attach(me)
				if f == 100 and me.puck != null:
					me.begin_charge()
				if f == 114:
					me.release_shot()
			elif f < leaves:
				game.puck.place(me.global_position + Vector3(1.0, 0, -3.6 * me.stick_side))
			else:
				game.puck.place(Vector3(12, 0, 8))
			await process_frame
			var bend := top_wrist_bend(v, top)
			var late := shooting and f > 114
			if v._one_hand <= 0.0:
				if not shooting and f >= 60:
					worst_two = maxf(worst_two, bend)
					striding += 1
				recent.append(bend)
				if recent.size() > 6:
					recent.pop_front()
			elif v._one_hand < 1.0 and (late or (not shooting and f >= leaves)):
				for earlier in recent:
					bend = maxf(bend, earlier)
				recent.clear()
				if late:
					worst_shot = maxf(worst_shot, bend)
					after_shot += 1
				else:
					worst_off = maxf(worst_off, bend)
					changing += 1
		me.stick_side = usual_side
		me.look.build = usual_build
		v.apply_look()
		me.intent_move = Vector2.ZERO
		me.intent_hustle = false
	check(striding > 100 and worst_two < 38.0,
		"striding hard with both hands on the stick leaves the top wrist straight (worst %.0f degrees over %d frames)" % [worst_two, striding])
	check(changing > 60 and worst_off < 36.0,
		"the top wrist stays straight while the lower hand comes off the stick (worst %.0f degrees over %d frames)" % [worst_off, changing])
	check(after_shot > 10 and worst_shot < 36.0,
		"and when it comes off after a shot (worst %.0f degrees over %d frames)" % [worst_shot, after_shot])


## The top hand while rushing the puck: striding hard with it straight ahead
## and through turns each way, on a right and a left shot and four builds, then
## with the puck held across on the backhand and swept from side to side.
func check_puck_rush() -> void:
	var worst_straight := 0.0
	var sum_straight := 0.0
	var straight := 0
	var worst_turn := 0.0
	var turning := 0
	var sum_back := 0.0
	var high_back := -INF   # how high the top hand rides over the hips on the backhand
	var across := 0
	var jump := 0.0         # the furthest the top hand moves against the hips in one frame
	# Which way they shoot, their build, how hard they turn, and where the puck
	# is held: 0 in front, -1 across on the backhand, 2 swept from side to side.
	var runs := [[1.0, 0, 0.0, 0], [-1.0, 3, 0.0, 0], [1.0, 4, 0.02, 0], [1.0, 0, -0.02, 0],
		[-1.0, 1, 0.02, 0], [1.0, 0, 0.037, 0], [1.0, 0, 0.0, -1], [-1.0, 0, 0.0, 2]]
	for chosen: Array in runs:
		game._start(game.Mode.FREE_SKATE)
		await frames(8)
		var me: Skater = game.human
		var v := visual(me)
		me.get_node("Controller").set_physics_process(false)
		var usual_side := me.stick_side
		var usual_build := me.look.build
		me.stick_side = chosen[0]
		me.look.build = chosen[1]
		v.apply_look()
		var turn: float = chosen[2]
		var held: int = chosen[3]
		me.teleport(Vector3(-13 if turn == 0.0 else -11, 0, -4.5 * signf(turn) if absf(turn) < 0.03 else 0.0), PI * 0.5)
		game.puck.place(Vector3(0, 0, -9.5 if turn > 0.0 else 9.5))
		var top := 0 if me.stick_side > 0.0 else 1
		var last := Vector3.ZERO
		for f in 175:
			me.intent_move = Vector2.RIGHT.rotated(maxf(0.0, f - 4) * turn)
			me.intent_hustle = true
			if held == -1:
				me.stick_input = -me.stick_side
			elif held == 2:
				me.stick_input = me.stick_side * sin(f * 0.105)
			if f == 20:
				game.puck.place(me.get_blade_position())
				game.puck.attach(me)
			await process_frame
			var hand := v._gloves[top].position - v._lean.position
			if f >= 80 and me.puck != null and v._one_hand <= 0.0:
				var bend := top_wrist_bend(v, top)
				if f > 80:
					jump = maxf(jump, hand.distance_to(last))
				if held == -1:
					sum_back += bend
					high_back = maxf(high_back, hand.y)
					across += 1
				elif held == 0 and turn == 0.0:
					worst_straight = maxf(worst_straight, bend)
					sum_straight += bend
					straight += 1
				elif held == 0:
					worst_turn = maxf(worst_turn, bend)
					turning += 1
			last = hand
		me.stick_side = usual_side
		me.look.build = usual_build
		v.apply_look()
		me.stick_input = 0.0
		me.intent_move = Vector2.ZERO
		me.intent_hustle = false
	check(straight > 150 and worst_straight < 48.0 and sum_straight / maxf(1.0, straight) < 26.0,
		"rushing the puck leaves the top wrist straight (worst %.0f degrees, %.0f on average over %d frames)" % [worst_straight, sum_straight / maxf(1.0, straight), straight])
	check(turning > 300 and worst_turn < 58.0,
		"and through a turn toward the puck or away from it (worst %.0f degrees over %d frames)" % [worst_turn, turning])
	check(across > 70 and high_back < 0.30 and sum_back / maxf(1.0, across) < 60.0,
		"with the puck across on the backhand the top hand stays down at the belt (%.2f m over the hips, wrist %.0f degrees on average)" % [high_back, sum_back / maxf(1.0, across)])
	check(jump < 0.14,
		"the top hand never jumps as the puck sweeps from side to side (%.1f cm in a frame at most)" % (100.0 * jump))


## The top wrist through puck protect, dekes, shots, passes, and wide or
## backhand turns at speed.
func check_stick_actions() -> void:
	var worst_protect := 0.0
	var protect_frames := 0
	var worst_wide_turn := 0.0
	var worst_back_turn := 0.0
	var worst_deke_mean := 0.0
	var deke_high := -INF
	var worst_wrist_shot := 0.0
	var worst_slap_fin := 0.0
	var worst_bh_shot := 0.0
	var worst_pass := 0.0

	# 1. Puck protect while sprinting
	game._start(game.Mode.FREE_SKATE)
	await frames(8)
	var me: Skater = game.human
	var v := visual(me)
	me.get_node("Controller").set_physics_process(false)
	me.teleport(Vector3(-12, 0, 0), PI * 0.5)
	game.puck.place(me.get_blade_position())
	game.puck.attach(me)
	var top := 0 if me.stick_side > 0.0 else 1
	for f in 155:
		me.intent_move = Vector2.RIGHT
		me.intent_hustle = true
		me.skills.protect = f >= 80
		await process_frame
		if f >= 80 and me.puck != null and v._one_hand <= 0.0:
			worst_protect = maxf(worst_protect, top_wrist_bend(v, top))
			protect_frames += 1
	me.skills.protect = false

	# 2. Wide forehand and backhand turns into the stick side
	for held: float in [1.0, -1.0]:
		game._start(game.Mode.FREE_SKATE)
		await frames(8)
		me = game.human
		v = visual(me)
		me.get_node("Controller").set_physics_process(false)
		me.teleport(Vector3(-11, 0, -4.5), PI * 0.5)
		game.puck.place(me.get_blade_position())
		game.puck.attach(me)
		for f in 165:
			me.intent_move = Vector2.RIGHT.rotated(maxf(0.0, f - 4) * 0.02)
			me.intent_hustle = true
			me.stick_input = me.stick_side * held
			await process_frame
			if f >= 80 and me.puck != null and v._one_hand <= 0.0:
				var bend := top_wrist_bend(v, top)
				if held > 0.0:
					worst_wide_turn = maxf(worst_wide_turn, bend)
				else:
					worst_back_turn = maxf(worst_back_turn, bend)
		me.stick_input = 0.0

	# 3. Dekes at speed (no flagpole hand-over-head lift or severe wrist break)
	for trick in [SkateSkills.Move.TOE, SkateSkills.Move.LEGS, SkateSkills.Move.SPIN, SkateSkills.Move.TUCK, SkateSkills.Move.KICK]:
		game._start(game.Mode.FREE_SKATE)
		await frames(8)
		me = game.human
		v = visual(me)
		me.get_node("Controller").set_physics_process(false)
		me.teleport(Vector3(-12, 0, 0), PI * 0.5)
		game.puck.place(me.get_blade_position())
		game.puck.attach(me)
		var d_sum := 0.0
		var d_n := 0
		for f in 140:
			me.intent_move = Vector2.RIGHT
			me.intent_hustle = true
			if f == 85 and me.puck != null:
				me.skills.start(me, trick)
			await process_frame
			if f >= 85 and v._one_hand <= 0.0:
				d_sum += top_wrist_bend(v, top)
				d_n += 1
				deke_high = maxf(deke_high, v._gloves[top].position.y - v._lean.position.y)
		worst_deke_mean = maxf(worst_deke_mean, d_sum / maxf(1.0, d_n))

	# 4. Wrist shot, slapshot follow-through, backhand shot, and quick pass at speed
	for spec: Array in [[16, 0.0, 0], [34, 0.0, 1], [14, -1.0, 2], [0, 0.0, 3]]:
		game._start(game.Mode.FREE_SKATE)
		await frames(8)
		me = game.human
		v = visual(me)
		me.get_node("Controller").set_physics_process(false)
		me.teleport(Vector3(-12, 0, 0), PI * 0.5)
		game.puck.place(me.get_blade_position())
		game.puck.attach(me)
		var hold: int = spec[0]
		var kind: int = spec[2]
		for f in 160:
			me.intent_move = Vector2.RIGHT
			me.intent_hustle = true
			me.stick_input = me.stick_side * float(spec[1])
			if kind == 3:
				if f == 85 and me.puck != null:
					me.pass_puck()
			else:
				if f == 85 and me.puck != null:
					me.begin_charge()
				if f == 85 + hold:
					me.release_shot()
			await process_frame
			if f >= 85 and f <= 85 + hold + 35 and v._one_hand <= 0.0:
				var bend := top_wrist_bend(v, top)
				if kind == 0:
					worst_wrist_shot = maxf(worst_wrist_shot, bend)
				elif kind == 1 and f > 85 + hold:
					worst_slap_fin = maxf(worst_slap_fin, bend)
				elif kind == 2:
					worst_bh_shot = maxf(worst_bh_shot, bend)
				elif kind == 3:
					worst_pass = maxf(worst_pass, bend)
		me.stick_input = 0.0

	check(protect_frames > 50 and worst_protect < 45.0,
		"shielding the puck at speed keeps the top wrist straight (worst %.0f degrees over %d frames)" % [worst_protect, protect_frames])
	check(worst_wide_turn < 66.0 and worst_back_turn < 66.0,
		"turning into wide forehand or backhand carries keeps the top wrist controlled (wide %.0f, backhand %.0f degrees)" % [worst_wide_turn, worst_back_turn])
	check(worst_deke_mean < 40.0 and deke_high < 0.66,
		"dekes at speed keep the top hand down and the wrist controlled (worst mean %.0f degrees, peak %.2f m over hips)" % [worst_deke_mean, deke_high])
	check(worst_wrist_shot < 50.0 and worst_slap_fin < 70.0 and worst_bh_shot < 90.0 and worst_pass < 45.0,
		"shots and passes at speed keep the top wrist controlled (wrist %.0f, slap follow %.0f, backhand %.0f, pass %.0f degrees)" % [worst_wrist_shot, worst_slap_fin, worst_bh_shot, worst_pass])


func check_stride() -> void:
	game._start(game.Mode.FREE_SKATE)
	await frames(8)
	var me: Skater = game.human
	var v := visual(me)
	me.get_node("Controller").set_physics_process(false)
	me.teleport(Vector3(-12, 0, -4), PI * 0.5)
	game.puck.place(Vector3(12, 0, 6))
	me.intent_move = Vector2.RIGHT
	me.intent_hustle = true
	var previous := [Vector3.ZERO, Vector3.ZERO]
	var sideways := 0.0
	var skating_time := 0.0
	var grounded := true
	var sleeves_fit := true
	var lift := Vector2.ZERO
	var extension := Vector2.ZERO
	var crossover := false
	var top := 0 if me.stick_side > 0.0 else 1
	var one_handed := 0
	var wrist_bend := 0.0
	var blade_low := INF
	var blade_high := -INF
	for f in 165:
		if f >= 105:
			me.intent_move = Vector2.RIGHT.rotated((f - 105) * 0.037)
		await process_frame
		var lowest := INF
		for i in 2:
			var skate := v._skates[i]
			var height := skate.position.y - SkaterVisual.runner_drop(skate.basis)
			lowest = minf(lowest, height)
			if f > 40 and f < 105 and height < 0.001:
				var across := Vector3.UP.cross(skate.global_basis.z).normalized()
				sideways += absf(across.dot(skate.global_position - previous[i]))
				skating_time += v.get_process_delta_time()
			previous[i] = skate.global_position
			if f < 105:
				lift[i] = maxf(lift[i], height)
				var ankle := skate.transform * (Vector3.UP * SkaterVisual.ANKLE)
				extension[i] = maxf(extension[i], ankle.distance_to(v._thighs[i].position))
			var cuff := -v.rig.get_bone_global_pose(SkaterRig.ELBOW + SkaterRig.SIDE * i).basis.y
			sleeves_fit = sleeves_fit and cuff.normalized().dot(-v._forearms[i].basis.y.normalized()) > 0.999
		grounded = grounded and lowest >= -0.00001 and lowest < 0.004
		if v._one_hand > 0.999:
			if f < 105:
				wrist_bend = maxf(wrist_bend, top_wrist_bend(v, top))
				one_handed += 1
			blade_low = minf(blade_low, v._shaft.position.y)
			blade_high = maxf(blade_high, v._shaft.position.y)
		if f >= 105 and v._skates[0].position.x < v._skates[1].position.x:
			crossover = true
	check(skating_time > 0.5 and sideways / skating_time < 0.32,
		"planted blades track the sprint direction (%.3f m/s sideways)" % (sideways / maxf(0.001, skating_time)))
	check(grounded, "a runner stays on the ice without either blade sinking during pushes and turns")
	check(lift.x > 0.07 and lift.y > 0.07, "each free skate clears the ice during recovery")
	check(extension.x > 0.86 and extension.y > 0.86, "both legs reach full extension during a sprint")
	check(crossover, "turning under power crosses the outside foot over the inside skate")
	check(sleeves_fit, "sleeves bend with both forearms through a sprint and turn")
	check(one_handed > 40 and wrist_bend < 30.0,
		"skating hard with one hand on the stick leaves the top wrist straight (worst %.0f degrees)" % wrist_bend)
	check(blade_low > SkaterVisual.HEEL_HEIGHT - 0.001 and blade_high < 0.16,
		"the blade skims the ice through a one-handed stride (%.2f to %.2f m)" % [blade_low, blade_high])
	var lag := v.cloth_lag()
	var back_drag := lag.dot(-me.velocity.normalized())
	v.step_replay_cloth(0.016)
	check(lag.is_finite() and lag.length() > 0.025 and back_drag > 0.015 and v.cloth_lag().is_finite(),
		"dynamic clothing trails smoothly behind sprinting velocity (%.3f m)" % lag.length())


func run() -> void:
	while current_scene == null:
		await process_frame
	game = current_scene
	seed(612)
	await frames(10)
	await check_stride()
	await check_one_hand_turns()
	await check_hand_comes_off()
	await check_puck_rush()
	await check_stick_actions()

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
	check(v.rig.get_bone_count() == 5 + 2 * SkaterRig.SIDE and v.rig.get_bone_global_pose(SkaterRig.CHEST).basis.is_equal_approx(v._lean.basis * v._upper.basis),
		"full skeleton follows the pelvis and upper body")
	var rest_hip_y := v._lean.position.y
	var rest_skate_span := absf(v._skates[0].position.x - v._skates[1].position.x)
	check(grip_fits(me, true) and limbs_healthy(me), "resting stance keeps natural grip and healthy limbs")

	# ------------------------------------------- top arm hangs into the knob --
	var top_i := 0 if me.stick_side > 0 else 1
	check(v._forearms[top_i].position.y > v._gloves[top_i].position.y,
		"the top elbow rests above the knob so the forearm drops into it")
	me.teleport(Vector3(-15, 0, 3), PI * 0.5)
	p.place(me.get_blade_position())
	p.attach(me)
	me.intent_move = Vector2.RIGHT
	await frames(50)
	var climb := -INF
	var elbow_step := 0.0
	var carry_grip := true
	var knuckles_down := true
	var last_elbow := v._forearms[top_i].position - v._upper_arms[top_i].position
	for f in 100:
		await process_frame
		var forearm := v._forearms[top_i]
		var wrist := forearm.transform * (Vector3.DOWN * SkaterVisual.FOREARM)
		climb = maxf(climb, rad_to_deg(asin(clampf((wrist.y - forearm.position.y) / SkaterVisual.FOREARM, -1.0, 1.0))))
		var elbow := forearm.position - v._upper_arms[top_i].position
		elbow_step = maxf(elbow_step, elbow.distance_to(last_elbow))
		last_elbow = elbow
		carry_grip = carry_grip and grip_fits(me) and limbs_healthy(me)
		# Top glove holds overhand (padded backhand forward/up, palm hidden
		# against the knob); lower glove stays palm-up (knuckles toward ice).
		var top_back := v._gloves[top_i].basis.z
		var low_knuck := v._gloves[1 - top_i].basis.z
		knuckles_down = knuckles_down \
			and top_back.y > 0.2 and top_back.dot(v._shaft.basis.z) > 0.5 \
			and low_knuck.y < -0.3 and low_knuck.dot(v._shaft.basis.z) < -0.5
	check(me.puck == p and carry_grip, "both hands keep their grip through a carry at speed")
	check(knuckles_down, "top hand stays overhand and bottom knuckles face the ice through the stride")
	check(climb < 32.0, "the top forearm does not climb up to the knob during a carry (%.0f degrees)" % climb)
	check(elbow_step < 0.09, "the top elbow swings without jumping during a carry (%.3f m a frame)" % elbow_step)
	me.intent_move = Vector2.ZERO
	me.teleport(Vector3.ZERO, 0.0)
	p.place(me.get_blade_position())
	p.attach(me)
	await frames(12)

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
	# Charging a slapshot activates focused Strain expression.
	me.teleport(Vector3.ZERO, 0.0)
	me.skills.reset()
	p.place(me.get_blade_position())
	p.attach(me)
	me.begin_charge()
	await frames(22)
	check(float(v.expression_state().strain) > 0.55, "charging a heavy shot engages focused Strain facial expression")
	me.cancel_charge()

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
	check(float(v.expression_state().grimace) > 0.55, "body-check impact triggers Grimace wince expression")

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
	me.celebrating = true
	await frames(14)
	check(float(v.expression_state().cheer) > 0.55, "goal celebrations trigger roaring Cheer facial expression")
	me.celebrating = false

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

	# Broadcast presentation: pre-game matchup weather bar, club-crested goal card & 2-angle replay cuts.
	game.hud.show_banner("LAKE NOKOMIS", "MINNEAPOLIS", 2.0, Hud.ICE)
	game.hud.show_matchup(game.home, game.away, Pond.named(Pond.Id.NOKOMIS).weather_line)
	var matchup_ok: bool = game.hud._matchup_bar.visible and "GOLDEN HOUR" in game.hud._matchup_weather.text
	game.hud.hide_banner()
	matchup_ok = matchup_ok and not game.hud._matchup_bar.visible
	game.hud.show_goal_card("GOAL  •  LOONS", "#7 LINDGREN  •  SLAP  •  68 MPH", game.home.color, game.home.name)
	var card_ok: bool = game.hud._goal_card.visible and game.hud._goal_badge.visible and game.hud._goal_crest.texture != null
	game.hud.hide_goal_card()
	check(matchup_ok and card_ok,
		"broadcast matchup weather strip and crested lower-third goal card render and hide cleanly")
	game.camera.focus_goal(game.home.target_goal.global_position, 1.95, h)
	var celly_cam_ok: bool = game.camera._goal_scorer == h
	game.camera.clear_goal_focus()
	game._replay.reset()
	game._replay.recording = true
	await frames(24)
	game._replay.recording = false
	var started_rep: bool = game._replay.start(game.home.target_goal.global_position, h)
	await frames(6)
	var saw_cut0: bool = game._replay.angle_index() == 0 and "ICE-LEVEL" in game._replay.angle_label()
	var saw_cut1 := false
	for _r in 120:
		await process_frame
		if game._replay.angle_index() == 1 and "GOAL-LINE" in game._replay.angle_label():
			saw_cut1 = true
			break
	game._replay.stop()
	check(celly_cam_ok and started_rep and saw_cut0 and saw_cut1,
		"celebration scorer push-in and two-angle slow-mo broadcast replay cut from ice-level to goal-line")

	print("ANIMATION REGRESSION failures=", failed)
	quit(1 if failed else 0)
