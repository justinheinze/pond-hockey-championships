class_name BroadcastCamera
extends Camera3D
## Sideline, home-end or behind the local team. Only the opening and replay orbit the play.
## It follows the puck, leaning toward the skater the player is driving.

@export var height := 12.3
## How far back from centre ice the camera sits, in metres.
@export var distance := 21.4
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
enum View { BROADCAST, ALWAYS_UP, END_ICE }
const VIEWS := ["BROADCAST", "ALWAYS UP", "END ICE"]
var view := View.BROADCAST
var portrait := false
var _portrait_mix := 0.0
var attract := false
var use_lens := true

## A shared screen follows the first local seat. Possession changes never
## flip the picture. Each online peer has their own subject.
func orientation() -> int:
	if view == View.BROADCAST:
		return 0
	if view == View.ALWAYS_UP and is_instance_valid(subject) and subject.team != null:
		return int(subject.team.attack_dir)
	return 1


static func ice_direction(input: Vector2, direction: int) -> Vector2:
	return Vector2(-input.y, input.x) * direction if direction != 0 else input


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
var _goal_duration := 1.95
var _goal_scorer: Skater
var _goal_zoom := 0.0
var _celly_mix := 0.0
var _rush_fov := 0.0


func _ready() -> void:
	fov = 33.0
	attributes = CameraAttributesPractical.new()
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


## Lean in toward the scoring mouth, then smoothly push onto the celebrating scorer.
func focus_goal(at: Vector3, seconds := 1.95, scorer: Skater = null) -> void:
	_goal_focus = Vector3(at.x, 0.0, at.z)
	_goal_left = maxf(seconds, 0.0)
	_goal_duration = maxf(seconds, 0.01)
	_goal_scorer = scorer


func clear_goal_focus() -> void:
	_goal_left = 0.0
	_goal_zoom = 0.0
	_celly_mix = 0.0
	_goal_scorer = null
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
	var celly_want := 0.0
	if _goal_left > 0.0 and not _shared() and is_instance_valid(_goal_scorer):
		var elapsed := _goal_duration - _goal_left
		celly_want = smoothstep(0.45, 1.05, elapsed)
	_celly_mix = lerpf(_celly_mix, celly_want, 1.0 - exp(-5.2 * dt))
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
	_portrait_mix = lerpf(_portrait_mix, float(portrait), 1.0 - exp(-9.0 * dt)) if is_instance_valid(showcase) else 0.0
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
	sync_lens()
	if _opening_left <= 0.0 or is_instance_valid(showcase) or closeup:
		return
	var t := 1.0 - _opening_left / _opening_length
	var from := Vector3(-11.0, 1.5, 9.8).lerp(Vector3(-3.0, 2.35, 10.4), t)
	var wide := Transform3D(Basis.IDENTITY, from).looking_at(Vector3(2.0, 1.2, -8.0), Vector3.UP)
	var rise := smoothstep(0.55, 1.0, t)
	transform = wide.interpolate_with(transform, rise)
	fov = lerpf(43.0, fov, rise)


## Update depth-of-field parameters immediately (including while paused in Settings).
func sync_lens() -> void:
	# Restrict far blur to the cinematic shots, keeping the entire playing
	# surface in focus once the puck drops.
	var lens := attributes as CameraAttributesPractical
	if lens == null:
		return
	lens.dof_blur_far_enabled = use_lens and (attract or closeup or is_instance_valid(showcase) or _opening_left > 0.0 or _celly_mix > 0.12)
	lens.dof_blur_far_distance = 16.0 if _opening_left > 0.0 else (10.5 if attract else (8.5 if _celly_mix > 0.12 else 7.0))
	lens.dof_blur_far_distance = lerpf(lens.dof_blur_far_distance, 3.0, _portrait_mix)
	lens.dof_blur_far_transition = lerpf(16.0, 7.0, _portrait_mix)
	lens.dof_blur_amount = 0.092 if _opening_left <= 0.0 else 0.075 * smoothstep(0.0, 0.6, _opening_left)
	if _celly_mix > 0.12 and _opening_left <= 0.0 and not is_instance_valid(showcase) and not attract and not closeup:
		lens.dof_blur_amount = 0.075 * _celly_mix
	# The blur is measured in drawn pixels. When the pond is drawn smaller than
	# the window (see render_scale.gd) it takes fewer of them to look the same.
	if is_inside_tree():
		lens.dof_blur_amount *= get_viewport().scaling_3d_scale


## True when the camera is close enough to a skater for skin subsurface scattering to read.
func is_closeup_view() -> bool:
	return closeup or is_instance_valid(showcase) or _celly_mix > 0.12


## The broadcast framing for this frame.
func _frame() -> void:
	if is_instance_valid(showcase):
		var stand := showcase.render_position()
		fov = 27.0
		var face := (showcase.get_node("Visual") as SkaterVisual).face_center()
		var target := (stand + Vector3(1.11, 1.01, 0)).lerp(face + Vector3(0.415, -0.095, 0), _portrait_mix)
		position = target + Vector3(0, lerpf(0.22, 0.11, _portrait_mix), lerpf(5.94, 1.96, _portrait_mix))
		look_at(target, Vector3.UP)
		return
	if attract:
		# Keep the play on the right of the title, clear of the menu.
		var target := _focus + Vector3.UP * 0.85
		position = target + Vector3(2.5, 1.1, 6.2)
		look_at(target - Vector3(2.05, 0.0, -0.82), Vector3.UP)
		fov = 32.0
		return
	if closeup and is_instance_valid(subject):
		var at := subject.render_position()
		position = at + Vector3(2.6, 1.9, 4.6)
		look_at(at + Vector3(0.0, 0.95, 0.0), Vector3.UP)
		return
	var x := clampf(_focus.x, -pan_limit, pan_limit)
	var z := clampf(_focus.z, -11.0, 11.0)
	var direction := orientation()
	if direction != 0:
		var lane := z * 0.43
		position = Vector3(x - direction * 17.5, 17.6, lane)
		look_at(Vector3(x + direction * 0.35, 0.0, lane), Vector3.UP)
	else:
		position = Vector3(x * 0.86, height, distance + z * 0.65)
		look_at(Vector3(x, 0.0, z * 0.8 - 0.5), Vector3.UP)

	if puck == null:
		return
	# Fit the puck and controlled skater inside the safe frame, including the
	# near boards. Expand immediately on a turnover and ease back into play.
	var aspect := get_viewport().get_visible_rect().size.aspect()
	var required := lerpf(35.0, 31.0, smoothstep(8.0, 15.0, absf(x))) + _rush_fov - _goal_zoom * 5.2
	if direction != 0:
		required = 36.0 + _rush_fov - _goal_zoom * 4.0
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
	if _celly_mix > 0.005 and is_instance_valid(_goal_scorer):
		var sp := _goal_scorer.render_position()
		var to_cam := position - sp
		to_cam.y = 0.0
		var side_dir := to_cam.normalized() if to_cam.length_squared() > 0.01 else Vector3(0.0, 0.0, 1.0)
		var cam_at := sp + side_dir * 5.2 + Vector3(0.0, 2.05, 0.0)
		cam_at.x = clampf(cam_at.x, -21.0, 21.0)
		cam_at.z = clampf(cam_at.z, -11.0, 15.0)
		var look_at_pt := sp + Vector3(0.0, 1.14, 0.0)
		if cam_at.distance_squared_to(look_at_pt) > 0.5:
			var celly_xf := Transform3D(Basis.IDENTITY, cam_at).looking_at(look_at_pt, Vector3.UP)
			transform = transform.interpolate_with(celly_xf, _celly_mix)
			fov = lerpf(fov, 29.0, _celly_mix)

func _shared() -> bool:
	return is_instance_valid(subject) and subject.player != null and subject.player.device != LocalPlayer.SOLO
