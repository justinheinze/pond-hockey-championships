class_name Locker
extends RefCounted
## Everything kept between sessions: the look of each of the four local
## players (player 1's is also the solo player's), the clubs made in the Team
## Builder, the career in progress, and the counts the trophies are earned
## from. Saved as plain text in user://locker.cfg
## (on a Mac: ~/Library/Application Support/Godot/app_userdata/Warming House Hockey/).

const SLOTS := 4
const DEFAULT_PATH := "user://locker.cfg"
## The engine picks its renderer before any of the game runs, so the choice is
## left for it here: project.godot names this file as its settings override.
## The Lite preset needs one, and so does drawing on a thread of its own;
## with neither chosen the file is taken away.
const RENDERER_PATH := "user://renderer.cfg"
## The folder the save was kept in before the game was renamed. A save found
## there is carried over the first time the game runs under its new name.
const OLD_FOLDER := "Pond Hockey Championships"

## Where the looks are kept. Empty keeps them in memory only, which is what
## the tests, the demo and the simulator use so they never depend on a save.
var path := DEFAULT_PATH
var looks: Array[SkaterLook] = []
## The pond picked on the main menu, kept alongside the looks.
var pond := 0
## Pond rules (0) or arcade (1), as last picked when setting up a game.
var rules := 0
## Preferred gamepad layout (false = Classic, true = Skill Stick).
var pro := false
var camera_view := BroadcastCamera.View.BROADCAST
## The graphics preset: one of Scenery.Tier.
var graphics := Scenery.Tier.BALANCED
## The share of the window's pixels the pond is drawn with, each way, as set
## on the Resolution slider. 0 lets the game fit it to the frame time.
var resolution := 0.0
## Each frame waits for the screen's next refresh.
var vsync := true
## The most frames a second: RenderScale.AUTO, SCREEN, UNLIMITED or a number.
var frame_rate := RenderScale.AUTO
## Show the frame counter in the corner of the screen.
var frame_counter := false
## Draw on a thread of its own. Like Lite, the engine has to start that way.
var render_thread := false
## Draw the scoreboard, captions and prompts a size up (see Hud.LARGE), for
## a small screen or one across the room.
var large_hud := false
## False until a preset has been picked for this computer, by the player or
## by the game timing its first few seconds (see FirstLook).
var sized_up := false
## Audio mix levels (0.0 .. 1.0).
var sfx_volume := 1.0
var ambience_volume := 1.0
var music_volume := 1.0
var announcer_volume := 1.0
## Clubs made in the Team Builder, oldest first. Team.customs points here.
var clubs: Array = []
## The career in progress, if there is one.
var career: Career
## What the player has done, by name (see Trophies): mostly plain counts.
var records := {}
## Keys and pad buttons the player has moved.
var controls := Controls.new()
## A number made up once for this save and shown to the host of an online
## game on the way in. It says nothing about the player: it is how a host
## knows somebody who dropped out of a game and has come back for their seat.
var ticket := 0


func _init() -> void:
	reset()


func reset() -> void:
	looks.clear()
	for slot in SLOTS:
		looks.append(default_look(slot))


## Player 1 starts in the classic kit. The others start out different enough
## to tell apart on a shared screen.
static func default_look(slot: int) -> SkaterLook:
	var look := SkaterLook.new()
	if slot > 0:
		look = SkaterLook.random(900 + slot)
		look.shoots = 0
	look.number = [7, 12, 23, 9][slot]
	return look


func look(slot: int) -> SkaterLook:
	return looks[clampi(slot, 0, SLOTS - 1)]


## The ticket for online play, made up the first time it is asked for.
func online_ticket() -> int:
	if ticket <= 0:
		var dice := RandomNumberGenerator.new()
		dice.randomize()
		ticket = (dice.randi() << 30 | dice.randi()) & 0x3FFFFFFFFFFFFFFF
		ticket = maxi(1, ticket)
	return ticket


## Every club name in use, stock and made, except the one at `skip` in clubs.
func names_taken(skip := -1) -> Array:
	var taken := []
	for data: Array in Team.CLUBS:
		taken.append(data[0])
	for i in clubs.size():
		if i != skip:
			taken.append(clubs[i].name)
	return taken


## Add to one of the counts.
func add(what: String, amount := 1) -> void:
	records[what] = int(records.get(what, 0)) + amount


## Take a Team Builder club away. Refused while the career is using it.
func remove_club(slot: int) -> bool:
	var id := Team.CLUBS.size() + slot
	if slot < 0 or slot >= clubs.size() or (career != null and career.club == id):
		return false
	clubs.remove_at(slot)
	# The clubs after it move up one, and the career has to follow its own.
	if career != null and career.club > id:
		career.club -= 1
		career.clubs[0] = career.club
	return true


## Copies a save from where the game used to keep it. Leaves a save that is
## already in the new place alone.
static func adopt(from: String, to: String) -> bool:
	if FileAccess.file_exists(to) or not FileAccess.file_exists(from):
		return false
	return DirAccess.copy_absolute(from, to) == OK


func load_file() -> bool:
	if path == "":
		return false
	if path == DEFAULT_PATH:
		adopt(OS.get_user_data_dir().get_base_dir().path_join(OLD_FOLDER).path_join("locker.cfg"),
			ProjectSettings.globalize_path(path))
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return false
	pond = posmod(int(file.get_value("game", "pond", 0)), Pond.COUNT)
	rules = clampi(int(file.get_value("game", "rules", 0)), 0, 1)
	var previous := BroadcastCamera.View.END_ICE if file.get_value("video", "end_view", false) else BroadcastCamera.View.BROADCAST
	camera_view = clampi(int(file.get_value("video", "camera", previous)), 0, BroadcastCamera.VIEWS.size() - 1)
	# Saved by name. A save from before Lite numbered the other three from 0.
	var preset := Scenery.QUALITY.find(str(file.get_value("video", "quality", "")))
	graphics = preset if preset >= 0 else clampi(int(file.get_value("video", "graphics", 1)), 0, 2) + 1
	resolution = float(file.get_value("video", "resolution", 0.0))
	resolution = clampf(snappedf(resolution, 0.1), 0.5, 1.0) if resolution >= 0.45 else 0.0
	vsync = bool(file.get_value("video", "vsync", true))
	frame_rate = clampi(int(file.get_value("video", "frame_rate", RenderScale.AUTO)), RenderScale.UNLIMITED, 1000)
	frame_counter = bool(file.get_value("video", "frame_counter", false))
	render_thread = bool(file.get_value("video", "render_thread", false))
	large_hud = bool(file.get_value("video", "large_hud", false))
	# A save from before the game sized computers up already names a preset.
	sized_up = bool(file.get_value("video", "sized_up",
		file.has_section_key("video", "quality") or file.has_section_key("video", "graphics")))
	if path == DEFAULT_PATH:
		leave_renderer()
	pro = bool(file.get_value("game", "pro", false))
	var kept_ticket: Variant = file.get_value("game", "ticket", 0)
	ticket = maxi(0, kept_ticket) if kept_ticket is int else 0
	sfx_volume = clampf(float(file.get_value("audio", "sfx", 1.0)), 0.0, 1.0)
	ambience_volume = clampf(float(file.get_value("audio", "ambience", 1.0)), 0.0, 1.0)
	music_volume = clampf(float(file.get_value("audio", "music", 1.0)), 0.0, 1.0)
	announcer_volume = clampf(float(file.get_value("audio", "announcer", 1.0)), 0.0, 1.0)
	var moved := {}
	if file.has_section("controls"):
		for key: String in file.get_section_keys("controls"):
			moved[key] = file.get_value("controls", key)
	controls.from_dict(moved)
	for slot in SLOTS:
		var section := "player%d" % (slot + 1)
		if not file.has_section(section):
			continue
		var data := default_look(slot).to_dict()
		for key: String in file.get_section_keys(section):
			data[key] = file.get_value(section, key)
		looks[slot] = SkaterLook.from_dict(data)
	clubs.clear()
	for slot in CustomClub.MAX:
		var section := "club%d" % (slot + 1)
		if not file.has_section(section):
			break
		var data := {}
		for key: String in file.get_section_keys(section):
			data[key] = file.get_value(section, key)
		clubs.append(CustomClub.from_dict(data))
	records = {}
	if file.has_section("records"):
		for key: String in file.get_section_keys("records"):
			var value: Variant = file.get_value("records", key)
			if value is int or value is float:
				records[key] = maxi(0, int(value))
	career = null
	if file.has_section("career"):
		var data := {}
		for key: String in file.get_section_keys("career"):
			data[key] = file.get_value("career", key)
		# The career names clubs by number, so it is read with the made clubs
		# in place and put back as they were.
		var before := Team.customs
		Team.customs = clubs
		career = Career.from_dict(data)
		Team.customs = before
	return true


func save() -> bool:
	if path == "":
		return false
	var file := ConfigFile.new()
	file.set_value("game", "pond", pond)
	file.set_value("game", "rules", rules)
	file.set_value("game", "pro", pro)
	if ticket > 0:
		file.set_value("game", "ticket", ticket)
	file.set_value("video", "camera", camera_view)
	file.set_value("video", "quality", Scenery.QUALITY[graphics])
	# The number an older copy of the game reads, which has no Lite.
	file.set_value("video", "graphics", clampi(graphics - 1, 0, 2))
	file.set_value("video", "resolution", resolution)
	file.set_value("video", "vsync", vsync)
	file.set_value("video", "frame_rate", frame_rate)
	file.set_value("video", "frame_counter", frame_counter)
	file.set_value("video", "render_thread", render_thread)
	file.set_value("video", "large_hud", large_hud)
	file.set_value("video", "sized_up", sized_up)
	file.set_value("audio", "sfx", snappedf(sfx_volume, 0.05))
	file.set_value("audio", "ambience", snappedf(ambience_volume, 0.05))
	file.set_value("audio", "music", snappedf(music_volume, 0.05))
	file.set_value("audio", "announcer", snappedf(announcer_volume, 0.05))
	var moved := controls.to_dict()
	for key: String in moved:
		file.set_value("controls", key, moved[key])
	for slot in SLOTS:
		var data := looks[slot].to_dict()
		for key: String in data:
			file.set_value("player%d" % (slot + 1), key, data[key])
	for slot in clubs.size():
		var data: Dictionary = clubs[slot].to_dict()
		for key: String in data:
			file.set_value("club%d" % (slot + 1), key, data[key])
	for key: String in records:
		file.set_value("records", key, records[key])
	if career != null:
		var data := career.to_dict()
		for key: String in data:
			file.set_value("career", key, data[key])
	# Only the real save says how the game starts next time, never a test's.
	if path == DEFAULT_PATH:
		leave_renderer()
	return file.save(path) == OK


## Leave word of how the engine has to start for what was chosen, where it
## reads it as the game opens: the lighter renderer for Lite, and a thread of
## its own for the drawing. Returns true if the file is as it should be.
func leave_renderer(at := RENDERER_PATH) -> bool:
	if graphics != Scenery.Tier.LITE and not render_thread:
		return not FileAccess.file_exists(at) or DirAccess.remove_absolute(ProjectSettings.globalize_path(at)) == OK
	var file := ConfigFile.new()
	if graphics == Scenery.Tier.LITE:
		file.set_value("rendering", "renderer/rendering_method", Scenery.LITE_RENDERER)
	if render_thread:
		file.set_value("rendering", "driver/threads/thread_model", 2)
	return file.save(at) == OK
