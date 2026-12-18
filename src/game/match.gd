extends Node3D
## Runs the session: the start menu, a 4-on-4 game, and Free Skate practice.
##
## Pond rules: no goalies, no offsides, no icing. A puck that leaves the rink
## goes to the other team. Tied at the end means next goal wins.

enum Mode {
	ATTRACT,     ## Computer plays computer behind the start menu.
	GAME,        ## 4-on-4 exhibition or cup, solo or shared screen.
	TRAINING,
	FREE_SKATE,  ## One skater, no clock: for practising and tuning the feel.
	LOCKER,      ## One skater standing still while a player picks their gear.
}
enum Phase { DROP, PLAY, GOAL, FINAL, REPLAY }

const SKATER_SCENE := preload("res://scenes/skater.tscn")
const FEET_PER_METRE := 3.28084
const MENU := ["PLAY", "PRACTICE", "CLUBHOUSE", "SETTINGS", "QUIT"]
const TITLE_NOTES := [
	"4-on-4 game, Nokomis Cup, Career or Local Play",
	"Free Skate, Skills drills and Field Guide",
	"Locker Room, Team Builder and Trophy Case",
	"Choose pond, sound mix and gamepad controls",
	"Leave the ice",
]
const LOCKER_TABS := ["PLAYER", "LOOK", "GEAR"]
const LOCKER_GROUPS := [
	["number", "shoots"],
	["hat", "hat_colour", "hair", "hair_colour", "face", "skin", "eyewear"],
	["layer", "gloves", "stick", "tape", "skates"],
]
const BUILDER_TABS := ["CLUB", "LINEUP"]
const GUIDE_TABS := ["SKATING", "HANDS", "PASSING", "SHOOTING", "ARCADE"]
const TROPHIES_A_PAGE := 7
## Numbers the computer's skaters wear, in order, skipping any a person has taken.
const NUMBERS := [7, 12, 23, 9, 14, 19, 4, 27, 16, 88]
const LEVELS := ["ROOKIE", "PRO", "ALL-STAR"]
const RULES := ["POND RULES", "ARCADE"]
const RULE_NOTES := [
	"Pond hockey as it is played: light contact, tired legs, one goal at a time",
	"Big hits, a heat meter, a special for every role, and double for long shots",
]
const LEVEL_NOTES := [
	"Slow to read a pass, loose in their own end, and they rarely block a shot",
	"Sound positions, safer passes, and they play the scoreboard late",
	"Active sticks, shot blocks, saucer passes and one-timers",
]
var _club := 0
var _rival := 1
## The pond picked on the main menu. Cup games are played where the cup says.
var _pond := 0
## Set by the menus so the next game opens with a look around the pond.
var _open_wide := false
var _difficulty := 1
## 0 pond rules, 1 arcade. Arcade games carry an Arcade node; nothing else does.
var _rules := 0
var arcade: Arcade
var _last_boom := 0
var _cup: Championship
var _cup_setup := false
## The season a game belongs to. Null outside career games.
var _career: Career
## True once NEW CAREER or DELETE TEAM has been pressed and needs a second press.
var _erase_armed := false
## The Team Builder borrows the locker room's skater. _build_slot is the club
## being changed; one past the last is the new club on offer (_draft).
var _builder := false
var _build_slot := 0
var _draft: CustomClub
var _build_note := ""
var _trophy_page := 0
## Big hits landed and specials used by the player's side this game.
var _hits := 0
var _specials := 0
var station := SkillsRink.Drill.EDGES
var training: SkillsRink
var _guide_page := 0
## Saved looks for the four local players.
var locker := Locker.new()
var _locker_slot := 0
var _locker_row := 0
var _locker_tab := 0
var _builder_tab := 0
var _play_index := 0
var _practice_index := 0
var _clubhouse_index := 0
var _guide_from := Clubhouse.Page.PRACTICE
var _model: Skater         ## the skater on show in the locker room
var _model_turn := 0.0     ## where the turntable is
var _model_hold := 0.0     ## seconds it stays put after a change
var sound := PondAudio.new()
var _replay := GoalReplay.new()
var _goal_at := Vector3.ZERO
var _is_demo := false
var _default_skill := 0.6
var _exiting := false
@onready var menu: Clubhouse = $HUD.menu

## Length of a game in seconds. The clock only runs while the puck is live.
@export var match_seconds := 180.0
@export_range(2, 6) var team_size := 4
## How good the computer skaters are, 0..1.
@export_range(0.0, 1.0) var ai_skill := 0.6
## How long a game's opening shot of the pond lasts. Zero skips it.
@export var opening_seconds := 3.4

@onready var rink: Rink = $Rink
@onready var scenery: Scenery = $Scenery
@onready var puck: Puck = $Puck
@onready var camera: BroadcastCamera = $Camera
@onready var hud: Hud = $HUD
@onready var _skater_root: Node3D = $Skaters
@onready var _brain_root: Node = $Brains

var mode := Mode.ATTRACT
var phase := Phase.DROP
var home: Team
var away: Team
var roster := LocalRoster.new()
# The primary skater remains the subject for practice and demo tools.
var human: Skater:
	get: return null if roster.players.is_empty() else roster.players[0].skater
var clock := 0.0
var overtime := false

var _phase_time := 0.0
var _menu_index := 0
var _brains: Array[TeamBrain] = []
var _shot_speed := 0.0
var _shot_from := Vector3.ZERO
# A new puck on its way in after one was lost in the snow.
var _new_puck_in := -1.0
var _new_puck_at := Vector3.ZERO
var _new_puck_for: Team
# --sim: play computer against computer, print what happened, quit.
var _sim_left := -1.0
# --home-skill= and --away-skill= for the sim. Below zero means use ai_skill.
var _sim_skill := [-1.0, -1.0]
var _all_computer := false
var _stats := {"shots": 0, "passes": 0, "catches": 0, "steals": 0, "lost": 0}


func _ready() -> void:
	# Puck moves at priority 10, goals resolve at 20, then the clock ticks.
	process_physics_priority = 30
	print("Pond Hockey ready")
	_default_skill = ai_skill
	add_child(sound)
	sound.puck = puck
	puck.banked.connect(func(speed: float, wood: bool) -> void: sound.bank(speed, wood, puck.global_position))
	puck.bounced_ice.connect(func(speed: float) -> void: sound.puck_bounce(speed, puck.global_position))
	get_tree().auto_accept_quit = false
	menu.roster = roster
	roster.capacity = team_size
	menu.moved.connect(sound.tick)
	menu.moved.connect(_refresh_tip)
	menu.reconnected.connect(_on_reconnect)
	Input.joy_connection_changed.connect(_connection_changed)
	add_child(_replay)
	menu.chosen.connect(_choose)
	menu.adjust.connect(_adjust)
	menu.back.connect(_back)
	menu.typed.connect(_on_typed)
	menu.tab_changed.connect(_on_tab_changed)
	menu.drag_spin.connect(_on_drag_spin)
	menu.mute_requested.connect(_toggle_mute)
	menu.fullscreen_requested.connect(_toggle_fullscreen)
	puck.passed.connect(_pass_attempt)
	rink.goal_scored.connect(_on_goal)
	puck.rink_half = rink.half_extents()
	puck.lost_in_snow.connect(_on_puck_lost)
	puck.shot.connect(_on_shot)
	puck.gained.connect(_on_puck_gained)

	var args := OS.get_cmdline_user_args()
	camera.closeup = "--closeup" in args
	for arg in args:
		if arg.begins_with("--sim="):
			_sim_left = float(arg.trim_prefix("--sim="))
		elif arg.begins_with("--home="):
			_club = posmod(int(arg.trim_prefix("--home=")), Team.CLUBS.size())
		elif arg.begins_with("--away="):
			_rival = posmod(int(arg.trim_prefix("--away=")), Team.CLUBS.size())
		elif arg.begins_with("--skill="):
			ai_skill = clampf(float(arg.trim_prefix("--skill=")), 0.0, 1.0)
		elif arg.begins_with("--home-skill="):
			_sim_skill[0] = clampf(float(arg.trim_prefix("--home-skill=")), 0.0, 1.0)
		elif arg.begins_with("--away-skill="):
			_sim_skill[1] = clampf(float(arg.trim_prefix("--away-skill=")), 0.0, 1.0)
		elif arg.begins_with("--seed="):
			seed(int(arg.trim_prefix("--seed=")))
		elif arg.begins_with("--pond="):
			_pond = posmod(int(arg.trim_prefix("--pond=")), Pond.COUNT)
		elif arg == "--arcade":
			_rules = 1
		elif arg.begins_with("--shots="):
			var recorder := ShotRecorder.new()
			recorder.folder = arg.trim_prefix("--shots=")
			add_child(recorder)
	# Tests, the demo and the simulator always use the stock looks, and go
	# straight to the face-off.
	if "--script" in OS.get_cmdline_args() or "--demo" in args or _sim_left > 0.0:
		locker.path = ""
		opening_seconds = 0.0
	var pond_given := false
	for arg in args:
		pond_given = pond_given or arg.begins_with("--pond=")
	# A pond named on the command line is for this run only and leaves the
	# saved one alone.
	var loaded := locker.load_file()
	sound.apply_volumes(locker.sfx_volume, locker.ambience_volume, locker.music_volume)
	Team.customs = locker.clubs
	_refresh_unlocks()
	if loaded and "--arcade" not in args:
		_rules = locker.rules
	if loaded:
		roster.pro = locker.pro
	if loaded and not pond_given:
		_pond = locker.pond
	if not pond_given:
		locker.pond = _pond
	if _sim_left > 0.0:
		_start(Mode.GAME, false)
		match_seconds = _sim_left
		clock = _sim_left
	elif "--demo" in args:
		_is_demo = true
		_start(Mode.FREE_SKATE)
		var pilot := DemoPilot.new()
		pilot.setup(human, puck, rink)
		add_child(pilot)
	elif "--game" in args:
		_open_wide = true
		_start(Mode.GAME)
	else:
		_start(Mode.ATTRACT)


# -------------------------------------------------------------- starting a session --

func _start(new_mode: Mode, with_player: bool = true) -> void:
	Skater.sim_rng.seed = 612 if new_mode == Mode.ATTRACT else randi()
	mode = new_mode
	var where_to := _pond
	if mode == Mode.GAME and _cup != null:
		where_to = _cup.pond()
	elif mode == Mode.GAME and _career != null:
		where_to = _career.pond()
	_show_pond(where_to)
	_all_computer = not with_player or mode == Mode.ATTRACT
	sound.on_ice = mode not in [Mode.ATTRACT, Mode.LOCKER] and _sim_left < 0
	_clear()
	menu.close()
	_stats = {"shots": 0, "passes": 0, "catches": 0, "steals": 0, "lost": 0}
	_shot_speed = 0.0
	_hits = 0
	_specials = 0
	home = Team.club(_club)
	if mode == Mode.LOCKER and _builder:
		home = Team.from_custom(_build_club(), Team.CLUBS.size() + _build_slot)
	var visitors := _rival
	if mode == Mode.GAME and _cup != null:
		visitors = _cup.opponent()
	elif mode == Mode.GAME and _career != null:
		visitors = _career.opponent()
	away = Team.club(visitors)
	home.attack_dir = 1.0
	home.target_goal = rink.goals[1]
	home.own_goal = rink.goals[0]
	away.attack_dir = -1.0
	away.target_goal = rink.goals[0]
	away.own_goal = rink.goals[1]
	overtime = false
	clock = match_seconds
	rink.marks.clear()

	if mode == Mode.TRAINING:
		_spawn(home, 2 if station == SkillsRink.Drill.PASSING else 1)
		var helper: Skater
		if station == SkillsRink.Drill.DEFENSE:
			_spawn(away, 1)
			helper = away.skaters[0]
		elif station == SkillsRink.Drill.PASSING:
			helper = home.skaters[1]
		roster.start_game()
		roster.line_up(home, away)
		training = SkillsRink.new()
		add_child(training)
		training.setup(station, human, helper, puck, hud)
		rink.set_goals_armed(true)
		phase = Phase.PLAY
	elif mode == Mode.FREE_SKATE:
		_spawn(home, 1)
		roster.start_game()
		roster.line_up(home, away)
		human.teleport(Vector3(-6.0, 0.0, 2.5), PI * 0.5)
		puck.place(Vector3.ZERO)
		rink.set_goals_armed(true)
		phase = Phase.PLAY
	elif mode == Mode.LOCKER:
		_spawn(home, 1)
		_model = home.skaters[0]
		_model.teleport(Vector3(0.0, 0.0, 1.5), 0.0)
		_model.frozen = true
		puck.hold(Vector3(0.0, 0.0, -9.0))
		rink.set_goals_armed(false)
		phase = Phase.FINAL
	else:
		_spawn(home, team_size)
		_spawn(away, team_size)
		if mode == Mode.GAME and with_player:
			roster.start_game()
		if mode == Mode.GAME and _game_rules() == 1:
			_add_arcade()
		_add_brain(home, away)
		_add_brain(away, home)
		_face_off()

	_sync_focus()
	_replay.setup(camera, puck)
	camera.showcase = _model
	camera.follow(puck, human)
	_refresh_hud()
	if _open_wide and mode == Mode.GAME and opening_seconds > 0.0 and _sim_left < 0.0:
		# Hold the face-off while the camera takes in the pond.
		_phase_time += opening_seconds
		camera.establish(opening_seconds)
		var where := scenery.pond
		var billing := "%s    •    %s  vs  %s" % [where.town.to_upper(), home.name, away.name]
		if _cup != null:
			billing = "%s    •    %s" % [where.town.to_upper(), Championship.ROUNDS[_cup.stage]]
		elif _career != null:
			billing = "%s    •    %s    •    %s" % [where.town.to_upper(), Career.LEAGUES[_career.league], _career.stage_title()]
		hud.show_banner(where.name, billing, opening_seconds - 0.7, Hud.ICE)
	elif mode == Mode.FREE_SKATE and not _is_demo:
		hud.show_toast("%s    •    %s" % [scenery.pond.name, scenery.pond.town.to_upper()])
	_open_wide = false
	if mode == Mode.GAME and roster.missing_player() != null:
		_pause()


## Arcade or pond rules for the game being played. A career keeps to the
## rules it began with.
func _game_rules() -> int:
	return _career.rules if _career != null else _rules


## How hard the computer is trying: 0 rookie, 1 pro, 2 all-star.
func _level() -> int:
	return _career.league if _career != null else _difficulty


## Put up a pond's scenery, ice and sounds. The rink itself never changes.
func _show_pond(which: int) -> void:
	scenery.show_pond(which)
	var where := scenery.pond
	rink.tint_ice(where.ice_deep, where.ice_milky)
	sound.wind_gain = where.wind
	sound.crowd_gain = where.crowd
	sound.distant = where.distant
	menu.place = where.name


func _add_arcade() -> void:
	arcade = Arcade.new()
	add_child(arcade)
	arcade.setup(home, away, puck)
	arcade.charged.connect(_on_heat_full)
	arcade.special_used.connect(_on_special)
	arcade.big_hit.connect(_on_big_hit)
	arcade.cannon_fired.connect(func(by: Skater) -> void: sound.hit("cannon", 0.54, 1.0, by.global_position if is_instance_valid(by) else Vector3.INF))
	arcade.popped.connect(func() -> void: sound.hit("boom", 0.16, 2.0))
	arcade.thump.connect(camera.shake)


func _clear() -> void:
	if arcade != null:
		remove_child(arcade)
		arcade.queue_free()
		arcade = null
	if training != null:
		remove_child(training)
		training.queue_free()
		training = null
	_replay.stop()
	for brain in _brains:
		brain.set_physics_process(false)
		_brain_root.remove_child(brain)
		brain.queue_free()
	_brains.clear()
	puck.release()
	if roster.local:
		roster.release_skaters()
	else:
		roster.clear()
	_sync_focus()
	_model = null
	camera.showcase = null
	for child in _skater_root.get_children():
		_skater_root.remove_child(child)
		child.queue_free()
	_new_puck_for = null
	_new_puck_in = -1.0


func _spawn(team: Team, count: int) -> void:
	# People bring their own look from the locker room; the computer's skaters
	# are made up from the club and the seat, so a club always looks the same.
	var people := {}
	var spare := NUMBERS.duplicate()
	for i in count:
		var slot := _locker_slot if mode == Mode.LOCKER else roster.slot_for(team == away, i)
		if slot >= 0 and not _all_computer:
			people[i] = locker.look(slot).copy()
			spare.erase(people[i].number)
	for i in count:
		var skater := SKATER_SCENE.instantiate() as Skater
		skater.name = "%s%d" % [team.name.capitalize(), i + 1]
		skater.team = team
		var role := roster.role_for(team == away, i)
		# Skaters the computer starts on come from the club's own lineup.
		if team.style != null and (_all_computer or not roster.seat_taken(team == away, i)):
			role = team.style.roles[i % team.style.roles.size()]
		skater.set_role(role)
		skater.practice = mode == Mode.FREE_SKATE
		skater.jersey_color = team.jersey
		skater.trim_color = team.trim
		skater.sock_color = team.sock
		skater.toque_color = team.toques[i % team.toques.size()]
		skater.kit = team.kit
		if people.has(i):
			skater.look = people[i]
			skater.number = skater.look.number
			skater.stick_side = skater.look.stick_side()
		else:
			skater.stick_side = -1.0 if i % 3 == 1 else 1.0
			skater.look = SkaterLook.random(team.club_index * 16 + i)
			skater.look.shoots = int(skater.stick_side < 0.0)
			skater.number = spare.pop_front()
		_skater_root.add_child(skater)
		team.skaters.append(skater)
		skater.pass_made.connect(_on_pass.bind(skater))
		skater.stripped.connect(_on_steal)
		skater.poked.connect(func() -> void: sound.stick_clack(0.24, skater.global_position))
		skater.stick_lifted.connect(func(victim: Skater) -> void: sound.stick_clack(0.50, victim.global_position))
		skater.body_bumped.connect(func(victim: Skater, impact: float) -> void: sound.body_bump(impact, victim.global_position))
		skater.shot_blocked.connect(func(speed: float) -> void: sound.shot_block(speed, skater.global_position))
		skater.caught_puck.connect(func(speed: float, was_pass: bool) -> void: sound.catch_puck(speed, was_pass, skater.global_position))
		skater.puck_bobbled.connect(func(speed: float) -> void: sound.stick_clack(clampf(0.28 + speed * 0.01, 0.28, 0.48), skater.global_position))
		skater.stride_pushed.connect(func(power: float) -> void: sound.stride(power, skater == sound.observer or skater.is_human, skater.global_position))
		(skater.get_node("Controller") as PlayerController).switch_requested.connect(_switch_skater.bind(skater))


func _add_brain(team: Team, foes: Team) -> void:
	var brain := TeamBrain.new()
	brain.name = team.name.capitalize() + "Brain"
	var teammates := roster.count_side(team == away)
	brain.skill = _default_skill if teammates > 0 and teammates == roster.players.size() else ai_skill
	var forced: float = _sim_skill[1 if team == away else 0]
	if _sim_left > 0.0 and forced >= 0.0:
		brain.skill = forced
	brain.setup(team, foes, puck, rink)
	_brain_root.add_child(brain)
	_brains.append(brain)


# ------------------------------------------------------------------- the game loop --

func _physics_process(dt: float) -> void:
	if training != null:
		training.advance(dt)
		return
	if arcade != null:
		arcade.running = phase == Phase.PLAY and _new_puck_in < 0.0
	match phase:
		Phase.DROP:
			_phase_time -= dt
			if _phase_time <= 0.0:
				_drop_puck()
		Phase.PLAY:
			if _new_puck_in >= 0.0:
				_new_puck_in -= dt
				if _new_puck_in < 0.0:
					puck.place(_new_puck_at)
					_replay.recording = mode == Mode.GAME and human != null
					if _new_puck_for != null:
						puck.reserve_for(_new_puck_for, 2.5)
				return
			if puck.carrier != null:
				puck.carrier.team.possession += dt
			if mode != Mode.FREE_SKATE and not overtime:
				clock -= dt
				if clock <= 0.0:
					clock = 0.0
					_time_up()
			for brain in _brains:
				brain.seconds_left = clock
				brain.sudden_death = overtime
		Phase.GOAL, Phase.REPLAY:
			_phase_time -= dt
			if _phase_time <= 0.0:
				if phase == Phase.GOAL and _replay.start(_goal_at):
					phase = Phase.REPLAY
					_phase_time = _replay.duration()
					hud.replay_hint()
				else:
					_after_goal()
		Phase.FINAL:
			pass

	if _sim_left > 0.0 and phase == Phase.FINAL and not _exiting:
		_print_sim_report()
		_quit_game()


func _process(dt: float) -> void:
	if is_instance_valid(_model):
		# A slow turntable. It waits a moment after each change so the player
		# can see what they just picked.
		_model_hold = maxf(0.0, _model_hold - dt)
		if _model_hold <= 0.0:
			_model_turn = wrapf(_model_turn + dt * 0.55, -PI, PI)
		var visual := _model.get_node("Visual") as SkaterVisual
		visual.spin = lerp_angle(visual.spin, _model_turn, 1.0 - exp(-7.0 * dt))
	if human != null and not roster.local:
		hud.set_speed(human.velocity.length())
	if mode in [Mode.ATTRACT, Mode.GAME]:
		hud.set_clock(clock, overtime)
	if arcade != null:
		for side in 2:
			var team: Team = [home, away][side]
			hud.set_heat(side, arcade.heat(team) / Arcade.FULL, team.color, _heat_note(team))


## Line both teams up around centre ice with the puck dead on the dot.
func _face_off() -> void:
	_replay.reset()
	_shot_speed = 0.0
	phase = Phase.DROP
	_phase_time = 1.3
	_new_puck_in = -1.0
	rink.set_goals_armed(false)
	puck.hold(Vector3.ZERO)
	for team: Team in [home, away]:
		var d := team.attack_dir
		# Centre, two wings, and one back by the goal.
		var spots: Array[Vector3] = [
			Vector3(-d * 2.6, 0, 0), Vector3(-d * 4.5, 0, -5.5), Vector3(-d * 4.5, 0, 5.5),
			Vector3(-d * 11.0, 0, 0), Vector3(-d * 8.0, 0, -3.0), Vector3(-d * 8.0, 0, 3.0)]
		for i in team.skaters.size():
			var skater := team.skaters[i]
			skater.teleport(spots[i % spots.size()], PI * 0.5 * d)
			skater.frozen = true
	if mode == Mode.GAME:
		roster.line_up(home, away)
		_sync_focus()


func _drop_puck() -> void:
	phase = Phase.PLAY
	_replay.recording = mode == Mode.GAME and human != null
	puck.place(Vector3.ZERO)
	# A dropped puck never lands dead: it skips off a little way, so neither
	# centre is handed the draw.
	puck.velocity = Vector3(Skater.sim_rng.randf_range(-1.6, 1.6), 0.0, Skater.sim_rng.randf_range(-2.2, 2.2))
	rink.set_goals_armed(true)
	for brain in _brains:
		brain.active = true
	for skater in Skater.all:
		skater.frozen = false


func _time_up() -> void:
	if home.score == away.score:
		overtime = true
		if mode != Mode.ATTRACT:
			hud.show_banner("OVERTIME", "Next goal wins", 1.6, Hud.ICE)
	else:
		_finish()


func _finish() -> void:
	phase = Phase.FINAL
	_replay.reset()
	rink.set_goals_armed(false)
	puck.hold(puck.global_position)
	for skater in Skater.all:
		skater.frozen = true
	for brain in _brains:
		brain.stand_down()
	roster.release_skaters()
	_sync_focus()
	var winner := home if home.score > away.score else away
	hud.clear_messages()
	if _sim_left > 0.0:
		return
	if mode == Mode.ATTRACT:
		_face_off()
		home.score = 0
		away.score = 0
		overtime = false
		clock = match_seconds
		return
	var label := "OVERTIME" if overtime else "FINAL SCORE"
	var had := Trophies.won(locker.records)
	if _cup != null:
		label = Championship.ROUNDS[_cup.stage] + "    /    " + label
		_cup.record(home, away, overtime)
		if _cup.champion == _club and not _cup.eliminated and _counts():
			locker.add("cups")
	elif _career != null:
		label = "%s    /    %s    /    %s" % [Career.LEAGUES[_career.league], _career.stage_title(), label]
		var decider := _career.stage == Career.Stage.FINAL
		_career.record(home, away, overtime)
		if decider and winner == home:
			locker.add("league%d" % _career.league)
	var prizes := _keep_score(had)
	hud.show_play(false)
	menu.home = home
	menu.away = away
	var options := ["REMATCH", "MAIN MENU"]
	if _cup != null:
		options = ["VIEW BRACKET"]
	elif _career != null:
		options = ["STANDINGS"]
	menu.show_page(Clubhouse.Page.RESULTS, winner.name + " WIN", options, 0, label)
	if not prizes.is_empty():
		menu.scout = "UNLOCKED    •    " + "    •    ".join(prizes)
		sound.hit("power", 0.3, 1.3)


## True for games that go towards the trophies: a person or a team of people
## against the computer.
func _counts() -> bool:
	return mode == Mode.GAME and not _all_computer and _sim_left < 0.0 \
		and roster.count_side(false) > 0 and roster.count_side(true) == 0


## Add the game just finished to the player's records, and say which prizes
## it won them. `before` is the trophies they already had.
func _keep_score(before: Array[int]) -> Array:
	if _counts():
		locker.add("games")
		locker.add("goals", home.score)
		locker.add("hits", _hits)
		locker.add("specials", _specials)
		locker.add("doubles", int(home.tally.get("doubles", 0)))
		if home.score > away.score:
			locker.add("wins")
			locker.add("shutouts", int(away.score == 0))
			locker.add("ot_wins", int(overtime))
			locker.add("star_wins", int(_level() == 2))
			locker.records["ponds"] = int(locker.records.get("ponds", 0)) | (1 << scenery.pond.id)
	var prizes := []
	for i in Trophies.won(locker.records):
		if i not in before:
			prizes.append(Trophies.LIST[i].prize)
	_refresh_unlocks()
	if _counts() or _career != null:
		locker.save()
	return prizes


## Tell the locker room which gear is still to be won.
func _refresh_unlocks() -> void:
	SkaterLook.shut = Trophies.shut(locker.records)
	for look in locker.looks:
		look.settle()


# ------------------------------------------------------------------- things happen --

func _on_shot(speed: float) -> void:
	if arcade == null or puck.blaze < 1.0:
		var shooter := puck.last_touch
		var kind := shooter.skills.shot if shooter != null else "WRIST"
		sound.shot(kind, speed, puck.global_position)
	_shot_speed = speed
	_shot_from = puck.global_position
	_stats["shots"] += 1
	puck.last_touch.team.shots += 1
	if arcade != null:
		arcade.earn(puck.last_touch.team, "shot")
	if training != null:
		training.shot(puck.last_touch)
	if puck.last_touch.is_human and not _is_demo:
		if roster.local:
			hud.local_shot(puck.last_touch.player, speed)
		else:
			hud.set_last_shot(speed, puck.last_touch.skills)
		puck.last_touch.player.rumble(0.15, 0.36, 0.1)


func _on_goal(goal: Goal) -> void:
	if training != null:
		training.goal(goal)
		return
	if phase != Phase.PLAY:
		return
	rink.set_goals_armed(false)
	# In Free Skate either goal counts. In a game, a goal belongs to the team attacking it.
	var scorers := home
	if mode != Mode.FREE_SKATE and goal == away.target_goal:
		scorers = away
	# Arcade: a shot from the scorers' own half counts double.
	var long := arcade != null and _shot_speed > 0.0 and puck.state != Puck.State.CARRIED \
		and puck.last_shooter != null and puck.last_shooter == puck.last_touch \
		and puck.last_shooter.team == scorers and _shot_from.x * scorers.attack_dir < 0.0
	var cannon := arcade != null and puck.blaze >= 1.0
	scorers.score += 2 if long else 1
	sound.goal(goal.global_position)
	for player in roster.players:
		if not _is_demo and player.skater != null and player.skater.team == scorers:
			player.rumble(0.4, 0.55, 0.24)
	var feet := _shot_from.distance_to(goal.global_position) * FEET_PER_METRE
	var detail := "%d MPH from %d feet" % [roundi(_shot_speed * Hud.MPH_PER_MPS), roundi(feet)]
	if puck.state == Puck.State.CARRIED:
		detail = "Walked it right in"
	if mode != Mode.FREE_SKATE:
		detail = "%s    %s" % [scorers.name, detail]
	if _shot_speed == 0.0 and puck.state != Puck.State.CARRIED:
		detail = scorers.name + "    •    LOOSE PUCK"
	var shout := "GOAL!"
	if arcade != null:
		arcade.earn(scorers, "goal")
		arcade.earn(away if scorers == home else home, "conceded")
		arcade.celebrate(goal.global_position, scorers.color)
		if long:
			shout = "LONG SHOT!  DOUBLE!"
			scorers.count("doubles")
		elif cannon:
			shout = "CANNON GOAL!"
	if mode != Mode.ATTRACT:
		hud.show_banner(shout, detail, 1.55, scorers.color if mode != Mode.FREE_SKATE else Hud.GOLD)
	_goal_at = goal.global_position
	if _replay.recording:
		_replay.capture()
		_replay.recording = false
	puck.hold(puck.global_position)
	for brain in _brains:
		brain.stand_down()
	if mode == Mode.GAME:
		var scorer := puck.last_touch
		var hero_style := posmod(scorers.score + (scorer.number if scorer != null else 0), 4)
		var mate_slot := 0
		for s in Skater.all:
			s.frozen = true
			s.celebrating = s.team == scorers
			if s.celebrating:
				if s == scorer:
					s.celebrate_style = hero_style
				else:
					mate_slot += 1
					s.celebrate_style = posmod(hero_style + mate_slot, 4)
	phase = Phase.GOAL
	_phase_time = 2.4 if mode == Mode.FREE_SKATE else 1.95
	_show_score()
	if _sim_left > 0.0:
		print("GOAL %s (%d-%d) clock=%.0f %s" % [scorers.name, home.score, away.score, clock, detail])


func _after_goal() -> void:
	_replay.stop()
	if mode == Mode.GAME:
		_refresh_hud()
	if mode == Mode.FREE_SKATE:
		puck.place(Vector3.ZERO)
		rink.set_goals_armed(true)
		phase = Phase.PLAY
	elif overtime:
		_finish()
	else:
		_face_off()


func _on_puck_lost() -> void:
	if training != null:
		return
	if phase != Phase.PLAY:
		return
	_replay.reset()
	sound.hit("bank", 0.62, 0.86, puck.global_position)
	_stats["lost"] += 1
	var half := rink.half_extents()
	var where := puck.global_position
	_new_puck_in = 1.2
	_new_puck_for = null
	if mode == Mode.FREE_SKATE:
		_new_puck_at = Vector3.ZERO
		hud.show_banner("LOST IN THE SNOW", "Somebody grab another puck", 1.0, Hud.ICE)
		return
	# The team that put it out loses it: a new puck comes in near where it left.
	_new_puck_at = Vector3(
		clampf(where.x, -half.x + 3.0, half.x - 3.0), 0.0,
		clampf(where.z, -half.y + 3.0, half.y - 3.0))
	var culprit := puck.last_touch
	if culprit != null and culprit.team != null:
		_new_puck_for = away if culprit.team == home else home
		hud.show_toast("IN THE SNOW    %s PUCK" % _new_puck_for.name)
	else:
		hud.show_toast("IN THE SNOW")


func _on_puck_gained(carrier: Skater) -> void:
	if training != null:
		training.gained(carrier)
	_shot_speed = 0.0
	if puck.pass_target == carrier:
		_stats["catches"] += 1
		carrier.team.completed += 1
		if arcade != null:
			arcade.earn(carrier.team, "pass")
	puck.last_shooter = null
	if mode == Mode.GAME:
		if not is_instance_valid(carrier.skills.return_to):
			roster.pickup(carrier)
		_sync_focus()


func _pass_attempt(by: Skater) -> void:
	_shot_speed = 0.0
	_stats["passes"] += 1
	by.team.passes += 1
	sound.pass_puck(by.skills.pass_kind, by.global_position)


func _on_pass(to: Skater, from: Skater) -> void:
	# Hand control to the receiver straight away so the player can skate onto it.
	if mode == Mode.GAME and from.is_human and not to.is_human and to.skills.return_to != from:
		from.player.control(to)
		_sync_focus()


func _on_steal(by: Skater) -> void:
	sound.stick_clack(0.54, by.global_position)
	if by.is_human:
		by.player.rumble(0.3, 0.1, 0.09)
	by.team.steals += 1
	_stats["steals"] += 1
	if arcade != null:
		arcade.earn(by.team, "steal")


## One thud however many went down at once (an avalanche can flatten four).
func _on_big_hit(_victim: Skater, by: Skater) -> void:
	if by != null and by.team == home:
		_hits += 1
	var now := Time.get_ticks_msec()
	if now - _last_boom > 120:
		_last_boom = now
		sound.hit("boom", 0.54, 1.0, _victim.global_position if is_instance_valid(_victim) else Vector3.INF)


func _on_heat_full(team: Team) -> void:
	sound.hit("power", 0.2, 1.5)
	if _people_on(team) > 0:
		hud.show_toast("%s READY    LT + RT  /  X" % ("SPECIAL" if roster.local else Arcade.NAMES[human.skills.role]))


func _on_special(skater: Skater, title: String) -> void:
	_specials += int(skater.team == home)
	sound.hit("power", 0.42)
	if skater.skills.role == SkateSkills.Role.TWO_WAY:
		sound.hit("ice", 0.5, 1.7)
	hud.show_toast("%s    •    %s" % [skater.team.name, title])


func _people_on(team: Team) -> int:
	var count := 0
	for skater in team.skaters:
		if skater.is_human:
			count += 1
	return count


func _local_help() -> String:
	var text := roster.help_text()
	if arcade != null:
		text = "SPECIAL    X  on WASD     6  on arrows     LT + RT  on a pad\n" + text
	return text


## What to say under a team's full heat meter.
func _heat_note(team: Team) -> String:
	if not arcade.ready(team):
		return ""
	for skater in team.skaters:
		# The special on offer is the one the player's skater has right now.
		if skater.is_human and _people_on(team) == 1:
			return Arcade.NAMES[skater.skills.role] + " READY"
	return "SPECIAL READY"


func _switch_skater(current: Skater) -> void:
	if mode == Mode.GAME and phase == Phase.PLAY:
		roster.switch_from(current, puck)
		_sync_focus()


func _sync_focus() -> void:
	camera.subject = human
	sound.observer = human
	if roster.local and puck.carrier != null and puck.carrier.is_human:
		sound.observer = puck.carrier


# ------------------------------------------------------------------------ the menu --

func _mute_key() -> Key:
	return KEY_V if roster.find_device(LocalPlayer.ARROWS) != null else KEY_M


func _toggle_mute() -> void:
	sound.toggle_mute()
	hud.show_toast("SOUND OFF" if sound.muted else "SOUND ON")
	if menu.page == Clubhouse.Page.SETTINGS:
		_settings_menu(menu.index)


func _toggle_fullscreen() -> void:
	var window := get_window()
	var full := window.mode == Window.MODE_FULLSCREEN
	window.mode = Window.MODE_WINDOWED if full else Window.MODE_FULLSCREEN


func _unhandled_input(event: InputEvent) -> void:
	if not menu.naming():
		if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == _mute_key():
			_toggle_mute()
			return
		if event.is_action_pressed(&"toggle_fullscreen"):
			_toggle_fullscreen()
			return
		if event.is_action_pressed(&"toggle_help"):
			hud.toggle_help()
			return

	if menu.visible or _is_demo or _sim_left > 0:
		return
	if roster.local and event is InputEventJoypadButton and roster.find_device(event.device) == null:
		return
	if event.is_action_pressed("quit") or event.is_action_pressed("pause_game") or Clubhouse.button(event, JOY_BUTTON_START):
		_pause()
	elif phase == Phase.DROP and camera.establishing() and Clubhouse.accept(event):
		# Skip the opening shot and get to the face-off.
		camera.hurry(0.5)
		_phase_time = minf(_phase_time, 1.0)
		hud.hide_banner()
	elif phase == Phase.REPLAY and Clubhouse.accept(event):
		_after_goal()
	elif training != null and event.is_action_pressed(&"reset_puck"):
		hud.clear_messages()
		training.reset_rep()
	elif mode == Mode.FREE_SKATE and event.is_action_pressed(&"reset_puck"):
		_new_puck_in = -1.0
		hud.clear_messages()
		puck.place(Vector3.ZERO)
		rink.set_goals_armed(true)
		phase = Phase.PLAY


func _title() -> void:
	sound.preview_music = false
	_cup = null
	_career = null
	_builder = false
	_erase_armed = false
	roster.clear()
	if mode != Mode.ATTRACT:
		_start(Mode.ATTRACT)
		return
	menu.show_page(Clubhouse.Page.TITLE, "", MENU.duplicate(), _menu_index)
	_refresh_tip()


func _play_menu(row := _play_index) -> void:
	sound.preview_music = false
	_cup = null
	_career = null
	_builder = false
	_erase_armed = false
	roster.clear()
	if mode != Mode.ATTRACT:
		_start(Mode.ATTRACT)
	var career_row := "CAREER"
	if locker.career != null:
		career_row = "CAREER|S%d • %s" % [locker.career.season, locker.career.stage_title()]
	var options := ["4-ON-4 GAME", "NOKOMIS CUP", career_row, "LOCAL PLAY", "BACK"]
	_play_index = clampi(row, 0, options.size() - 1)
	menu.show_page(Clubhouse.Page.PLAY, "PLAY", options, _play_index,
		"Pick a mode on " + scenery.pond.name, "MAIN    /    PLAY")
	_refresh_tip()


func _practice_menu(row := _practice_index) -> void:
	sound.preview_music = false
	_builder = false
	roster.clear()
	if mode != Mode.ATTRACT:
		_start(Mode.ATTRACT)
	var options := ["FREE SKATE", "SKILLS & DRILLS", "FIELD GUIDE", "BACK"]
	_practice_index = clampi(row, 0, options.size() - 1)
	menu.show_page(Clubhouse.Page.PRACTICE, "PRACTICE", options, _practice_index,
		"Warm up, learn moves or review controls", "MAIN    /    PRACTICE")
	_refresh_tip()


func _clubhouse_menu(row := _clubhouse_index) -> void:
	sound.preview_music = false
	_builder = false
	_erase_armed = false
	roster.clear()
	if mode != Mode.ATTRACT:
		_start(Mode.ATTRACT)
	var options := [
		"LOCKER ROOM",
		"TEAM BUILDER|%d / %d" % [locker.clubs.size(), CustomClub.MAX],
		"TROPHY CASE|%d / %d" % [Trophies.won(locker.records).size(), Trophies.LIST.size()],
		"BACK",
	]
	_clubhouse_index = clampi(row, 0, options.size() - 1)
	menu.show_page(Clubhouse.Page.CLUBHOUSE, "CLUBHOUSE", options, _clubhouse_index,
		"Personalize skaters, build clubs and track trophies", "MAIN    /    CLUBHOUSE")
	_refresh_tip()


func _settings_menu(row := 0) -> void:
	var paused_in_game := get_tree().paused
	var options := []
	if not paused_in_game:
		options.append("POND|" + scenery.pond.name)
	options.append("ON-ICE SFX|%d%%" % roundi(locker.sfx_volume * 100.0))
	options.append("LAKE AMBIENCE|%d%%" % roundi(locker.ambience_volume * 100.0))
	options.append("CLUBHOUSE MUSIC|%d%%" % roundi(locker.music_volume * 100.0))
	options.append("GAMEPAD|" + ("SKILL STICK" if roster.pro else "CLASSIC"))
	options.append("BACK")
	row = clampi(row, 0, options.size() - 1)
	var label: String = str(options[row]).split("|")[0]
	sound.preview_music = paused_in_game and label == "CLUBHOUSE MUSIC"
	var key_label := "V" if _mute_key() == KEY_V else "M"
	var sub := "Mute anytime with %s%s" % [key_label, "    •    MUTED" if sound.muted else ""]
	var crumb := ("PAUSED" if paused_in_game else "MAIN") + "    /    SETTINGS"
	menu.show_page(Clubhouse.Page.SETTINGS, "SETTINGS", options, row, sub, crumb)
	_refresh_tip()


func _lobby() -> void:
	roster.local = true
	roster.notice = ""
	_cup_setup = false
	menu.show_page(Clubhouse.Page.LOBBY, "LOCAL PLAY", [], 0, "", "PLAY    /    LOCAL PLAY")


func _setup(row := 0) -> void:
	if roster.local:
		var choices := ["HOME|" + Team.title(_club), "AWAY|" + Team.title(_rival),
			"POND|" + scenery.pond.name, "DIFFICULTY|" + LEVELS[_difficulty],
			"RULES|" + RULES[_rules], "DROP THE PUCK"]
		if roster.count_side(true) == 0:
			choices.append("PLAY NOKOMIS CUP")
		var line := "%d home    /    %d away    •    Computer fills open spots" % [roster.count_side(false), roster.count_side(true)]
		menu.show_page(Clubhouse.Page.SETUP, "LOCAL PLAY", choices, row, line, "LOCAL PLAY    /    SETUP")
		menu.scout = _scout(menu.index)
		return
	var options := ["YOUR TEAM|" + Team.title(_club)]
	if not _cup_setup:
		options.append("OPPONENT|" + Team.title(_rival))
		options.append("POND|" + scenery.pond.name)
	options.append("DIFFICULTY|" + LEVELS[_difficulty])
	options.append("RULES|" + RULES[_rules])
	options.append("DRAW BRACKET" if _cup_setup else "DROP THE PUCK")
	var title := "NOKOMIS CUP" if _cup_setup else "4-ON-4 GAME"
	var town := Team.town(_club)
	menu.show_page(Clubhouse.Page.SETUP, title, options, row,
		town + "    /    " + ("Win three games to lift the cup" if _cup_setup else "Three minutes  •  Sudden death OT"),
		"PLAY    /    " + title)
	menu.scout = _scout(menu.index)


## Two lines for the game setup page explaining whatever the highlighted row sets.
func _scout(row: int) -> String:
	if row < 0 or row >= menu.rows.size():
		return ""
	var label: String = str(menu.rows[row]).split("|")[0]
	match label:
		"YOUR TEAM", "HOME":
			var style := TeamStyle.for_club(_club)
			return "%s  •  %s|%s" % [Team.title(_club), style.name, style.blurb]
		"OPPONENT", "AWAY":
			var style := TeamStyle.for_club(_rival)
			return "%s  •  %s|%s" % [Team.title(_rival), style.name, style.blurb]
		"POND":
			return "%s  •  %s|%s" % [scenery.pond.name, scenery.pond.town, scenery.pond.blurb]
		"DIFFICULTY":
			return "%s|%s" % [LEVELS[_difficulty], LEVEL_NOTES[_difficulty]]
		"RULES":
			return "%s|%s" % [RULES[_rules], RULE_NOTES[_rules]]
		"DROP THE PUCK":
			return "%s  VS  %s|%s  •  %s" % [Team.title(_club), Team.title(_rival), scenery.pond.name, RULES[_rules].capitalize()]
		"DRAW BRACKET", "PLAY NOKOMIS CUP":
			return "NOKOMIS CUP|Two road ponds, then the championship final on Lake Nokomis"
	return ""


func _adjust(row: int, step: int) -> void:
	if menu.page == Clubhouse.Page.GUIDE:
		_guide(_guide_page + step)
		return
	if menu.page == Clubhouse.Page.TROPHIES:
		_trophies(_trophy_page + step)
		return
	if row < 0 or row >= menu.rows.size():
		return
	var label: String = str(menu.rows[row]).split("|")[0]
	if menu.page == Clubhouse.Page.SETTINGS:
		match label:
			"POND":
				_pond = posmod(_pond + step, Pond.COUNT)
				locker.pond = _pond
				locker.save()
				_show_pond(_pond)
			"ON-ICE SFX":
				locker.sfx_volume = clampf(snappedf(locker.sfx_volume + step * 0.1, 0.1), 0.0, 1.0)
				sound.apply_volumes(locker.sfx_volume, locker.ambience_volume, locker.music_volume)
				sound.audition("sfx")
				locker.save()
			"LAKE AMBIENCE":
				locker.ambience_volume = clampf(snappedf(locker.ambience_volume + step * 0.1, 0.1), 0.0, 1.0)
				sound.apply_volumes(locker.sfx_volume, locker.ambience_volume, locker.music_volume)
				sound.audition("ambience")
				locker.save()
			"CLUBHOUSE MUSIC":
				locker.music_volume = clampf(snappedf(locker.music_volume + step * 0.1, 0.1), 0.0, 1.0)
				sound.apply_volumes(locker.sfx_volume, locker.ambience_volume, locker.music_volume)
				locker.save()
			"GAMEPAD":
				roster.pro = not roster.pro
				locker.pro = roster.pro
				locker.save()
				for p in roster.players:
					p.pro = roster.pro
					p.bind_input()
			_:
				return
		_settings_menu(row)
		return
	if menu.page == Clubhouse.Page.CAREER:
		if locker.career == null and label == "YOUR TEAM":
			_club = posmod(_club + step, Team.total())
			if _club == _rival:
				_rival = posmod(_rival + step, Team.total())
		elif locker.career == null and label == "RULES":
			_rules = posmod(_rules + step, RULES.size())
			locker.rules = _rules
			locker.save()
		else:
			return
		_career_menu(row)
		return
	if menu.page == Clubhouse.Page.BUILDER:
		_build(row, step)
		return
	if menu.page == Clubhouse.Page.SKILLS:
		match label:
			"DRILL": station = posmod(station + step, SkillsRink.NAMES.size()) as SkillsRink.Drill
			"STARTING ROLE": roster.solo_role = posmod(roster.solo_role + step, SkateSkills.ROLES.size()) as SkateSkills.Role
			"GAMEPAD":
				roster.pro = not roster.pro
				locker.pro = roster.pro
				locker.save()
			_: return
		_skills_menu(row)
		return
	if menu.page == Clubhouse.Page.LOCKER:
		if label == "PLAYER":
			_locker_slot = posmod(_locker_slot + step, Locker.SLOTS)
			_dress_model("hat")
		elif label == "JERSEY":
			_club = posmod(_club + step, Team.total())
			if _club == _rival:
				_rival = posmod(_rival + step, Team.total())
			_locker_row = row
			_start(Mode.LOCKER)
		else:
			var field := _locker_field_for(label)
			if field != "":
				locker.look(_locker_slot).step(field, step)
				_dress_model(field)
		return
	if menu.page != Clubhouse.Page.SETUP:
		return
	match label:
		"YOUR TEAM", "HOME":
			_club = posmod(_club + step, Team.total())
			if _club == _rival:
				_rival = posmod(_rival + step, Team.total())
		"OPPONENT", "AWAY":
			_rival = posmod(_rival + step, Team.total())
			if _rival == _club:
				_rival = posmod(_rival + step, Team.total())
		"POND":
			_pond = posmod(_pond + step, Pond.COUNT)
			locker.pond = _pond
			locker.save()
			_show_pond(_pond)
		"DIFFICULTY":
			_difficulty = posmod(_difficulty + step, LEVELS.size())
		"RULES":
			_rules = posmod(_rules + step, RULES.size())
			locker.rules = _rules
			locker.save()
		_:
			return
	_setup(row)


func _connection_changed(device: int, connected: bool) -> void:
	if connected or not roster.local:
		return
	var player := roster.find_device(device)
	if player == null:
		return
	if mode == Mode.ATTRACT and menu.page != Clubhouse.Page.DRAW:
		roster.leave(device)
		_lobby()
		return
	player.missing = true
	player.unbind_input()
	if mode == Mode.GAME and phase != Phase.FINAL:
		_pause()


func _pause() -> void:
	for player in roster.players:
		if player.skater != null:
			player.skater.cancel_charge()
			player.skater.skills.reset_input()
			(player.skater.get_node("Controller") as PlayerController).reset_buttons()
	get_tree().paused = true
	_show_pause()


func _on_reconnect() -> void:
	if phase != Phase.REPLAY:
		hud.set_help(_local_help())
	_show_pause()


func _show_pause() -> void:
	sound.preview_music = false
	hud.show_play(false)
	var missing := roster.missing_player()
	if missing != null:
		menu.show_page(Clubhouse.Page.PAUSE, "PAD DISCONNECTED", ["MAIN MENU"], 0,
			missing.badge() + "    •    Press A on a free pad to reconnect")
		return
	var line := "Free Skate" if mode == Mode.FREE_SKATE else "%s  %d    /    %d  %s" % [home.name, home.score, away.score, away.name]
	if training != null:
		line = SkillsRink.NAMES[station]
	menu.show_page(Clubhouse.Page.PAUSE, "PAUSED",
		["RESUME", "CHANGE DRILL" if training != null else "RESTART GAME", "FIELD GUIDE", "SETTINGS", "MAIN MENU"],
		0, line, scenery.pond.name + "    /    PAUSED")


func _resume() -> void:
	sound.preview_music = false
	menu.close()
	get_tree().paused = false
	hud.show_play(true)
	for player in roster.players:
		if player.skater != null:
			player.skater.control_frame = Engine.get_physics_frames() + 1


func _bracket() -> void:
	hud.show_play(false)
	menu.cup = _cup
	var title := "ROUND %d    /    %s" % [_cup.stage + 1, Championship.ROUNDS[_cup.stage]]
	var action: String = "PLAY " + Championship.ROUNDS[_cup.stage]
	if _cup.champion >= 0:
		title = ("CHAMPIONS    /    " if not _cup.eliminated else "CUP WINNER    /    ") + Team.title(_cup.champion)
		action = "MAIN MENU"
	menu.show_page(Clubhouse.Page.DRAW, title, [action])
	if _cup.champion < 0:
		var next := _cup.opponent()
		var style := TeamStyle.for_club(next)
		menu.scout = "NEXT  •  %s  •  %s|%s" % [Team.title(next), style.name, style.blurb]


# --------------------------------------------------------------------- the career --

## The career's own menu: start one or carry on, and the way into the Team
## Builder and the Trophy Case. `at` puts the cursor on the row that starts
## with it.
func _career_menu(row := 0, at := "") -> void:
	var career := locker.career
	var options := []
	var line := "Three leagues  •  Seven games a season  •  Top four play off"
	if career == null:
		options = ["YOUR TEAM|" + Team.title(_club), "RULES|" + RULES[_rules], "START CAREER", "BACK"]
	else:
		options = ["CONTINUE|" + career.stage_title(),
			"NEW CAREER" + ("|AGAIN TO ERASE" if _erase_armed else ""), "BACK"]
		line = "%s    /    %s    /    Season %d" % [Team.title(career.club), Career.LEAGUES[career.league], career.season]
	for i in options.size():
		if at != "" and str(options[i]).begins_with(at):
			row = i
	menu.show_page(Clubhouse.Page.CAREER, "CAREER", options, clampi(row, 0, options.size() - 1), line, "PLAY    /    CAREER")
	menu.scout = _career_scout(menu.index)


## Two lines about the highlighted row of the career menu.
func _career_scout(row: int) -> String:
	var career := locker.career
	var label: String = str(menu.rows[row]).split("|")[0]
	match label:
		"YOUR TEAM":
			var style := TeamStyle.for_club(_club)
			return "%s  •  %s|%s" % [Team.title(_club), style.name, style.blurb]
		"RULES":
			return "%s|%s" % [RULES[_rules], RULE_NOTES[_rules]]
		"START CAREER":
			return "PARK LEAGUE|Start at the bottom against rookies. Reach a final to move up"
		"CONTINUE":
			if career.stage == Career.Stage.DONE:
				return career.verdict()
			var next := career.opponent()
			return "NEXT  •  %s  •  %s|%s  •  %s" % [Team.title(next), Pond.title(career.pond()),
				RULES[career.rules].capitalize(), LEVELS[career.league].capitalize() + " opposition"]
		"TEAM BUILDER":
			return "%d OF %d CLUBS MADE|Name a club, dress it and pick how it plays. It joins every team list" % [locker.clubs.size(), CustomClub.MAX]
		"TROPHY CASE":
			return "%d OF %d WON|Each trophy unlocks gear for the Locker Room or a jersey design" % [Trophies.won(locker.records).size(), Trophies.LIST.size()]
		"NEW CAREER":
			return "START OVER|Erases this career. Trophies, gear and clubs are kept"
	return ""


## Back to the career menu from a game, the builder or the standings.
func _career_hub(at := "") -> void:
	_career = null
	_builder = false
	_erase_armed = false
	if mode != Mode.ATTRACT:
		roster.clear()
		_start(Mode.ATTRACT)
	_career_menu(0, at)


func _standings() -> void:
	var career := locker.career
	hud.show_play(false)
	var action := "PLAY " + career.stage_title()
	var line := career.stage_title()
	var note := ""
	if career.stage == Career.Stage.DONE:
		var verdict := career.verdict().split("|")
		action = "NEXT SEASON"
		line = verdict[0]
		note = "SEASON %d IS OVER|%s" % [career.season, verdict[1]]
	else:
		var next := career.opponent()
		var style := TeamStyle.for_club(next)
		note = "NEXT  •  %s  •  %s|%s  •  %s" % [Team.title(next), Pond.title(career.pond()), style.name, style.blurb]
	menu.show_page(Clubhouse.Page.TABLE, Career.LEAGUES[career.league], [action], 0, line)
	menu.career = career
	menu.scout = note


func _play_career() -> void:
	_career = locker.career
	_club = _career.club
	_mend_picks()
	roster.clear()
	ai_skill = [0.18, _default_skill, 0.94][_career.league]
	_open_wide = true
	_start(Mode.GAME)


func _trophies(page: int) -> void:
	var pages := ceili(float(Trophies.LIST.size()) / TROPHIES_A_PAGE)
	_trophy_page = posmod(page, pages)
	var lines := []
	for i in range(_trophy_page * TROPHIES_A_PAGE, mini((_trophy_page + 1) * TROPHIES_A_PAGE, Trophies.LIST.size())):
		var entry: Dictionary = Trophies.LIST[i]
		lines.append("%d|%s|%s|%s|%d / %d" % [int(Trophies.earned(i, locker.records)), entry.title, entry.how,
			entry.prize, Trophies.progress(i, locker.records), entry.need])
	var tab_names := []
	for p in pages:
		tab_names.append("PAGE %d" % (p + 1))
	menu.show_page(Clubhouse.Page.TROPHIES, "TROPHY CASE", lines, 0,
		"%d OF %d WON     /     %d OF %d" % [Trophies.won(locker.records).size(), Trophies.LIST.size(), _trophy_page + 1, pages],
		"CLUBHOUSE    /    TROPHY CASE", tab_names, _trophy_page)


# --------------------------------------------------------------- the team builder --

## The club on the builder's skater: one already made, or the new one on offer.
func _build_club() -> CustomClub:
	if _build_slot < locker.clubs.size():
		return locker.clubs[_build_slot]
	if _draft == null:
		_draft = CustomClub.random(locker.names_taken())
	return _draft


## How many stops the builder's TEAM row has: every club made, and a new one
## while there is room.
func _build_stops() -> int:
	return mini(locker.clubs.size() + 1, CustomClub.MAX)


func _open_builder() -> void:
	_builder = true
	_build_slot = 0
	_builder_tab = 0
	_build_note = ""
	_locker_slot = 0
	_locker_row = 0
	_start(Mode.LOCKER)


func _builder_menu(row := 0) -> void:
	var made := _build_club()
	var style := TeamStyle.for_club(made.style)
	var options := []
	var tab_names: Array = []
	var line := "%s    •    %s" % [made.town_name(), style.name]
	if _build_slot >= locker.clubs.size():
		options = ["TEAM|NEW    •    %d OF %d" % [_build_slot + 1, _build_stops()], "KEEP THIS TEAM", "ANOTHER IDEA", "DONE"]
		line = "%s of %s    •    Keep them, then make them yours" % [made.name, made.town_name()]
	else:
		tab_names = BUILDER_TABS.duplicate()
		if _builder_tab == 0:
			options = [
				"TEAM|%d OF %d" % [_build_slot + 1, _build_stops()],
				"NAME|" + made.name,
				"TOWN|" + made.town_name(),
				"SWEATER|%s|%s" % [CustomClub.COLOURS[made.sweater][0], CustomClub.COLOURS[made.sweater][1]],
				"STRIPE|%s|%s" % [CustomClub.COLOURS[made.stripe][0], CustomClub.COLOURS[made.stripe][1]],
				"DESIGN|" + Team.KITS[made.kit],
				"SURPRISE ME",
				"DONE",
			]
		else:
			options = ["STYLE|" + style.name]
			for i in made.roles.size():
				options.append("SKATER %d|%s" % [i + 1, SkateSkills.ROLES[made.roles[i]]])
			options.append("SURPRISE ME")
			options.append("DELETE TEAM" + ("|AGAIN TO DELETE" if _erase_armed else ""))
			options.append("DONE")
	row = clampi(row, 0, options.size() - 1)
	var label: String = str(options[row]).split("|")[0]
	if _build_note != "":
		line = _build_note
	elif label == "STYLE":
		line = style.blurb
	elif label.begins_with("SKATER "):
		var slot_idx := int(label.trim_prefix("SKATER ")) - 1
		line = SkateSkills.FOCUS[made.roles[clampi(slot_idx, 0, made.roles.size() - 1)]]
	elif label == "DESIGN":
		var locked: Array = SkaterLook.shut.get("kit", [])
		line = "%d of %d designs    •    More in the Trophy Case" % [Team.KITS.size() - locked.size(), Team.KITS.size()]
	menu.show_page(Clubhouse.Page.BUILDER, "TEAM BUILDER", options, row, line,
		"CLUBHOUSE    /    TEAM BUILDER", tab_names, _builder_tab)


## Change one setting of the club being built.
func _build(row: int, step: int) -> void:
	_build_note = ""
	_erase_armed = false
	if row < 0 or row >= menu.rows.size():
		return
	var label: String = str(menu.rows[row]).split("|")[0]
	if label == "TEAM":
		_settle_name()
		_build_slot = posmod(_build_slot + step, _build_stops())
		_builder_tab = 0
		_locker_row = 0
		_start(Mode.LOCKER)
		return
	if _build_slot >= locker.clubs.size():
		return
	var made := _build_club()
	var paint := CustomClub.COLOURS.size()
	match label:
		"NAME":
			var taken := locker.names_taken(_build_slot)
			var at := CustomClub.NAMES.find(made.name)
			for i in CustomClub.NAMES.size():
				at = posmod(at + step, CustomClub.NAMES.size())
				if CustomClub.NAMES[at] not in taken:
					made.name = CustomClub.NAMES[at]
					break
		"TOWN":
			made.town = posmod(made.town + step, CustomClub.TOWNS.size())
		"SWEATER":
			made.sweater = posmod(made.sweater + step, paint)
			if made.sweater == made.stripe:
				made.sweater = posmod(made.sweater + step, paint)
		"STRIPE":
			made.stripe = posmod(made.stripe + step, paint)
			if made.stripe == made.sweater:
				made.stripe = posmod(made.stripe + step, paint)
		"DESIGN":
			var locked: Array = SkaterLook.shut.get("kit", [])
			for i in Team.KITS.size():
				made.kit = posmod(made.kit + step, Team.KITS.size())
				if made.kit not in locked:
					break
		"STYLE":
			made.style = posmod(made.style + step, Team.CLUBS.size())
		_:
			if label.begins_with("SKATER "):
				var slot_idx := int(label.trim_prefix("SKATER ")) - 1
				if slot_idx >= 0 and slot_idx < made.roles.size():
					made.roles[slot_idx] = posmod(made.roles[slot_idx] + step, SkateSkills.ROLES.size())
				else:
					return
			else:
				return
	locker.save()
	_dress_club()


## Put the club's jersey on the builder's skater and show the page again.
func _dress_club() -> void:
	var made := _build_club()
	if is_instance_valid(_model):
		home = Team.from_custom(made, Team.CLUBS.size() + _build_slot)
		home.skaters.append(_model)
		_model.team = home
		_model.jersey_color = home.jersey
		_model.trim_color = home.trim
		_model.sock_color = home.sock
		_model.toque_color = home.toques[0]
		_model.kit = home.kit
		_model.restyle()
		_model_turn = 0.42
		_model_hold = 2.6
	_builder_menu(menu.index)


func _on_typed(letter: String) -> void:
	if not _builder or _build_slot >= locker.clubs.size():
		return
	var made := _build_club()
	if letter == "\b":
		made.name = made.name.substr(0, maxi(0, made.name.length() - 1))
	else:
		made.name = CustomClub.clean(made.name + letter)
	_build_note = ""
	sound.tick()
	_dress_club()


## A name left empty, or the same as another club's, is swapped for the first
## idea going spare. Called when the cursor leaves the name.
func _settle_name() -> void:
	if not _builder or _build_slot >= locker.clubs.size():
		return
	var made: CustomClub = locker.clubs[_build_slot]
	var tidy := made.name.strip_edges()
	var taken := locker.names_taken(_build_slot)
	if tidy == "" or tidy in taken:
		_build_note = "Every club needs a name of its own" if tidy == "" else "There is already a club called %s" % tidy
		for idea: String in CustomClub.NAMES:
			if idea not in taken:
				tidy = idea
				break
	if tidy != made.name or _build_note != "":
		made.name = tidy
		if menu.page == Clubhouse.Page.BUILDER and is_instance_valid(_model):
			_dress_club()
	locker.save()


## The club picked for the next game may have been a Team Builder club that
## is gone now.
func _mend_picks() -> void:
	if _club >= Team.total():
		_club = 0
	if _rival >= Team.total() or _rival == _club:
		_rival = (_club + 1) % Team.CLUBS.size()


func _on_tab_changed(tab: int) -> void:
	sound.tick()
	match menu.page:
		Clubhouse.Page.LOCKER:
			_locker_tab = posmod(tab, LOCKER_TABS.size())
			_locker_menu(0)
		Clubhouse.Page.BUILDER:
			_settle_name()
			_erase_armed = false
			_build_note = ""
			_builder_tab = posmod(tab, BUILDER_TABS.size())
			_builder_menu(0)
		Clubhouse.Page.GUIDE:
			_guide(tab)
		Clubhouse.Page.TROPHIES:
			_trophies(tab)


func _on_drag_spin(delta_x: float) -> void:
	if mode == Mode.LOCKER and is_instance_valid(_model):
		_model_turn += delta_x * 0.012
		_model_hold = 3.5
		(_model.get_node("Visual") as SkaterVisual).spin = _model_turn


func _choose(row: int) -> void:
	sound.tick()
	var label := str(menu.rows[row]).split("|")[0] if row >= 0 and row < menu.rows.size() else ""
	match menu.page:
		Clubhouse.Page.TITLE:
			_menu_index = row
			match label:
				"PLAY": _play_menu(_play_index)
				"PRACTICE": _practice_menu(_practice_index)
				"CLUBHOUSE": _clubhouse_menu(_clubhouse_index)
				"SETTINGS": _settings_menu(0)
				_: _quit_game()
		Clubhouse.Page.PLAY:
			_play_index = row
			match label:
				"4-ON-4 GAME":
					_cup_setup = false
					_setup()
				"NOKOMIS CUP":
					_cup_setup = true
					_setup()
				"CAREER":
					_career_menu()
				"LOCAL PLAY":
					_lobby()
				_:
					_title()
		Clubhouse.Page.PRACTICE:
			_practice_index = row
			match label:
				"FREE SKATE": _start(Mode.FREE_SKATE)
				"SKILLS & DRILLS": _skills_menu()
				"FIELD GUIDE":
					_guide_from = Clubhouse.Page.PRACTICE
					_guide(0)
				_: _title()
		Clubhouse.Page.CLUBHOUSE:
			_clubhouse_index = row
			match label:
				"LOCKER ROOM":
					_locker_row = 0
					_locker_tab = 0
					_start(Mode.LOCKER)
				"TEAM BUILDER":
					_open_builder()
				"TROPHY CASE":
					_trophies(0)
				_:
					_title()
		Clubhouse.Page.SETTINGS:
			if label == "BACK":
				_back()
			else:
				_adjust(row, 1)
		Clubhouse.Page.LOCKER:
			if label == "DONE":
				_clubhouse_menu(0)
			elif label == "SURPRISE ME":
				var fresh := SkaterLook.random(randi())
				fresh.number = locker.look(_locker_slot).number
				fresh.shoots = locker.look(_locker_slot).shoots
				locker.looks[_locker_slot] = fresh
				_dress_model("hat")
			else:
				_adjust(row, 1)
		Clubhouse.Page.SKILLS:
			if label == "START DRILL":
				_start(Mode.TRAINING)
			elif label == "BACK":
				_practice_menu(1)
			else:
				_adjust(row, 1)
		Clubhouse.Page.GUIDE:
			_guide(_guide_page + 1)
		Clubhouse.Page.TROPHIES:
			_trophies(_trophy_page + 1)
		Clubhouse.Page.CAREER:
			var again := _erase_armed
			_erase_armed = false
			match label:
				"START CAREER":
					locker.career = Career.begin(_club, _rules)
					locker.save()
					_standings()
				"CONTINUE":
					_standings()
				"NEW CAREER":
					if again:
						locker.career = null
						locker.save()
					else:
						_erase_armed = true
					_career_menu(0 if again else row)
				"BACK":
					_play_menu(2)
				_:
					_adjust(row, 1)
		Clubhouse.Page.TABLE:
			var career := locker.career
			if career.stage == Career.Stage.DONE:
				career.next_season()
				locker.save()
				sound.hit("power", 0.3, 1.2)
				_standings()
			else:
				_play_career()
		Clubhouse.Page.BUILDER:
			var again := _erase_armed
			_erase_armed = false
			match label:
				"KEEP THIS TEAM":
					locker.clubs.append(_build_club())
					_draft = null
					_builder_tab = 0
					locker.save()
					_builder_menu(1)
				"ANOTHER IDEA":
					_draft = null
					_dress_club()
				"SURPRISE ME":
					var fresh := CustomClub.random(locker.names_taken())
					var made := _build_club()
					for field: String in ["sweater", "stripe", "kit", "style"]:
						made.set(field, fresh.get(field))
					made.roles = fresh.roles
					locker.save()
					_build_note = ""
					_dress_club()
				"DELETE TEAM":
					if not again:
						_erase_armed = true
						_builder_menu(row)
					elif locker.remove_club(_build_slot):
						locker.save()
						_mend_picks()
						_build_slot = mini(_build_slot, _build_stops() - 1)
						_builder_tab = 0
						_locker_row = 0
						_start(Mode.LOCKER)
					else:
						_build_note = "Your career is with this club. Start a new career first"
						_builder_menu(row)
				"DONE":
					_settle_name()
					_clubhouse_menu(1)
				"NAME":
					_build_note = ""
					_settle_name()
					_builder_menu(row + 1)
				_:
					_build(row, 1)
		Clubhouse.Page.LOBBY:
			_setup()
		Clubhouse.Page.SETUP:
			match label:
				"DROP THE PUCK":
					ai_skill = [0.18, _default_skill, 0.94][_difficulty]
					_open_wide = true
					_start(Mode.GAME)
				"DRAW BRACKET", "PLAY NOKOMIS CUP":
					ai_skill = [0.18, _default_skill, 0.94][_difficulty]
					_cup = Championship.new(_club)
					_bracket()
				_:
					_adjust(row, 1)
		Clubhouse.Page.PAUSE:
			if label == "FIELD GUIDE":
				_guide_from = Clubhouse.Page.PAUSE
				_guide(0)
				return
			if label == "SETTINGS":
				_settings_menu(0)
				return
			_resume()
			if roster.missing_player() != null:
				_title()
			elif label in ["RESTART GAME", "CHANGE DRILL"]:
				if training != null:
					_start(Mode.ATTRACT)
					_skills_menu()
				else:
					_start(mode)
			elif label == "MAIN MENU":
				_title()
		Clubhouse.Page.RESULTS:
			if _cup != null:
				_bracket()
			elif _career != null:
				_standings()
			elif row == 0:
				_start(Mode.GAME)
			else:
				_title()
		Clubhouse.Page.DRAW:
			if _cup.champion >= 0:
				_title()
			else:
				_open_wide = true
				_start(Mode.GAME)


func _back() -> void:
	match menu.page:
		Clubhouse.Page.PLAY, Clubhouse.Page.PRACTICE, Clubhouse.Page.CLUBHOUSE:
			_title()
		Clubhouse.Page.SETTINGS:
			sound.preview_music = false
			if get_tree().paused:
				_show_pause()
			else:
				_title()
		Clubhouse.Page.GUIDE:
			if get_tree().paused:
				_show_pause()
			else:
				_practice_menu(2)
		Clubhouse.Page.SKILLS:
			_practice_menu(1)
		Clubhouse.Page.LOBBY:
			roster.local = false
			_play_menu(3)
		Clubhouse.Page.SETUP:
			if roster.local:
				_lobby()
			else:
				_play_menu(1 if _cup_setup else 0)
		Clubhouse.Page.CAREER:
			_play_menu(2)
		Clubhouse.Page.PAUSE:
			if roster.missing_player() == null:
				_resume()
		Clubhouse.Page.TITLE:
			_quit_game()
		Clubhouse.Page.RESULTS:
			if _cup != null:
				_bracket()
			elif _career != null:
				_standings()
			else:
				_title()
		Clubhouse.Page.TABLE:
			_career_hub("CONTINUE")
		Clubhouse.Page.TROPHIES:
			_clubhouse_menu(2)
		Clubhouse.Page.LOCKER:
			_clubhouse_menu(0)
		Clubhouse.Page.BUILDER:
			_settle_name()
			_clubhouse_menu(1)
		_:
			_title()


func _show_score() -> void:
	if training != null:
		return
	if mode == Mode.FREE_SKATE:
		hud.set_free_skate(home.score)
	else:
		hud.set_scoreboard(home, away)


## Set the HUD up for the mode that just started.
func _refresh_hud() -> void:
	hud.clear_messages()
	hud.show_play(mode not in [Mode.ATTRACT, Mode.LOCKER])
	hud.show_heat(arcade != null)
	_show_score()
	match mode:
		Mode.ATTRACT:
			if not menu.visible:
				_title()
			hud.set_help("")
			hud.show_readout(false)
		Mode.LOCKER:
			hud.show_play(false)
			hud.set_help("")
			hud.show_readout(false)
			_model_turn = 0.42
			_model_hold = 1.5
			(_model.get_node("Visual") as SkaterVisual).spin = _model_turn
			if _builder:
				_builder_menu(_locker_row)
			else:
				_locker_menu(clampi(_locker_row, 0, SkaterLook.FIELDS.size() + 3))
		Mode.GAME, Mode.FREE_SKATE, Mode.TRAINING:
			if roster.local:
				hud.set_help(_local_help())
				hud.show_readout(false)
				return
			var hint := "SHOOT  X / Space    PASS  A / E    HUSTLE  RT / Shift    VISION  L3 / Q"
			if roster.pro:
				hint = "SHOOT  X / Space    PASS  RT / E    HUSTLE  L3 / Shift    VISION  LT / Q"
			if arcade != null:
				hint += "    SPECIAL  LT + RT / X"
			hint += "\nSKILLS  LB / Z + RS / J I K L     PAUSE & GUIDE  Start / Esc     HIDE  H"
			if training != null:
				hint = SkillsRink.TASKS[station] + "     •     RESET  Back / R\n" + hint
			elif mode == Mode.FREE_SKATE:
				hint = "NEW PUCK  Back / R\n" + hint
			hud.set_help(hint)
			hud.show_readout(human != null)


func _locker_field_for(label: String) -> String:
	for field: String in SkaterLook.FIELDS:
		if SkaterLook.TITLES[field] == label:
			return field
	return ""


## Tabbed locker room page (PLAYER / LOOK / GEAR) with concise rows.
func _locker_menu(row := 0) -> void:
	var look := locker.look(_locker_slot)
	var options := []
	if _locker_tab == 0:
		options.append("PLAYER|P%d%s" % [_locker_slot + 1, "  •  SOLO" if _locker_slot == 0 else ""])
		options.append("JERSEY|" + Team.title(_club))
	for field: String in LOCKER_GROUPS[_locker_tab]:
		options.append("%s|%s" % [SkaterLook.TITLES[field], look.label(field)])
	options.append("SURPRISE ME")
	options.append("DONE")
	menu.show_page(Clubhouse.Page.LOCKER, "LOCKER ROOM", options, row,
		"%s  •  %s jersey" % [Team.town(_club), Team.KITS[Team.kit_of(_club)].capitalize()],
		"CLUBHOUSE    /    LOCKER ROOM", LOCKER_TABS.duplicate(), _locker_tab)


## Put the current look on the skater in the locker room, keep it, and turn
## the skater to show what changed.
func _dress_model(changed: String) -> void:
	var look := locker.look(_locker_slot)
	locker.save()
	if is_instance_valid(_model):
		_model.look = look.copy()
		_model.number = look.number
		_model.stick_side = look.stick_side()
		_model.restyle()
		_model_turn = PI - 0.35 if changed == "number" else 0.42
		_model_hold = 2.6
	_locker_menu(menu.index)


func _skills_menu(row := 0) -> void:
	var options := [
		"DRILL|" + SkillsRink.NAMES[station],
		"STARTING ROLE|" + SkateSkills.ROLES[roster.solo_role],
		"GAMEPAD|" + ("SKILL STICK" if roster.pro else "CLASSIC"),
		"START DRILL",
		"BACK",
	]
	menu.show_page(Clubhouse.Page.SKILLS, "SKILLS & DRILLS", options, row, "", "PRACTICE    /    SKILLS & DRILLS")
	_refresh_tip()


func _refresh_tip() -> void:
	var label := str(menu.rows[menu.index]).split("|")[0] if menu.index >= 0 and menu.index < menu.rows.size() else ""
	if menu.page == Clubhouse.Page.SETTINGS:
		sound.preview_music = get_tree().paused and label == "CLUBHOUSE MUSIC"
		match label:
			"POND":
				menu.scout = "%s  •  %s|%s" % [scenery.pond.name, scenery.pond.town, scenery.pond.blurb]
			"ON-ICE SFX":
				menu.scout = "ON-ICE FOLEY|Sticks, pucks, wooden goal boxes, snowbanks and skate edges"
			"LAKE AMBIENCE":
				menu.scout = "LAKE AMBIENCE|Winter wind, singing lake ice and distant harbor horns"
			"CLUBHOUSE MUSIC":
				menu.scout = "CLUBHOUSE ORGAN|Plays on menus; preview live while highlighted"
			"GAMEPAD":
				menu.scout = "GAMEPAD LAYOUT|Classic uses RT hustle & A pass; Skill Stick uses RT pass & LT vision"
			_:
				menu.scout = ""
		menu.queue_redraw()
		return
	if menu.page == Clubhouse.Page.TITLE:
		menu.subtitle = TITLE_NOTES[menu.index] if menu.index < TITLE_NOTES.size() else ""
		menu.queue_redraw()
		return
	if menu.page == Clubhouse.Page.PLAY:
		match label:
			"4-ON-4 GAME": menu.scout = "4-ON-4 GAME|Single three-minute game on any Minnesota pond"
			"NOKOMIS CUP": menu.scout = "NOKOMIS CUP|Three-round playoff: two road lakes and the final at Lake Nokomis"
			"CAREER": menu.scout = "CAREER|Park, City and State leagues with promotion, playoffs and trophies"
			"LOCAL PLAY": menu.scout = "LOCAL PLAY|2 to 4 players on one screen with gamepads, WASD or arrow keys"
			_: menu.scout = ""
		menu.queue_redraw()
		return
	if menu.page == Clubhouse.Page.PRACTICE:
		match label:
			"FREE SKATE": menu.scout = "FREE SKATE|Open ice with shot speed, accuracy readout and instant puck reset"
			"SKILLS & DRILLS": menu.scout = "SKILLS & DRILLS|Four timed drills to practice edges, shooting, passing and dekes"
			"FIELD GUIDE": menu.scout = "FIELD GUIDE|Complete controls reference for Classic, Skill Stick and keyboard"
			_: menu.scout = ""
		menu.queue_redraw()
		return
	if menu.page == Clubhouse.Page.CLUBHOUSE:
		match label:
			"LOCKER ROOM": menu.scout = "LOCKER ROOM|Customize all four local players: hats, hair, gloves, sticks and skates"
			"TEAM BUILDER": menu.scout = "%d OF %d CLUBS MADE|Name a club, design its jersey and pick its lineup and play style" % [locker.clubs.size(), CustomClub.MAX]
			"TROPHY CASE": menu.scout = "%d OF %d WON|Win trophies in matches and Career to unlock new gear and jerseys" % [Trophies.won(locker.records).size(), Trophies.LIST.size()]
			_: menu.scout = ""
		menu.queue_redraw()
		return
	if menu.page == Clubhouse.Page.CAREER:
		if _erase_armed:
			_erase_armed = false
			_career_menu(menu.index)
		menu.scout = _career_scout(menu.index)
		menu.queue_redraw()
		return
	if menu.page == Clubhouse.Page.BUILDER:
		_erase_armed = false
		_build_note = ""
		_settle_name()
		if menu.page == Clubhouse.Page.BUILDER:
			_builder_menu(menu.index)
		return
	if menu.page == Clubhouse.Page.SETUP:
		menu.scout = _scout(menu.index)
		menu.queue_redraw()
		return
	if menu.page != Clubhouse.Page.SKILLS:
		return
	menu.subtitle = SkillsRink.TASKS[station]
	match label:
		"DRILL": menu.scout = "%s|%s" % [SkillsRink.NAMES[station], SkillsRink.TASKS[station]]
		"STARTING ROLE": menu.scout = "%s|%s" % [SkateSkills.ROLES[roster.solo_role], SkateSkills.FOCUS[roster.solo_role]]
		"GAMEPAD": menu.scout = "GAMEPAD LAYOUT|Saved across sessions — Classic or Skill Stick"
		_: menu.scout = ""
	menu.queue_redraw()


func _guide(page: int) -> void:
	var content := FieldGuide.pages(roster.pro)
	_guide_page = posmod(page, content.size())
	var data: Array = content[_guide_page]
	var layout := "SKILL STICK" if roster.pro else "CLASSIC"
	menu.show_page(Clubhouse.Page.GUIDE, data[0], data.slice(1), 0,
		"%s     /     %d OF %d" % [layout, _guide_page + 1, content.size()],
		"", GUIDE_TABS.duplicate(), _guide_page)


func _print_sim_report() -> void:
	print("FINAL %s %d - %d %s%s" % [home.name, home.score, away.score, away.name, " (OT)" if overtime else ""])
	if arcade != null:
		print("rules=ARCADE")
	print("shots=%d passes=%d completed=%d steals=%d lost_in_snow=%d" % [
		_stats["shots"], _stats["passes"], _stats["catches"], _stats["steals"], _stats["lost"]])
	for i in 2:
		var team: Team = [home, away][i]
		var extras := ""
		var keys := team.tally.keys()
		keys.sort()
		for key: String in keys:
			extras += " %s=%d" % [key, team.tally[key]]
		print("%s style=%s skill=%.2f goals=%d shots=%d passes=%d completed=%d steals=%d possession=%.0f%s" % [
			team.name, team.style.name if team.style != null else "-", _brains[i].skill if i < _brains.size() else 0.0,
			team.score, team.shots, team.passes, team.completed, team.steals, team.possession, extras])


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and is_node_ready():
		_quit_game()
	elif what == NOTIFICATION_APPLICATION_FOCUS_OUT and is_node_ready():
		if not get_tree().paused and not menu.visible and not _is_demo and _sim_left <= 0.0 \
				and mode in [Mode.GAME, Mode.FREE_SKATE, Mode.TRAINING] \
				and phase in [Phase.PLAY, Phase.DROP, Phase.GOAL, Phase.REPLAY]:
			_pause()


func _quit_game() -> void:
	if _exiting:
		return
	_exiting = true
	sound.shutdown()
	get_tree().paused = true
	# Let the mixer retire any active streams before releasing their samples.
	for i in 5:
		await get_tree().process_frame
	get_tree().quit()


func _exit_tree() -> void:
	roster.clear()
