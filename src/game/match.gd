class_name PondMatch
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
	"4-on-4 game, Warming House Cup, Career, Local or Online Play",
	"Free Skate, Skills drills and Field Guide",
	"Locker Room, Team Builder and Trophy Case",
	"Choose pond, sound mix and gamepad controls",
	"Leave the ice",
]
const LOCKER_TABS := ["PLAYER", "LOOK", "GEAR"]
const LOCKER_GROUPS := [
	["number", "shoots", "build"],
	["hat", "hat_colour", "hair", "hair_colour", "profile", "face", "skin", "eyes", "eyewear"],
	["layer", "bottoms", "gloves", "stick", "tape", "skates"],
]
const BUILDER_TABS := ["CLUB", "LINEUP"]
const GUIDE_TABS := ["SKATING", "HANDS", "PASSING", "SHOOTING", "ARCADE"]
const SETTINGS_TABS := ["GAME", "PICTURE", "SOUND", "CONTROLS"]
## What Frame Rate steps through. Those a screen cannot show are left out.
const FRAME_RATES := [RenderScale.AUTO, 30, 60, 90, 120, RenderScale.SCREEN, RenderScale.UNLIMITED]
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
var _cup: Cup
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
var _settings_tab := 0
## The Controls tab lists the keyboard's keys, or the gamepad's buttons.
var _controls_pad := false
## On a Steam Deck (see Handheld), and whether Steam's keyboard was asked for.
var _handheld := false
var _keyboard_up := false
var _controls_note := ""
## True when the engine started with the drawing on a thread of its own.
var _threaded := false
## Set where the game would have closed and reopened, in a test that must not.
var _restart_asked := false
var _benchmark: Benchmark
## --benchmark: run the Settings benchmark as the game opens, print it, quit.
var _bench_and_quit := false
var _bench_result := {}
var _play_index := 0
var _practice_index := 0
var _clubhouse_index := 0
var _guide_from := Clubhouse.Page.PRACTICE
var _model: Skater         ## the skater on show in the locker room
var _model_turn := 0.0     ## where the turntable is
var _model_hold := 0.0     ## seconds it stays put after a change
var _tip_age := 0.0        ## seconds since the Resolution row's note was last brought up to date
var _locker_lights: Node3D ## subtle portrait key/rim rig active only in Locker Room
var sound := PondAudio.new()
var announcer := BroadcastAnnouncer.new()
var impact_fx := ImpactFx.new()
var _replay := GoalReplay.new()
var _goal_at := Vector3.ZERO
var _goal_scorer: Skater
var _is_demo := false
var _in_script := false
var _hitstop_until_usec := 0
var _scrape_rumble_cd := {}
var _last_countdown := 11
var _called_halfway := false
var _called_one_min := false
## Not the host: the length of the game the host is running.
var _net_seconds := 180.0
var _last_net_banner := ""
var _default_skill := 0.6
## Online play: Steamworks bridge, connection session, and Online Play pages.
var steam := SteamBridge.new()
var net := NetSession.new()
var _online_view := "hub"   ## "hub", "join", "browse" or "wait"
## The open games Steam last listed, and how the search for them stands:
## "searching", "found", or why it failed.
var _open_games: Array = []
var _browse_note := ""
## Where "wait" was reached from, to go back there if the join fails.
var _wait_from := "join"
var _online_lan := false    ## true when browsing LAN Play instead of Steam Online Play
var _online_note := ""
var _join_text := ""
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
	get: return null if roster.players.is_empty() else roster.me().skater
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
var _exhibition := false
var _stats := {"shots": 0, "passes": 0, "catches": 0, "steals": 0, "lost": 0}


func _ready() -> void:
	# Puck moves at priority 10, goals resolve at 20, then the clock ticks.
	process_physics_priority = 30
	print("Warming House Hockey ready")
	_default_skill = ai_skill
	add_child(sound)
	sound.puck = puck
	add_child(announcer)
	announcer.line_started.connect(hud.show_chyron)
	announcer.line_finished.connect(hud.hide_chyron)
	add_child(impact_fx)
	impact_fx.relay = func(kind: String, args: Array) -> void:
		if net.hosting():
			net.event({"burst": NetSession.Fx.BURST, "ring": NetSession.Fx.RING, "flash": NetSession.Fx.FLASH}[kind], args)
	puck.banked.connect(_on_puck_banked)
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
	menu.captured.connect(_on_captured)
	menu.fullscreen_requested.connect(_toggle_fullscreen)
	puck.passed.connect(_pass_attempt)
	rink.goal_scored.connect(_on_goal)
	puck.rink_half = rink.half_extents()
	puck.lost_in_snow.connect(_on_puck_lost)
	puck.shot.connect(_on_shot)
	puck.gained.connect(_on_puck_gained)
	add_child(steam)
	steam.invite_accepted.connect(_on_steam_invite)
	steam.lobbies_found.connect(_on_lobbies_found)
	net.game = self
	net.bind_steam(steam)
	add_child(net)
	menu.net = net
	net.lobby_changed.connect(_on_net_lobby_changed)
	net.failed.connect(_on_net_failed)
	net.started.connect(_net_started)
	net.ended.connect(_net_ended)
	net.back_to_lobby.connect(_net_show_lobby)
	net.player_left.connect(_on_net_player_left)
	net.player_joined.connect(_on_net_player_joined)
	sound.relay = func(key: String, gain: float, pitch: float, at: Vector3) -> void:
		net.event(NetSession.Fx.SOUND, [key, gain, pitch, at])

	var args := OS.get_cmdline_user_args()
	camera.closeup = "--closeup" in args
	var go_online := ""
	var no_steam := false
	var force_steam := false
	var steam_app_id := 0
	for arg in args:
		if arg == "--host" or arg.begins_with("--join="):
			go_online = arg
		elif arg.begins_with("--net-lag="):
			net.lag_ms = clampi(int(arg.trim_prefix("--net-lag=")), 0, 1000)
		elif arg.begins_with("--net-jitter="):
			net.jitter_ms = clampi(int(arg.trim_prefix("--net-jitter=")), 0, 500)
		elif arg.begins_with("--net-loss="):
			net.loss = clampf(float(arg.trim_prefix("--net-loss=")), 0.0, 0.5)
		elif arg == "--no-predict":
			net.predict = false
		elif arg == "--no-steam":
			no_steam = true
		elif arg == "--steam":
			force_steam = true
		elif arg.begins_with("--steam-app-id="):
			steam_app_id = int(arg.trim_prefix("--steam-app-id="))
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
			# Every capture draws the same full-size picture unless told otherwise.
			if not scenery.resolution.pinned:
				scenery.resolution.hold(1.0)
			scenery.resolution.lasting = true
		elif arg == "--benchmark":
			_bench_and_quit = true
		elif arg == "--deck":
			Handheld.forced = 1
		elif arg.begins_with("--bench="):
			var bench := Bench.new()
			bench.setup(args, self)
			add_child(bench)
	# Tests, the demo and the simulator always use the stock looks, and go
	# straight to the face-off.
	_in_script = "--script" in OS.get_cmdline_args()
	_exhibition = "--exhibition" in args
	if _exhibition:
		locker.path = ""
	if _in_script or "--demo" in args or _sim_left > 0.0:
		locker.path = ""
		opening_seconds = 0.0
	steam.startup(steam_app_id, no_steam or _in_script or _sim_left > 0.0, force_steam)
	var pond_given := false
	for arg in args:
		pond_given = pond_given or arg.begins_with("--pond=")
	# A pond named on the command line is for this run only and leaves the
	# saved one alone.
	var loaded := locker.load_file()
	Controls.live = locker.controls
	locker.controls.apply()
	_greet_handheld(not loaded)
	camera.view = locker.camera_view
	if "--end-view" in args:
		camera.view = BroadcastCamera.View.END_ICE
	if "--always-up" in args:
		camera.view = BroadcastCamera.View.ALWAYS_UP
	if _exhibition and "--cinematic" in args:
		locker.graphics = Scenery.Tier.CINEMATIC
	if _exhibition:
		for arg in args:
			if arg.begins_with("--graphics="):
				locker.graphics = maxi(0, Scenery.QUALITY.find(arg.trim_prefix("--graphics=").to_upper()))
	_threaded = not RenderingServer.is_on_render_thread()
	_apply_picture()
	if locker.path == Locker.DEFAULT_PATH and not locker.sized_up and not scenery.resolution.pinned:
		var look := FirstLook.new()
		look.sizing = scenery.resolution
		look.decided.connect(_on_first_look)
		add_child(look)
	sound.apply_volumes(locker.sfx_volume, locker.ambience_volume, locker.music_volume)
	announcer.apply_volume(locker.announcer_volume)
	Team.customs = locker.clubs
	_refresh_unlocks()
	if locker.path != "":
		steam.sync_achievements(locker.records)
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
	elif "--game" in args or _exhibition:
		_open_wide = true
		_start(Mode.GAME, not _exhibition)
		if _exhibition:
			# Leave the mixer time to drain at the end of a movie capture.
			for arg in args:
				if arg.begins_with("--clip-seconds="):
					var duration := maxf(1.0, float(arg.trim_prefix("--clip-seconds=")))
					get_tree().create_timer(duration, true, false, true).timeout.connect(_quit_game)
					break
	else:
		_start(Mode.ATTRACT)
		if _bench_and_quit:
			get_tree().create_timer(2.0).timeout.connect(_run_benchmark)
		var pending_lobby := steam.take_pending_lobby()
		# Straight to a lobby, for trying online play on one desk or launching from a Steam invite.
		if go_online == "--host":
			_net_host()
		elif go_online != "":
			_join_text = go_online.trim_prefix("--join=")
			_net_connect()
		elif pending_lobby > 0:
			_net_join_steam_lobby(pending_lobby)


# -------------------------------------------------------------- starting a session --

func _start(new_mode: Mode, with_player: bool = true) -> void:
	var prev_mode := mode
	Skater.sim_rng.seed = 612 if new_mode == Mode.ATTRACT else randi()
	mode = new_mode
	if prev_mode != new_mode and not _in_script and not _is_demo and _sim_left < 0.0:
		hud.transition_dissolve(0.28, 0.78)
	var where_to := _pond
	if mode == Mode.GAME and _cup != null:
		where_to = _cup.pond()
	elif mode == Mode.GAME and _career != null:
		where_to = _career.pond()
	_show_pond(where_to)
	_all_computer = not with_player or mode == Mode.ATTRACT
	sound.on_ice = mode not in [Mode.ATTRACT, Mode.LOCKER] and _sim_left < 0
	# Back from drawing somebody else's game: this machine runs its own again.
	puck.set_physics_process(true)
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
		training.gate_cleared.connect(sound.drill_gate)
		training.rep_finished.connect(sound.drill_rep)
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
		_set_locker_lights(true)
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
	camera.attract = mode == Mode.ATTRACT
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
			billing = "%s    •    %s" % [where.town.to_upper(), Cup.ROUNDS[_cup.stage]]
		elif _career != null:
			billing = "%s    •    %s    •    %s" % [where.town.to_upper(), Career.LEAGUES[_career.league], _career.stage_title()]
		_banner(where.name, billing, opening_seconds - 0.7, Hud.ICE)
		hud.show_matchup(home, away, where.weather_line)
	elif mode == Mode.FREE_SKATE and not _is_demo:
		hud.show_toast("%s    •    %s" % [scenery.pond.name, scenery.pond.town.to_upper()])
	_open_wide = false
	if _broadcast_live():
		_announce_pregame()
	if mode == Mode.GAME and roster.missing_player() != null:
		_pause()
	_update_presence()


func _broadcast_live() -> bool:
	return mode == Mode.GAME and (_exhibition or not _all_computer) and _sim_left < 0.0 and not _is_demo


func _announce_pregame() -> void:
	var online := roster.online
	var local_coop := roster.local and roster.count_side(true) == 0 and roster.players.size() >= 2
	var local_vs := roster.local and roster.count_side(true) > 0 and roster.count_side(false) > 0
	announcer.call_pregame({
		"cup_stage": _cup.stage if _cup != null else -1,
		"career_league": _career.league if _career != null else -1,
		"career_stage": _career.stage if _career != null else 0,
		"online": online,
		"online_players": roster.players.size(),
		"local_coop": local_coop,
		"local_vs": local_vs,
		"arcade": arcade != null,
		"pond_id": int(scenery.pond.id),
		"home_club": home.club_index if home != null else _club,
		"away_club": away.club_index if away != null else _rival,
	})


func _announce_recap(cup_champ := false, ot_flag := false) -> void:
	if home == null or away == null or _sim_left > 0.0 or _is_demo:
		return
	announcer.call_recap({
		"home_score": home.score,
		"away_score": away.score,
		"overtime": overtime or ot_flag,
		"cup_champ": cup_champ,
		"online": roster.online,
		"arcade": arcade != null,
		"hits": _hits,
		"home_shots": home.shots,
		"away_shots": away.shots,
		"home_passes": home.passes,
		"home_completed": home.completed,
		"away_passes": away.passes,
		"away_completed": away.completed,
		"home_steals": home.steals,
		"away_steals": away.steals,
	})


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
	rink.set_snow_sparkle(where.snow_sparkle)
	sound.wind_gain = where.wind
	sound.crowd_gain = where.crowd
	sound.distant = where.distant
	menu.place = where.name


func _set_locker_lights(active: bool) -> void:
	if active and _locker_lights == null:
		_locker_lights = Node3D.new()
		_locker_lights.name = "LockerLights"
		add_child(_locker_lights)
		# Sculptural 3/4 Rembrandt winter key light for crisp corneal catchlights & skin pore relief.
		var key := Kit.lamp(_locker_lights, Vector3(2.05, 2.38, 2.85), Color("fff0de"), 1.60, 7.0)
		key.light_specular = 0.90
		# Crisp cool sky-blue rim kicker to carve silhouette & subsurface ear glow.
		var rim := Kit.lamp(_locker_lights, Vector3(-1.75, 2.15, 0.45), Color("8cc0ff"), 1.85, 6.0)
		rim.light_specular = 0.45
		# Subtle cool snow-bounce fill under the brow and helmet brim without flattening facial contrast.
		var fill := Kit.lamp(_locker_lights, Vector3(-0.65, 0.90, 3.15), Color("b8d6ff"), 0.28, 5.0)
		fill.light_specular = 0.12
	if _locker_lights != null:
		_locker_lights.visible = active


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
	if net.hosting():
		arcade.thump.connect(func(amount: float) -> void: net.event(NetSession.Fx.SHAKE, [amount]))
		arcade.relay = func(kind: String, args: Array) -> void:
			net.event({"burst": NetSession.Fx.BURST, "ring": NetSession.Fx.RING, "flash": NetSession.Fx.FLASH}[kind], args)


func _clear() -> void:
	_clear_hitstop()
	announcer.stop()
	impact_fx.clear()
	_scrape_rumble_cd.clear()
	_last_countdown = 11
	_called_halfway = false
	_called_one_min = false
	_last_net_banner = ""
	sound.replay_speed = 1.0
	hud.reset_scores()
	hud.set_replay_chrome(false)
	camera.clear_goal_focus()
	_goal_scorer = null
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
	if roster.seated():
		roster.release_skaters()
	else:
		roster.clear()
	_sync_focus()
	_set_locker_lights(false)
	_model = null
	camera.attract = false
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
			# Online, everybody brings the look from their own locker room.
			var guest := roster.in_slot(slot) if roster.online else null
			people[i] = (guest.look if guest != null and guest.look != null else locker.look(slot)).copy()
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
			skater.number = spare.pop_front() if not spare.is_empty() else 30 + i
		_skater_root.add_child(skater)
		team.skaters.append(skater)
		skater.pass_made.connect(_on_pass.bind(skater))
		skater.stripped.connect(_on_steal)
		skater.poked.connect(func() -> void: sound.stick_clack(0.24, skater.global_position))
		skater.stick_lifted.connect(_on_stick_lifted.bind(skater))
		skater.body_bumped.connect(_on_body_bumped.bind(skater))
		skater.shot_blocked.connect(_on_shot_blocked.bind(skater))
		skater.caught_puck.connect(func(speed: float, was_pass: bool) -> void: sound.catch_puck(speed, was_pass, skater.global_position))
		skater.puck_bobbled.connect(func(speed: float) -> void: sound.stick_clack(clampf(0.28 + speed * 0.01, 0.28, 0.48), skater.global_position))
		skater.stride_pushed.connect(_on_stride.bind(skater))
		(skater.get_node("Controller") as PlayerController).switch_requested.connect(_switch_skater.bind(skater))


func _on_stride(power: float, skater: Skater) -> void:
	# Online, the loud skates are this machine's player's, not everybody's.
	var close := skater == sound.observer or (skater.is_human and not roster.online)
	sound.stride(power, close, skater.global_position)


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
	# A machine that is drawing the host's game runs none of its own.
	if net.watching():
		return
	_game_tick(dt)
	if net.hosting() and net.in_game:
		net.host_after_tick()


func _game_tick(dt: float) -> void:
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
					_record(true)
					if _new_puck_for != null:
						puck.reserve_for(_new_puck_for, 2.5)
				return
			if puck.carrier != null:
				puck.carrier.team.possession += dt
			if mode != Mode.FREE_SKATE and not overtime:
				clock -= dt
				_clock_calls(match_seconds)
				if mode == Mode.GAME and _sim_left < 0.0 and clock > 0.0 and clock <= 10.0:
					var sec := ceili(clock)
					if sec < _last_countdown:
						_last_countdown = sec
						sound.countdown_tick(sec)
				if clock <= 0.0:
					clock = 0.0
					_time_up()
			for brain in _brains:
				brain.seconds_left = clock
				brain.sudden_death = overtime
			if not _is_demo and _sim_left < 0.0 and not _in_script:
				for player in roster.players:
					var s := player.skater
					if not is_instance_valid(s) or s.frozen:
						continue
					var cd := maxf(0.0, float(_scrape_rumble_cd.get(s, 0.0)) - dt)
					if s.scrape > 0.72 and s.velocity.length() > 5.5 and cd <= 0.0:
						player.rumble(0.14, 0.06, 0.06)
						cd = 0.18
					_scrape_rumble_cd[s] = cd
		Phase.GOAL, Phase.REPLAY:
			_phase_time -= dt
			if _phase_time <= 0.0:
				if phase == Phase.GOAL and _replay.start(_goal_at, _goal_scorer):
					phase = Phase.REPLAY
					_phase_time = _replay.duration()
					hud.replay_hint()
					hud.set_replay_angle(_replay.angle_label())
				else:
					_after_goal()
		Phase.FINAL:
			pass

	if _sim_left > 0.0 and phase == Phase.FINAL and not _exiting:
		_print_sim_report()
		_quit_game()


## The booth's halfway and final-minute calls. `length` is how long the game
## is: this machine's own setting, or the host's in a game it is drawing.
func _clock_calls(length: float) -> void:
	if not _broadcast_live():
		return
	if not _called_halfway and length >= 120.0 and clock <= length * 0.5 and clock > 65.0:
		_called_halfway = true
		announcer.call_midgame(home.score, away.score)
	if not _called_one_min and length >= 90.0 and clock <= 60.0 and clock > 15.0:
		_called_one_min = true
		announcer.call_final_minute(home.score, away.score)


func _process(dt: float) -> void:
	_tick_hitstop()
	# The Resolution row reports the size the picture has settled at.
	_tip_age += dt
	if _tip_age > 0.5 and menu.visible and menu.page == Clubhouse.Page.SETTINGS \
			and menu.index < menu.rows.size() and str(menu.rows[menu.index]).begins_with("RESOLUTION|"):
		_tip_age = 0.0
		_refresh_tip()
	# The host keeps the clock in an online game. Everybody else reads it here,
	# so they hear the same calls from their own booth.
	if net.watching() and phase == Phase.PLAY and not overtime:
		_clock_calls(_net_seconds)
	# A Deck has no keys. Steam's keyboard comes up while a name or a code is
	# being typed and goes away with the row. On a desk it is only asked for
	# when the row was reached on a pad, and Steam only shows it in Big Picture.
	var typing := menu.visible and menu.naming()
	if typing != _keyboard_up:
		_keyboard_up = typing
		if not typing:
			steam.hide_keyboard()
		elif _handheld or menu.on_pad():
			steam.show_keyboard(menu.field_rect())
	sound.voice_ducking = announcer.is_speaking()
	sound.replay_speed = _replay.current_speed() if phase == Phase.REPLAY and _replay.playing else 1.0
	if phase == Phase.REPLAY and _replay.playing:
		hud.set_replay_angle(_replay.angle_label())
	if is_instance_valid(_model):
		camera.portrait = mode == Mode.LOCKER and _locker_tab == 1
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
	_record(false)
	camera.clear_goal_focus()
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
	_record(true)
	puck.place(Vector3.ZERO)
	# A dropped puck never lands dead: it skips off a little way, so neither
	# centre is handed the draw.
	puck.velocity = Vector3(Skater.sim_rng.randf_range(-1.6, 1.6), 0.0, Skater.sim_rng.randf_range(-2.2, 2.2))
	sound.puck_drop(puck.global_position)
	rink.set_goals_armed(true)
	for brain in _brains:
		brain.active = true
	for skater in Skater.all:
		skater.frozen = false


func _time_up() -> void:
	if mode != Mode.ATTRACT:
		sound.final_buzzer(home.score == away.score)
	if home.score == away.score:
		overtime = true
		if mode != Mode.ATTRACT:
			_banner("OVERTIME", "Next goal wins", 1.6, Hud.ICE)
		if _broadcast_live():
			announcer.call_overtime()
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
	if roster.online:
		_net_results(winner.name + " WIN", label)
		return
	var had := Trophies.won(locker.records)
	var cup_won := false
	if _cup != null:
		label = Cup.ROUNDS[_cup.stage] + "    /    " + label
		_cup.record(home, away, overtime)
		if _cup.champion == _club and not _cup.eliminated:
			cup_won = true
			if _counts():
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
	if not _all_computer:
		_announce_recap(cup_won)


## True for games that go towards the trophies: a person or a team of people
## against the computer.
func _counts() -> bool:
	return mode == Mode.GAME and not _all_computer and _sim_left < 0.0 and not roster.online \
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
		if locker.path != "":
			steam.sync_achievements(locker.records)
	return prizes


## Tell the locker room which gear is still to be won.
func _refresh_unlocks() -> void:
	SkaterLook.shut = Trophies.shut(locker.records)
	for look in locker.looks:
		look.settle()


# ------------------------------------------------------------------- things happen --

func _on_puck_banked(speed: float, wood: bool) -> void:
	sound.bank(speed, wood, puck.global_position)
	var n := puck.last_hit_normal
	if wood and speed >= 5.0:
		impact_fx.wood_clang(puck.global_position, n, clampf(speed / 22.0, 0.25, 1.35))
		if speed >= 11.5 and mode != Mode.ATTRACT:
			sound.near_miss(speed, puck.global_position)
		if speed >= 13.5 and _broadcast_live():
			announcer.call_post_clang()
		if speed >= 13.0:
			scenery.cheer_goal(0.75, 0.45)
		if speed >= 10.0 and mode != Mode.ATTRACT:
			var amt := clampf(speed / 48.0, 0.08, 0.22)
			camera.shake(amt)
			if net.hosting():
				net.event(NetSession.Fx.SHAKE, [amt])
		if puck.last_shooter != null and puck.last_shooter.is_human and not _is_demo and speed >= 8.0:
			puck.last_shooter.player.rumble(0.35, 0.22, 0.09)
	elif not wood and speed >= 6.5:
		impact_fx.snow_burst(puck.global_position, n, clampf(speed / 22.0, 0.25, 1.25))


func _on_stick_lifted(victim: Skater, skater: Skater) -> void:
	sound.stick_clack(0.50, victim.global_position)
	if not _is_demo:
		if skater.is_human:
			skater.player.rumble(0.16, 0.05, 0.05)
		if victim.is_human:
			victim.player.rumble(0.18, 0.08, 0.06)


func _on_shot_blocked(speed: float, skater: Skater) -> void:
	sound.shot_block(speed, skater.global_position)
	if speed >= 10.0:
		impact_fx.check_burst(skater.global_position, clampf(speed / 28.0, 0.25, 0.95))
	if skater.is_human and not _is_demo:
		skater.player.rumble(0.28, 0.44, 0.11)


func _on_body_bumped(victim: Skater, impact: float, skater: Skater) -> void:
	sound.body_bump(impact, victim.global_position)
	if impact < 2.2:
		return
	var mid := (skater.global_position + victim.global_position) * 0.5
	impact_fx.check_burst(mid, clampf(impact / 7.5, 0.25, 1.3))
	if impact >= 3.5 and mode != Mode.ATTRACT:
		var amt := clampf(impact / 22.0, 0.07, 0.18)
		camera.shake(amt)
		if net.hosting():
			net.event(NetSession.Fx.SHAKE, [amt])
	if not _is_demo:
		if skater.is_human:
			skater.player.rumble(0.22, 0.30, 0.09)
		if victim.is_human:
			victim.player.rumble(0.28, 0.38, 0.11)


## Brief visual-only impact pause in live offline human play (never touches sim/tests/online).
func _hitstop(seconds: float) -> void:
	if seconds <= 0.0 or _in_script or _is_demo or _sim_left > 0.0 or net.active() or mode == Mode.ATTRACT or get_tree().paused:
		return
	var until := Time.get_ticks_usec() + int(clampf(seconds, 0.01, 0.07) * 1000000.0)
	if until > _hitstop_until_usec:
		_hitstop_until_usec = until
	Engine.time_scale = 0.08


func _tick_hitstop() -> void:
	if _hitstop_until_usec > 0 and (Time.get_ticks_usec() >= _hitstop_until_usec or get_tree().paused or net.active()):
		_clear_hitstop()


func _clear_hitstop() -> void:
	_hitstop_until_usec = 0
	if not is_equal_approx(Engine.time_scale, 1.0):
		Engine.time_scale = 1.0


func _on_shot(speed: float) -> void:
	var shooter := puck.last_touch
	var kind := shooter.skills.shot if shooter != null else "WRIST"
	if arcade == null or puck.blaze < 1.0:
		sound.shot(kind, speed, puck.global_position)
	var is_one_timer := kind == "ONE-TIMER"
	var is_slap := kind == "SLAP" or speed >= 26.0
	var power := clampf((speed - 13.0) / 20.0, 0.0, 1.2)
	if speed >= 18.0 or is_one_timer:
		impact_fx.shot_burst(puck.global_position, puck.velocity, power, is_one_timer)
	if mode != Mode.ATTRACT:
		if is_one_timer:
			camera.punch(puck.velocity, 0.26)
			camera.shake(0.16)
			if net.hosting():
				net.event(NetSession.Fx.SHAKE, [0.16])
			_hitstop(0.036)
		elif is_slap:
			camera.punch(puck.velocity, 0.14)
			camera.shake(0.08)
			if net.hosting():
				net.event(NetSession.Fx.SHAKE, [0.08])
	_shot_speed = speed
	_shot_from = puck.global_position
	_stats["shots"] += 1
	puck.last_touch.team.shots += 1
	if arcade != null:
		arcade.earn(puck.last_touch.team, "shot")
	if training != null:
		training.shot(puck.last_touch)
	if puck.last_touch.is_human and not _is_demo:
		if roster.online:
			# The readout belongs on the shooter's own screen.
			var who := puck.last_touch.player
			if who == roster.me():
				hud.set_last_shot(speed, puck.last_touch.skills)
			else:
				net.event(NetSession.Fx.SHOT, [who.slot, hud.shot_text(speed, puck.last_touch.skills)])
		elif roster.local:
			hud.local_shot(puck.last_touch.player, speed)
		else:
			hud.set_last_shot(speed, puck.last_touch.skills)
		if is_one_timer:
			puck.last_touch.player.rumble(0.45, 0.78, 0.16)
		elif is_slap:
			puck.last_touch.player.rumble(0.26, 0.56, 0.13)
		else:
			puck.last_touch.player.rumble(0.12, 0.24, 0.075)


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
	scenery.cheer_goal(2.6, 1.0)
	var card_scorer := puck.last_touch
	_goal_scorer = card_scorer
	var goal_color := scorers.color if mode != Mode.FREE_SKATE else Hud.GOLD
	impact_fx.goal_pop(goal.global_position, goal.front_normal(), goal_color, arcade == null)
	if mode != Mode.ATTRACT:
		camera.punch(-goal.front_normal(), 0.28)
		camera.shake(0.28)
		camera.focus_goal(goal.global_position, 1.95, card_scorer)
		if net.hosting() and arcade == null:
			net.event(NetSession.Fx.SHAKE, [0.28])
		_hitstop(0.052)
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
		_banner(shout, detail, 0.95, goal_color)
		var kicker := "%s  •  %s" % [shout.replace("!", ""), scorers.name if mode != Mode.FREE_SKATE else "FREE SKATE"]
		var scorer_tag := ""
		if card_scorer != null and card_scorer.number > 0:
			var surname := scorers.nameplate_for(card_scorer) if mode != Mode.FREE_SKATE else ""
			scorer_tag = ("#%d %s   •   " % [card_scorer.number, surname]) if surname != "" else ("#%d   •   " % card_scorer.number)
		var card_line: String
		if puck.state == Puck.State.CARRIED:
			card_line = "%sWALKED IT IN" % scorer_tag
		elif _shot_speed <= 0.0:
			card_line = "%sLOOSE PUCK" % scorer_tag
		else:
			var shot_label := card_scorer.skills.shot if card_scorer != null else "SHOT"
			card_line = "%s%s   •   %d MPH   •   %d FT" % [scorer_tag, shot_label, roundi(_shot_speed * Hud.MPH_PER_MPS), roundi(feet)]
		hud.show_goal_card(kicker, card_line, goal_color, scorers.name if mode != Mode.FREE_SKATE else "")
		if _broadcast_live():
			announcer.call_goal({
				"long_double": long,
				"cannon": cannon,
				"one_timer": card_scorer != null and card_scorer.skills.shot == "ONE-TIMER",
				"walkin": puck.state == Puck.State.CARRIED,
				"home_score": home.score,
				"away_score": away.score,
				"points": 2 if long else 1,
				"scorer_home": scorers == home,
			})
	_goal_at = goal.global_position
	net.event(NetSession.Fx.GOAL, [_goal_at])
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
	camera.clear_goal_focus()
	_goal_scorer = null
	hud.set_replay_chrome(false)
	hud.hide_goal_card()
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
	_record(false)
	sound.hit("bank", 0.62, 0.86, puck.global_position)
	var inward := -Vector3(puck.global_position.x, 0.0, puck.global_position.z)
	impact_fx.snow_burst(puck.global_position, inward, 1.15)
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
		_toast("IN THE SNOW    %s PUCK" % _new_puck_for.name)
	else:
		_toast("IN THE SNOW")


func _on_puck_gained(carrier: Skater) -> void:
	if training != null:
		training.gained(carrier)
	_shot_speed = 0.0
	if puck.pass_target == carrier:
		_stats["catches"] += 1
		carrier.team.completed += 1
		if arcade != null:
			arcade.earn(carrier.team, "pass")
		if carrier.is_human and not _is_demo:
			carrier.player.rumble(0.14, 0.08, 0.05)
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
	if by.is_human and not _is_demo:
		by.player.rumble(0.10, 0.05, 0.045)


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
		_hitstop(0.045)
		if _broadcast_live():
			announcer.call_arcade_event("bighit")


func _on_heat_full(team: Team) -> void:
	# A machine drawing the host's game is sent the sound; the words are for
	# whoever is on that team at this one.
	if not net.watching():
		sound.hit("power", 0.2, 1.5)
	if roster.online:
		if human != null and human.team == team:
			hud.show_toast("%s READY    LT + RT  /  X" % Arcade.NAMES[human.skills.role])
		return
	if _people_on(team) > 0:
		hud.show_toast("%s READY    LT + RT  /  X" % ("SPECIAL" if roster.local else Arcade.NAMES[human.skills.role]))


func _on_special(skater: Skater, title: String) -> void:
	_specials += int(skater.team == home)
	sound.hit("power", 0.42)
	if skater.skills.role == SkateSkills.Role.TWO_WAY:
		sound.hit("ice", 0.5, 1.7)
	_toast("%s    •    %s" % [skater.team.name, title])
	if _broadcast_live():
		announcer.call_arcade_event("special")


func _people_on(team: Team) -> int:
	var count := 0
	for skater in team.skaters:
		if skater.is_human:
			count += 1
	return count


func _local_help() -> String:
	var text := roster.help_text()
	if arcade != null:
		var keys := locker.controls
		text = "SPECIAL    %s  on WASD     6  on arrows     %s + %s  on a pad\n" % [
			Controls.name_of(keys.seat_key("special")), keys.button_name("lt"), keys.button_name("rt")] + text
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
	announcer.set_muted(sound.muted)
	hud.show_toast("SOUND OFF" if sound.muted else "SOUND ON")
	if menu.page == Clubhouse.Page.SETTINGS:
		_settings_menu(menu.index)


func _toggle_fullscreen() -> void:
	var window := get_window()
	var full := window.mode == Window.MODE_FULLSCREEN or window.mode == Window.MODE_EXCLUSIVE_FULLSCREEN
	if full:
		window.mode = Window.MODE_WINDOWED
		var usable := DisplayServer.screen_get_usable_rect(window.current_screen)
		var target := Vector2i(mini(1600, usable.size.x - 40), mini(900, usable.size.y - 60))
		if target.x > 640 and target.y > 360:
			window.size = target
			window.move_to_center()
	else:
		window.mode = Window.MODE_FULLSCREEN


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

	if is_instance_valid(_benchmark):
		if event.is_action_pressed("quit") or Clubhouse.button(event, JOY_BUTTON_B) or Clubhouse.button(event, JOY_BUTTON_START):
			_stop_benchmark()
		return
	if menu.visible or _is_demo or _sim_left > 0:
		return
	if roster.local and event is InputEventJoypadButton and roster.find_device(event.device) == null:
		return
	if event.is_action_pressed("quit") or event.is_action_pressed("pause_game") or Clubhouse.button(event, JOY_BUTTON_START):
		_pause()
	elif net.watching():
		# The host decides; anybody may ask.
		if (camera.establishing() or phase == Phase.REPLAY) and Clubhouse.accept(event):
			net.ask_skip()
	elif phase == Phase.DROP and camera.establishing() and Clubhouse.accept(event):
		net_skip()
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
	_clear_hitstop()
	announcer.stop()
	sound.preview_music = false
	if net.active():
		net.leave()
	net.listen(false)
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
	announcer.stop()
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
	var online_row := "ONLINE PLAY" if steam.active() else "ONLINE PLAY|STEAM ONLY"
	var options := ["4-ON-4 GAME", "WARMING HOUSE CUP", career_row, "LOCAL PLAY", "LAN PLAY", online_row, "BACK"]
	_play_index = clampi(row, 0, options.size() - 1)
	menu.show_page(Clubhouse.Page.PLAY, "PLAY", options, _play_index,
		"Pick a mode on " + scenery.pond.name, "MAIN    /    PLAY")
	_refresh_tip()


func _practice_menu(row := _practice_index) -> void:
	announcer.stop()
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
	announcer.stop()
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


func _apply_picture() -> void:
	scenery.set_quality(locker.graphics)
	camera.use_lens = scenery.drawn_quality() >= Scenery.Tier.BALANCED
	scenery.resolution.choose(locker.resolution)
	scenery.resolution.pace(locker.frame_rate, locker.vsync)
	scenery.sync_picture()
	camera.sync_lens()
	# The menus fit themselves to the window either way; this sizes the rest.
	get_window().content_scale_factor = Hud.LARGE if locker.large_hud else 1.0
	hud.counter.sizing = scenery.resolution
	hud.counter.preset = Scenery.QUALITY[scenery.drawn_quality()]
	if hud.counter.visible != locker.frame_counter:
		hud.counter.show_counter(locker.frame_counter)


## The Frame Rate choices that mean something on this screen, with V-Sync as
## it is set: a screen cannot show more frames than it refreshes, and without
## V-Sync there is nothing for "unlimited" to be held back by.
func _frame_rates() -> Array:
	var out := []
	for rate: int in FRAME_RATES:
		if locker.vsync and (rate == RenderScale.UNLIMITED or rate > scenery.resolution.refresh() + 0.5):
			continue
		out.append(rate)
	return out


static func _frame_rate_name(rate: int) -> String:
	match rate:
		RenderScale.AUTO: return "AUTO"
		RenderScale.SCREEN: return "SCREEN"
		RenderScale.UNLIMITED: return "UNLIMITED"
	return str(rate)


## A whole number of frames a second where there is one, a tenth otherwise.
static func _rate_text(rate: float) -> String:
	return "%d" % roundi(rate) if absf(rate - roundf(rate)) < 0.05 else "%.1f" % rate


## True when something chosen in Settings waits for the game to be reopened:
## Lite, which another renderer draws, and the thread the drawing runs on.
func _restart_pending() -> bool:
	return scenery.drawn_quality() != locker.graphics or locker.render_thread != _threaded


## Close the game and open it again as it was started.
func _restart() -> void:
	locker.save()
	if _in_script:
		_restart_asked = true
		return
	# The engine keeps what came after "--" apart: the game's own switches.
	var args := OS.get_cmdline_args()
	if not OS.get_cmdline_user_args().is_empty():
		args.append("--")
		args.append_array(OS.get_cmdline_user_args())
	OS.set_restart_on_exit(true, args)
	_quit_game()


## The first few seconds on a new computer have been timed (see FirstLook).
func _on_first_look(preset: int, balanced_ms: float) -> void:
	# The player got to Settings first: their choice stands.
	if locker.sized_up:
		return
	locker.sized_up = true
	print("first look: Balanced takes %.1f ms a frame here; starting on %s" % [balanced_ms, Scenery.QUALITY[preset]])
	if preset != locker.graphics:
		locker.graphics = preset
		_apply_picture()
		var name_of: String = Scenery.QUALITY[preset].capitalize()
		if preset == Scenery.Tier.LITE:
			hud.show_banner("PICTURE SET TO LITE", "The best fit for this computer. It starts the next time the game is opened", 6.0)
		else:
			hud.show_banner("PICTURE SET TO " + name_of.to_upper(), "The best fit for this computer. Change it in Settings", 5.0)
		if menu.visible and menu.page == Clubhouse.Page.SETTINGS:
			_settings_menu(menu.index)
	locker.save()


## Sets the game up for a Steam Deck when it is on one: its own pad is what
## it is played on from the first screen, and a save nobody has played on
## gets the handheld's starting settings.
func _greet_handheld(fresh: bool) -> void:
	_handheld = Handheld.deck(steam)
	if not _handheld:
		return
	menu.pad_first()
	_controls_pad = true
	if fresh:
		Handheld.settle(locker)


# --------------------------------------------------------------------- controls --

## The Controls tab's line for a key or button row.
func _control_tip(row: int) -> String:
	var keys := locker.controls
	if menu.listening == row:
		return "PRESS IT NOW|Press the %s for this. Esc leaves it as it was" % ("button" if _controls_pad else "key")
	if _controls_note != "":
		return "%s|%s" % [str(menu.rows[row]).split("|")[0], _controls_note]
	if _controls_pad:
		var id: String = Controls.BUTTONS[clampi(row - 1, 0, Controls.BUTTONS.size() - 1)]
		var layout := "Skill Stick" if roster.pro else "Classic"
		return "%s LAYOUT|Enter or A, then the button to use. The game came with this on %s" % [layout.to_upper(), Controls.BUTTON_NAMES[id]]
	var action: String = Controls.KEYS[clampi(row - 1, 0, Controls.KEYS.size() - 1)][0]
	if keys.crowds_second_keyboard():
		return "CHANGE KEY|One of these keys is the arrow-keys player's, so Local Play's WASD player keeps the standard keys"
	return "CHANGE KEY|Enter, then the key to use. The game came with this on %s" % Controls.name_of(Controls.default_key(action))


## A key or button was pressed for the row that was waiting for one.
func _on_captured(row: int, event: InputEvent) -> void:
	if menu.page != Clubhouse.Page.SETTINGS or SETTINGS_TABS[_settings_tab] != "CONTROLS":
		return
	var keys := locker.controls
	var note := ""
	if _controls_pad:
		var id := Controls.id_of(event)
		if event is InputEventKey:
			note = "That was a key. Set Showing to Keyboard to move keys"
		elif id == "" or row < 1 or row > Controls.BUTTONS.size():
			note = "Only A, B, X, Y, the bumpers, the triggers and the stick clicks can trade places"
		else:
			note = keys.set_button(Controls.BUTTONS[row - 1], id)
	elif not event is InputEventKey:
		note = "That was a gamepad button. Set Showing to Gamepad to move buttons"
	elif row >= 1 and row <= Controls.KEYS.size():
		note = keys.set_key(Controls.KEYS[row - 1][0], (event as InputEventKey).physical_keycode)
	_controls_changed(row, note)


## Put the controls as they now stand into use, and keep them.
func _controls_changed(row: int, note := "") -> void:
	locker.controls.apply()
	for player in roster.players:
		player.bind_input()
	locker.save()
	_controls_note = note
	_settings_menu(row)
	# The corner hints name keys and buttons: bring them up to date under the menu.
	if mode in [Mode.GAME, Mode.FREE_SKATE, Mode.TRAINING]:
		hud.set_help(_local_help() if roster.local else _play_hint())


# -------------------------------------------------------------------- benchmark --

func _run_benchmark() -> void:
	if is_instance_valid(_benchmark):
		return
	_benchmark = Benchmark.new()
	_benchmark.scenery = scenery
	_benchmark.share = locker.resolution if locker.resolution > 0.0 else scenery.resolution.sharp_share()
	_benchmark.apply = func(preset: int) -> void:
		scenery.set_quality(preset)
		camera.use_lens = scenery.drawn_quality() >= Scenery.Tier.BALANCED
		scenery.sync_picture()
		camera.sync_lens()
	_benchmark.progressed.connect(func(preset: int, step: int, steps: int) -> void:
		hud.show_banner("BENCHMARK", "%s    •    %d of %d    •    Esc to stop" % [Scenery.QUALITY[preset], step, steps],
			Benchmark.WARM_UP + Benchmark.WATCH + 1.0))
	_benchmark.finished.connect(_on_benchmark)
	menu.close()
	add_child(_benchmark)
	_benchmark.start()


func _stop_benchmark() -> void:
	if not is_instance_valid(_benchmark):
		return
	_benchmark.cancel()
	_benchmark = null
	hud.hide_banner()
	_apply_picture()
	_settings_menu(0)


func _on_benchmark(result: Dictionary) -> void:
	_benchmark = null
	_bench_result = result
	hud.hide_banner()
	_apply_picture()
	if _bench_and_quit:
		print(Benchmark.as_text(result, "%s, %s" % [RenderingServer.get_video_adapter_name(), OS.get_name()]))
		_quit_game()
		return
	_benchmark_page()


func _benchmark_page(row := -1) -> void:
	var options := []
	var best: int = _bench_result.best
	for line: Dictionary in _bench_result.rows:
		options.append("%s|%s%d FPS%s" % [Scenery.QUALITY[line.preset], "" if line.measured else "ABOUT ", roundi(line.fps),
			"  •  BEST FIT" if line.preset == best else ""])
	if best != locker.graphics:
		options.append("USE " + Scenery.QUALITY[best])
	options.append("COPY RESULTS")
	options.append("BACK")
	var drawn: Vector2i = _bench_result.drawn
	# Open on the offer to switch if there is one, and on the way out if not.
	var opens_on := options.size() - 3 if best != locker.graphics else options.size() - 1
	menu.show_page(Clubhouse.Page.BENCH, "BENCHMARK", options, opens_on if row < 0 else row,
		"Timed at %d × %d with V-Sync off and no frame cap" % [drawn.x, drawn.y], "SETTINGS    /    BENCHMARK")
	_refresh_tip()


func _benchmark_choose(row: int, label: String) -> void:
	if label.begins_with("USE "):
		locker.graphics = _bench_result.best
		locker.sized_up = true
		_apply_picture()
		locker.save()
		_benchmark_page(menu.rows.size() - 3)
	elif label == "COPY RESULTS":
		DisplayServer.clipboard_set(Benchmark.as_text(_bench_result, "%s, %s" % [
			RenderingServer.get_video_adapter_name(), OS.get_name()]))
		hud.show_toast("RESULTS COPIED")
	elif label == "BACK":
		_settings_menu(0)
	else:
		menu.index = row
		_refresh_tip()


## Settings, a tab at a time. Opened from the pause menu it leaves out what
## cannot change with a game under way.
func _settings_menu(row := 0) -> void:
	var paused_in_game := get_tree().paused
	var options := []
	match SETTINGS_TABS[_settings_tab]:
		"GAME":
			if not paused_in_game:
				options.append("POND|" + scenery.pond.name)
			options.append("CAMERA|" + BroadcastCamera.VIEWS[camera.view])
			options.append("GAMEPAD|" + ("SKILL STICK" if roster.pro else "CLASSIC"))
			options.append("HUD SIZE|" + ("LARGE" if locker.large_hud else "NORMAL"))
		"PICTURE":
			options.append("GRAPHICS|" + Scenery.QUALITY[locker.graphics])
			options.append("RESOLUTION|" + ("AUTO" if locker.resolution <= 0.0 else "%d%%" % roundi(locker.resolution * 100.0)))
			options.append("V-SYNC|" + ("ON" if locker.vsync else "OFF"))
			options.append("FRAME RATE|" + _frame_rate_name(locker.frame_rate))
			options.append("FRAME COUNTER|" + ("ON" if locker.frame_counter else "OFF"))
			options.append("THREADED DRAWING|" + ("ON" if locker.render_thread else "OFF"))
			# Neither is for the middle of a game: one closes it, one takes the ice over.
			if not paused_in_game and not net.active():
				if _restart_pending():
					options.append("RESTART NOW")
				options.append("RUN BENCHMARK")
		"CONTROLS":
			var keys := locker.controls
			options.append("SHOWING|" + ("GAMEPAD" if _controls_pad else "KEYBOARD"))
			if _controls_pad:
				for id: String in Controls.BUTTONS:
					options.append("%s|%s|key" % [Controls.role(id, roster.pro), keys.button_name(id)])
			else:
				for entry: Array in Controls.KEYS:
					options.append("%s|%s|key" % [entry[1], keys.key_name(entry[0]).to_upper()])
			options.append("RESET TO DEFAULTS")
		"SOUND":
			options.append("ON-ICE SFX|%d%%" % roundi(locker.sfx_volume * 100.0))
			options.append("LAKE AMBIENCE|%d%%" % roundi(locker.ambience_volume * 100.0))
			options.append("CLUBHOUSE MUSIC|%d%%" % roundi(locker.music_volume * 100.0))
			options.append("ANNOUNCERS|%d%%" % roundi(locker.announcer_volume * 100.0))
	options.append("BACK")
	row = clampi(row, 0, options.size() - 1)
	var label: String = str(options[row]).split("|")[0]
	sound.preview_music = paused_in_game and label == "CLUBHOUSE MUSIC"
	var key_label := "V" if _mute_key() == KEY_V else "M"
	var sub := "Mute anytime with %s%s" % [key_label, "    •    MUTED" if sound.muted else ""]
	var crumb := ("PAUSED" if paused_in_game else "MAIN") + "    /    SETTINGS"
	menu.show_page(Clubhouse.Page.SETTINGS, "SETTINGS", options, row, sub, crumb, SETTINGS_TABS.duplicate(), _settings_tab)
	_refresh_tip()


## Settings opened afresh, on its first tab.
func _open_settings() -> void:
	_settings_tab = 0
	_settings_menu(0)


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
			choices.append("PLAY THE CUP")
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
	var title := "WARMING HOUSE CUP" if _cup_setup else "4-ON-4 GAME"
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
		"DRAW BRACKET", "PLAY THE CUP":
			return "WARMING HOUSE CUP|Two road ponds, then the final back at the warming house"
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
			"ANNOUNCERS":
				locker.announcer_volume = clampf(snappedf(locker.announcer_volume + step * 0.1, 0.1), 0.0, 1.0)
				announcer.apply_volume(locker.announcer_volume)
				if locker.announcer_volume > 0.01:
					announcer.audition()
				locker.save()
			"CAMERA":
				camera.view = posmod(camera.view + step, BroadcastCamera.VIEWS.size())
				locker.camera_view = camera.view
				locker.save()
			"GRAPHICS":
				locker.graphics = posmod(locker.graphics + step, Scenery.QUALITY.size())
				locker.sized_up = true
				_apply_picture()
				locker.save()
			"V-SYNC":
				locker.vsync = not locker.vsync
				# With V-Sync on, the screen's own rate is as unlimited as it gets.
				if locker.frame_rate not in _frame_rates():
					locker.frame_rate = RenderScale.SCREEN
				_apply_picture()
				locker.save()
			"FRAME RATE":
				var rates := _frame_rates()
				locker.frame_rate = rates[posmod(maxi(0, rates.find(locker.frame_rate)) + step, rates.size())]
				_apply_picture()
				locker.save()
			"FRAME COUNTER":
				locker.frame_counter = not locker.frame_counter
				_apply_picture()
				locker.save()
			"THREADED DRAWING":
				locker.render_thread = not locker.render_thread
				locker.save()
			"RESOLUTION":
				# Tenths of the window, from half to all of it. One notch below
				# half hands the choice back to the game.
				var notch := (roundi(locker.resolution * 10.0) if locker.resolution > 0.0 else 4) + step
				locker.resolution = clampi(notch, 5, 10) / 10.0 if notch >= 5 else 0.0
				_apply_picture()
				locker.save()
			"GAMEPAD":
				roster.pro = not roster.pro
				locker.pro = roster.pro
				locker.save()
				for p in roster.players:
					p.pro = roster.pro
					p.bind_input()
			"HUD SIZE":
				locker.large_hud = not locker.large_hud
				_apply_picture()
				locker.save()
			"SHOWING":
				_controls_pad = not _controls_pad
				_controls_note = ""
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
	if menu.page == Clubhouse.Page.NET_LOBBY:
		_net_adjust(label, step)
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
	_clear_hitstop()
	if net.watching():
		# Only the host can stop the game. This is a menu over the top of it.
		_show_pause()
		return
	for player in roster.players:
		if player.skater != null:
			player.skater.cancel_charge()
			player.skater.skills.reset_input()
			(player.skater.get_node("Controller") as PlayerController).reset_buttons()
	get_tree().paused = true
	net.host_paused()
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
	if net.watching():
		menu.show_page(Clubhouse.Page.PAUSE, "GAME MENU", ["RESUME", "LEAVE GAME"], 0,
			"The game carries on while this is open", scenery.pond.name + "    /    ONLINE")
		return
	if net.hosting():
		menu.show_page(Clubhouse.Page.PAUSE, "PAUSED", ["RESUME", "FIELD GUIDE", "SETTINGS", "BACK TO LOBBY"],
			0, line + "    •    Paused for everybody", scenery.pond.name + "    /    PAUSED")
		return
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
	var title := "ROUND %d    /    %s" % [_cup.stage + 1, Cup.ROUNDS[_cup.stage]]
	var action: String = "PLAY " + Cup.ROUNDS[_cup.stage]
	if _cup.champion >= 0:
		title = ("CHAMPIONS    /    " if not _cup.eliminated else "CUP WINNER    /    ") + Team.title(_cup.champion)
		action = "MAIN MENU"
	menu.show_page(Clubhouse.Page.DRAW, title, [action])
	if _cup.champion < 0:
		var next := _cup.opponent()
		var style := TeamStyle.for_club(next)
		menu.scout = "NEXT  •  %s  •  %s|%s" % [Team.title(next), style.name, style.blurb]
	if _sim_left < 0.0 and not _is_demo:
		announcer.call_between_cup(_cup)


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
	announcer.stop()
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
	if _sim_left < 0.0 and not _is_demo:
		announcer.call_between_career(career)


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
	if menu.page == Clubhouse.Page.ONLINE:
		if letter == "\b":
			_join_text = _join_text.left(maxi(0, _join_text.length() - 1))
		elif _join_text.length() < 40 and letter.to_upper() in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-.:":
			_join_text += letter.to_upper()
		_online_note = ""
		sound.tick()
		_join_menu(0)
		return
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
			if _locker_tab == 1:
				_model_hold = 4.0
				_model_turn = 0.22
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
		Clubhouse.Page.SETTINGS:
			sound.preview_music = false
			announcer.stop()
			_controls_note = ""
			_settings_tab = posmod(tab, SETTINGS_TABS.size())
			_settings_menu(0)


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
				"SETTINGS": _open_settings()
				_: _quit_game()
		Clubhouse.Page.PLAY:
			_play_index = row
			match label:
				"4-ON-4 GAME":
					_cup_setup = false
					_setup()
				"WARMING HOUSE CUP":
					_cup_setup = true
					_setup()
				"CAREER":
					_career_menu()
				"LOCAL PLAY":
					_lobby()
				"LAN PLAY":
					_online_lan = true
					_online_note = ""
					_online_menu(0)
				"ONLINE PLAY":
					if not steam.active():
						# Grayed out in standalone / non-Steam builds: stay on Play hub.
						_refresh_tip()
						return
					_online_lan = false
					_online_note = ""
					_online_menu(0)
				_:
					_title()
		Clubhouse.Page.ONLINE:
			_online_choose(row, label)
		Clubhouse.Page.NET_LOBBY:
			match label:
				"DROP THE PUCK": _net_drop(true)
				"INVITE FRIENDS":
					if steam.open_invite_overlay():
						_online_note = "Pick friends in the Steam overlay to invite them"
					else:
						_online_note = "Steam overlay isn't available right now — share the code instead"
					_net_lobby(row)
				"COPY CODE":
					DisplayServer.clipboard_set(net.code)
					_online_note = "Code copied. Paste it to your friends"
					_net_lobby(row)
				"LEAVE": _net_leave()
				_: _adjust(row, 1)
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
			match label:
				"BACK": _back()
				"RESTART NOW": _restart()
				"RUN BENCHMARK": _run_benchmark()
				"RESET TO DEFAULTS":
					locker.controls.reset()
					_controls_changed(row, "Every key and button is back where the game put it")
				_:
					if str(menu.rows[row]).ends_with("|key"):
						# The next key or button pressed is this control's.
						_controls_note = ""
						menu.listen(row)
						_refresh_tip()
					else:
						_adjust(row, 1)
		Clubhouse.Page.BENCH:
			_benchmark_choose(row, label)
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
				"DRAW BRACKET", "PLAY THE CUP":
					ai_skill = [0.18, _default_skill, 0.94][_difficulty]
					_cup = Cup.new(_club)
					_bracket()
				_:
					_adjust(row, 1)
		Clubhouse.Page.PAUSE:
			if label == "FIELD GUIDE":
				_guide_from = Clubhouse.Page.PAUSE
				_guide(0)
				return
			if label == "SETTINGS":
				_open_settings()
				return
			_resume()
			if label == "LEAVE GAME":
				_net_leave()
			elif label == "BACK TO LOBBY":
				_net_to_lobby()
			elif roster.missing_player() != null:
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
			if net.active():
				if label == "REMATCH":
					_net_drop(false)
				elif label == "BACK TO LOBBY":
					_net_to_lobby()
				else:
					_net_leave()
			elif _cup != null:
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
			announcer.stop()
			if get_tree().paused:
				_show_pause()
			else:
				_title()
		Clubhouse.Page.BENCH:
			_settings_menu(0)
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
		Clubhouse.Page.ONLINE:
			if _online_view == "hub":
				net.listen(false)
				_play_menu(4)
			elif _online_view == "join":
				_online_note = ""
				_online_menu(2 if not _online_lan else 1)
			elif _online_view == "browse":
				_online_note = ""
				_online_menu(1)
			elif _wait_from == "browse":
				net.leave()
				_browse_menu(0)
			elif _wait_from == "hub":
				net.leave()
				_online_menu(0)
			else:
				net.leave()
				_join_menu(0)
		Clubhouse.Page.NET_LOBBY:
			_net_leave()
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
			if net.hosting():
				_net_to_lobby()
			elif net.active():
				pass   # LEAVE GAME is there to be chosen
			elif _cup != null:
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
## The solo player's controls, as shown in the corner while on the ice.
func _play_hint() -> String:
	var keys := locker.controls
	var on := func(id: String) -> String: return keys.button_name(id)
	var hint := "SHOOT  %s / %s    PASS  %s / %s    HUSTLE  %s / %s    VISION  %s / %s" % [
		on.call("x"), keys.key_name("shoot"), on.call("rt" if roster.pro else "a"), keys.key_name("pass"),
		on.call("l3" if roster.pro else "rt"), keys.key_name("hustle"), on.call("lt" if roster.pro else "l3"), keys.key_name("vision")]
	if arcade != null:
		hint += "    SPECIAL  %s + %s / %s" % [on.call("lt"), on.call("rt"), keys.key_name("special")]
	hint += "\nSKILLS  %s / %s + RS / %s %s %s %s     PAUSE & GUIDE  Start / Esc     HIDE  %s" % [
		on.call("lb"), keys.key_name("modifier"), keys.key_name("stick_left"), keys.key_name("stick_up"),
		keys.key_name("stick_down"), keys.key_name("stick_right"), keys.key_name("toggle_help")]
	if training != null:
		hint = SkillsRink.TASKS[station] + "     •     RESET  Back / %s\n" % keys.key_name("reset_puck") + hint
	elif mode == Mode.FREE_SKATE:
		hint = "NEW PUCK  Back / %s\n" % keys.key_name("reset_puck") + hint
	return hint


func _refresh_hud() -> void:
	hud.clear_messages()
	hud.show_play(mode not in [Mode.ATTRACT, Mode.LOCKER])
	hud.show_heat(arcade != null)
	_show_score()
	match mode:
		Mode.ATTRACT:
			# An online lobby puts its own page up over the game behind it.
			if not menu.visible and not net.active():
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
			hud.set_help(_play_hint())
			hud.show_readout(human != null)


func _locker_field_for(label: String) -> String:
	for field: String in SkaterLook.FIELDS:
		if SkaterLook.TITLES[field] == label:
			return field
	return ""


## Tabbed locker room page (PLAYER / LOOK / GEAR) with concise rows.
func _locker_menu(row := 0) -> void:
	menu.home = home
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
			"ANNOUNCERS":
				menu.scout = "BROADCAST BOOTH|Dave & Gordy call intros, goals, brackets and recaps (0% hides captions)"
			"CAMERA":
				menu.scout = [
					"BROADCAST|Side view. Home attacks right.",
					"ALWAYS UP|Your team attacks up. Shared screen follows Player 1.",
					"END ICE|Fixed end view. Home attacks up, Away attacks down.",
				][camera.view]
			"GRAPHICS":
				if scenery.drawn_quality() != locker.graphics:
					# Lite is drawn by another renderer, picked as the game starts.
					menu.scout = "PICTURE QUALITY|%s starts the next time the game is opened. Until then: %s" % [
						Scenery.QUALITY[locker.graphics].capitalize(), Scenery.QUALITY[scenery.drawn_quality()].capitalize()]
				elif locker.graphics == Scenery.Tier.LITE:
					menu.scout = "PICTURE QUALITY|Lite: the Performance picture from a lighter renderer, for older graphics cards"
				else:
					menu.scout = "PICTURE QUALITY|Adjust reflections, shadows and anti-aliasing"
			"RESOLUTION":
				var drawn := scenery.resolution.drawn()
				if locker.resolution <= 0.0:
					var rate := scenery.resolution.frame_rate()
					var rate_str := "%d" % roundi(rate) if absf(rate - roundf(rate)) < 0.05 else "%.1f" % rate
					menu.scout = "PICTURE SIZE|Auto: %d × %d at %s frames a second, sized to keep play smooth" % [
						drawn.x, drawn.y, rate_str]
				else:
					menu.scout = "PICTURE SIZE|%d × %d. 100%% draws every pixel; go back to Auto if play turns choppy" % [drawn.x, drawn.y]
			"GAMEPAD":
				menu.scout = "GAMEPAD LAYOUT|Classic uses RT hustle & A pass; Skill Stick uses RT pass & LT vision"
			"HUD SIZE":
				menu.scout = "HUD SIZE|Large draws the scoreboard, captions and prompts a size up, for a small screen or a far couch"
			"V-SYNC":
				menu.scout = "V-SYNC|On: each frame waits for the screen, so the picture never tears" if locker.vsync \
					else "V-SYNC|Off: frames show the moment they are drawn. Quicker to respond, but the picture can tear"
			"FRAME RATE":
				var top := _rate_text(scenery.resolution.top_rate())
				match locker.frame_rate:
					RenderScale.AUTO:
						menu.scout = "FRAME RATE|Auto: %s frames a second, the fastest this screen shows evenly up to 75" % top
					RenderScale.SCREEN:
						menu.scout = "FRAME RATE|Every refresh of this screen: %s frames a second" % top
					RenderScale.UNLIMITED:
						menu.scout = "FRAME RATE|As many frames as the graphics card can draw. Uses the most power"
					_:
						menu.scout = "FRAME RATE|At most %d frames a second%s" % [locker.frame_rate,
							"" if top == str(locker.frame_rate) else ": %s here, which this screen shows evenly" % top]
			"FRAME COUNTER":
				menu.scout = "FRAME COUNTER|Frames a second, the slowest frame and the picture's size, in the top corner"
			"THREADED DRAWING":
				if locker.render_thread != _threaded:
					menu.scout = "EXPERIMENTAL|%s the next time the game is opened" % ("Starts" if locker.render_thread else "Stops")
				else:
					menu.scout = "EXPERIMENTAL|Draws on a second processor core. May help an older processor; turn it off if anything misbehaves"
			"RESTART NOW":
				menu.scout = "RESTART NOW|Closes the game and opens it again with the picture settings chosen"
			"RUN BENCHMARK":
				menu.scout = "RUN BENCHMARK|Times each preset on this pond for a few seconds and says which fits this computer"
			"SHOWING":
				menu.scout = "GAMEPAD BUTTONS|Two buttons trade places. Sticks, D-pad and menus stay as they are" if _controls_pad \
					else "KEYBOARD KEYS|For solo play and Local Play's WASD player. The arrow-keys player keeps a set of their own"
			"RESET TO DEFAULTS":
				menu.scout = "RESET TO DEFAULTS|" + (_controls_note if _controls_note != "" else "Puts every key and button back where the game had it")
			_:
				menu.scout = _control_tip(menu.index) if str(menu.rows[menu.index]).ends_with("|key") else ""
		menu.queue_redraw()
		return
	if menu.page == Clubhouse.Page.BENCH:
		var best: int = _bench_result.get("best", locker.graphics)
		if label.begins_with("USE "):
			menu.scout = "BEST FIT|The highest preset that held sixty frames a second with room to spare"
		elif label == "COPY RESULTS":
			menu.scout = "COPY RESULTS|Puts the figures on the clipboard, with the graphics card's name"
		elif label == "LITE" and not Scenery.lite_renderer():
			menu.scout = "LITE|Worked out from Performance: another renderer draws it. Switch to Lite, restart and run again to time it"
		elif label in Scenery.QUALITY and Scenery.lite_renderer() and label != "LITE":
			menu.scout = "%s|Worked out from Lite: another renderer draws it. Switch, restart and run again to time it" % label
		elif label in Scenery.QUALITY:
			var line: Dictionary = _bench_result.rows[Scenery.QUALITY.find(label)]
			menu.scout = "%s|%d frames a second on average; the slowest hundredth of them ran at %d" % [label, roundi(line.fps), roundi(line.low)]
		else:
			menu.scout = "BEST FIT: %s|Sixty frames a second with room to spare" % Scenery.QUALITY[best]
		menu.queue_redraw()
		return
	if menu.page == Clubhouse.Page.TITLE:
		menu.subtitle = TITLE_NOTES[menu.index] if menu.index < TITLE_NOTES.size() else ""
		menu.queue_redraw()
		return
	if menu.page == Clubhouse.Page.PLAY:
		match label:
			"4-ON-4 GAME": menu.scout = "4-ON-4 GAME|Single three-minute game on any Minnesota pond"
			"WARMING HOUSE CUP": menu.scout = "WARMING HOUSE CUP|Three-round playoff: two road lakes, then the final back at the warming house"
			"CAREER": menu.scout = "CAREER|Park, City and State leagues with promotion, playoffs and trophies"
			"LOCAL PLAY": menu.scout = "LOCAL PLAY|2 to 4 players on one screen with gamepads, WASD or arrow keys"
			"LAN PLAY": menu.scout = "LAN PLAY|2 to 4 players on the same Wi-Fi or wired network, or by IP address"
			"ONLINE PLAY":
				if steam.active():
					menu.scout = "ONLINE PLAY|2 to 4 players over Steam — invite friends or share a 6-character code"
				else:
					menu.scout = "ONLINE PLAY  •  STEAM ONLY|Available in the Steam version — play solo, Local Play or LAN Play here"
			_: menu.scout = ""
		menu.queue_redraw()
		return
	if menu.page == Clubhouse.Page.ONLINE:
		match label:
			"HOST A GAME": menu.scout = "HOST A GAME|Your computer runs the game. Invite friends on Steam or share the room code"
			"HOST LAN GAME": menu.scout = "HOST LAN GAME|Your computer runs the game for friends on this Wi-Fi or wired network"
			"JOIN WITH A CODE": menu.scout = "JOIN WITH A CODE|Type the host's 6-character Steam room code"
			"FIND A GAME": menu.scout = "FIND A GAME|Games their hosts have opened to anyone, in the lobby or already playing"
			"REFRESH": menu.scout = "REFRESH|Ask Steam for the open games again"
			"JOIN BY ADDRESS": menu.scout = "JOIN BY ADDRESS|Type the host's LAN code or IP address (e.g. 192.168.1.20)"
			"CODE":
				if _online_lan:
					menu.scout = "LAN CODE OR ADDRESS|Like 7KQ2-M9XA or 192.168.1.20   •   Paste works too"
				else:
					menu.scout = "STEAM ROOM CODE|6 characters like K7M-4NP   •   Paste works too"
			"CONNECT": menu.scout = "CONNECT|Join the game at that code"
			_:
				if "|" not in str(menu.rows[menu.index]):
					menu.scout = ""
				elif _online_view == "browse":
					menu.scout = "OPEN GAME|Join it. If the puck has dropped, you take over one of the computer's skaters"
				else:
					menu.scout = "ON THIS NETWORK|A game somebody in the same house is hosting. One that is playing has a skater for you"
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
	var content := FieldGuide.pages(roster.pro, locker.controls)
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
		if not _all_computer and not get_tree().paused and not menu.visible and not _is_demo and _sim_left <= 0.0 and not net.active() \
				and mode in [Mode.GAME, Mode.FREE_SKATE, Mode.TRAINING] \
				and phase in [Phase.PLAY, Phase.DROP, Phase.GOAL, Phase.REPLAY]:
			_pause()


func _quit_game() -> void:
	if _exiting:
		return
	_exiting = true
	_clear_hitstop()
	net.leave()
	announcer.shutdown()
	sound.shutdown()
	get_tree().paused = true
	# Let the mixer retire any active streams before releasing their samples.
	for i in 5:
		await get_tree().process_frame
	get_tree().quit()


func _exit_tree() -> void:
	_clear_hitstop()
	roster.clear()


# -------------------------------------------------------------------- online play --
# One machine hosts and plays the game exactly as it plays a local one, with
# the other players' controls arriving over the wire. Everybody else's machine
# builds the same skaters and draws what the host sends (see NetSession).

## A banner everybody in an online game sees.
func _banner(text: String, sub: String, seconds: float, color: Color) -> void:
	hud.show_banner(text, sub, seconds, color)
	net.event(NetSession.Fx.BANNER, [text, sub, seconds, color])


func _toast(text: String) -> void:
	hud.show_toast(text)
	net.event(NetSession.Fx.TOAST, [text])


## Start keeping the replay's few seconds, or throw them away.
func _record(on: bool) -> void:
	if on:
		_replay.recording = mode == Mode.GAME and (human != null or _exhibition)
	else:
		_replay.reset()
	net.event(NetSession.Fx.REC, [on])


## What this machine's player brings to an online game.
func _net_me() -> Dictionary:
	# The ticket is how a host knows this player again if they drop out of a
	# game and come back: their Steam number where there is one, and otherwise
	# a number made up once and kept in the save.
	var made := locker.ticket <= 0 and not steam.active()
	var who := steam.steam_id() if steam.active() else locker.online_ticket()
	if made:
		locker.save()
	return {"role": int(roster.solo_role), "look": locker.look(0).to_dict(), "pro": roster.pro,
		"name": steam.persona_name(), "who": who}


func _online_menu(row := 0) -> void:
	get_tree().paused = false
	if net.active():
		net.leave()
	roster.clear()
	if mode != Mode.ATTRACT:
		_start(Mode.ATTRACT)
	if scenery.pond.id != _pond:
		_show_pond(_pond)
	if not steam.active():
		_online_lan = true
	net.listen(_online_lan)
	_online_view = "hub"
	if _online_lan:
		var options := ["HOST LAN GAME", "JOIN BY ADDRESS"]
		for i in mini(3, net.lan_games.size()):
			var found: Dictionary = net.lan_games[i]
			options.append("JOIN %s|%d / %d  •  %s" % [found.title if found.title != "" else "A GAME", found.players,
				NetSession.SEATS, "PLAYING" if found.playing else "ON THIS NETWORK"])
		options.append("BACK")
		menu.show_page(Clubhouse.Page.ONLINE, "LAN PLAY", options, clampi(row, 0, options.size() - 1),
			_online_note if _online_note != "" else "Up to four players on the same Wi-Fi or wired network", "PLAY    /    LAN PLAY")
	else:
		var options := ["HOST A GAME", "FIND A GAME", "JOIN WITH A CODE", "BACK"]
		menu.show_page(Clubhouse.Page.ONLINE, "ONLINE PLAY", options, clampi(row, 0, options.size() - 1),
			_online_note if _online_note != "" else "Up to four players over Steam — invite friends, find an open game or use a room code", "PLAY    /    ONLINE PLAY")
	_refresh_tip()


## The games their hosts have opened to anybody. `search` asks Steam again.
func _browse_menu(row := 0, search := true) -> void:
	_online_view = "browse"
	if search:
		_open_games = []
		var err := steam.find_open_lobbies()
		_browse_note = "searching" if err == OK or err == ERR_BUSY else "Finding games takes the Steam version"
	var options := []
	for found: Dictionary in _open_games:
		options.append("JOIN %s|%d / %d  •  %s%s" % [found.title, found.players, found.capacity,
			"PLAYING" if found.playing else "IN THE LOBBY", ("  •  " + found.pond) if found.pond != "" else ""])
	options.append("REFRESH")
	options.append("BACK")
	var sub := _online_note
	if sub == "":
		if _browse_note == "searching":
			sub = "Looking for open games…"
		elif _browse_note != "found":
			sub = _browse_note
		elif _open_games.is_empty():
			sub = "No open games right now. Host one and open it to anyone, or refresh in a moment"
		else:
			sub = "%d open game%s. One that is playing has a skater waiting for you" % [_open_games.size(), "" if _open_games.size() == 1 else "s"]
	menu.show_page(Clubhouse.Page.ONLINE, "FIND A GAME", options, clampi(row, 0, options.size() - 1), sub, "ONLINE PLAY    /    FIND A GAME")
	_refresh_tip()


func _on_lobbies_found(list: Array, note: String) -> void:
	_open_games = list
	_browse_note = note if note != "" else "found"
	if menu.visible and menu.page == Clubhouse.Page.ONLINE and _online_view == "browse":
		_browse_menu(menu.index, false)


func _join_menu(row := 0) -> void:
	_online_view = "join"
	var sub := "Ask your host for their LAN code or IP address" if _online_lan else "Ask your host for the 6-character code on their lobby screen"
	var crumb := "LAN PLAY    /    JOIN" if _online_lan else "ONLINE PLAY    /    JOIN"
	menu.show_page(Clubhouse.Page.ONLINE, "JOIN A GAME", ["CODE|" + _join_text, "CONNECT", "BACK"], row,
		_online_note if _online_note != "" else sub, crumb)
	_refresh_tip()


func _online_choose(row: int, label: String) -> void:
	if _online_view == "hub":
		if label == "HOST A GAME":
			_net_host(false)
		elif label == "HOST LAN GAME":
			_net_host(true)
		elif label == "FIND A GAME":
			_online_note = ""
			_browse_menu(0)
		elif label in ["JOIN WITH A CODE", "JOIN BY ADDRESS"]:
			_online_note = ""
			_join_menu(0)
		elif label == "BACK":
			_back()
		elif _online_lan and row - 2 >= 0 and row - 2 < net.lan_games.size():
			var found: Dictionary = net.lan_games[row - 2]
			_join_text = "%s:%d" % [found.address, found.port]
			_net_connect()
	elif _online_view == "join" and label != "BACK":
		_net_connect()
	elif _online_view == "browse" and label == "REFRESH":
		_online_note = ""
		_browse_menu(row)
	elif _online_view == "browse" and row < _open_games.size():
		_net_join_steam_lobby(int(_open_games[row].id), "browse")
	else:
		_back()


func _net_connect() -> void:
	var where := JoinCode.decode(_join_text, NetSession.PORT)
	if where.is_empty():
		_online_note = "That isn't a code or address (e.g. 7KQ2-M9XA or 192.168.1.20)" if _online_lan else "That isn't a code — Steam room codes look like K7M-4NP"
		_join_menu(0)
		return
	net.listen(false)
	var err := OK
	var display := _join_text.strip_edges().to_upper()
	if where.has("room"):
		if _online_lan or not steam.active():
			_online_note = "Room codes require the Steam version — enter an IP address or LAN code"
			_join_menu(0)
			return
		display = where.room
		err = net.join_room(where.room, _net_me())
		if err == ERR_UNAVAILABLE:
			_online_note = "Online Play requires the Steam version"
			_join_menu(0)
			return
	else:
		err = net.join(where.address, where.port, _net_me())
	if err != OK:
		_online_note = "Couldn't open a connection from this computer"
		_join_menu(0)
		return
	_online_view = "wait"
	_wait_from = "join"
	menu.show_page(Clubhouse.Page.ONLINE, "CONNECTING", ["CANCEL"], 0,
		"Connecting to " + display + "…", "LAN PLAY    /    JOIN" if _online_lan else "ONLINE PLAY    /    JOIN")


func _net_host(lan_only := false) -> void:
	net.listen(false)
	_online_lan = lan_only or not steam.active()
	var err := net.host_lan(_net_me()) if _online_lan else net.host(_net_me())
	if err != OK:
		_online_note = "Couldn't open a port for the game on this computer"
		_online_menu(0)
		return
	_online_note = ""
	_mend_picks()
	_net_share_settings()
	_net_lobby(0)


func _on_steam_invite(target_lobby_id: int) -> void:
	if target_lobby_id <= 0 or _in_script or _sim_left > 0.0:
		return
	_net_join_steam_lobby(target_lobby_id)


func _net_join_steam_lobby(target_lobby_id: int, from := "hub") -> void:
	get_tree().paused = false
	net.listen(false)
	if net.active():
		net.leave()
	_cup = null
	_career = null
	_builder = false
	roster.clear()
	if mode != Mode.ATTRACT:
		_start(Mode.ATTRACT)
	var err := net.join_steam_lobby(target_lobby_id, _net_me())
	if err != OK:
		_online_note = "Couldn't join that Steam invite"
		_online_menu(0)
		return
	_online_lan = false
	_online_note = ""
	_online_view = "wait"
	_wait_from = from
	menu.show_page(Clubhouse.Page.ONLINE, "CONNECTING", ["CANCEL"], 0,
		"Joining the game…" if from == "browse" else "Joining friend's Steam game…",
		"ONLINE PLAY    /    FIND A GAME" if from == "browse" else "ONLINE PLAY    /    STEAM")


func _update_presence() -> void:
	if not steam.active():
		return
	if net.active():
		var pond_name := Pond.title(int(net.settings.get("pond", _pond)))
		if net.in_game:
			# A friend can still join from here: there is a skater for them.
			steam.set_presence("Online 4-on-4 — %s" % pond_name, steam.lobby_id, net.seats.size(), NetSession.SEATS, true)
		else:
			steam.set_presence("Online Lobby (%d/%d) — %s" % [net.seats.size(), NetSession.SEATS, pond_name],
				steam.lobby_id, net.seats.size(), NetSession.SEATS, true)
		return
	match mode:
		Mode.GAME:
			if _cup != null:
				steam.set_presence("Warming House Cup — %s" % scenery.pond.name)
			elif _career != null:
				steam.set_presence("Career (%s) — %s" % [Career.LEAGUES[_career.league], scenery.pond.name])
			elif roster.players.size() > 1:
				steam.set_presence("Local Play (%dP) — %s" % [roster.players.size(), scenery.pond.name])
			else:
				steam.set_presence("4-on-4 on %s" % scenery.pond.name)
		Mode.FREE_SKATE:
			steam.set_presence("Free Skate — %s" % scenery.pond.name)
		Mode.TRAINING:
			steam.set_presence("Skills & Drills")
		Mode.LOCKER:
			steam.set_presence("Team Builder" if _builder else "Locker Room")
		_:
			steam.set_presence("At the Warming House")


## Host: tell everybody what has been picked.
func _net_share_settings() -> void:
	net.settings = {"home": _club, "away": _rival, "home_name": Team.title(_club), "away_name": Team.title(_rival),
		"pond": _pond, "pond_name": Pond.title(_pond), "rules": _rules, "level": _difficulty}
	net.share_lobby()


func _net_lobby(row := 0) -> void:
	var mine := net.seat(net.my_slot)
	if mine.is_empty():
		return
	var names := [str(net.settings.get("home_name", "HOME")), str(net.settings.get("away_name", "AWAY"))]
	var options := ["SIDE|" + names[int(mine.away)], "ROLE|" + SkateSkills.ROLES[mine.role]]
	if net.hosting():
		options.append_array(["HOME|" + Team.title(_club), "AWAY|" + Team.title(_rival), "POND|" + scenery.pond.name,
			"DIFFICULTY|" + LEVELS[_difficulty], "RULES|" + RULES[_rules]])
		if net.reach == "steam":
			options.append("OPEN TO|" + ("ANYONE" if net.open else "INVITES & CODE"))
		options.append("DROP THE PUCK")
		if net.reach == "steam":
			options.append("INVITE FRIENDS")
		if net.code != "":
			options.append("COPY CODE")
	options.append("LEAVE")
	var line := _online_note
	if line == "":
		if net.hosting():
			line = "Invite friends through Steam or share the code on the right" if net.reach == "steam" else "Friends on this Wi-Fi see this game automatically, or enter the code"
		else:
			line = "Waiting for the host to drop the puck"
	var lobby_title := "LAN LOBBY" if _online_lan else "ONLINE LOBBY"
	var lobby_crumb := "PLAY    /    LAN PLAY" if _online_lan else "PLAY    /    ONLINE PLAY"
	menu.show_page(Clubhouse.Page.NET_LOBBY, lobby_title, options, clampi(row, 0, options.size() - 1), line, lobby_crumb)
	if not net.hosting():
		# Wait on the pond the game will be played on.
		var where: int = net.settings.get("pond", _pond)
		if scenery.pond.id != where:
			_show_pond(where)
	_update_presence()


func _net_adjust(label: String, step: int) -> void:
	var mine := net.seat(net.my_slot)
	if mine.is_empty():
		return
	_online_note = ""
	match label:
		"SIDE":
			net.set_seat(not mine.away, mine.role)
		"ROLE":
			roster.solo_role = posmod(mine.role + step, SkateSkills.ROLES.size()) as SkateSkills.Role
			net.set_seat(mine.away, roster.solo_role)
		_:
			if not net.hosting():
				return
			match label:
				"HOME":
					_club = posmod(_club + step, Team.total())
					if _club == _rival:
						_rival = posmod(_rival + step, Team.total())
				"AWAY":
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
				"OPEN TO":
					net.open = not net.open
					_online_note = "Anyone can find this game under Find a Game and join it, before or after the puck drops" if net.open \
						else "Only friends you invite, and anyone you give the code to, can join"
				_:
					return
			_net_share_settings()


func _on_net_lobby_changed() -> void:
	if net.watching():
		_net_fill_roster()
	if not net.active():
		# A game on this network came or went.
		if menu.page == Clubhouse.Page.ONLINE and _online_view == "hub":
			_online_menu(menu.index)
		_update_presence()
		return
	if menu.page == Clubhouse.Page.NET_LOBBY:
		_net_lobby(menu.index)
	elif menu.page == Clubhouse.Page.ONLINE and _online_view == "wait" and net.my_slot >= 0:
		_online_note = ""
		_net_lobby(0)
	_update_presence()


func _on_net_failed(reason: String) -> void:
	get_tree().paused = false
	_online_note = reason
	if menu.page == Clubhouse.Page.ONLINE and _online_view == "wait" and _wait_from == "browse":
		_browse_menu(0)
	elif menu.page == Clubhouse.Page.ONLINE and _online_view == "wait" and _wait_from == "join":
		_join_menu(0)
	else:
		_online_menu(0)


func _net_leave(note := "") -> void:
	_online_note = note
	_online_menu(0)
	_update_presence()


func _on_net_player_left(slot: int) -> void:
	var player := roster.in_slot(slot) if roster.online else null
	if player == null:
		return
	var mine := roster.me()
	player.control(null)
	roster.players.erase(player)
	roster.mine = maxi(0, roster.players.find(mine))
	_sync_focus()
	if net.hosting() and mode == Mode.GAME and phase != Phase.FINAL:
		# Their skater is kept for them in case they come back.
		net.keep_place(slot, player.seat)
		_toast("%s LEFT    •    The computer takes over" % player.badge())


## Host: somebody joined a game that is under way, or came back to it. They
## take over one of the computer's skaters on their side, and their machine
## is sent the game as it stands. Somebody coming back gets the skater they
## had, which still wears their look; somebody new dresses theirs as they came.
func _on_net_player_joined(slot: int, place: int) -> void:
	var entry := net.seat(slot)
	if not net.hosting() or mode != Mode.GAME or not roster.online or entry.is_empty() or roster.in_slot(slot) != null:
		return
	var me := roster.me()
	var team := away if entry.away else home
	var player := LocalPlayer.new(slot, LocalPlayer.REMOTE, entry.away)
	player.role = entry.role as SkateSkills.Role
	player.look = SkaterLook.from_dict(entry.look)
	player.online = true
	player.pro = entry.pro
	player.pad = net.pad_for(slot)
	player.rumble_far = _net_rumble
	var back := place >= 0 and place < team.skaters.size() and not roster.place_taken(entry.away, place)
	player.seat = place if back else roster.free_place(entry.away, team.skaters.size(), net.places_kept(entry.away))
	# Kept in seat order, the order everybody was in when the puck dropped.
	var at := 0
	while at < roster.players.size() and roster.players[at].slot < slot:
		at += 1
	roster.players.insert(at, player)
	roster.mine = maxi(0, roster.players.find(me))
	var theirs: Skater = team.skaters[player.seat] if player.seat >= 0 else null
	if theirs != null and not back:
		_net_dress(theirs, player.look)
		net.event(NetSession.Fx.DRESS, [net.index_of(theirs), player.look.to_dict()])
	if phase != Phase.FINAL:
		# Somebody may have switched onto it: then another of the computer's
		# will do until the next face-off puts everybody back on their own.
		var taking := theirs
		if taking == null or taking.is_human:
			taking = null
			for mate in team.skaters:
				if not mate.is_human:
					taking = mate
					break
		if taking != null:
			player.control(taking)
	_sync_focus()
	var missed := []
	if _replay.recording:
		missed.append([NetSession.Fx.REC, [true]])
	if get_tree().paused:
		missed.append([NetSession.Fx.PAUSE, [true]])
	net.admit(slot, _net_def(true), missed)
	_toast("%s %s    •    Takes over from the computer" % [player.badge(), "IS BACK" if back else "JOINED"])
	_update_presence()


## Not the host: the lobby changed while the game was being played. Anybody
## new gets a seat here too, so that their skater is marked as a person's.
func _net_fill_roster() -> void:
	if not roster.online or mode != Mode.GAME:
		return
	var me := roster.me()
	for entry: Dictionary in net.seats:
		if roster.in_slot(entry.slot) == null and roster.players.size() < NetSession.SEATS:
			var player := LocalPlayer.new(entry.slot, LocalPlayer.REMOTE, entry.away)
			player.online = true
			roster.players.append(player)
	roster.mine = maxi(0, roster.players.find(me))


## A skater changes into the look somebody brought from their locker room.
func _net_dress(skater: Skater, look: SkaterLook) -> void:
	skater.look = look.copy()
	skater.number = skater.look.number
	skater.stick_side = skater.look.stick_side()
	skater.restyle()


func _net_rumble(slot: int, weak: float, strong: float, duration: float) -> void:
	net.event(NetSession.Fx.RUMBLE, [slot, weak, strong, duration])


## Host: drop the puck with whoever is in the lobby.
func _net_drop(first: bool) -> void:
	if not net.hosting():
		return
	get_tree().paused = false
	roster.clear()
	roster.online = true
	var list := net.seats.duplicate()
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.slot < b.slot)
	for entry: Dictionary in list:
		var mine: bool = entry.slot == net.my_slot
		var player := LocalPlayer.new(entry.slot, LocalPlayer.SOLO if mine else LocalPlayer.REMOTE, entry.away)
		player.role = entry.role as SkateSkills.Role
		player.look = SkaterLook.from_dict(entry.look)
		player.online = true
		if mine:
			roster.mine = roster.players.size()
		else:
			player.pro = entry.pro
			player.pad = net.pad_for(entry.slot)
			player.rumble_far = _net_rumble
		roster.players.append(player)
	ai_skill = [0.18, _default_skill, 0.94][_difficulty]
	_cup = null
	_career = null
	_open_wide = first
	net.prepare()
	_start(Mode.GAME)
	net.begin(_net_def())


## Host: everything another machine needs to put the same game on its ice.
func _net_def(late := false) -> Dictionary:
	var teams := []
	for team: Team in [home, away]:
		var list := []
		for s in team.skaters:
			list.append({"role": int(s.skills.role), "number": s.number, "side": s.stick_side,
				"toque": s.toque_color, "look": s.look.to_dict()})
		teams.append({"name": team.name, "color": team.color, "jersey": team.jersey, "trim": team.trim,
			"sock": team.sock, "kit": team.kit, "club": team.club_index, "skaters": list})
	var seats := []
	for player in roster.players:
		seats.append({"slot": player.slot, "away": player.away})
	# Somebody let in late gets no opening shot and no word from the booth:
	# the game is already going.
	return {"pond": int(scenery.pond.id), "rules": _game_rules(), "teams": teams, "seats": seats,
		"open": opening_seconds if camera.establishing() and not late else 0.0, "seconds": match_seconds, "late": late}


## Not the host: the host dropped the puck. Put its game on this ice.
func _net_started(def: Dictionary) -> void:
	var teams: Variant = def.get("teams")
	var seats: Variant = def.get("seats")
	if not (teams is Array) or teams.size() != 2 or not (seats is Array):
		_net_leave("The host sent a game this version can't read")
		return
	get_tree().paused = false
	mode = Mode.GAME
	_cup = null
	_career = null
	_builder = false
	_show_pond(posmod(NetState.num(def.get("pond"), 0), Pond.COUNT))
	_all_computer = false
	sound.on_ice = true
	roster.clear()
	_clear()
	menu.close()
	_shot_speed = 0.0
	roster.online = true
	for item: Variant in seats:
		if not (item is Dictionary) or roster.players.size() >= NetSession.SEATS:
			continue
		var slot := clampi(NetState.num(item.get("slot"), 0), 0, NetSession.SEATS - 1)
		if roster.in_slot(slot) != null:
			continue
		var mine := slot == net.my_slot
		var player := LocalPlayer.new(slot, LocalPlayer.SOLO if mine else LocalPlayer.REMOTE, item.get("away") == true)
		player.online = true
		if mine:
			roster.mine = roster.players.size()
			player.pro = roster.pro
		roster.players.append(player)
	home = _net_team(teams[0])
	away = _net_team(teams[1])
	home.attack_dir = 1.0
	home.target_goal = rink.goals[1]
	home.own_goal = rink.goals[0]
	away.attack_dir = -1.0
	away.target_goal = rink.goals[0]
	away.own_goal = rink.goals[1]
	overtime = false
	# An older host doesn't say how long its game is. It is then as long as ours.
	_net_seconds = clampf(float(NetState.num(def.get("seconds"), match_seconds)), 10.0, 3600.0)
	clock = _net_seconds
	rink.marks.clear()
	_net_spawn(home, teams[0])
	_net_spawn(away, teams[1])
	if NetState.num(def.get("rules"), 0) == 1:
		_add_arcade()
		arcade.set_physics_process(false)
	# Nothing here moves by itself: the host says where everything is.
	puck.set_physics_process(false)
	puck.hold(Vector3.ZERO)
	rink.set_goals_armed(false)
	phase = Phase.DROP
	var me := roster.in_slot(net.my_slot)
	if me != null:
		me.bind_input()
	net.adopt()
	_sync_focus()
	_replay.setup(camera, puck)
	camera.attract = false
	camera.showcase = null
	camera.follow(puck, human)
	_refresh_hud()
	hud.show_readout(me != null)
	var open := clampf(float(NetState.num(def.get("open"), 0.0)), 0.0, 8.0)
	if open > 0.0:
		camera.establish(open)
	if not _in_script:
		hud.transition_dissolve(0.30, 0.82)
	if def.get("late") != true:
		_announce_pregame()
	_update_presence()


func _net_team(data: Variant) -> Team:
	var team := Team.new()
	var d: Dictionary = data if data is Dictionary else {}
	team.name = _net_text(d.get("name"), 14).to_upper()
	if team.name == "":
		team.name = "TEAM"
	team.color = _net_color(d.get("color"), Color("b5192a"))
	team.jersey = _net_color(d.get("jersey"), team.color)
	team.trim = _net_color(d.get("trim"), Color.WHITE)
	team.sock = _net_color(d.get("sock"), team.jersey)
	team.toques = [team.trim, team.color, Color.WHITE, Color("192840")]
	team.kit = clampi(NetState.num(d.get("kit"), 0), 0, Team.KITS.size() - 1)
	team.club_index = maxi(0, NetState.num(d.get("club"), 0))
	return team


func _net_spawn(team: Team, data: Variant) -> void:
	var list: Variant = data.get("skaters") if data is Dictionary else null
	var count := clampi(list.size(), 1, 6) if list is Array else team_size
	for i in count:
		var item: Dictionary = list[i] if list is Array and i < list.size() and list[i] is Dictionary else {}
		var look: Variant = item.get("look")
		var skater := SKATER_SCENE.instantiate() as Skater
		skater.name = "%s%d" % ["Away" if team == away else "Home", i + 1]
		skater.team = team
		skater.set_role(clampi(NetState.num(item.get("role"), 0), 0, SkateSkills.ROLES.size() - 1) as SkateSkills.Role)
		skater.jersey_color = team.jersey
		skater.trim_color = team.trim
		skater.sock_color = team.sock
		skater.toque_color = _net_color(item.get("toque"), team.toques[i % team.toques.size()])
		skater.kit = team.kit
		skater.look = SkaterLook.from_dict(look if look is Dictionary else {})
		skater.number = clampi(NetState.num(item.get("number"), 0), 0, 99)
		skater.stick_side = -1.0 if float(NetState.num(item.get("side"), 1.0)) < 0.0 else 1.0
		skater.net_mode = Skater.Net.PUPPET
		_skater_root.add_child(skater)
		skater.set_physics_process(false)
		(skater.get_node("Controller") as PlayerController).set_physics_process(false)
		team.skaters.append(skater)
		skater.stride_pushed.connect(_on_stride.bind(skater))


## Text from another machine, cut to length and with nothing odd in it.
func _net_text(value: Variant, limit: int, lines := false) -> String:
	var out := ""
	if value is String:
		for letter: String in (value as String).left(limit * 2):
			var code := letter.unicode_at(0)
			if (code >= 32 and code != 127) or (lines and letter == "\n"):
				out += letter
	return out.left(limit)


func _net_color(value: Variant, fallback: Color) -> Color:
	return value if value is Color else fallback


## Host: a player on another machine asked to skip the opening or the replay.
## Also what the host's own button does for the opening.
func net_skip() -> void:
	if phase == Phase.DROP and camera.establishing():
		camera.hurry(0.5)
		_phase_time = minf(_phase_time, 1.0)
		hud.hide_banner()
		net.event(NetSession.Fx.HIDE_BANNER, [])
	elif phase == Phase.REPLAY and net.hosting():
		_after_goal()


## Not the host: who is on which skater changed.
func net_control(_player: LocalPlayer) -> void:
	_sync_focus()


func net_score(goals_home: int, goals_away: int) -> void:
	home.score = goals_home
	away.score = goals_away
	_show_score()


func net_phase(next: int) -> void:
	var before := phase
	phase = clampi(next, 0, Phase.size() - 1) as Phase
	if before == Phase.REPLAY and phase != Phase.REPLAY:
		_replay.stop()
		_refresh_hud()
		hud.show_readout(human != null)
	if phase == Phase.REPLAY and before != Phase.REPLAY and _replay.start(_goal_at):
		hud.replay_hint()
		hud.set_replay_angle(_replay.angle_label())


## Not the host: something happened on the host's ice that a snapshot can't
## show. Everything in `a` came off the wire, so nothing about it is assumed.
func net_event(kind: int, a: Array) -> void:
	match kind:
		NetSession.Fx.SOUND:
			if a.size() == 4 and a[0] is String and a[1] is float and a[2] is float and a[3] is Vector3 \
					and is_finite(a[1]) and is_finite(a[2]) and (a[3] as Vector3).is_finite():
				sound.hit_far(_net_text(a[0], 32), clampf(a[1], 0.0, 2.0), clampf(a[2], 0.25, 3.0), a[3])
		NetSession.Fx.BANNER:
			if a.size() == 4 and a[2] is float and a[3] is Color:
				var title_txt := _net_text(a[0], 40)
				_last_net_banner = title_txt
				hud.show_banner(title_txt, _net_text(a[1], 110), clampf(a[2], -1.0, 12.0), a[3])
				if title_txt == "OVERTIME":
					announcer.call_overtime()
		NetSession.Fx.TOAST:
			if a.size() == 1:
				hud.show_toast(_net_text(a[0], 110))
		NetSession.Fx.HIDE_BANNER:
			hud.hide_banner()
			if camera.establishing():
				camera.hurry(0.5)
		NetSession.Fx.BURST:
			if a.size() == 7 and a[0] is Vector3 and a[1] is Color and a[2] is int \
					and a[3] is float and a[4] is float and a[5] is float and a[6] is float and (a[0] as Vector3).is_finite():
				var count := clampi(a[2], 1, 160)
				var speed := clampf(a[3], 0.0, 20.0)
				var life := clampf(a[4], 0.1, 3.0)
				var size := clampf(a[5], 0.01, 1.0)
				var fall := clampf(a[6], 0.0, 30.0)
				if arcade != null:
					arcade.burst(a[0], a[1], count, speed, life, size, fall)
				elif impact_fx != null:
					impact_fx.burst(a[0], a[1], count, speed, life, size, fall)
		NetSession.Fx.RING:
			if a.size() == 4 and a[0] is Vector3 and a[1] is Color and a[2] is float \
					and a[3] is float and (a[0] as Vector3).is_finite():
				var reach := clampf(a[2], 0.1, 12.0)
				var dur := clampf(a[3], 0.1, 3.0)
				if arcade != null:
					arcade.ring(a[0], a[1], reach, dur)
				elif impact_fx != null:
					impact_fx.ring(a[0], a[1], reach, dur)
		NetSession.Fx.FLASH:
			if a.size() == 3 and a[0] is Vector3 and a[1] is Color and a[2] is float \
					and (a[0] as Vector3).is_finite():
				var energy := clampf(a[2], 0.0, 10.0)
				if arcade != null:
					arcade.flash(a[0], a[1], energy)
				elif impact_fx != null:
					impact_fx.flash(a[0], a[1], energy)
		NetSession.Fx.SHAKE:
			if a.size() == 1 and a[0] is float and is_finite(a[0]):
				camera.shake(clampf(a[0], 0.0, 2.0))
		NetSession.Fx.NOTE:
			var who := net.skater_at(a[0]) if a.size() == 3 and a[0] is int and a[2] is float else null
			if who != null:
				who.skills.note = _net_text(a[1], 30)
				who.skills.note_time = clampf(a[2], 0.0, 4.0)
		NetSession.Fx.GOAL:
			if a.size() == 1 and a[0] is Vector3 and (a[0] as Vector3).is_finite():
				_goal_at = a[0]
				scenery.cheer_goal(2.6, 1.0)
				camera.focus_goal(_goal_at, 1.95)
				if _replay.recording:
					_replay.capture()
					_replay.recording = false
				announcer.call_goal({
					"long_double": "LONG SHOT" in _last_net_banner,
					"cannon": "CANNON" in _last_net_banner,
					"one_timer": false,
					"walkin": false,
					"home_score": home.score,
					"away_score": away.score,
					"points": 2 if "LONG SHOT" in _last_net_banner else 1,
					"scorer_home": true,
				})
		NetSession.Fx.SHOT:
			if a.size() == 2 and a[0] is int and a[0] == net.my_slot:
				hud.set_shot_text(_net_text(a[1], 90, true))
		NetSession.Fx.RUMBLE:
			var me := roster.in_slot(net.my_slot)
			if me != null and a.size() == 4 and a[0] is int and a[0] == net.my_slot \
					and a[1] is float and a[2] is float and a[3] is float:
				me.rumble(clampf(a[1], 0.0, 1.0), clampf(a[2], 0.0, 1.0), clampf(a[3], 0.0, 1.0))
		NetSession.Fx.PAUSE:
			var stopped: bool = a.size() == 1 and a[0] == true
			net.hold(stopped)
			if stopped:
				hud.show_banner("PAUSED", "The host has stopped the game", -1.0, Hud.ICE)
			else:
				hud.hide_banner()
		NetSession.Fx.DRESS:
			var changing := net.skater_at(a[0]) if a.size() == 2 and a[0] is int and a[1] is Dictionary else null
			if changing != null:
				_net_dress(changing, SkaterLook.from_dict(a[1]))
		NetSession.Fx.REC:
			if a.size() == 1 and a[0] == true:
				_replay.recording = true
			elif not _replay.playing:
				_replay.reset()


## Host: the final horn in an online game.
func _net_results(title: String, label: String) -> void:
	var sides := []
	for team: Team in [home, away]:
		sides.append({"score": team.score, "shots": team.shots, "passes": team.passes,
			"completed": team.completed, "steals": team.steals, "possession": team.possession})
	net.finish({"title": title, "label": label, "teams": sides})
	hud.show_play(false)
	menu.home = home
	menu.away = away
	menu.show_page(Clubhouse.Page.RESULTS, title, ["REMATCH", "BACK TO LOBBY"], 0, label)
	_announce_recap(false)


## Not the host: the final horn, with the host's numbers.
func _net_ended(result: Dictionary) -> void:
	phase = Phase.FINAL
	_replay.stop()
	roster.release_skaters()
	_sync_focus()
	hud.clear_messages()
	hud.show_play(false)
	var sides: Variant = result.get("teams")
	for i in 2:
		var team: Team = [home, away][i]
		var d: Dictionary = sides[i] if sides is Array and sides.size() == 2 and sides[i] is Dictionary else {}
		team.score = clampi(NetState.num(d.get("score"), team.score), 0, 255)
		team.shots = clampi(NetState.num(d.get("shots"), 0), 0, 999)
		team.passes = clampi(NetState.num(d.get("passes"), 0), 0, 999)
		team.completed = clampi(NetState.num(d.get("completed"), 0), 0, 999)
		team.steals = clampi(NetState.num(d.get("steals"), 0), 0, 999)
		team.possession = clampf(float(NetState.num(d.get("possession"), 0.0)), 0.0, 9999.0)
	_show_score()
	menu.home = home
	menu.away = away
	var title := _net_text(result.get("title"), 30)
	var label_txt := _net_text(result.get("label"), 40)
	menu.show_page(Clubhouse.Page.RESULTS, title if title != "" else "FINAL", ["LEAVE GAME"], 0,
		label_txt + "    •    Waiting for the host")
	_announce_recap(false, "OVERTIME" in label_txt)


## Host: everybody back to the lobby.
func _net_to_lobby() -> void:
	if not net.hosting():
		return
	net.to_lobby()
	_net_show_lobby()


func _net_show_lobby() -> void:
	get_tree().paused = false
	roster.clear()
	_start(Mode.ATTRACT)
	_online_note = ""
	_net_lobby(0)
