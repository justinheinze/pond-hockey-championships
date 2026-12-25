class_name Controls
extends RefCounted
## The player's own keys and pad buttons, kept with the rest of the save and
## changed on the Controls tab in Settings.
##
## Keys move one control at a time. Each control has one key the page shows;
## where the game also answers to a spare (the arrow keys for skating, Ctrl
## for stopping) the spare stays until another control is given that key.
## Two controls never share a key: asking for one that is taken trades them.
##
## A gamepad is different. What a button does depends on the layout (Classic
## or Skill Stick) and on what is happening, so buttons are not given to
## controls one by one. Instead two buttons trade places: everything the game
## asks of "X" is asked of the button the player put there. The sticks, the
## D-pad, Start and Back stay where they are, and so do the menus, which are
## always A to choose and B to go back.

## The keyboard controls that can be moved, in the order the page lists them.
const KEYS := [
	["move_up", "SKATE UP"], ["move_down", "SKATE DOWN"], ["move_left", "SKATE LEFT"], ["move_right", "SKATE RIGHT"],
	["hustle", "HUSTLE"], ["brake", "STOP & BUMP"], ["shoot", "SHOOT  •  POKE"], ["pass", "PASS  •  SWITCH"],
	["sauce", "SAUCER"], ["flip", "FLIP  •  TUCK"], ["vision", "VISION"], ["guard", "PROTECT  •  BLOCK"],
	["modifier", "MODIFIER"], ["special", "SPECIAL"],
	["stick_up", "STICK UP"], ["stick_down", "STICK DOWN"], ["stick_left", "STICK LEFT"], ["stick_right", "STICK RIGHT"],
	["reset_puck", "NEW PUCK  •  RESET"], ["pause_game", "PAUSE"], ["toggle_help", "SHOW  •  HIDE HELP"],
	["toggle_fullscreen", "FULL SCREEN"],
]
## Where a control's first key in the project is not the one to show.
const SHOWN_KEY := {"brake": KEY_C}
## Keys the game keeps for itself: Escape leaves any screen, M mutes.
const KEPT := {KEY_ESCAPE: "Escape always pauses and goes back", KEY_M: "M always mutes the sound"}

## The pad buttons that can trade places, and what each is called.
const BUTTONS := ["a", "b", "x", "y", "lb", "rb", "lt", "rt", "l3", "r3"]
const BUTTON_NAMES := {"a": "A", "b": "B", "x": "X", "y": "Y", "lb": "LB", "rb": "RB", "lt": "LT", "rt": "RT", "l3": "L3", "r3": "R3"}
const BUTTON_INDEX := {"a": JOY_BUTTON_A, "b": JOY_BUTTON_B, "x": JOY_BUTTON_X, "y": JOY_BUTTON_Y,
	"lb": JOY_BUTTON_LEFT_SHOULDER, "rb": JOY_BUTTON_RIGHT_SHOULDER, "l3": JOY_BUTTON_LEFT_STICK, "r3": JOY_BUTTON_RIGHT_STICK}
const TRIGGER_AXIS := {"lt": JOY_AXIS_TRIGGER_LEFT, "rt": JOY_AXIS_TRIGGER_RIGHT}
## What each button does in play, by layout: Classic first, then Skill Stick.
const ROLES := {
	"a": ["PASS  •  SWITCH", "SWITCH  •  PROTECT"],
	"b": ["STOP & BUMP", "STOP & BUMP"],
	"x": ["SHOOT  •  POKE", "SHOOT  •  STICK LIFT"],
	"y": ["FLIP  •  TUCK", "BLOCK  •  TUCK"],
	"lb": ["MODIFIER", "MODIFIER"],
	"rb": ["HUSTLE  •  SAUCER", "POKE  •  SAUCER"],
	"lt": ["STOP  •  SPECIAL", "VISION  •  SPECIAL"],
	"rt": ["HUSTLE  •  SPECIAL", "PASS  •  SPECIAL"],
	"l3": ["VISION", "HUSTLE"],
	"r3": ["PROTECT  •  BLOCK", "NOT USED"],
}

## The controls in use, for the code that binds each player's inputs and
## writes the on-screen hints. The game sets it once the save is read.
static var live: Controls

## Keys that are not where the project puts them: control -> physical keycode.
var keys := {}
## Buttons that have traded places: the button the game asks for -> the one pressed.
var pad := {}

var _applied := false


## The key the project gives a control.
static func default_key(action: String) -> int:
	if SHOWN_KEY.has(action):
		return SHOWN_KEY[action]
	var setting: Variant = ProjectSettings.get_setting("input/" + action, {})
	if setting is Dictionary:
		for event: InputEvent in setting.get("events", []):
			if event is InputEventKey:
				return event.physical_keycode
	return KEY_NONE


## The key a control is on.
func key(action: String) -> int:
	return int(keys.get(action, default_key(action)))


## That key's name as it is printed on this keyboard: "Space", "Shift", "Q".
func key_name(action: String) -> String:
	return name_of(key(action))


static func name_of(code: int) -> String:
	if code == KEY_NONE:
		return "—"
	# What is printed on the key differs by keyboard layout; with no window
	# there is no keyboard to ask.
	var label := KEY_NONE
	if DisplayServer.get_name() != "headless":
		label = DisplayServer.keyboard_get_label_from_physical(code as Key)
	var text := OS.get_keycode_string(label if label != KEY_NONE else (code as Key))
	return text if text != "" else OS.get_keycode_string(code as Key)


## The listed control that has `code`, or "".
func control_on(code: int) -> String:
	for entry: Array in KEYS:
		if key(entry[0]) == code:
			return entry[0]
	return ""


static func title(action: String) -> String:
	for entry: Array in KEYS:
		if entry[0] == action:
			return entry[1]
	return action.to_upper()


## Put a control on a key. Returns a line for the player when there is
## something to say: the key was refused, or another control took the old one.
func set_key(action: String, code: int) -> String:
	if KEPT.has(code):
		return KEPT[code]
	if code == KEY_NONE:
		return "That key cannot be used"
	var mine := key(action)
	if code == mine:
		return ""
	var other := control_on(code)
	_place(action, code)
	if other != "":
		_place(other, mine)
		return "%s moved to %s to make room" % [title(other).capitalize(), name_of(mine)]
	return ""


func _place(action: String, code: int) -> void:
	if code == default_key(action):
		keys.erase(action)
	else:
		keys[action] = code


## True when one of the keys chosen belongs to Local Play's arrow-keys
## player, whose set never changes.
func crowds_second_keyboard() -> bool:
	for entry: Array in KEYS:
		if key(entry[0]) in LocalPlayer.SECOND_KEYS:
			return true
	return false


## The key the WASD player uses in Local Play: the one chosen, unless any of
## the chosen keys would land on the arrow-keys player. Then the WASD player
## gets the keys the game came with, all of them, so no two can collide.
func seat_key(action: String) -> int:
	return default_key(action) if crowds_second_keyboard() else key(action)


## Every key the WASD player has for a control in Local Play, spares too,
## but never an arrow key.
func seat_keys(action: String) -> Array[int]:
	var out: Array[int] = []
	var events: Array = InputMap.action_get_events(action) if InputMap.has_action(action) else []
	if crowds_second_keyboard():
		var setting: Variant = ProjectSettings.get_setting("input/" + action, {})
		events = setting.get("events", []) if setting is Dictionary else []
	for event: InputEvent in events:
		if event is InputEventKey and event.physical_keycode not in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
			out.append(event.physical_keycode)
	return out


## The button pressed for what the game calls `id`.
func button(id: String) -> String:
	return str(pad.get(id, id))


func button_name(id: String) -> String:
	return BUTTON_NAMES.get(button(id), id.to_upper())


## What the button the game calls `id` does in play.
static func role(id: String, pro: bool) -> String:
	return ROLES[id][1 if pro else 0]


## Have `pressed` do the job of `id`. The button that was doing it takes over
## whatever `pressed` did, so every job keeps a button.
func set_button(id: String, pressed: String) -> String:
	if id not in BUTTONS or pressed not in BUTTONS:
		return "Only A, B, X, Y, the bumpers, the triggers and the stick clicks can trade places"
	var mine := button(id)
	if pressed == mine:
		return ""
	var other := ""
	for candidate: String in BUTTONS:
		if button(candidate) == pressed:
			other = candidate
	_seat(id, pressed)
	if other != "":
		_seat(other, mine)
	return ""


func _seat(id: String, pressed: String) -> void:
	if id == pressed:
		pad.erase(id)
	else:
		pad[id] = pressed


## Which of the movable buttons an event is, or "" if it is none of them.
static func id_of(event: InputEvent) -> String:
	if event is InputEventJoypadButton:
		for id: String in BUTTON_INDEX:
			if BUTTON_INDEX[id] == event.button_index:
				return id
	elif event is InputEventJoypadMotion and event.axis_value > 0.0:
		for id: String in TRIGGER_AXIS:
			if TRIGGER_AXIS[id] == event.axis:
				return id
	return ""


## The press that does the job of `id`, on one pad or (-1) any.
func pad_event(id: String, device := -1) -> InputEvent:
	var pressed := button(id)
	if TRIGGER_AXIS.has(pressed):
		var pull := InputEventJoypadMotion.new()
		pull.axis = TRIGGER_AXIS[pressed]
		pull.axis_value = 1.0
		pull.device = device
		return pull
	var press := InputEventJoypadButton.new()
	press.button_index = BUTTON_INDEX[pressed]
	press.device = device
	return press


func changed() -> bool:
	return not keys.is_empty() or not pad.is_empty()


func reset() -> void:
	keys.clear()
	pad.clear()


## Rebuild the game's input map from the project's and these changes. Every
## player's own copy of it has to be bound again afterwards (see LocalPlayer).
func apply() -> void:
	if not _applied and not changed():
		return
	_applied = changed()
	InputMap.load_from_project_settings()
	var holder := {}
	for entry: Array in KEYS:
		holder[key(entry[0])] = entry[0]
	for entry: Array in KEYS:
		var action: String = entry[0]
		var shown := default_key(action)
		var want := key(action)
		for event: InputEvent in InputMap.action_get_events(action):
			if not event is InputEventKey:
				continue
			var code: int = event.physical_keycode
			# The key on show moves; a spare goes when another control has taken it.
			if (code == shown and want != shown) or (holder.has(code) and holder[code] != action):
				InputMap.action_erase_event(action, event)
		if want != shown:
			var press := InputEventKey.new()
			press.physical_keycode = want as Key
			InputMap.action_add_event(action, press)
	if pad.is_empty():
		return
	for action: StringName in InputMap.get_actions():
		if str(action).begins_with("ui_"):
			continue
		for event: InputEvent in InputMap.action_get_events(action):
			var id := id_of(event)
			if id != "" and button(id) != id:
				InputMap.action_erase_event(action, event)
				InputMap.action_add_event(action, pad_event(id, event.device))


func to_dict() -> Dictionary:
	var out := {}
	for action: String in keys:
		out["key_" + action] = int(keys[action])
	for id: String in pad:
		out["pad_" + id] = str(pad[id])
	return out


func from_dict(data: Dictionary) -> void:
	reset()
	for entry: Array in KEYS:
		var saved := int(data.get("key_" + entry[0], KEY_NONE))
		if saved != KEY_NONE and not KEPT.has(saved) and saved != default_key(entry[0]):
			keys[entry[0]] = saved
	# Two controls on one key cannot be told apart: a save like that starts over.
	var seen := {}
	for entry: Array in KEYS:
		seen[key(entry[0])] = true
	if seen.size() != KEYS.size():
		keys.clear()
	for id: String in BUTTONS:
		var pressed := str(data.get("pad_" + id, id))
		if pressed in BUTTONS and pressed != id:
			pad[id] = pressed
	# The buttons must still be one each. If they are not, they all go home.
	var used := {}
	for id: String in BUTTONS:
		used[button(id)] = true
	if used.size() != BUTTONS.size():
		pad.clear()
