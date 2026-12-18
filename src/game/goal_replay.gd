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
var _frames: Array = []
var _time := 0.0
var _start_time := 0.0
var _cursor := 0.0
var _camera: BroadcastCamera
var _target: Vector3
var _puck: Puck


func setup(camera: BroadcastCamera, puck: Puck) -> void:
	process_priority = 50
	_camera = camera
	_puck = puck
	_nodes.clear()
	for s in Skater.all:
		var visual := s.get_node("Visual") as SkaterVisual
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
		_cursor = minf(_time, _cursor + dt * _speed_at(_cursor))
		while _frames.size() > 2 and _frames[1].time < _cursor:
			_frames.pop_front()
		var a: Dictionary = _frames[0]
		var b: Dictionary = _frames[1]
		var weight := clampf((_cursor - a.time) / maxf(0.0001, b.time - a.time), 0.0, 1.0)
		for i in _nodes.size():
			_nodes[i].transform = a.pose[i].interpolate_with(b.pose[i], weight)
		var disc := _nodes.back() as Node3D
		_puck.sync_replay_shadow(disc.global_position)
		var prog := clampf((_cursor - _start_time) / maxf(0.01, _time - _start_time), 0.0, 1.0)
		var focus := disc.global_position + ((_target - disc.global_position) * 0.34).limit_length(2.6)
		var side := -signf(_target.x)
		if is_zero_approx(side):
			side = 1.0
		var orbit := lerpf(-0.22, 0.24, smoothstep(0.0, 1.0, prog)) * side
		var offset := Vector3(side * 5.2, 4.9 - prog * 0.55, 8.8 - prog * 0.7).rotated(Vector3.UP, orbit)
		offset.z = maxf(offset.z, 4.2)
		_camera.global_position = focus + offset
		_camera.look_at(focus + Vector3.UP * 0.35)
		_camera.fov = lerpf(41.0, 33.5, smoothstep(0.2, 0.95, prog))


func capture() -> void:
	var pose: Array[Transform3D] = []
	for n in _nodes:
		pose.append(n.transform)
	pose[-1].origin = _puck.global_position
	_frames.append({"time": _time, "pose": pose})
	while _frames[0].time < _time - HISTORY:
		_frames.pop_front()


func start(goal: Vector3) -> bool:
	if _frames.size() < 2:
		return false
	playing = true
	_target = goal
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
