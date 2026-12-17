extends "res://src/dev/local_regression.gd"
## Checks on how the computer plays: team shape, reading the scoreboard,
## passing decisions, shot blocking and getting around the goal.
## godot --headless --fixed-fps 60 --path . --script src/dev/ai_regression.gd

const J := TeamBrain.Job

var p: Puck
var us: Team       # home, attacks +X
var them: Team     # away, attacks -X
var ours: TeamBrain
var theirs: TeamBrain


## A fresh computer-against-computer game with the puck in play and nobody moving.
func fresh(home_club := 0, away_club := 1, skill := 0.94) -> void:
	game._club = home_club
	game._rival = away_club
	game.ai_skill = skill
	game._start(game.Mode.GAME, false)
	while game.phase != game.Phase.PLAY:
		await process_frame
	game.rink.set_goals_armed(false)
	game.clock = 170.0
	p = game.puck
	us = game.home
	them = game.away
	ours = game._brains[0]
	theirs = game._brains[1]


## Stand skaters at spots given as [x, z] pairs, facing the way they attack.
func line_up(team: Team, spots: Array) -> void:
	for i in spots.size():
		team.skaters[i].teleport(Vector3(spots[i][0], 0, spots[i][1]), PI * 0.5 * team.attack_dir)


func give(skater: Skater) -> void:
	p.place(skater.get_blade_position())
	p.attach(skater)
	skater._settle_time = 0.0


func count(brain: TeamBrain, job: TeamBrain.Job) -> int:
	var n := 0
	for skater in brain.team.skaters:
		if brain.job_of(skater) == job:
			n += 1
	return n


func run() -> void:
	while current_scene == null:
		await process_frame
	game = current_scene
	seed(77)
	await frames(10)

	# ---- every club is its own problem ----
	var names := {}
	var lineups_ok := true
	for i in Team.CLUBS.size():
		var club := Team.club(i)
		names[club.style.name] = true
		lineups_ok = lineups_ok and club.style.roles.size() == 4
	check(names.size() == Team.CLUBS.size() and lineups_ok, "eight clubs, eight styles, four skaters each")
	await fresh(2, 6)
	check(us.skaters[0].skills.role == SkateSkills.Role.SPEEDSTER and them.skaters[0].skills.role == SkateSkills.Role.PLAYMAKER,
		"computer skaters come from the club's lineup")
	check(ours._style == us.style and ours._style.tempo > 0.9 and theirs._style.passing > 0.8, "each brain plays its club's style")

	# ---- shape with the puck ----
	await fresh()
	theirs.stand_down()
	line_up(us, [[-2, 0], [-6, -5], [-6, 5], [-13, 0]])
	line_up(them, [[8, 0], [10, -5], [10, 5], [16, 0]])
	give(us.skaters[0])
	await frames(20)
	check(count(ours, J.CARRY) == 1 and count(ours, J.SAFETY) == 1 and count(ours, J.SUPPORT) == 2,
		"attack: one carries, two support, one trails")
	var spots := {}
	for skater in us.skaters:
		if ours.job_of(skater) == J.SUPPORT:
			spots[ours._order(skater).spot] = true
	check(spots.size() == 2, "the two support skaters take different spots")
	var trailer: Skater
	for skater in us.skaters:
		if ours.job_of(skater) == J.SAFETY:
			trailer = skater
	check(trailer == us.skaters[3], "the skater who was back stays back")

	# ---- shape without it ----
	await fresh()
	theirs.stand_down()
	line_up(us, [[6, 0], [2, -5], [2, 6], [-13, 0]])
	line_up(them, [[-4, 0], [-9, -6], [-10, 6], [8, 0]])
	give(them.skaters[0])
	await frames(15)
	check(count(ours, J.PRESSURE) == 1 and count(ours, J.GUARD) == 1 and count(ours, J.MARK) == 2,
		"defence: one on the puck, one home, two marking")
	var marks := {}
	for skater in us.skaters:
		if ours.job_of(skater) == J.MARK:
			marks[ours._order(skater).mark] = true
	check(marks.size() == 2 and not marks.has(them.skaters[0]), "markers pick up different opponents, not the carrier")
	them.skaters[0]._settle_time = 6.0   # nobody can take it off them for now
	await frames(200)
	var own_goal := us.own_goal.global_position
	var goal_side := true
	for skater in us.skaters:
		if ours.job_of(skater) == J.MARK:
			var man: Skater = ours._order(skater).mark
			goal_side = goal_side and skater.global_position.distance_to(own_goal) < man.global_position.distance_to(own_goal)
	check(goal_side, "markers get goal-side of their check")
	var guard: Skater
	for skater in us.skaters:
		if ours.job_of(skater) == J.GUARD:
			guard = skater
	var to_puck := (p.global_position - own_goal).normalized()
	var to_guard := (guard.global_position - own_goal).normalized()
	check(guard != null and to_puck.dot(to_guard) > 0.9 and guard.global_position.distance_to(own_goal) < 5.0,
		"the last skater back sits between the puck and the goal")

	# ---- reading the scoreboard ----
	await fresh()
	theirs.stand_down()
	line_up(us, [[6, 0], [2, -5], [2, 6], [-13, 0]])
	line_up(them, [[12, 0], [9, -6], [8, 6], [16, 0]])
	give(them.skaters[0])
	them.skaters[0]._settle_time = 8.0
	us.score = 0
	them.score = 1
	game.clock = 30.0
	await frames(15)
	check(ours.plan == TeamBrain.Plan.ALL_OUT and count(ours, J.GUARD) == 0 and count(ours, J.PRESSURE) >= 2,
		"trailing late: nobody stays back and two go at the puck")
	theirs.active = true
	theirs._think_at = 0.0
	await frames(4)
	check(theirs.plan == TeamBrain.Plan.LOCK_DOWN and count(theirs, J.GUARD) == 1 and count(theirs, J.SAFETY) == 1,
		"leading late: two stay back even with the puck")
	theirs.stand_down()
	game.clock = 120.0
	await frames(15)
	check(ours.plan == TeamBrain.Plan.NORMAL and count(ours, J.GUARD) == 1, "plenty of time left: normal shape")
	game.clock = 30.0
	ours.skill = 0.18
	await frames(15)
	check(ours.plan == TeamBrain.Plan.NORMAL, "a rookie side doesn't play the scoreboard")

	# ---- choosing a pass ----
	await fresh()
	theirs.stand_down()
	ours.stand_down()
	line_up(us, [[-5, 0], [5, 0], [-14, -8], [-14, 8]])
	line_up(them, [[16, -9], [16, 9], [17, -6], [17, 6]])
	give(us.skaters[0])
	var start := p.global_position
	check(ours._pass_kind(start, us.skaters[1]) == Skater.Pass.FLAT, "open lane: pass along the ice")
	them.skaters[0].teleport(Vector3(0, 0, 0.4), 0)
	check(ours._pass_kind(start, us.skaters[1]) == Skater.Pass.SAUCER, "stick in the middle of the lane: saucer over it")
	them.skaters[0].teleport(Vector3(4.2, 0, 0.4), 0)
	check(ours._pass_kind(start, us.skaters[1]) == -1, "checker on the receiver: no pass")
	ours.skill = 0.2
	them.skaters[0].teleport(Vector3(0, 0, 0.4), 0)
	seed(5)
	check(ours._pass_kind(start, us.skaters[1]) != Skater.Pass.SAUCER, "rookies don't have the saucer pass")
	ours.skill = 0.94
	line_up(us, [[-5, 8], [7, 8.5], [-14, -8], [-14, 0]])
	them.skaters[0].teleport(Vector3(1, 0, 8.3), 0)
	them.skaters[1].teleport(Vector3(6.4, 0, 6.6), 0)
	give(us.skaters[0])
	check(ours._pass_kind(p.global_position, us.skaters[1]) == Skater.Pass.BANK, "lane and landing both covered near the bank: off the snow")

	# ---- moving it under pressure ----
	await fresh()
	theirs.stand_down()
	us.style.flair = 0.0
	line_up(us, [[-2, 0], [-1, 7], [-7, -6], [-13, 0]])
	line_up(them, [[5, 0], [16, -9], [16, 9], [17, 0]])
	give(us.skaters[0])
	var checker: Skater = them.skaters[0]
	var passes_before := us.passes
	for i in 90:
		var to := us.skaters[0].global_position - checker.global_position
		checker.intent_move = Vector2(to.x, to.z).normalized()
		checker.intent_hustle = true
		await process_frame
		if us.passes > passes_before:
			break
	check(us.passes > passes_before and them.steals == 0, "carrier moves the puck before the checker arrives")
	await frames(70)
	check(p.carrier != null and p.carrier.team == us, "and a teammate collects it")

	# ---- receiving ----
	await fresh()
	theirs.stand_down()
	line_up(us, [[-6, -3], [4, 4], [-12, -8], [-14, 0]])
	line_up(them, [[17, -9], [17, 9], [18, -6], [18, 6]])
	give(us.skaters[0])
	us.skaters[0].pass_to(us.skaters[1], 0.3, Skater.Pass.SAUCER)
	await frames(9)
	check(ours.job_of(us.skaters[1]) == J.RECEIVE, "the target of a pass knows it is coming")
	var caught := false
	for i in 90:
		await process_frame
		caught = caught or p.carrier == us.skaters[1]
	check(caught, "receiver gets under a saucer pass and catches it")

	# ---- defenders need a moment to read a pass ----
	await fresh(0, 1, 0.6)
	ours.stand_down()
	line_up(us, [[-6, -3], [4, 4], [-12, -8], [-14, 0]])
	line_up(them, [[-2, -3], [8, 3], [9, -6], [16, 0]])
	give(us.skaters[0])
	await frames(12)
	var marker_job := theirs.job_of(them.skaters[1])
	us.skaters[0].pass_to(us.skaters[1], 0.3)
	await frames(4)
	check(theirs.job_of(them.skaters[0]) == J.PRESSURE and theirs.job_of(them.skaters[1]) == marker_job,
		"defenders are still playing the passer just after the puck leaves")

	# ---- blocking shots ----
	await fresh()
	ours.stand_down()
	them.style.physical = 1.0
	theirs.skill = 1.0
	var went_down := 0
	var blocked := 0
	for attempt in 6:
		line_up(us, [[9, 0.3], [-6, -8], [-6, 8], [-14, 0]])
		# One checker stands rooted nearby so the skater at home is the guard.
		line_up(them, [[-10, 9], [-10, -9], [6, -4], [16, 0]])
		for skater in them.skaters:
			skater.frozen = skater != them.skaters[3]
		give(us.skaters[0])
		await frames(30)
		var blocks_before: int = them.tally.get("blocks", 0)
		us.skaters[0].intent_move = Vector2(1, 0)
		us.skaters[0].begin_charge()
		var seen := false
		for i in 30:
			await process_frame
			seen = seen or them.skaters[3].skills.blocking
		us.skaters[0].release_shot()
		for i in 40:
			await process_frame
			seen = seen or them.skaters[3].skills.blocking
		went_down += int(seen)
		blocked += int(int(them.tally.get("blocks", 0)) > blocks_before)
	check(went_down >= 3, "the last skater back goes down in front of a wind-up (%d of 6)" % went_down)
	check(blocked >= 2, "and the shot hits them (%d of 6)" % blocked)
	theirs.skill = 0.0
	seed(9)
	line_up(us, [[9, 0.3], [-6, -8], [-6, 8], [-14, 0]])
	line_up(them, [[-10, 9], [-10, -9], [6, -4], [16, 0]])
	give(us.skaters[0])
	await frames(30)
	us.skaters[0].begin_charge()
	var rookie_blocks := false
	for i in 30:
		await process_frame
		rookie_blocks = rookie_blocks or them.skaters[3].skills.blocking
	us.skaters[0].cancel_charge()
	check(not rookie_blocks, "a rookie guard just stands there")

	# ---- the goal is in the way ----
	await fresh()
	theirs.stand_down()
	line_up(us, [[15.5, 0], [-6, -8], [-6, 8], [-14, 0]])
	line_up(them, [[-10, 9], [-10, -9], [-8, 0], [-12, 5]])
	for skater in them.skaters:
		skater.frozen = true
	p.place(Vector3(20.2, 0, -0.4))
	var fetched := false
	for i in 300:
		await process_frame
		fetched = fetched or (p.carrier != null and p.carrier.team == us)
	check(fetched, "a puck behind the goal is fetched by going around it")
	check(ours._crosses_box(Vector3(15, 0, 0), Vector3(21, 0, 0), Vector3(18.7, 0, 0), 0.8, 1.7)
		and not ours._crosses_box(Vector3(15, 0, 3), Vector3(21, 0, 3), Vector3(18.7, 0, 0), 0.8, 1.7), "box crossing test")

	# ---- a whole game doesn't stall ----
	await fresh(4, 3, 0.6)
	game.rink.set_goals_armed(true)
	var idle := 0.0
	var worst := 0.0
	var last := p.global_position
	for i in 1500:
		await process_frame
		if game.phase == game.Phase.PLAY and p.global_position.distance_to(last) < 0.02:
			idle += 1.0 / 60.0
		else:
			idle = 0.0
		worst = maxf(worst, idle)
		last = p.global_position
	check(worst < 3.0, "the puck never sits untouched for three seconds (longest %.1f s)" % worst)
	check(us.passes + them.passes + us.shots + them.shots >= 5, "25 seconds of play has passes and shots")

	print("AI REGRESSION failures=", failed)
	quit(int(failed > 0))
