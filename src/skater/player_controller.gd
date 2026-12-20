class_name PlayerController
extends Node
## All input is scoped to the current seat. Queue first-touch actions only
## for the actual receiver, so a defender's poke never turns into a shot.
signal switch_requested

var _stick_charge := false
var _neutral_time := 0.0
var _flick_ready := true
var _combo := false
var _wait_neutral := false
var _mod_time := 0.0
var _prefix := ""
# Seconds since each trigger was squeezed (arcade special).
var _lt_age := 9.0
var _rt_age := 9.0
## The controls of a player on another machine (online play), or null.
var _pad: NetPad
@onready var skater: Skater = get_parent() as Skater


func _ready() -> void:
	process_physics_priority = -10


func reset_buttons() -> void:
	_stick_charge = false
	_neutral_time = 0.0
	_flick_ready = true
	_combo = false
	_wait_neutral = false
	_mod_time = 0.0
	_lt_age = 9.0
	_rt_age = 9.0


func held(action: String) -> bool:
	if _pad != null:
		return _pad.held(action)
	return Input.is_action_pressed(_prefix + action)


func hit(action: String) -> bool:
	if _pad != null:
		return _pad.hit(action)
	return Input.is_action_just_pressed(_prefix + action)


func released(action: String) -> bool:
	if _pad != null:
		return _pad.released(action)
	return Input.is_action_just_released(_prefix + action)


func _physics_process(dt: float) -> void:
	if not skater.is_human or skater.frozen:
		reset_buttons()
		return
	_prefix = skater.player.prefix
	_pad = skater.player.pad
	var pro := skater.player.pro
	var skill := skater.skills
	var mod := held("modifier")
	var has_puck := skater.puck != null
	skater.intent_move = _pad.move if _pad != null else Input.get_vector(_prefix + "move_left", _prefix + "move_right", _prefix + "move_up", _prefix + "move_down", 0.2)
	var cam := get_viewport().get_camera_3d() as BroadcastCamera
	var direction := cam.orientation() if cam != null else 0
	if _pad == null:
		skater.intent_move = BroadcastCamera.ice_direction(skater.intent_move, direction)
	else:
		direction = _pad.orientation
	skater.intent_hustle = held("hustle") and not mod
	skater.intent_brake = held("brake") and not mod
	skater.intent_look = Vector2.ZERO
	skill.vision = held("vision")
	skill.protect = has_puck and not mod and (held("guard") or (pro and held("pad_a")))
	skill.blocking = not has_puck and not mod and (held("guard") or (pro and held("pad_y")))
	if Engine.get_physics_frames() == skater.control_frame:
		return
	var stick := _pad.stick if _pad != null else Input.get_vector(_prefix + "stick_left", _prefix + "stick_right", _prefix + "stick_up", _prefix + "stick_down", 0.22)
	if _wait_neutral:
		_wait_neutral = stick.length() > 0.3
		stick = Vector2.ZERO
	skater.stick_input = stick.x if has_puck and not mod else 0.0
	skill.defend = BroadcastCamera.ice_direction(stick, direction) if not has_puck and not mod else Vector2.ZERO
	if not has_puck or not skater.is_charging():
		_stick_charge = false
	if absf(stick.y) < 0.35:
		_flick_ready = true

	# Arcade: the special, when the team's meter is full.
	if Arcade.live != null and _special_pressed(dt, pro) and Arcade.live.use(skater):
		skater.cancel_charge()
		skater.intent_brake = false
		skill.pass_held = false
		skill.pass_load = 0.0
		return

	if hit("modifier"):
		skater.cancel_charge()
		skill.pass_held = false
		skill.pass_load = 0.0
		_combo = false
		_mod_time = 0.0
	if mod:
		_mod_time += dt
		if not _combo:
			_combo = _trick(stick, pro)
		if _combo and stick.length() > 0.4:
			_wait_neutral = true
			_flick_ready = false
		return
	if released("modifier") and not _combo and _mod_time > 0 and _mod_time < 0.3 and has_puck:
		skill.start(skater, SkateSkills.Move.FAKE)
	if skill.stick_lock > 0:
		return

	var flick := stick.y < -0.55 and _flick_ready
	if flick:
		_flick_ready = false
	var pass_press := hit("pass") or (pro and hit("pad_rt"))
	var shoot_press := hit("shoot") or flick
	if not has_puck:
		var incoming := skater._free_puck != null and skater._free_puck.pass_target == skater
		if incoming and (shoot_press or pass_press):
			skill.queued = "shot" if shoot_press else "pass"
			skill.queue_time = 0.65
			skill.notify("ONE-TIMER" if shoot_press else "ONE TOUCH", 0.55)
		elif hit("pass") or (pro and hit("pad_a")):
			switch_requested.emit()
		elif pro and hit("pad_x"):
			skill.contact(skater, true)
		elif shoot_press or (pro and hit("pad_rb")):
			skater.poke()
		elif hit("brake"):
			skill.contact(skater, false)
		return

	if pro and hit("pad_y"):
		skill.start(skater, SkateSkills.Move.FAKE)
	if hit("sauce") or (pro and hit("pad_rb")):
		skater.pass_puck(0.2, Skater.Pass.SAUCER)
		return
	if pass_press:
		skater.cancel_charge()
		skill.pass_held = true
		skill.pass_load = 0.0
	if skill.pass_held:
		if not held("pass") and not (pro and held("pad_rt")):
			skater.pass_puck(skill.pass_load)
			skill.pass_held = false
		else:
			skill.pass_load = minf(1, skill.pass_load + dt * 1.85)
		return
	if hit("flip"):
		skater.flip_puck()
		return
	if stick.y > 0.55 and not skater.is_charging():
		skater.begin_charge()
		_stick_charge = true
	if flick:
		if not skater.is_charging():
			skater.begin_charge()
		skater.release_shot()
		_stick_charge = false
		return
	_neutral_time = _neutral_time + dt if _stick_charge and stick.y < 0.35 else 0.0
	if _neutral_time > 0.22:
		skater.cancel_charge()
		_stick_charge = false
	if hit("shoot"):
		skater.begin_charge()
	if released("shoot"):
		skater.release_shot()


## X on the keyboard (6 for the arrow keys), or both triggers squeezed together.
## On Skill Stick both triggers must arrive within 0.22s so holding Vision (LT)
## and tapping Pass (RT) never misfires. On Classic, squeezing the other trigger
## while already hustling (RT) or braking (LT) fires straight away.
func _special_pressed(dt: float, pro: bool) -> bool:
	_lt_age = 0.0 if hit("pad_lt") else _lt_age + dt
	_rt_age = 0.0 if hit("pad_rt") else _rt_age + dt
	var triggers := held("pad_lt") and held("pad_rt") and minf(_lt_age, _rt_age) == 0.0
	var both := triggers and (not pro or maxf(_lt_age, _rt_age) < 0.22)
	return hit("special") or both


func _trick(stick: Vector2, pro: bool) -> bool:
	var skill := skater.skills
	if hit("shoot"):
		if skater.puck == null:
			skill.contact(skater, true)
		else:
			skill.start(skater, SkateSkills.Move.FAKE_SHOT)
	elif hit("pass") or hit("pad_a"):
		skater.pass_puck(0.3, Skater.Pass.GIVE_GO)
	elif hit("sauce") or (pro and hit("pad_rb")) or (not pro and hit("pad_rt")):
		skater.pass_puck(0.6, Skater.Pass.BANK)
	elif not pro and hit("pad_rb"):
		skater.pass_puck(0.2, Skater.Pass.SAUCER)
	elif pro and hit("pad_rt"):
		skater.flip_puck()
	elif hit("flip") or hit("pad_y"):
		skill.start(skater, SkateSkills.Move.TUCK)
	elif hit("brake"):
		skill.start(skater, SkateSkills.Move.KICK)
	elif stick.length() > 0.58:
		if absf(stick.x) > absf(stick.y):
			skill.start(skater, SkateSkills.Move.SPIN if stick.x > 0 else SkateSkills.Move.LEGS)
		else:
			skill.start(skater, SkateSkills.Move.TOE if stick.y > 0 else SkateSkills.Move.LOOSE)
	else:
		return false
	return true
