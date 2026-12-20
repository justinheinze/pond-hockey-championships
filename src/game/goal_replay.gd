class_name GoalReplay
extends Node
## A short rolling buffer of rendered poses played back with a broadcast
## speed ramp (crisp approach -> dramatic slow-mo at release/impact -> tail)
## and a gentle orbital goal-line camera sweep. Physics stays stopped at the
## goal, so reviewing a shot never changes possession, stats or the score.

const HISTORY := 1.75
const SPEED_APPROACH := 0.92
const SPEED_IMPACT := 0.32
const SPEED_TAIL := 0.55
const HOLD_TAIL := 0.28

var recording := false
var playing := false
var _nodes: Array[Node3D] = []
var _skaters: Array[SkaterVisual] = []
var _frames: Array = []
var _time := 0.0
var _start_time := 0.0
var _cursor := 0.0
var _camera: BroadcastCamera
var _target: Vector3
var _puck: Puck
var _scorer_idx := -1
var _angle := 0


func angle_index() -> int:
	return _angle


func angle_label() -> String:
	return "•  ANGLE 1  •  ICE-LEVEL" if _angle == 0 else "•  ANGLE 2  •  GOAL-LINE CAM"


func setup(camera: BroadcastCamera, puck: Puck) -> void:
	process_priority = 50
	_camera = camera
	_puck = puck
	_nodes.clear()
	_skaters.clear()
	for s in Skater.all:
		var visual := s.get_node("Visual") as SkaterVisual
		_skaters.append(visual)
		_nodes.append_array(visual.pose_nodes())
	_nodes.append(puck.get_node("Disc") as Node3D)
	reset()


func reset() -> void:
	recording = false
	playing = false
	_frames.clear()
	_time = 0.0
	_start_time = 0.0


func _speed_at(cursor: float) -> float:
	var rem := maxf(0.0, _time - cursor)
	if rem > 0.72:
		return SPEED_APPROACH
	if rem > 0.08:
		var ramp := smoothstep(0.54, 0.72, rem)
		return lerpf(SPEED_IMPACT, SPEED_APPROACH, ramp)
	return lerpf(SPEED_TAIL, SPEED_IMPACT, clampf(rem / 0.08, 0.0, 1.0))


func current_speed() -> float:
	return _speed_at(_cursor) if playing else 1.0


func _process(dt: float) -> void:
	if recording:
		_time += dt
		if _frames.is_empty() or _time - _frames.back().time >= 0.016:
			capture()
	elif playing:
		var step_dt := dt * _speed_at(_cursor)
		_cursor = minf(_time, _cursor + step_dt)
		while _frames.size() > 2 and _frames[1].time < _cursor:
			_frames.pop_front()
		var a: Dictionary = _frames[0]
		var b: Dictionary = _frames[1]
		var weight := clampf((_cursor - a.time) / maxf(0.0001, b.time - a.time), 0.0, 1.0)
		for i in _nodes.size():
			_nodes[i].transform = a.pose[i].interpolate_with(b.pose[i], weight)
		for i in _skaters.size():
			var visual := _skaters[i]
			visual.pose_body()
			visual.step_replay_cloth(step_dt)
			var ea: Dictionary = a.expr[i]
			var eb: Dictionary = b.expr[i]
			visual.apply_expressions({
				"exhale": lerpf(ea.exhale, eb.exhale, weight),
				"cheer": lerpf(ea.cheer, eb.cheer, weight),
				"grimace": lerpf(ea.grimace, eb.grimace, weight),
				"strain": lerpf(ea.strain, eb.strain, weight),
				"smirk": lerpf(ea.smirk, eb.smirk, weight),
			})
		var disc := _nodes.back() as Node3D
		_puck.sync_replay_shadow(disc.global_position)
		var prog := clampf((_cursor - _start_time) / maxf(0.01, _time - _start_time), 0.0, 1.0)
		var side := -signf(_target.x)
		if is_zero_approx(side):
			side = 1.0
		if prog < 0.56:
			_angle = 0
			var cut1_t := clampf(prog / 0.56, 0.0, 1.0)
			var look_pt := disc.global_position
			if _scorer_idx >= 0 and _scorer_idx < _skaters.size() and is_instance_valid(_skaters[_scorer_idx]):
				look_pt = look_pt.lerp(_skaters[_scorer_idx].global_position + Vector3(0.0, 0.85, 0.0), 0.42)
			var orbit := lerpf(-0.36, 0.10, smoothstep(0.0, 1.0, cut1_t)) * side
			var offset := Vector3(side * 3.6, lerpf(1.95, 1.48, cut1_t), lerpf(6.5, 5.4, cut1_t)).rotated(Vector3.UP, orbit)
			offset.z = maxf(offset.z, 2.8)
			var cam_pos := look_pt + offset
			cam_pos.y = maxf(cam_pos.y, 1.15)
			_camera.global_position = cam_pos
			_camera.look_at(look_pt + Vector3(0.0, 0.25, 0.0), Vector3.UP)
			_camera.fov = lerpf(37.0, 30.5, smoothstep(0.0, 1.0, cut1_t))
		else:
			_angle = 1
			var cut2_t := clampf((prog - 0.56) / 0.44, 0.0, 1.0)
			var cam_pos := Vector3(
				_target.x + side * lerpf(5.2, 3.8, cut2_t),
				lerpf(1.65, 1.08, cut2_t),
				lerpf(5.5, 4.2, cut2_t)
			)
			var look_goal := _target.lerp(disc.global_position, 0.46) + Vector3(0.0, 0.30, 0.0)
			_camera.global_position = cam_pos
			_camera.look_at(look_goal, Vector3.UP)
			_camera.fov = lerpf(36.0, 28.5, smoothstep(0.0, 1.0, cut2_t))


func capture() -> void:
	var pose: Array[Transform3D] = []
	for n in _nodes:
		pose.append(n.transform)
	pose[-1].origin = _puck.global_position
	var expr: Array = []
	for visual in _skaters:
		expr.append(visual.expression_state())
	_frames.append({"time": _time, "pose": pose, "expr": expr})
	while _frames[0].time < _time - HISTORY:
		_frames.pop_front()


func start(goal: Vector3, scorer: Skater = null) -> bool:
	if _frames.size() < 2:
		return false
	playing = true
	_target = goal
	_angle = 0
	_scorer_idx = -1
	if scorer != null and is_instance_valid(scorer):
		var sv := scorer.get_node_or_null("Visual") as SkaterVisual
		if sv != null:
			_scorer_idx = _skaters.find(sv)
	_start_time = _frames[0].time
	_cursor = _start_time
	for s in Skater.all:
		(s.get_node("Visual") as SkaterVisual).set_replay(true)
	_camera.clear_goal_focus()
	_camera.set_process(false)
	_puck.set_replay(true)
	return true


func duration() -> float:
	var cur := _cursor
	var total := 0.0
	var step := 0.02
	while cur < _time:
		var span := minf(step, _time - cur)
		total += span / maxf(0.1, _speed_at(cur + span * 0.5))
		cur += span
	return total + HOLD_TAIL


func stop() -> void:
	if playing:
		for s in Skater.all:
			(s.get_node("Visual") as SkaterVisual).set_replay(false)
		_camera.set_process(true)
		_puck.set_replay(false)
		_camera.follow(_puck, _camera.subject)
	reset()
