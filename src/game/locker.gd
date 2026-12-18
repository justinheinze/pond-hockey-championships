class_name Locker
extends RefCounted
## The look each of the four local players keeps between sessions.
## Player 1's is also the solo player's. Saved as plain text in user://locker.cfg
## (on a Mac: ~/Library/Application Support/Godot/app_userdata/Pond Hockey Championships/).

const SLOTS := 4
const DEFAULT_PATH := "user://locker.cfg"

## Where the looks are kept. Empty keeps them in memory only, which is what
## the tests, the demo and the simulator use so they never depend on a save.
var path := DEFAULT_PATH
var looks: Array[SkaterLook] = []
## The pond picked on the main menu, kept alongside the looks.
var pond := 0
## Pond rules (0) or arcade (1), as last picked when setting up a game.
var rules := 0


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


func load_file() -> bool:
	if path == "":
		return false
	var file := ConfigFile.new()
	if file.load(path) != OK:
		return false
	pond = posmod(int(file.get_value("game", "pond", 0)), Pond.COUNT)
	rules = clampi(int(file.get_value("game", "rules", 0)), 0, 1)
	for slot in SLOTS:
		var section := "player%d" % (slot + 1)
		if not file.has_section(section):
			continue
		var data := default_look(slot).to_dict()
		for key: String in file.get_section_keys(section):
			data[key] = file.get_value(section, key)
		looks[slot] = SkaterLook.from_dict(data)
	return true


func save() -> bool:
	if path == "":
		return false
	var file := ConfigFile.new()
	file.set_value("game", "pond", pond)
	file.set_value("game", "rules", rules)
	for slot in SLOTS:
		var data := looks[slot].to_dict()
		for key: String in data:
			file.set_value("player%d" % (slot + 1), key, data[key])
	return file.save(path) == OK
