class_name LocalPlayer
extends RefCounted
## A seat belongs to a person for the whole session, even when their
## controller changes, their skater switches, or a new round begins.
const SOLO := -1
const WASD := -2
const ARROWS := -3
## A seat played from another machine in an online game.
const REMOTE := -4
const COLORS := [Color("56ffe1"), Color("ff9d48"), Color("ff83d4"), Color("9ebaff")]
const ACTIONS := ["move_left", "move_right", "move_up", "move_down", "shoot", "pass", "flip",
	"hustle", "brake", "stick_left", "stick_right", "stick_up", "stick_down",
	"vision", "guard", "modifier", "sauce", "special", "pad_rt", "pad_rb", "pad_a", "pad_y", "pad_x", "pad_lt"]
const SECOND_KEYS := [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_N, KEY_M, KEY_COMMA,
	KEY_PERIOD, KEY_SLASH, KEY_7, KEY_9, KEY_8, KEY_0, KEY_U, KEY_O, KEY_B, KEY_Y, KEY_6]
# Only replace the affected gamepad bindings. Keyboard and stick axes
# remain usable alongside a Skill Stick pad in solo games.
## The button each takes on a Skill Stick pad, by the name Controls gives
## it. Empty means the control has no button of its own in that layout.
const PRO_PAD := {"hustle": "l3", "brake": "b", "pass": "", "flip": "", "guard": "", "vision": "lt"}
var pro := false
var role := SkateSkills.Role.TWO_WAY

var slot: int
var device: int
var away: bool
var missing := false
var skater: Skater
## Which of their team's skaters they line up on at a face-off, and so the one
## that wears their look. -1 until the first face-off of a game gives it.
var seat := -1
var prefix := ""
## Online play. Every seat in an online game is `online`. On the host, a seat
## played from another machine reads its controls from `pad`. `look` is what
## the player brought from their own locker room.
var online := false
var pad: NetPad
var look: SkaterLook
## Online: called with (slot, weak, strong, duration) instead of shaking a pad
## that is plugged into somebody else's computer.
var rumble_far: Callable


func _init(index := 0, source := SOLO, visitors := false) -> void:
	slot = index
	device = source
	away = visitors
	if device != SOLO:
		prefix = "seat%d_" % slot


func device_label() -> String:
	if device == REMOTE:
		return "ONLINE"
	if device == WASD:
		return "WASD"
	if device == ARROWS:
		return "ARROWS"
	return "PAD %d" % (device + 1)


func badge() -> String:
	return "P%d" % (slot + 1)


func bind_input() -> void:
	if device == REMOTE:
		return
	if (device == SOLO and not pro) or missing:
		return
	unbind_input()
	if device == SOLO:
		prefix = "solo_skill_"
	var controls := Controls.live if Controls.live != null else Controls.new()
	# Clone the project's gamepad bindings with an explicit device filter.
	# Each button edge is then owned by exactly one seat, even during a pass.
	for i in ACTIONS.size():
		var action: String = ACTIONS[i]
		var local := prefix + action
		InputMap.add_action(local, InputMap.action_get_deadzone(action))
		if device == ARROWS:
			if i >= SECOND_KEYS.size():
				continue
			var key := InputEventKey.new()
			key.physical_keycode = SECOND_KEYS[i]
			InputMap.action_add_event(local, key)
		else:
			if device == WASD:
				# The keys chosen in Settings, kept clear of the arrow-keys player.
				for code in controls.seat_keys(action):
					var key := InputEventKey.new()
					key.physical_keycode = code as Key
					InputMap.action_add_event(local, key)
			for event in InputMap.action_get_events(action):
				if device == SOLO and event is InputEventKey:
					InputMap.action_add_event(local, event)
				elif (device >= 0 or device == SOLO) and (event is InputEventJoypadButton or event is InputEventJoypadMotion):
					if pro and PRO_PAD.has(action):
						continue
					var binding := event.duplicate() as InputEvent
					binding.device = maxi(0, device)
					InputMap.action_add_event(local, binding)
			if pro and device != WASD and PRO_PAD.get(action, "") != "":
				InputMap.action_add_event(local, controls.pad_event(PRO_PAD[action], maxi(0, device)))


func unbind_input() -> void:
	if prefix == "" or device == REMOTE:
		return
	for action in ACTIONS:
		var local: String = prefix + action
		if InputMap.has_action(local):
			Input.action_release(local)
			InputMap.erase_action(local)


func control(next: Skater) -> void:
	if is_instance_valid(skater):
		skater.skills.reset_input()
		skater.player = null
		skater.stick_input = 0.0
		skater.intent_move = Vector2.ZERO
		skater.intent_brake = false
		skater.intent_hustle = false
		skater.cancel_charge()
	skater = next
	if skater != null:
		assert(not skater.is_human)
		skater.player = self
		skater.control_frame = Engine.get_physics_frames()
		(skater.get_node("Controller") as PlayerController).reset_buttons()


func rumble(weak: float, strong: float, duration: float) -> void:
	if device == REMOTE:
		if rumble_far.is_valid():
			rumble_far.call(slot, weak, strong, duration)
		return
	var joypad := 0 if device == SOLO else device
	if joypad >= 0 and not missing and joypad in Input.get_connected_joypads():
		Input.start_joy_vibration(joypad, weak, strong, duration)
