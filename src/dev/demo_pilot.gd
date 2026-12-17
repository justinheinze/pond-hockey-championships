class_name DemoPilot
extends Node
## Test driver for Free Skate: skates a fixed routine with no one at the
## controls and prints what the skater is doing. Used to check changes to the
## skating model without a human in the loop.
##
##   godot --path . -- --demo             watch it play itself
##   add --closeup to put the camera right beside the skater
##   add --shots=/some/dir to save a PNG every second (see shot_recorder.gd)

const DURATION := 16.0

var skater: Skater
var puck: Puck
var rink: Rink

var _time := 0.0
var _phase := 0
var _phase_time := 0.0
var _next_log := 0.0
var _top_speed := 0.0


func setup(new_skater: Skater, new_puck: Puck, new_rink: Rink) -> void:
	skater = new_skater
	puck = new_puck
	rink = new_rink


func _ready() -> void:
	process_physics_priority = -5
	# Take the stick away from the player's controller, but stay the "player's"
	# skater so it keeps the aim assist and control ring a real player would have.
	skater.get_node("Controller").set_physics_process(false)
	skater.shot_taken.connect(func(speed: float) -> void: print("  shot %.1f m/s" % speed))
	rink.goal_scored.connect(func(_g: Goal) -> void: print("  GOAL at t=%.2f" % _time))
	puck.lost_in_snow.connect(func() -> void: print("  puck lost in snow at t=%.2f" % _time))


func _physics_process(dt: float) -> void:
	_time += dt
	_phase_time += dt
	var pos := skater.global_position
	var speed := skater.velocity.length()
	_top_speed = maxf(_top_speed, speed)
	skater.intent_brake = false
	skater.intent_hustle = true

	match _phase:
		0:  # Chase down the puck at centre ice.
			_steer_to(puck.global_position)
			if skater.puck != null:
				_advance()
		1:  # Carry it up the right wing and wind up.
			_steer_to(Vector3(13.0, 0.0, 3.0))
			if pos.x > 7.0 and not skater.is_charging():
				skater.begin_charge()
			if pos.x > 11.0:
				_advance()
		2:  # Aim at the near mouth of the east goal and let it go.
			var mouth := rink.goals[1].mouth_targets()[0]
			if mouth.z < rink.goals[1].mouth_targets()[1].z:
				mouth = rink.goals[1].mouth_targets()[1]
			_steer_to(mouth)
			if _phase_time > 0.45:
				skater.release_shot()
				_advance()
		3:  # Keep going, then throw it into reverse: hockey stop.
			skater.intent_move = Vector2(1.0, 0.0) if _phase_time < 0.5 else Vector2(-1.0, 0.0)
			if _phase_time > 2.2:
				_advance()
		4:  # Tight figure of carves at cruising speed.
			skater.intent_hustle = false
			var a := _phase_time * 1.9
			skater.intent_move = Vector2(cos(a), sin(a))
			if _phase_time > 4.5:
				_advance()
		5:  # Build speed, then stand on the brake.
			skater.intent_move = Vector2(-1.0, -0.2)
			if _phase_time > 1.8:
				skater.intent_brake = true
			if _phase_time > 3.0:
				_advance()
		_:
			skater.intent_move = Vector2.ZERO

	if _time >= _next_log:
		_next_log += 0.25
		print("t=%5.2f phase=%d pos=(%6.2f,%6.2f) speed=%5.2f thrust=%.2f scrape=%.2f puck=%s puck_speed=%5.2f" % [
			_time, _phase, pos.x, pos.z, speed, skater.thrust, skater.scrape,
			"carried" if skater.puck != null else Puck.State.keys()[puck.state].to_lower(),
			puck.velocity.length()])

	if _time >= DURATION:
		print("top speed %.2f m/s" % _top_speed)
		set_physics_process(false)
		get_parent()._quit_game()


func _steer_to(target: Vector3) -> void:
	var to := target - skater.global_position
	skater.intent_move = Vector2(to.x, to.z).normalized()


func _advance() -> void:
	print("  -> phase %d done at t=%.2f" % [_phase, _time])
	_phase += 1
	_phase_time = 0.0
