class_name GoalReplay
extends Node
## A short rolling buffer of rendered poses. Physics remains stopped at the
## goal, so reviewing a shot cannot change possession, stats or the score.
const HISTORY := 1.7
const SPEED := 0.55
var recording := false
var playing := false
var _nodes: Array[Node3D] = []
var _frames: Array = []
var _time := 0.0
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


func _process(dt: float) -> void:
	if recording:
		_time += dt
		if _frames.is_empty() or _time - _frames.back().time >= 0.016:
			capture()
	elif playing:
		_cursor += dt * SPEED
		while _frames.size() > 2 and _frames[1].time < _cursor:
			_frames.pop_front()
		var a: Dictionary = _frames[0]
		var b: Dictionary = _frames[1]
		var weight := clampf((_cursor - a.time) / maxf(0.0001, b.time - a.time), 0.0, 1.0)
		for i in _nodes.size():
			_nodes[i].transform = a.pose[i].interpolate_with(b.pose[i], weight)
		var disc := _nodes.back() as Node3D
		_puck.sync_replay_shadow(disc.global_position)
		var focus := disc.global_position + ((_target - disc.global_position) * 0.28).limit_length(2.4)
		_camera.global_position = focus + Vector3(-signf(_target.x) * 5.0, 5.4, 9.0)
		_camera.look_at(focus + Vector3.UP * 0.35)
		_camera.fov = 40.0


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
	_cursor = _frames[0].time
	for s in Skater.all:
		(s.get_node("Visual") as SkaterVisual).set_replay(true)
	_camera.set_process(false)
	_puck.set_replay(true)
	return true


func duration() -> float:
	return (_time - _cursor) / SPEED + 0.28


func stop() -> void:
	if playing:
		for s in Skater.all:
			(s.get_node("Visual") as SkaterVisual).set_replay(false)
		_camera.set_process(true)
		_puck.set_replay(false)
		_camera.follow(_puck, _camera.subject)
	reset()
