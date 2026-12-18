extends "res://src/dev/regression.gd"
## Arcade rules: the setup row, the heat meter, big hits, the six specials, the
## double for a long shot, and that none of it leaks into a game by pond rules.
## godot --headless --fixed-fps 60 --path . --script src/dev/arcade_regression.gd --quit-after 9000

const SAVE := "user://arcade_test.cfg"
const R := SkateSkills.Role

var p: Puck
var us: Team       # home, attacks +X
var them: Team     # away, attacks -X
var rules: Arcade


func frames(n: int = 3) -> void:
	for i in n:
		await process_frame


## Game time, at the fixed sixty frames a second the suites run at.
func seconds(time: float) -> void:
	for i in roundi(time * 60.0):
		await process_frame


## A fresh computer-against-computer game with the puck live and nobody moving.
func fresh(arcade_rules: bool) -> void:
	game._rules = 1 if arcade_rules else 0
	game._club = 0
	game._rival = 1
	game._start(game.Mode.GAME, false)
	while game.phase != game.Phase.PLAY:
		await process_frame
	for brain in game._brains:
		brain.stand_down()
	game.clock = 170.0
	p = game.puck
	us = game.home
	them = game.away
	rules = game.arcade
	p.place(Vector3(0, 0, 9.5))
	for team: Team in [us, them]:
		for i in team.skaters.size():
			var skater: Skater = team.skaters[i]
			skater.skills.role = R.TWO_WAY
			# Out of the way along the far side until a check needs them.
			stand(skater, -team.attack_dir * (12.0 + i * 2.0), -9.0)
	await frames(2)


func stand(skater: Skater, x: float, z: float, facing_x := 0.0) -> void:
	var way := skater.team.attack_dir if facing_x == 0.0 else facing_x
	skater.teleport(Vector3(x, 0, z), PI * 0.5 * way)
	skater.velocity = Vector3.ZERO


func give(skater: Skater) -> void:
	p.place(skater.get_blade_position())
	p.attach(skater)
	skater._settle_time = 0.0


func fill(team: Team) -> void:
	rules.add_heat(team, Arcade.FULL)


func run() -> void:
	while current_scene == null:
		await process_frame
	game = current_scene
	seed(1010)
	await frames(12)
	var hud: Hud = game.hud

	# ---------------------------------------------------------- pond rules first --
	check(game._rules == 0 and game.arcade == null and Arcade.live == null and not hud.heat_shown(),
		"the game opens on pond rules with nothing arcade running")
	await fresh(false)
	check(game.arcade == null and Arcade.live == null and not hud.heat_shown(), "a pond rules game has no arcade")
	var hitter: Skater = us.skaters[0]
	var target: Skater = them.skaters[0]
	stand(hitter, 0, 0)
	stand(target, 1.0, 0)
	give(target)
	hitter.velocity = Vector3(9, 0, 0)
	hitter.skills.contact(hitter, false)
	await frames(2)
	check(hitter.skills.bump > 0.0 and target.down == 0.0 and not target.helpless() and target.puck == null,
		"pond rules: a hard bump frees the puck and leaves them standing")
	# A long shot is worth one goal.
	var shooter: Skater = us.skaters[1]
	stand(shooter, -6.0, 0)
	give(shooter)
	shooter.begin_charge()
	await frames(4)
	shooter.release_shot()
	await frames(1)
	check(p.blaze == 0.0 and game._shot_from.x < 0.0, "pond rules: no shot catches fire")
	p.global_position = us.target_goal.to_global(Vector3(-0.3, 0.02, Goal.MOUTH_OFFSET))
	p.velocity = Vector3.ZERO
	await frames(3)
	check(us.score == 1 and not us.tally.has("doubles"), "pond rules: a goal from their own half counts once")

	# ---------------------------------------------------------------- the menu --
	game._title()
	await frames(6)
	await tap(KEY_ENTER)
	await tap(KEY_ENTER)
	check(game.menu.page == Clubhouse.Page.SETUP and game.menu.rows.size() == 6 and game.menu.rows[4] == "RULES|POND RULES",
		"game setup has a rules row")
	for i in 4:
		await tap(KEY_DOWN)
	check(game.menu.scout.begins_with("POND RULES|"), "the rules row says what pond rules are")
	await tap(KEY_RIGHT)
	check(game._rules == 1 and game.menu.rows[4] == "RULES|ARCADE" and game.menu.scout.begins_with("ARCADE|")
		and game.locker.rules == 1, "right picks arcade and it is remembered")
	await snap("arcade_setup")
	await tap(KEY_RIGHT)
	check(game._rules == 0 and game.menu.rows[4] == "RULES|POND RULES", "and wraps back to pond rules")
	await tap(KEY_ENTER)
	check(game._rules == 1 and game.menu.page == Clubhouse.Page.SETUP, "enter on the row changes it too")
	await tap(KEY_ESCAPE)
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	check(game.menu.page == Clubhouse.Page.SETUP and game.menu.rows.size() == 4 and game.menu.rows[2] == "RULES|ARCADE"
		and game.menu.rows[3] == "DRAW BRACKET", "the cup can be played by arcade rules")
	await tap(KEY_ESCAPE)
	await tap(KEY_UP)
	var keeper := Locker.new()
	keeper.path = SAVE
	keeper.rules = 1
	keeper.save()
	var reader := Locker.new()
	reader.path = SAVE
	check(reader.load_file() and reader.rules == 1, "the rules picked are saved with the locker")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	var guide := FieldGuide.pages(false)
	check(guide.size() == 5 and guide[4][0] == "ARCADE RULES", "the field guide has an arcade page")

	# A solo arcade game from the menu: the player fires the special.
	await tap(KEY_ENTER)
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	check(game.mode == game.Mode.GAME and game.arcade != null and Arcade.live == game.arcade and hud.heat_shown()
		and game.human != null, "dropping the puck starts an arcade game with heat meters")
	while game.phase != game.Phase.PLAY:
		await process_frame
	rules = game.arcade
	us = game.home
	them = game.away
	await seconds(1.0)
	check(rules.heat(us) > 0.5 and rules.heat(them) > 0.5 and rules.heat(us) < 30.0, "heat builds while the puck is live")
	await snap("arcade_game")
	await tap(KEY_X)
	check(not us.tally.has("specials") and rules.heat(us) > 0.0, "the special does nothing until the meter is full")
	fill(us)
	fill(them)
	await frames(2)
	check(rules.ready(us) and hud._heat_notes[0].text == "COLD SNAP READY" and hud._heat_bars[0].value == 1.0,
		"a full meter names the player's special")
	await snap("arcade_ready")
	for brain in game._brains:
		brain.stand_down()
	await seconds(0.5)
	check(rules.ready(us) and not us.tally.has("specials"), "the computer leaves a person's special alone")
	await tap(KEY_X)
	check(us.tally.get("specials", 0) == 1 and rules.heat(us) < Arcade.HEAT["steal"] + 2.0 and hud._heat_notes[0].text == "",
		"X fires the special and empties the meter")
	await snap("arcade_special")

	# ------------------------------------------------------------------- heat --
	await fresh(true)
	check(rules != null and Arcade.live == rules and rules.heat(us) < 1.0, "a new game starts with empty meters")
	var filled := [0]
	rules.charged.connect(func(_team: Team) -> void: filled[0] += 1)
	var before := rules.heat(us)
	rules.earn(us, "steal")
	check(is_equal_approx(rules.heat(us) - before, Arcade.HEAT["steal"]) and not rules.ready(us), "a steal adds heat")
	rules.add_heat(us, 500.0)
	rules.add_heat(us, 500.0)
	check(rules.heat(us) == Arcade.FULL and rules.ready(us) and filled[0] == 1, "the meter stops at full and says so once")
	check(rules.heat(them) < 2.0, "each team has its own meter")
	rules._heat[us] = 0.0
	check(not rules.use(us.skaters[0]) and not us.tally.has("specials"), "no special without a full meter")

	# --------------------------------------------------------------- big hits --
	hitter = us.skaters[0]
	target = them.skaters[0]
	stand(hitter, 0, 0)
	stand(target, 1.0, 0)
	hitter.velocity = Vector3(1.5, 0, 0)
	hitter.skills.contact(hitter, false)
	await frames(2)
	check(hitter.skills.bump > 0.0 and target.down == 0.0, "arcade: a bump with nothing behind it is still a bump")
	stand(hitter, 0, 0)
	stand(target, 1.3, 0, 1.0)
	give(target)
	before = rules.heat(us)
	hitter.velocity = Vector3(9, 0, 0)
	hitter.skills.contact(hitter, false)
	await frames(2)
	check(target.down > 0.0 and target.helpless() and target.puck == null and p.carrier != target
		and target.velocity.x > 3.0, "arcade: a check at speed puts them on the ice and frees the puck")
	check(rules.heat(us) - before >= Arcade.HEAT["hit"] + Arcade.HEAT["steal"] - 0.5 and us.tally.get("big_hits", 0) == 1
		and them.tally.get("knocked_down", 0) == 1, "the hit and the steal both add heat")
	target.begin_charge()
	target.poke()
	target.intent_move = Vector2(-1, 0)
	var lying := target.global_position
	await seconds(0.5)
	check(not target.is_charging() and target._poke_time <= 0.0 and target.global_position.x >= lying.x,
		"a skater who is down can't skate, shoot or poke")
	var visual := target.get_node("Visual") as Node3D
	check(visual.global_basis.y.y < 0.6, "and is drawn lying on the ice")
	await snap("arcade_down")
	check(not rules.knock_down(target, hitter, Vector3(3, 0, 0)), "nobody is flattened twice at once")
	await seconds(Arcade.DOWN_SECONDS)
	check(target.down == 0.0 and not target.helpless() and target.steady > 0.0, "they get back up")
	check(not rules.knock_down(target, hitter, Vector3(3, 0, 0)), "and can't be flattened again straight away")
	await seconds(Arcade.STEADY_SECONDS + 0.1)
	check(target.steady == 0.0 and rules.knock_down(target, hitter, Vector3(3, 0, 0)), "until they have their feet")
	stand(target, 1.3, 0)
	check(target.down == 0.0 and target.steady == 0.0, "a face-off puts everyone back on their skates")

	# ------------------------------------------------------------- the specials --
	var user: Skater = us.skaters[0]
	var near: Skater = them.skaters[0]
	var close: Skater = them.skaters[1]
	var far: Skater = them.skaters[2]

	# Cold Snap.
	user.skills.role = R.TWO_WAY
	stand(user, 0, 0)
	stand(near, 3.0, 0)
	stand(close, -2.0, 4.0)
	stand(far, 14.0, 0)
	give(near)
	fill(us)
	check(rules.wants(user), "the computer would use cold snap with the carrier in reach")
	check(rules.use(user) and rules.heat(us) < Arcade.HEAT["steal"] + 1.0 and us.tally.get("specials", 0) == 1, "cold snap fires and empties the meter")
	check(near.iced > 0.0 and close.iced > 0.0 and far.iced == 0.0 and near.puck == null, "it freezes those close by, and the puck comes free")
	near.intent_move = Vector2(1, 0)
	var held := near.global_position
	await seconds(0.6)
	check(near.helpless() and near.global_position.distance_to(held) < 0.05, "a frozen skater stays put")
	await snap("arcade_cold_snap")
	await seconds(Arcade.COLD_SECONDS)
	check(near.iced == 0.0 and not near.helpless(), "and thaws")

	# Cannon.
	user.skills.role = R.SNIPER
	stand(user, 4.0, 0)
	stand(near, 8.0, 0, 1.0)
	stand(close, -14.0, 6.0)
	give(user)
	fill(us)
	check(rules.wants(user) and rules.use(user) and user.cannon > 0.0, "cannon loads the stick")
	user.begin_charge()
	await frames(3)
	user.release_shot()
	await frames(1)
	var cannon_speed := p.velocity.length()
	check(p.blaze == 1.0 and user.cannon == 0.0 and user.skills.shot == "CANNON" and cannon_speed > user.shot_speed_max * 1.4,
		"the next shot is a cannon: %d m/s" % roundi(cannon_speed))
	await seconds(0.25)
	check(near.down > 0.0 and near.puck == null and p.state == Puck.State.FREE and p.global_position.x > 8.5,
		"it goes through a skater in the way")
	await snap("arcade_cannon")

	# Rally.
	await seconds(2.0)
	user.skills.role = R.PLAYMAKER
	stand(user, 0, 0)
	give(user)
	fill(us)
	var plain := rules.pace(user)
	check(rules.wants(user) and rules.use(user), "rally fires with the puck")
	var lifted := true
	for mate in us.skaters:
		lifted = lifted and mate.rally > 0.0 and is_equal_approx(rules.pace(mate), Arcade.PACE * Arcade.RALLY_PACE)
	check(lifted and plain == Arcade.PACE and them.skaters[0].rally == 0.0, "the whole team is quicker, and only that team")
	await seconds(Arcade.RALLY_SECONDS + 0.1)
	check(user.rally == 0.0 and rules.pace(user) == Arcade.PACE, "and it wears off")

	# Jets.
	user.skills.role = R.SPEEDSTER
	p.place(Vector3(0, 0, 9.5))
	stand(user, -8.0, 0)
	stand(near, -2.0, 0)
	fill(us)
	check(rules.use(user) and user.jets > 0.0 and is_equal_approx(rules.pace(user), Arcade.PACE * Arcade.JETS_PACE), "jets fire")
	user.intent_move = Vector2(1, 0)
	user.intent_hustle = true
	var top := 0.0
	for i in 150:
		await process_frame
		top = maxf(top, user.velocity.length())
	check(top > user.hustle_speed * 1.3, "jets are far quicker than a skater can hustle: %.1f m/s" % top)
	check(near.down > 0.0 or them.tally.get("knocked_down", 0) >= 3, "and bowl over whoever is in the way")
	user.intent_move = Vector2.ZERO
	user.intent_hustle = false

	# Ghost.
	await seconds(2.5)
	user.skills.role = R.DANGLER
	stand(user, 0, 0)
	stand(near, -1.2, 0, 1.0)
	give(user)
	fill(us)
	check(rules.wants(user) and rules.use(user) and user.ghost > 0.0, "ghost fires with a defender on them")
	near.velocity = Vector3(9, 0, 0)
	near.skills.contact(near, false)
	near.poke()
	await seconds(0.3)
	check(user.puck == p and user.down == 0.0 and not rules.knock_down(user, near, Vector3(4, 0, 0)),
		"a ghost can't be checked, stripped or knocked down")
	var faded := false
	for part in rules._rigs[user].parts:
		faded = faded or part.transparency > 0.5
	check(faded, "and is drawn see-through")
	await snap("arcade_ghost")
	await seconds(Arcade.GHOST_SECONDS)
	check(user.ghost == 0.0 and rules.knock_down(user, near, Vector3(4, 0, 0)), "until it wears off")

	# Avalanche.
	await seconds(2.6)
	user.skills.role = R.GRINDER
	p.place(Vector3(0, 0, 9.5))
	stand(user, 0, 0)
	stand(near, 2.0, 1.0)
	stand(close, -3.0, -2.0)
	stand(far, 12.0, 0)
	stand(us.skaters[1], 1.5, -1.5)
	fill(us)
	check(rules.wants(user) and rules.use(user), "avalanche fires with two of them close")
	check(near.down > 0.0 and close.down > 0.0 and far.down == 0.0 and us.skaters[1].down == 0.0 and near.velocity.x > 2.0,
		"it throws everyone close on the other team outward")
	await snap("arcade_avalanche")
	check(us.tally.get("specials", 0) == 6, "six roles, six specials")

	# ------------------------------------------------------------- long shots --
	await seconds(3.0)
	game.rink.set_goals_armed(true)
	shooter = us.skaters[1]
	stand(shooter, -6.0, 0)
	give(shooter)
	shooter.begin_charge()
	await frames(4)
	shooter.release_shot()
	await frames(1)
	p.global_position = us.target_goal.to_global(Vector3(-0.3, 0.02, Goal.MOUTH_OFFSET))
	p.velocity = Vector3.ZERO
	before = rules.heat(them)
	await frames(3)
	check(us.score == 2 and us.tally.get("doubles", 0) == 1, "arcade: a goal from their own half counts double")
	check(rules.heat(them) - before >= Arcade.HEAT["conceded"] - 0.5, "being scored on fills the other team's meter")
	while game.phase != game.Phase.PLAY:
		await process_frame
	for brain in game._brains:
		brain.stand_down()
	shooter = us.skaters[1]
	stand(shooter, 9.0, 0)
	give(shooter)
	shooter.begin_charge()
	await frames(4)
	shooter.release_shot()
	await frames(1)
	p.global_position = us.target_goal.to_global(Vector3(-0.3, 0.02, Goal.MOUTH_OFFSET))
	p.velocity = Vector3.ZERO
	await frames(3)
	check(us.score == 3, "and one from the attacking half counts once")

	# ------------------------------------------------- the computer plays arcade --
	seed(44)
	game._rules = 1
	game._start(game.Mode.GAME, false)
	while game.phase != game.Phase.PLAY:
		await process_frame
	rules = game.arcade
	us = game.home
	them = game.away
	fill(us)
	fill(them)
	await seconds(45.0)
	var used: int = us.tally.get("specials", 0) + them.tally.get("specials", 0)
	var hits: int = us.tally.get("big_hits", 0) + them.tally.get("big_hits", 0)
	check(used >= 2 and us.tally.get("specials", 0) >= 1 and them.tally.get("specials", 0) >= 1,
		"both computer teams use their specials: %d in 45 seconds" % used)
	check(hits >= 1, "and knock each other down: %d times" % hits)
	var standing := true
	for skater in Skater.all:
		standing = standing and absf(skater.global_position.x) < 23.0 and absf(skater.global_position.z) < 12.0 \
			and absf(skater.global_position.y) < 0.01
	check(standing, "everybody is still on the ice")

	# ------------------------------------------------------------ and back out --
	game._rules = 0
	game._title()
	await frames(6)
	check(game.arcade == null and Arcade.live == null and not hud.heat_shown(), "leaving the game puts the arcade away")
	for skater in Skater.all:
		standing = standing and skater.down == 0.0 and skater.iced == 0.0 and skater.ghost == 0.0
	check(standing, "the game behind the menu is played by pond rules")

	print("ARCADE REGRESSION failures=", failed)
	quit(1 if failed > 0 else 0)
