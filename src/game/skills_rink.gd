class_name SkillsRink
extends Node3D
## Single-player stations on the lake. Use the live puck, banks, goals,
## and normal player controller throughout, including on return passes.
enum Drill { EDGES, HANDS, PASSING, TARGETS, DEFENSE }
const NAMES := ["EDGE COURSE", "STICKHANDLING", "GIVE & GO", "PICK A POCKET", "DEFEND THE RUSH"]
const TASKS := ["Skate through all six gates in order", "Carry through each gate during a deke",
	"Pass to the winger. Shoot on the return.", "Hit the lit opening on the right",
	"Win the puck or block the shot before it reaches your goal"]
const PATH := [Vector3(-12, 0, -2), Vector3(-7, 0, 2), Vector3(-2, 0, -2),
	Vector3(3, 0, 2), Vector3(8, 0, -2), Vector3(13, 0, 2)]
const GOLD := Color("ffbe31")
const TEAL := Color("12edbf")
const NAVY := Color("103856")
## A gate cleared in the Edge Course or Stickhandling, counting from 1. The
## last gate ends the rep and is not announced here.
signal gate_cleared(number: int)
## A rep ended. `record` is a lap that beat this session's best.
signal rep_finished(won: bool, record: bool)
var drill: Drill
var runner: Skater
var partner: Skater
var puck: Puck
var hud: Hud
var score := 0
var attempts := 0
var gate := 0
var elapsed := 0.0
var best := INF
var _retry := -1.0
var _return := -1.0
var _gates: Array[Node3D] = []
var _beacon: Node3D
var _sent := false
var _received := false
var _hit := false
var _last := ""
var _flight_time := 0.0
var _pass_wait := 0.0


func setup(station: Drill, skater: Skater, helper: Skater, disc: Puck, overlay: Hud) -> void:
	drill = station
	runner = skater
	partner = helper
	puck = disc
	hud = overlay
	if drill in [Drill.EDGES, Drill.HANDS]:
		for i in PATH.size():
			_gates.append(_make_gate(i))
	if drill == Drill.TARGETS:
		_beacon = Node3D.new()
		add_child(_beacon)
		var arrow := Label3D.new()
		arrow.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		arrow.text = "AIM HERE\n▼"
		arrow.font_size = 60
		arrow.outline_size = 16
		arrow.pixel_size = 0.007
		arrow.modulate = GOLD
		arrow.outline_modulate = NAVY
		arrow.position.y = 0.62
		_beacon.add_child(arrow)
		_marker(_beacon, Vector3.ZERO, 0.23, 0.04, 0.31, TEAL)
	reset_rep()


func reset_rep() -> void:
	_retry = -1
	_return = -1
	_sent = false
	_received = false
	_hit = false
	_flight_time = 0.0
	_pass_wait = 0.0
	elapsed = 0
	gate = 0
	puck.place(Vector3.ZERO)
	runner.teleport(Vector3(8, 0, 0), PI * 0.5)
	match drill:
		Drill.EDGES, Drill.HANDS:
			runner.teleport(Vector3(-16, 0, 0), PI * 0.5)
			_light_gate()
		Drill.PASSING:
			runner.teleport(Vector3(5, 0, 2.5), PI * 0.5)
			partner.teleport(Vector3(11.5, 0, -3.6), -PI * 0.5)
		Drill.TARGETS:
			_beacon.position = runner.team.target_goal.mouth_targets()[score % 2] + Vector3.UP * 0.56
		Drill.DEFENSE:
			runner.teleport(Vector3(-11, 0, 0), PI * 0.5)
			partner.teleport(Vector3(-1, 0, 2 if attempts % 2 == 0 else -2), -PI * 0.5)
	if drill == Drill.EDGES:
		puck.hold(Vector3.ZERO)
	else:
		var owner := partner if drill == Drill.DEFENSE else runner
		if owner == runner:
			owner.skills.notify(SkateSkills.ROLES[owner.skills.role], 0.7)
		puck.place(owner.get_blade_position())
		puck.attach(owner)
	_update_score()


func _update_score() -> void:
	var value := "%d / %d" % [score, attempts]
	if drill in [Drill.EDGES, Drill.HANDS]:
		value = "%d / 6     %.1fs" % [gate, elapsed]
		if best < INF:
			value += "     BEST %.1f" % best
	hud.set_station(NAMES[drill], value)


func _finish(won: bool, message: String, record := false) -> void:
	if _retry >= 0:
		return
	rep_finished.emit(won, record)
	attempts += 1
	if won:
		score += 1
	_retry = 1.45
	hud.show_toast(message)
	_update_score()
	puck.hold(puck.global_position)
	if partner != null:
		partner.intent_move = Vector2.ZERO
		partner.intent_brake = true


func goal(goal_box: Goal) -> void:
	if _retry >= 0:
		return
	if drill == Drill.TARGETS:
		var target := runner.team.target_goal
		var right_slot := goal_box == target and absf(puck.global_position.z - _beacon.position.z) < Goal.MOUTH_WIDTH * 0.5
		var won := right_slot and puck.last_shooter == runner
		_finish(won, "ON TARGET!" if won else "SHOOT AT THE LIT POCKET")
	elif drill == Drill.PASSING:
		_finish(_received and puck.last_shooter == runner, "GIVE & GO!" if _received else "TRY THE RETURN PASS")
	else:
		_finish(false, "RESET • TRY AGAIN")


func shot(by: Skater) -> void:
	if by == runner:
		_hit = true
		_flight_time = 0
		_last = runner.skills.shot


func gained(by: Skater) -> void:
	if drill == Drill.PASSING:
		if by == partner and puck.pass_target == partner:
			_pass_wait = 0
			_sent = true
			_return = 0.42
		elif by == runner and _sent and puck.pass_target == runner:
			_received = true


func advance(dt: float) -> void:
	if _retry >= 0:
		_retry -= dt
		if _retry <= 0:
			reset_rep()
		return
	elapsed += dt
	if _hit:
		_flight_time += dt
	if puck.state == Puck.State.BURIED:
		_finish(false, "IN THE SNOW")
		return
	match drill:
		Drill.EDGES, Drill.HANDS:
			if runner.global_position.distance_to(PATH[gate]) < 1.55:
				if drill == Drill.EDGES or (runner.puck != null and (absf(runner.deke) > 0.46 or runner.skills.move != SkateSkills.Move.NONE)):
					gate += 1
					_light_gate()
					if gate == PATH.size():
						var record := best < INF and elapsed < best
						best = minf(best, elapsed)
						_finish(true, "LAP COMPLETE   •   %.2f SEC" % elapsed, record)
					else:
						gate_cleared.emit(gate)
			_update_score()
		Drill.PASSING:
			if _sent or puck.state == Puck.State.FREE:
				_pass_wait += dt
			if _return >= 0:
				_return -= dt
				if _return <= 0 and partner.puck != null:
					partner.pass_to(runner)
			if _received and _hit and puck.last_shooter == runner and _flight_time > 0.7:
				_finish(true, _last + "   •   RETURN COMPLETE")
			elif (_pass_wait > 6) or (puck.carrier == partner and not _sent):
				_finish(false, "TRY AGAIN")
		Drill.TARGETS:
			_beacon.position.y = 0.62 + sin(elapsed * 5) * 0.09
			if _hit and (_flight_time > 1.7 or puck.velocity.length() < 3.0 or puck.velocity.x < 0 or puck.global_position.x > runner.team.target_goal.global_position.x + 0.6):
				_finish(false, "WIDE   •   SET YOUR EDGES")
		Drill.DEFENSE:
			if runner.puck != null or (puck.last_touch == runner and runner.skills.note == "BLOCK"):
				_finish(true, "STOP!" if runner.puck != null else "BLOCK!")
			elif elapsed > 5:
				_finish(false, "GET THE PUCK BACK")
			elif partner.puck != null:
				var aim := partner.team.target_goal.mouth_targets()[attempts % 2] - partner.global_position
				partner.intent_brake = false
				partner.intent_move = Vector2(aim.x, aim.z).normalized()
				if aim.length() < 12 and not partner.is_charging():
					partner.begin_charge()
				if partner.charge > 0.6:
					partner.release_shot()


func _light_gate() -> void:
	for i in _gates.size():
		var node := _gates[i]
		node.visible = i >= gate
		for piece in node.get_children():
			if piece is MeshInstance3D:
				piece.material_override.albedo_color = GOLD if i == gate else NAVY
			elif piece is Label3D:
				piece.modulate = GOLD if i == gate else Color.WHITE


func _make_gate(index: int) -> Node3D:
	var node := Node3D.new()
	add_child(node)
	node.position = PATH[index]
	for end in [-1, 1]:
		var at := Vector3(0, 0, end * 1.6)
		_marker(node, at + Vector3.UP * 0.04, 0.32, 0.32, 0.08, NAVY)
		_marker(node, at + Vector3.UP * 0.31, 0.07, 0.23, 0.48, NAVY)
	var label := Label3D.new()
	node.add_child(label)
	label.text = str(index + 1)
	label.font_size = 80
	label.outline_size = 14
	label.pixel_size = 0.008
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.position = Vector3(0, 1, -1.6)
	return node


func _marker(parent: Node3D, pos: Vector3, top: float, bottom: float, height: float, color: Color) -> void:
	var node := MeshInstance3D.new()
	var shape := CylinderMesh.new()
	shape.top_radius = top
	shape.bottom_radius = bottom
	shape.height = height
	node.mesh = shape
	var paint := StandardMaterial3D.new()
	paint.albedo_color = color
	node.material_override = paint
	node.position = pos
	parent.add_child(node)
