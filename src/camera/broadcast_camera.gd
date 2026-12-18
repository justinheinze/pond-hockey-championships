class_name BroadcastCamera
extends Camera3D
## Sideline TV camera. It never rotates around the rink, so "up" on the stick
## always means "away from the camera", whichever way play is going.
## It follows the puck, leaning toward the skater the player is driving.

@export var height := 10.5
## How far back from centre ice the camera sits, in metres.
@export var distance := 23.0
## Seconds of the play's motion to lead the shot by.
@export var look_ahead := 0.3
@export var follow_speed := 3.5
## How far toward either end the camera will pan.
@export var pan_limit := 15.0

var puck: Puck
## The player's skater, if there is one.
var subject: Skater
## Dev option (--closeup): sit right next to the subject to inspect the model.
var closeup := false

## Locker room: stand in front of this skater, leaving the right of the frame
## for the menu, and ignore the puck.
var showcase: Skater

var _pullback := 0.0
var _zoom := 33.0
var _focus := Vector3.ZERO
var _opening_left := 0.0
var _opening_length := 1.0
var _shake := 0.0
var _punch_pos := Vector2.ZERO
var _punch_vel := Vector2.ZERO
var _goal_focus := Vector3.ZERO
var _goal_left := 0.0
var _goal_zoom := 0.0
var _rush_fov := 0.0


func _ready() -> void:
	fov = 33.0
	near = 0.5
	far = 900.0
	_place()


func follow(new_puck: Puck, new_subject: Skater) -> void:
	puck = new_puck
	subject = new_subject
	clear_goal_focus()
	if subject != null:
		_focus = subject.global_position
	_place()


## Lean in toward the scoring mouth and tighten broadcast FOV during goal celly.
func focus_goal(at: Vector3, seconds := 1.95) -> void:
	_goal_focus = Vector3(at.x, 0.0, at.z)
	_goal_left = maxf(seconds, 0.0)


func clear_goal_focus() -> void:
	_goal_left = 0.0
	_goal_zoom = 0.0
	_rush_fov = 0.0


## Open on a low, wide look across the rink at the far shore, then rise to
## the broadcast position over the given time.
func establish(seconds: float) -> void:
	_opening_length = maxf(seconds, 0.01)
	_opening_left = maxf(seconds, 0.0)
	_place()


func establishing() -> bool:
	return _opening_left > 0.0


## Cut the opening shot short: finish the rise in the time given.
func hurry(seconds: float) -> void:
	if _opening_left > seconds:
		# Keep the camera where it is in the move, and speed the rest up.
		var done := 1.0 - _opening_left / _opening_length
		_opening_length = seconds / maxf(0.2, 1.0 - maxf(done, 0.55))
		_opening_left = _opening_length * (1.0 - maxf(done, 0.55))


## Rattle the picture: 0..1. Used for big hits, post clangs, goals and specials.
func shake(amount: float) -> void:
	_shake = maxf(_shake, clampf(amount, 0.0, 1.0))


## Directional camera recoil impulse in world space (for slapshots, one-timers, goals).
func punch(world_dir: Vector3, amount: float) -> void:
	var a := clampf(amount, 0.0, 1.0)
	if a <= 0.001 or world_dir.length_squared() < 0.0001:
		return
	var d := world_dir.normalized()
	# Project onto camera right/up so the recoil matches screen direction.
	var sx := d.dot(global_basis.x)
	var sy := d.dot(global_basis.y) - d.dot(global_basis.z) * 0.25
	var v := Vector2(sx, sy)
	if v.length_squared() < 0.0001:
		v = Vector2(0.0, -1.0)
	else:
		v = v.normalized()
	_punch_vel += v * (a * 3.8)


func _process(dt: float) -> void:
	_opening_left = maxf(0.0, _opening_left - dt)
	_goal_left = maxf(0.0, _goal_left - dt)
	_goal_zoom = lerpf(_goal_zoom, 1.0 if _goal_left > 0.0 else 0.0, 1.0 - exp(-4.2 * dt))
	_shake = maxf(0.0, _shake - dt * 2.6)
	# Critically damped spring for crisp directional punch settle (~140 ms).
	var k := 260.0
	var damp := 26.0
	var acc := -k * _punch_pos - damp * _punch_vel
	_punch_vel += acc * minf(dt, 0.05)
	_punch_pos += _punch_vel * minf(dt, 0.05)
	if _punch_pos.length_squared() < 0.000001 and _punch_vel.length_squared() < 0.00001:
		_punch_pos = Vector2.ZERO
		_punch_vel = Vector2.ZERO
	var rattle := _shake * _shake * 0.22
	h_offset = sin(Time.get_ticks_msec() * 0.071) * rattle + clampf(_punch_pos.x, -0.35, 0.35)
	v_offset = cos(Time.get_ticks_msec() * 0.093) * rattle + clampf(_punch_pos.y, -0.25, 0.25)
	if is_instance_valid(showcase):
		_place()
		return
	if puck == null:
		return
	var want := puck.render_position()
	var lead := Vector3.ZERO
	if puck.state == Puck.State.BURIED and is_instance_valid(subject):
		want = subject.render_position()
	elif puck.carrier != null:
		lead = puck.carrier.velocity * look_ahead
	else:
		# A hard shot shouldn't whip the camera around.
		lead = (puck.velocity * 0.12).limit_length(3.0)
	if _shared():
		var low := want
		var high := want
		for skater in Skater.all:
			if skater.is_human:
				low = low.min(skater.render_position())
				high = high.max(skater.render_position())
		want = ((low + high) * 0.5).lerp(want, 0.18)
		lead *= 0.55
	elif is_instance_valid(subject):
		want = want.lerp(subject.render_position(), 0.44)
	if _goal_left > 0.0:
		want = want.lerp(_goal_focus, 0.60)
		lead *= 0.25
	var rush_target := 0.0
	if not _shared() and _goal_left <= 0.0 and _opening_left <= 0.0:
		var runner := puck.carrier if is_instance_valid(puck.carrier) else subject
		if is_instance_valid(runner) and not runner.frozen:
			var spd := runner.velocity.length()
			rush_target = smoothstep(7.4, 11.4, spd) * 2.8
	_rush_fov = lerpf(_rush_fov, rush_target, 1.0 - exp(-2.8 * dt))
	want += lead
	want.y = 0.0
	_focus = _focus.lerp(want, 1.0 - exp(-follow_speed * dt))
	_place()


func _place() -> void:
	_frame()
	if _opening_left <= 0.0 or is_instance_valid(showcase) or closeup:
		return
	var t := 1.0 - _opening_left / _opening_length
	var from := Vector3(-16.0, 3.0, 17.5).lerp(Vector3(-9.0, 3.6, 17.0), t)
	var wide := Transform3D(Basis.IDENTITY, from).looking_at(Vector3(4.0, 5.6, -40.0), Vector3.UP)
	var rise := smoothstep(0.55, 1.0, t)
	transform = wide.interpolate_with(transform, rise)
	fov = lerpf(54.0, fov, rise)


## The broadcast framing for this frame.
func _frame() -> void:
	if is_instance_valid(showcase):
		var stand := showcase.render_position()
		fov = 27.0
		position = stand + Vector3(0.95, 1.3, 5.4)
		look_at(stand + Vector3(0.95, 1.08, 0.0), Vector3.UP)
		return
	if closeup and is_instance_valid(subject):
		var at := subject.render_position()
		position = at + Vector3(2.6, 1.9, 4.6)
		look_at(at + Vector3(0.0, 0.95, 0.0), Vector3.UP)
		return
	var x := clampf(_focus.x, -pan_limit, pan_limit)
	var z := clampf(_focus.z, -11.0, 11.0)
	position = Vector3(x * 0.9, height, distance + z * 0.6)
	look_at(Vector3(x, 0.0, z * 0.75 - 0.5), Vector3.UP)

	if puck == null:
		return
	# Fit the puck and controlled skater inside the safe frame, including the
	# near boards. Expand immediately on a turnover and ease back into play.
	var aspect := get_viewport().get_visible_rect().size.aspect()
	var required := lerpf(35.0, 31.0, smoothstep(8.0, 15.0, absf(x))) + _rush_fov - _goal_zoom * 5.2
	required = clampf(required, 25.0, 42.0)
	var points := [puck.render_position()]
	if _shared():
		for skater in Skater.all:
			if skater.is_human:
				points.append(skater.render_position())
				points.append(skater.render_position() + Vector3.UP * 2.7)
		# Move backwards along the optical axis until all players and the puck
		# fit, even at opposite corners. Keep perspective natural on wide plays.
		fov = 36.0
		var extra := 0.0
		for point in points:
			var v := to_local(point)
			var span := maxf(absf(v.x) / aspect, absf(v.y))
			extra = maxf(extra, span / (0.82 * tan(deg_to_rad(fov * 0.5))) + v.z)
		_pullback = maxf(extra, lerpf(_pullback, extra, 1.0 - exp(-2.6 * get_process_delta_time())))
		position += basis.z * _pullback
		return
	_pullback = 0.0
	if is_instance_valid(subject):
		points.append(subject.render_position())
		points.append(subject.render_position() + Vector3.UP * 2.1)
	for point in points:
		var v := to_local(point)
		var span := maxf(absf(v.x) / aspect, absf(v.y)) + 1.2
		required = maxf(required, rad_to_deg(2.0 * atan2(span, -v.z)))
	_zoom = maxf(required, lerpf(_zoom, required, 1.0 - exp(-3.0 * get_process_delta_time())))
	fov = minf(_zoom, 100.0)

func _shared() -> bool:
	return is_instance_valid(subject) and subject.player != null and subject.player.device != LocalPlayer.SOLO
