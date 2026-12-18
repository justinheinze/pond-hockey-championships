class_name SkaterVisual
extends Node3D
## Draws a skater using the Blender model (art/models/skater.glb) and animates
## it entirely in code: striding legs, body lean, dekes, passing, shot profiles,
## checks, pokes, multi-stage knockdowns, varied goal celebrations, snow spray
## and skate cuts in the ice.
##
## The model is a set of separate rigid parts, each with its origin on the
## joint it pivots at. Every frame this script works out where the joints are
## from what the parent Skater is doing and places the parts between them.
## It only reads the Skater's state, so the look can change without touching
## how the game plays.
##
## Local space matches the skater: +Z is forward, +X is the skater's left.

const MODEL := preload("res://art/models/skater.glb")
const RING_SHADER := preload("res://shaders/puck_halo.gdshader")
const AIM_SHADER := preload("res://shaders/aim_sight.gdshader")
const BREATH_SHADER := preload("res://shaders/breath_puff.gdshader")

static var _target_frame := -1
static var _pass_targets := {}
static var _incoming_target: Skater = null
static var _breath_mesh: QuadMesh

# Joint layout. Must match art/blender/build_skater.py.
const THIGH := 0.44
const SHIN := 0.44
const ANKLE := 0.15
const HIP_HALF_WIDTH := 0.15
const SHOULDER_UP := 0.50
const SHOULDER_HALF_WIDTH := 0.33
const NECK_UP := 0.60
const UPPER_ARM := 0.34
const FOREARM := 0.25
const WRIST_TO_GRIP := 0.09
const ARM_REACH := UPPER_ARM + FOREARM + WRIST_TO_GRIP - 0.012
const TOP_GRIP := 1.315
# Where the shaft seats inside the top palm and curled fingers.
const TOP_EXIT := TOP_GRIP - 0.012
const GLOVE_V := Vector3(-0.018, 0.014, 0.012)
const HEEL_HEIGHT := 0.04
const STICK_LIE := deg_to_rad(53.0)
const FORWARD := Vector3(0.0, 0.0, 1.0)

## Materials the game recolours, by their name in Blender. Each skater gets
## its own copy; apply_look() sets the colours.
const PAINTED := ["jersey", "yoke", "band", "hem", "armband", "cuff", "collar", "hood",
	"pants_stripe", "sock", "sock_stripe", "skin", "hair", "toque", "hat_trim",
	"glove", "glove_trim", "skate", "lace", "holder", "shaft", "shaft_accent", "blade", "tape", "grip"]

## Drawn a little larger than life so players read well from the broadcast camera.
@export var visual_scale := 1.12

## Extra turn on top of the skater's facing, for showing the model off.
var spin := 0.0

@onready var skater: Skater = get_parent() as Skater

var _marks: IceMarks
var _puck: Puck
var _lean: Node3D
var _upper: Node3D
var _head: Node3D
var _thighs: Array[Node3D] = []
var _shins: Array[Node3D] = []
var _skates: Array[Node3D] = []
var _upper_arms: Array[Node3D] = []
var _forearms: Array[Node3D] = []
var _gloves: Array[Node3D] = []
var _wrist_forward: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _shaft: Node3D
var _stick_mesh: Node3D
var _aim_line: MeshInstance3D
var _ring: MeshInstance3D
var _paint := {}         ## material name -> this skater's own StandardMaterial3D
var _gear := {}          ## optional part name -> MeshInstance3D
var _numeral := Label3D.new()
var _crest := Label3D.new()
var _badge := Label3D.new()
var _action := Label3D.new()
var _block_pose := 0.0
var _hip_turn := 0.0
var _spray: CPUParticles3D
var _breath_puffs: Array = []   # [{node, pos, vel, age, life, peak}]
var _breath_cd := 0.8
var _cheer := 0.0
var _cheer_time := 0.0
var _stride := 0.0
var _pose_id := -1
var _drive := 0.0        ## 0 gliding on two feet .. 1 striding
var _power := 0.0        ## 0 easy strides .. 1 full hustle
var _edge := 0.0         ## lean into a turn, + is toward the skater's left
var _stop := 0.0         ## 0..1 hockey stop
var _stop_side := 0.0    ## which way the skates turned for this stop
var _stop_turn := 0.0    ## how far the lower body is turned across the direction of travel
var _stop_aim := 0.0
var _cross_step := 0.0
var _back := 0.0         ## 0..1 skating backward
var _body_tilt := 0.0
var _handling := 0.0
var _load := 0.0
var _finish := 0.0
var _pass_load := 0.0
var _pass_follow := 0.0
var _catch := 0.0
var _protect := 0.0
var _poke := 0.0
var _bump := 0.0
var _bumped := 0.0
var _lift := 0.0
var _stick_lock := 0.0
var _one_hand := 0.0     ## 0 both hands on the stick .. 1 bottom hand off, arms pumping
var _one_ramp := 0.0
var _grip := Vector3.ZERO   ## top hand, relative to the hips
var _fore := 1.0
var _blade_pos := Vector3(-0.4, 0.0, 0.9)
var _last_mark: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]

# Per-frame knockdown breakdown (all zero whenever skater.down <= 0).
var _fall_sprawl := 0.0
var _fall_pushup := 0.0
var _fall_back := 0.0
var _fall_bounce := 0.0
var _fall_since := 0.0


func _ready() -> void:
	top_level = true
	scale = Vector3.ONE * visual_scale
	_marks = get_tree().get_first_node_in_group(&"ice_marks") as IceMarks
	_puck = get_tree().get_first_node_in_group(&"puck") as Puck
	_breath_cd = 0.35 + float(posmod(skater.number * 7 + int(absf(skater.global_position.x) * 3.0), 11)) * 0.18
	_build()
	global_position = skater.global_position
	for i in 2:
		_last_mark[i] = skater.global_position


func _process(dt: float) -> void:
	skater.ease_render(dt)
	global_position = skater.render_position()
	rotation = Vector3(0.0, skater.render_yaw() + spin, 0.0)

	var skill := skater.skills
	var stick_x := -skater.stick_side
	var move := skill.move
	var prog := skill.progress
	var arc := sin(PI * prog) if move != SkateSkills.Move.NONE else 0.0
	if _pose_id != skater.pose_reset:
		_pose_id = skater.pose_reset
		_hip_turn = 0
		_edge = 0
		_stop = 0
		_stop_side = 0
		_stop_turn = 0
		_stop_aim = 0
		_block_pose = 0
		_cross_step = 0
		_back = 0
		_drive = 0
		_power = 0
		_handling = 0
		_load = 0
		_finish = 0
		_pass_load = 0
		_pass_follow = 0
		_catch = 0
		_protect = 0
		_poke = 0
		_bump = 0
		_bumped = 0
		_lift = 0
		_stick_lock = 0
		_body_tilt = 0
		_one_hand = 0
		_one_ramp = 0
		_cheer = 0
		_cheer_time = 0
		_grip = Vector3(-stick_x * 0.23, 0.085, 0.40)
		_wrist_forward.fill(Vector3.ZERO)
		_fore = 1.0
		_blade_pos = skater.blade_local() / visual_scale
		for i in 2:
			_last_mark[i] = global_position

	_stride = skater.render_stride()

	# Knockdown phase decomposition (impact -> sprawl/slide -> knee push-up recovery).
	_fall_sprawl = 0.0
	_fall_pushup = 0.0
	_fall_back = 0.0
	_fall_bounce = 0.0
	_fall_since = 0.0
	if skater.down > 0.0:
		_fall_since = clampf(skater.down_length - skater.down, 0.0, skater.down_length)
		var fall_in := smoothstep(0.0, 0.20, _fall_since)
		var getup_len := minf(0.44, skater.down_length * 0.45)
		var stay_flat := smoothstep(0.0, getup_len, skater.down)
		_fall_sprawl = minf(fall_in, stay_flat)
		if skater.down < getup_len:
			var g := clampf((getup_len - skater.down) / maxf(getup_len, 0.01), 0.0, 1.0)
			_fall_pushup = sin(PI * g)
		_fall_back = -skater.fall.dot(Vector2(sin(skater.yaw), cos(skater.yaw)))
		if _fall_since > 0.14:
			var t_b := _fall_since - 0.14
			_fall_bounce = exp(-t_b * 14.0) * sin(t_b * 28.0) * smoothstep(0.14, 0.19, _fall_since) * stay_flat

	# Goal celebration timing & style (0: Leap, 1: Knee Fist Pump, 2: Stick Wave, 3: Airplane).
	_cheer = move_toward(_cheer, float(skater.celebrating), dt * 3.8)
	if skater.celebrating:
		_cheer_time += dt
	elif _cheer <= 0.01:
		_cheer_time = 0.0
	var celly := posmod(skater.celebrate_style, 4)
	var celly_t := maxf(0.0, _cheer_time - float(skater.number % 3) * 0.06)
	var celly_hop := absf(sin(celly_t * 5.4)) * _cheer if celly == 0 else 0.0
	global_position.y += celly_hop * 0.34

	# Everything below is in the skater's own space: +Z forward, +X left.
	var travel := skater.velocity.rotated(Vector3.UP, -rotation.y)
	var speed := travel.length()
	var travel_dir := travel / maxf(speed, 0.01) * smoothstep(0.2, 1.6, speed)
	var force := skater.accel.rotated(Vector3.UP, -rotation.y)
	var quick := 1.0 - exp(-13.0 * dt)
	var snappy := 1.0 - exp(-20.0 * dt)
	var easy := 1.0 - exp(-7.0 * dt)

	_block_pose = lerpf(_block_pose, float(skill.blocking), quick)
	_cross_step = lerpf(_cross_step, skill.crossover, easy)
	_back = lerpf(_back, skill.backstride, easy)
	_handling = lerpf(_handling, skater.deke, 1.0 - exp(-25.0 * dt))

	# Fake shot sells an early big wind-up then aborts cleanly back to the ice.
	var fake_shot_load := 0.0
	var fake_shot_abort := 0.0
	if move == SkateSkills.Move.FAKE_SHOT:
		fake_shot_load = smoothstep(0.0, 0.42, prog) * (1.0 - smoothstep(0.56, 0.84, prog))
		fake_shot_abort = smoothstep(0.54, 0.78, prog) * (1.0 - smoothstep(0.84, 1.0, prog))
	_load = lerpf(_load, maxf(skater.charge, fake_shot_load), quick)
	_finish = lerpf(_finish, skill.shot_follow, 1.0 - exp(-21.0 * dt))
	_pass_load = lerpf(_pass_load, skill.pass_load if skill.pass_held else 0.0, quick)
	_pass_follow = lerpf(_pass_follow, skill.pass_follow, snappy)
	_catch = lerpf(_catch, skill.catch_recoil, snappy)
	_protect = lerpf(_protect, float(skill.protect and skater.puck != null), quick)
	_poke = lerpf(_poke, smoothstep(0.0, 0.14, skater._poke_time) if skater.puck == null else 0.0, snappy)
	var bump_target := sin(PI * clampf(skill.bump / 0.25, 0.0, 1.0)) if skill.bump > 0.0 else 0.0
	_bump = lerpf(_bump, bump_target, snappy)
	_bumped = lerpf(_bumped, clampf(skill.bumped / 0.28, 0.0, 1.0), snappy)
	var lift_target := sin(PI * clampf(skill.lift / 0.28, 0.0, 1.0)) if skill.lift > 0.0 else 0.0
	_lift = lerpf(_lift, lift_target, snappy)
	_stick_lock = lerpf(_stick_lock, clampf(skill.stick_lock / 0.36, 0.0, 1.0), snappy)

	_power = lerpf(_power, float(skater.intent_hustle and not skill.tired), 1.0 - exp(-4.0 * dt))
	var open := atan2(travel.x, absf(travel.z) + 0.35) if skill.vision else 0.0
	_hip_turn = lerpf(_hip_turn, open * 0.65, easy)

	# Hockey stop: the skates turn across the direction of travel.
	var sliding := smoothstep(0.35, 0.8, absf(travel.x) / maxf(speed, 0.5))
	var stopping := skater.scrape * maxf(float(skater.intent_brake), sliding)
	_stop = lerpf(_stop, stopping, quick)
	var slide_angle := atan2(travel.x, travel.z)
	if _stop < 0.05 or speed < 0.4:
		_stop_side = 0.0
	elif _stop_side == 0.0:
		var left := absf(wrapf(slide_angle + PI * 0.5, -PI, PI))
		var right := absf(wrapf(slide_angle - PI * 0.5, -PI, PI))
		_stop_side = -stick_x if absf(left - right) < 0.35 else (1.0 if left < right else -1.0)
	var turn_target := 0.0
	if _stop_side != 0.0:
		turn_target = clampf(wrapf(slide_angle + _stop_side * PI * 0.5, -PI, PI), -1.5, 1.5)
	turn_target *= smoothstep(0.05, 0.55, _stop)
	_stop_aim = lerpf(_stop_aim, turn_target, 1.0 - exp(-(12.0 if absf(turn_target) > absf(_stop_aim) else 5.0) * dt))
	_stop_turn = lerpf(_stop_turn, _stop_aim, 1.0 - exp(-12.0 * dt))

	# Lean with the forces on the body.
	_edge = lerpf(_edge, clampf(force.x * 0.024, -0.44, 0.44), easy)
	_body_tilt = lerpf(_body_tilt, clampf(force.z * 0.013, -0.2, 0.17), easy)

	# Stride drive eases out smoothly when gliding, knocked down, or celebrating.
	var active_skate := (1.0 - 0.9 * _stop) * (1.0 - _cheer) * (1.0 - maxf(_fall_sprawl, _fall_pushup))
	var want_drive := smoothstep(0.04, 0.42, skater.thrust) * active_skate
	_drive = lerpf(_drive, want_drive, 1.0 - exp(-(8.0 if want_drive > _drive else 3.4) * dt))

	var cycle := _stride / TAU
	var weight := sin(TAU * cycle) * _drive * (1.0 - _back)   # + over the left skate

	# Distinct deke envelopes.
	var fake := arc if move == SkateSkills.Move.FAKE else 0.0
	var toe_drag := arc if move == SkateSkills.Move.TOE else 0.0
	var thru_legs := arc if move == SkateSkills.Move.LEGS else 0.0
	var spin_arc := arc if move == SkateSkills.Move.SPIN else 0.0
	var loose_arc := arc if move == SkateSkills.Move.LOOSE else 0.0
	var tuck_arc := arc if move == SkateSkills.Move.TUCK else 0.0
	var kick_arc := arc if move == SkateSkills.Move.KICK else 0.0

	# Shot profile metrics (only affect pose when _finish or _load > 0).
	var shot_prof := _shot_profile(skill.shot, skill.shot_side)
	var charging_bh := skater.is_charging() and skater.deke * skater.stick_side < -0.35
	var coil_sign := -stick_x if charging_bh else stick_x

	# Local direction of body contact for directional hitting & recoil.
	var local_hit := Vector3(skill.bump_dir.x, 0.0, skill.bump_dir.y).rotated(Vector3.UP, -rotation.y)
	if local_hit.length_squared() > 0.001:
		local_hit = local_hit.normalized()
	else:
		local_hit = FORWARD

	# --------------------------------------------------------- hips & pelvis --
	var hip_y := lerpf(0.885, 0.83 - 0.02 * _power, _drive)
	hip_y -= 0.018 * _drive * cos(2.0 * TAU * (cycle - 0.14))
	hip_y -= 0.15 * _stop + 0.055 * _load + 0.185 * _block_pose + 0.05 * _back
	hip_y -= 0.11 * absf(_edge) + 0.04 * _pass_load + 0.03 * _catch + 0.085 * _protect
	hip_y -= 0.06 * fake + 0.075 * toe_drag + 0.115 * thru_legs + 0.075 * spin_arc + 0.055 * loose_arc + 0.075 * tuck_arc + 0.055 * kick_arc + 0.055 * fake_shot_abort
	hip_y -= 0.065 * _poke + 0.095 * _bump + 0.04 * _bumped - 0.025 * _lift
	hip_y -= 0.22 * _fall_pushup
	if _cheer > 0.0:
		if celly == 1:
			hip_y -= 0.34 * _cheer
		elif celly == 3:
			hip_y -= 0.07 * _cheer
		elif celly == 2:
			hip_y -= 0.03 * _cheer

	var hips := Vector3(0.07 * weight + _edge * 0.36, hip_y, -0.06 - 0.07 * _drive)
	hips -= travel_dir * 0.17 * _stop
	# Weight shift on shots, passes, dekes, pokes, and physical hits.
	hips.x += -stick_x * float(shot_prof["side"]) * 0.085 * _finish
	hips.z += float(shot_prof["lunge"]) * _finish + 0.055 * _pass_follow + 0.14 * _poke - 0.035 * _catch
	hips.x += skill.side * (0.15 * fake - 0.11 * toe_drag - 0.15 * loose_arc - 0.14 * tuck_arc + 0.09 * kick_arc)
	hips.x += -signf(skater.deke) * 0.08 * _protect if absf(skater.deke) > 0.1 else stick_x * 0.06 * _protect
	hips += local_hit * (0.12 * _bump + 0.13 * _bumped)
	if _fall_sprawl > 0.0:
		hips = hips.lerp(Vector3(0.0, 0.86, 0.0), _fall_sprawl)
	_lean.position = hips

	var pelvis := _hip_turn + _stop_turn * 0.75
	pelvis += -stick_x * 0.24 * _protect + skill.side * (0.16 * thru_legs + 0.22 * spin_arc)
	pelvis *= (1.0 - _fall_sprawl)
	_lean.rotation.y = pelvis - 0.11 * weight

	# --------------------------------------------------------- torso & head --
	var pitch := lerpf(0.36, 0.56 + 0.08 * _power, _drive) + 0.11 * _load + _body_tilt
	pitch += 0.05 * minf(speed / 9.0, 1.0) + 0.06 * _stop - 0.14 * _back
	pitch += 0.05 * _pass_load + 0.06 * _catch + 0.12 * _protect + 0.24 * _poke + 0.20 * _bump
	pitch += -0.10 * _lift - 0.08 * _stick_lock + 0.07 * _pass_follow * (1.0 if skill.pass_kind != Skater.Pass.SAUCER else -0.4)
	pitch += 0.18 * toe_drag + 0.30 * thru_legs + 0.12 * spin_arc + 0.18 * tuck_arc + 0.12 * loose_arc + 0.10 * fake_shot_abort
	# Directional body-bump recoil: hit from front snaps chest back, hit from behind pitches forward.
	pitch += local_hit.z * 0.44 * _bumped

	# Chest twist counters the hips and rotates cleanly with shots, passes, dekes and contact.
	var twist: float = stick_x * (-0.17 * (1.0 - _finish) + 0.62 * _load * (1.0 if not charging_bh else -0.65) - float(shot_prof["twist"]) * _finish) * (1.0 - 0.6 * _one_hand)
	twist += -0.42 * _handling * (1.0 - _finish) + weight * (0.13 + 0.14 * _one_hand)
	twist += stick_x * (0.24 * _pass_load - 0.30 * _pass_follow - 0.32 * _poke + 0.24 * _stick_lock)
	twist += skill.side * (0.40 * fake - 0.38 * toe_drag + 0.48 * thru_legs + 0.42 * spin_arc - 0.44 * tuck_arc - 0.22 * kick_arc)
	twist += -stick_x * 0.42 * _protect
	var hit_side := -signf(local_hit.x) if absf(local_hit.x) > 0.2 else stick_x
	twist += hit_side * 0.32 * _bump + local_hit.x * 0.26 * _bumped

	var roll := -_edge * 0.50 - stick_x * 0.09 * (1.0 - _one_hand) - weight * 0.04
	roll += skill.side * (0.28 * fake - 0.16 * toe_drag + 0.22 * loose_arc - 0.20 * tuck_arc + 0.18 * kick_arc)
	roll += hit_side * 0.40 * _bump - local_hit.x * 0.42 * _bumped

	# Goal celebration upper body accents.
	var head_pitch_add := 0.0
	var head_yaw_add := skill.side * 0.34 * fake
	if _cheer > 0.0:
		match celly:
			0:
				pitch = lerpf(pitch, -0.14 - 0.12 * celly_hop, _cheer)
				head_pitch_add = -0.22 * _cheer
			1:
				pitch = lerpf(pitch, 0.14, _cheer)
				twist = lerpf(twist, -stick_x * 0.28, _cheer)
				roll = lerpf(roll, stick_x * 0.16, _cheer)
				head_pitch_add = -0.26 * _cheer
			2:
				pitch = lerpf(pitch, -0.06, _cheer)
				roll = lerpf(roll, sin(celly_t * 4.3) * 0.18, _cheer)
				twist = lerpf(twist, sin(celly_t * 4.3) * 0.24, _cheer)
				head_pitch_add = -0.28 * _cheer
			3:
				pitch = lerpf(pitch, 0.24, _cheer)
				roll = lerpf(roll, sin(celly_t * 5.2) * 0.26, _cheer)
				twist = lerpf(twist, sin(celly_t * 5.2) * 0.16, _cheer)
				head_pitch_add = -0.16 * _cheer

	# Fall & get-up upper body posture.
	if _fall_sprawl > 0.0 or _fall_pushup > 0.0:
		var flat_pitch := lerpf(0.20, -0.14, smoothstep(-0.3, 0.3, _fall_back))
		pitch = lerpf(pitch, flat_pitch, _fall_sprawl) + 0.30 * _fall_pushup
		twist = lerpf(twist, stick_x * 0.20, _fall_sprawl)
		roll = lerpf(roll, -stick_x * 0.14, _fall_sprawl)
		head_pitch_add += lerpf(-0.18, 0.24, smoothstep(-0.3, 0.3, _fall_back)) * _fall_sprawl
		head_yaw_add += stick_x * 0.36 * _fall_sprawl

	_upper.rotation = Vector3(pitch, twist - _hip_turn * 0.7 - _stop_turn * 0.4, roll)
	_head.rotation = Vector3(-pitch * 0.84 + head_pitch_add - local_hit.z * 0.18 * _bumped,
		-twist * 0.7 - _stop_turn * 0.3 + head_yaw_add, _edge * 0.35)

	var heading := (_hip_turn + _stop_turn) * (1.0 - _fall_sprawl)
	for i in 2:
		_pose_leg(i, cycle, heading, travel_dir, arc, stick_x, shot_prof, celly, celly_hop)
	_update_stick_and_arms(dt, stick_x, weight, speed, _stop_turn * 0.35 + _hip_turn * 0.3, shot_prof, celly, celly_t)
	_apply_down()
	_update_spray(speed)
	_update_breath(dt, skill)
	_update_aim_line()
	_update_ring(skill)


func _refresh_pass_targets() -> void:
	var frame := Engine.get_process_frames()
	if _target_frame == frame:
		return
	_target_frame = frame
	_pass_targets.clear()
	_incoming_target = null
	if _puck == null or not is_instance_valid(_puck):
		_puck = get_tree().get_first_node_in_group(&"puck") as Puck
	for s in Skater.all:
		if not is_instance_valid(s) or not s.is_human or s.frozen or s.puck == null or s.is_charging():
			continue
		var mate := s.pick_pass_target()
		if is_instance_valid(mate):
			var col: Color = LocalPlayer.COLORS[s.player.slot] if (s.player.device != LocalPlayer.SOLO or s.player.online) else Color("56ffde")
			_pass_targets[mate] = col
	if is_instance_valid(_puck) and _puck.state == Puck.State.FREE and is_instance_valid(_puck.pass_target):
		var target := _puck.pass_target
		if target.is_human or (is_instance_valid(_puck.last_touch) and _puck.last_touch.is_human):
			_incoming_target = target


func _update_ring(skill: SkateSkills) -> void:
	_refresh_pass_targets()
	var t := Time.get_ticks_msec() * 0.001
	var ring_mat := _ring.material_override as ShaderMaterial
	_badge.visible = skater.is_human and (skater.player.device != LocalPlayer.SOLO or skater.player.online)
	if skater.is_human:
		_ring.visible = true
		var color := Color("56ffde") if skater.puck != null else Color(0.95, 0.98, 1.0, 0.88)
		if _badge.visible:
			color = LocalPlayer.COLORS[skater.player.slot]
			_badge.text = skater.player.badge() + (" •" if skater.puck != null else "")
			_badge.modulate = color
		var ring_mode := 0
		var meter := skill.energy
		var pulse := 0.0
		if skater.is_charging() and skater.puck != null:
			ring_mode = 2
			meter = skater.charge
			if skater.charge >= 0.75:
				pulse = 0.5 + 0.5 * sin(t * 18.0)
		elif skill.pass_held:
			ring_mode = 1
			meter = skill.pass_load
			if skill.pass_load >= 0.85:
				pulse = 0.5 + 0.5 * sin(t * 14.0)
		elif skater == _incoming_target:
			pulse = 0.55 + 0.45 * sin(t * 18.0)
		var aim_show := 0.0
		var aim_angle := 0.0
		if not skater.frozen and skater.down <= 0.0:
			var world_aim := skater.aim_direction() if (skater.puck != null or skater.is_charging()) else skater.facing()
			var local_aim := world_aim.rotated(Vector3.UP, -rotation.y)
			aim_angle = atan2(local_aim.x, local_aim.z)
			if skater.is_charging() or skill.pass_held:
				aim_show = 1.0
			elif skater.puck != null:
				aim_show = 0.84
			else:
				aim_show = 0.42
		ring_mat.set_shader_parameter(&"ring_color", color)
		ring_mat.set_shader_parameter(&"mode", ring_mode)
		ring_mat.set_shader_parameter(&"meter", meter)
		ring_mat.set_shader_parameter(&"loading", skill.pass_held and ring_mode == 1)
		ring_mat.set_shader_parameter(&"tired", skill.tired)
		ring_mat.set_shader_parameter(&"pulse", pulse)
		ring_mat.set_shader_parameter(&"aim_show", aim_show)
		ring_mat.set_shader_parameter(&"aim_angle", aim_angle)
		ring_mat.set_shader_parameter(&"phase", t)
	elif not skater.frozen and (skater == _incoming_target or _pass_targets.has(skater)):
		_ring.visible = true
		var is_incoming := skater == _incoming_target
		var lock_col: Color = _pass_targets.get(skater, Color("56ffde"))
		lock_col.a = 0.88 if is_incoming else 0.64
		ring_mat.set_shader_parameter(&"ring_color", lock_col)
		ring_mat.set_shader_parameter(&"mode", 3)
		ring_mat.set_shader_parameter(&"meter", -1.0)
		ring_mat.set_shader_parameter(&"loading", false)
		ring_mat.set_shader_parameter(&"tired", false)
		ring_mat.set_shader_parameter(&"pulse", (0.55 + 0.45 * sin(t * 18.0)) if is_incoming else 0.0)
		ring_mat.set_shader_parameter(&"aim_show", 0.0)
		ring_mat.set_shader_parameter(&"phase", t)
	else:
		_ring.visible = false
	_action.visible = skater.is_human and (skill.note_time > 0 or skill.pass_held or skater.frozen)
	if _action.visible:
		_action.position.y = 2.62 if _badge.visible else 2.18
		_action.text = skill.note if skill.note_time > 0 else SkateSkills.ROLES[skill.role]
		if skill.pass_held:
			_action.text = "PASS   %d%%" % roundi(skill.pass_load * 100)


func _shot_profile(kind: String, shot_side: float) -> Dictionary:
	match kind:
		"SLAP", "ONE-TIMER", "CANNON":
			return {"y": 0.56, "x": 0.56, "z": 0.24, "twist": 0.66 * shot_side, "lunge": 0.10, "back_lift": 0.08, "side": shot_side}
		"SNAP":
			return {"y": 0.34, "x": 0.38, "z": 0.22, "twist": 0.46 * shot_side, "lunge": 0.05, "back_lift": 0.0, "side": shot_side}
		"BACKHAND":
			return {"y": 0.48, "x": 0.50, "z": 0.20, "twist": 0.42 * shot_side, "lunge": 0.06, "back_lift": 0.0, "side": shot_side}
		"FLIP":
			return {"y": 0.52, "x": 0.26, "z": 0.24, "twist": 0.32 * shot_side, "lunge": 0.04, "back_lift": 0.0, "side": shot_side}
		_:
			return {"y": 0.44, "x": 0.46, "z": 0.24, "twist": 0.54 * shot_side, "lunge": 0.07, "back_lift": 0.02, "side": shot_side}


## One leg of the stride. Through its own cycle a leg glides under the body
## carrying the weight (0 to 0.5), pushes out and back to full extension
## (0.5 to 0.78), then lifts and swings back in under the hip (0.78 to 1).
func _pose_leg(i: int, cycle: float, heading: float, travel_dir: Vector3, arc: float,
		stick_x: float, shot_prof: Dictionary, celly: int, celly_hop: float) -> void:
	var side := 1.0 if i == 0 else -1.0
	var skill := skater.skills
	var c := fposmod(cycle + 0.5 * i, 1.0)
	var glide := smoothstep(0.0, 0.5, c)
	var home := smoothstep(0.78, 1.0, c)
	var extend := smoothstep(0.5, 0.78, c) * (1.0 - home)
	var swing := sin(PI * clampf((c - 0.78) / 0.22, 0.0, 1.0))
	var outside := maxf(0.0, side * _cross_step)
	var inside := maxf(0.0, -side * _cross_step)
	var reach := 0.88 + 0.12 * _power

	var set_down := Vector2(0.11 - 0.30 * outside, 0.12 + 0.10 * outside)
	var loaded := Vector2(0.17 - 0.20 * outside, -0.03)
	var extended := Vector2((0.51 - 0.64 * inside) * reach, (-0.41 + 0.07 * inside) * reach)
	var spot := set_down.lerp(loaded, glide).lerp(set_down, home) + (extended - loaded) * extend
	var lift := swing * swing * (0.10 + 0.07 * outside)

	# Skating backward: both skates stay down and carve C-shaped cuts.
	var cut := 0.5 - 0.5 * cos(TAU * c)
	spot = spot.lerp(Vector2(0.16 + 0.27 * cut, 0.11 * sin(TAU * c)), _back)
	lift *= 1.0 - _back
	extend *= 1.0 - _back

	# Two-foot glide stance widened for blocks, stops, through-the-legs, protect, hits, and salutes.
	var stance_w := 0.20 + 0.20 * _block_pose + 0.09 * _stop + 0.10 * _protect + 0.09 * _bump
	if skill.move == SkateSkills.Move.LEGS:
		stance_w += 0.16 * arc
	elif skill.move == SkateSkills.Move.SPIN:
		stance_w -= 0.05 * arc
	if _cheer > 0.0 and celly == 2:
		stance_w += 0.10 * _cheer
	var stance := Vector2(stance_w, side * _edge * 0.36 * (1.0 - _stop))
	spot = stance.lerp(spot, _drive)
	lift *= _drive
	extend *= _drive

	var extra_pitch := 0.0
	var extra_yaw := 0.0
	var extra_roll := 0.0

	# Deke & shot footwork accents.
	if skill.move == SkateSkills.Move.KICK and side == -skill.side:
		spot.y += 0.30 * arc
		lift += 0.065 * arc
		extra_yaw += skill.side * 0.52 * arc
	elif skill.move == SkateSkills.Move.TUCK and side == skill.side:
		spot.y -= 0.18 * arc
		lift += 0.065 * arc
	# Heavy slapshot / one-timer lifts the trailing back skate slightly on follow-through.
	var is_back_skate := (side * stick_x * float(shot_prof["side"])) > 0.0
	if is_back_skate and float(shot_prof["back_lift"]) > 0.0 and _finish > 0.05:
		spot.y -= 0.16 * _finish
		lift += float(shot_prof["back_lift"]) * _finish
		extra_pitch += 0.35 * _finish
	# Poke check plants front skate forward and trails the back skate.
	if _poke > 0.01:
		var lead := -stick_x
		if side == lead:
			spot.y += 0.16 * _poke
		else:
			spot.y -= 0.18 * _poke
			lift += 0.03 * _poke

	# Goal celebrations footwork.
	if _cheer > 0.0:
		if celly == 0:
			lift += celly_hop * 0.12
			extra_pitch += celly_hop * 0.35
		elif celly == 1:
			# One-knee fist pump: front skate planted forward, back leg drops onto knee.
			var knee_side := stick_x
			if side == knee_side:
				spot = spot.lerp(Vector2(0.20, -0.34), _cheer)
				lift = lerpf(lift, 0.13, _cheer)
				extra_pitch += 0.95 * _cheer
			else:
				spot = spot.lerp(Vector2(0.18, 0.34), _cheer)
				lift *= (1.0 - _cheer)

	# Multi-stage fall & knee push-up recovery footwork.
	if _fall_sprawl > 0.0 or _fall_pushup > 0.0:
		var sprawl_spot := Vector2(0.26 + 0.07 * side, 0.22 * side + 0.10 * _fall_back)
		spot = spot.lerp(sprawl_spot, _fall_sprawl)
		lift = lerpf(lift, 0.09 + 0.05 * maxf(0.0, _fall_bounce) + (0.04 if side > 0.0 else 0.0), _fall_sprawl)
		extra_roll += side * 0.45 * _fall_sprawl
		extra_pitch += (0.55 if _fall_back < 0.0 else -0.35) * _fall_sprawl
		if _fall_pushup > 0.0:
			if i == 0:
				spot = spot.lerp(Vector2(0.18, 0.26), _fall_pushup)
				lift = lerpf(lift, 0.0, _fall_pushup)
			else:
				spot = spot.lerp(Vector2(0.24, -0.30), _fall_pushup)
				lift = lerpf(lift, 0.11, _fall_pushup)
				extra_pitch += 0.85 * _fall_pushup

	var toe_out := side * (0.07 + 0.50 * extend) - _cross_step * 0.20 * _drive + extra_yaw
	var yaw := heading + toe_out
	var foot := Vector3(side * spot.x, 0.0, spot.y).rotated(Vector3.UP, heading)
	foot += travel_dir * 0.17 * _stop
	foot.y = lift
	var hip := _lean.transform * Vector3(side * HIP_HALF_WIDTH, 0, 0)
	var horizontal := (foot - hip).slide(Vector3.UP)
	var dy := hip.y - ANKLE - lift
	var max_reach := sqrt(maxf(0.0, pow(THIGH + SHIN - 0.004, 2) - dy * dy))
	foot += horizontal.limit_length(max_reach) - horizontal

	var skate := _skates[i]
	skate.position = foot
	var across := travel_dir.rotated(Vector3.UP, -yaw).x
	var roll := side * 0.30 * extend - _edge * 0.55 + across * 0.36 * _stop + extra_roll
	skate.rotation = Vector3(0.55 * swing * _drive * (1.0 - _back) + extra_pitch, yaw, roll)
	var ankle := skate.transform * (Vector3.UP * ANKLE)
	var knee_yaw := heading + toe_out * 0.7 + side * (0.10 + _block_pose * 0.65) + _edge * 0.5
	var knee := _solve_joint(hip, ankle, THIGH, SHIN, FORWARD.rotated(Vector3.UP, knee_yaw))
	_place(_thighs[i], hip, knee, THIGH)
	_place(_shins[i], knee, ankle, SHIN)
	_leave_mark(i, lift < 0.012 and skater.down <= 0.0)


func _update_stick_and_arms(dt: float, stick_x: float, weight: float, speed: float, chest_yaw: float,
		shot_prof: Dictionary, celly: int, celly_t: float) -> void:
	var skill := skater.skills
	var carrying := skater.puck != null
	var target := skater.blade_local() / visual_scale
	if carrying:
		target = to_local(skater.puck.render_position())
	if skill.move == SkateSkills.Move.KICK:
		target = target.lerp(Vector3(skill.side * 0.63, 0, 0.65), sin(PI * skill.progress))

	# Distinct shot wind-up, follow-through, pass sweep, saucer scoop, catch give, poke & stick lift.
	var charging_bh := skater.is_charging() and skater.deke * skater.stick_side < -0.35
	var slap := 0.0 if charging_bh else smoothstep(0.60, 1.0, _load)
	var is_saucer := skill.pass_kind == Skater.Pass.SAUCER
	var pass_y := (0.28 if is_saucer else 0.08) * _pass_follow
	var shot_y := _finish * float(shot_prof["y"]) + slap * 0.50
	var lift_y := maxf(_lift * 0.85, _stick_lock * 1.15)
	target.y = maxf(lift_y, maxf(shot_y, pass_y))
	target.x += stick_x * (0.16 * slap - _finish * float(shot_prof["x"]) * float(shot_prof["side"]))
	target.x += stick_x * (0.09 * _pass_load - 0.22 * _pass_follow - 0.26 * _stick_lock)
	target.z += -0.30 * slap + float(shot_prof["z"]) * _finish - 0.16 * _pass_load + 0.30 * _pass_follow
	target.z += -0.14 * _catch + 0.22 * _poke + 0.14 * _lift
	# Stay tight to a carried puck, without ever snapping onto it.
	_blade_pos = _blade_pos.lerp(target, 1.0 - exp(-(48.0 if carrying else 21.0) * dt))

	var hips := _lean.position
	var body := _lean.transform * _upper.transform
	var top_shoulder := body * Vector3(-stick_x * SHOULDER_HALF_WIDTH, SHOULDER_UP, 0)
	var low_shoulder := body * Vector3(stick_x * SHOULDER_HALF_WIDTH, SHOULDER_UP, 0)

	# Lead with the knob in front of the jersey. Carry it across the body
	# on the backhand and make room for the knees as the skater crouches.
	var backhand := smoothstep(-0.10, 0.60, -stick_x * _blade_pos.x)
	var close := 1.0 - smoothstep(0.5, 0.95, Vector2(_blade_pos.x, _blade_pos.z).length())
	var thru_legs := sin(PI * skill.progress) if skill.move == SkateSkills.Move.LEGS else 0.0
	var grip := Vector3(
		-stick_x * (0.23 - 0.22 * backhand + 0.12 * _load + 0.08 * _poke) + 0.025 * weight,
		0.085 + 0.07 * backhand + 0.14 * _load + 0.16 * _finish - 0.08 * _block_pose + 0.12 * close
			- 0.10 * thru_legs + 0.14 * _lift + 0.10 * _stick_lock + 0.05 * _pass_follow,
		0.40 + 0.12 * backhand + 0.08 * _drive + 0.085 * _finish - 0.05 * _catch + 0.16 * _poke - 0.08 * thru_legs)
	_grip = _grip.lerp(grip, 1.0 - exp(-16.0 * dt))
	var top := hips + _grip.rotated(Vector3.UP, chest_yaw)

	var reach_out := (_blade_pos - top).slide(Vector3.UP)
	var natural := reach_out.normalized() if reach_out.length() > 0.05 else FORWARD
	_fore = lerpf(_fore, clampf(stick_x * (_blade_pos.x - top.x) / 0.3, -1.0, 1.0), 1.0 - exp(-18.0 * dt))
	var toe := (natural + Vector3(stick_x * _fore * 0.14, 0, 0)).normalized()
	toe = toe.lerp(FORWARD, 0.6 * _finish).normalized()
	var face := Vector3.UP.cross(toe) * (-stick_x * _fore)
	var heel := _blade_pos - toe * 0.13 - face * (0.09 if carrying else 0.0)
	heel.y += HEEL_HEIGHT

	# Skating hard without the puck the bottom hand comes off.
	var near_puck := true
	var loose := skater._free_puck
	if loose != null:
		near_puck = loose.pass_target == skater or \
			loose.global_position.distance_to(skater.global_position) < 5.0
	var pumping := not carrying and not near_puck and not skater.is_charging() and not skater.frozen \
		and skater._poke_time <= 0.0 and not skill.blocking and not skill.vision \
		and skill.defend.length() < 0.3 and skill.lift <= 0.0 and skill.stick_lock <= 0.0 \
		and _drive > 0.5 and speed > 3.0 and _cheer < 0.01 and skater.down <= 0.0
	_one_ramp = move_toward(_one_ramp, float(pumping), dt * (2.6 if pumping else 4.5))
	_one_hand = smoothstep(0.0, 1.0, _one_ramp)
	var top_swing := stick_x * weight
	var top_free := hips + Vector3(-stick_x * 0.48, 0.03 + 0.05 * top_swing, 0.44 + 0.18 * top_swing).rotated(Vector3.UP, chest_yaw)
	var hover := Vector3(stick_x * 0.12, 0.20 - 0.10 * top_swing, 1.15)
	var heel_free := top_free + (hover - top_free).normalized() * TOP_GRIP
	var free_hand := hips + Vector3(stick_x * 0.34, 0.07 + 0.10 * maxf(-top_swing, 0.0), 0.10 - 0.30 * top_swing).rotated(Vector3.UP, chest_yaw)
	heel = heel.lerp(heel_free, _one_hand)
	top = top.lerp(top_free, _one_hand)

	var release := _one_hand

	# One-hand tuck deke: bottom hand releases behind for counterbalance.
	if skill.move == SkateSkills.Move.TUCK:
		var tuck_r := sin(skill.progress * PI)
		release = maxf(release, tuck_r)
		free_hand = free_hand.lerp(low_shoulder + Vector3(stick_x * 0.29, -0.37, -0.17), tuck_r)

	# One-handed defensive poke check lunge.
	if _poke > 0.01:
		release = maxf(release, _poke * 0.94)
		free_hand = free_hand.lerp(low_shoulder + Vector3(stick_x * 0.24, -0.34, -0.26), _poke)

	# Multi-stage knockdown: sprawl arms wide on impact, then plant free hand to push up off the ice.
	if _fall_sprawl > 0.0 or _fall_pushup > 0.0:
		var fall_rel := clampf(_fall_sprawl + _fall_pushup * 0.78, 0.0, 1.0)
		release = maxf(release, fall_rel)
		var sprawl_top := top_shoulder + Vector3(-stick_x * 0.36, -0.14, 0.24)
		var sprawl_heel := sprawl_top + Vector3(-stick_x * 0.85, -0.30, 0.42).normalized() * TOP_GRIP
		top = top.lerp(sprawl_top, _fall_sprawl)
		heel = heel.lerp(sprawl_heel, _fall_sprawl)
		var sprawl_free := low_shoulder + Vector3(stick_x * 0.42, -0.18 + 0.12 * maxf(0.0, _fall_back), -0.10)
		var push_free := low_shoulder + Vector3(stick_x * 0.12, -0.52, 0.26)
		var fall_free := sprawl_free.lerp(push_free, clampf(_fall_pushup * 1.15, 0.0, 1.0))
		free_hand = free_hand.lerp(fall_free, fall_rel)

	# Goal celebrations: keep stick cleanly above head/toque on styles 0 and 2.
	if _cheer > 0.0:
		match celly:
			0:
				# Classic stick-high leap with rhythmic pump clear above the toque.
				var pump := sin(celly_t * 10.8) * 0.09
				heel = heel.lerp(Vector3(stick_x * 0.82, 2.52 + pump, 0.36), _cheer)
				top = top.lerp(Vector3(-stick_x * 0.48, 2.04 + pump, 0.42), _cheer)
			1:
				# One-knee fist pump: stick held low/out by top hand, free fist pumps high!
				release = maxf(release, _cheer)
				var fist_y := 0.28 + 0.24 * sin(celly_t * 11.0)
				free_hand = free_hand.lerp(low_shoulder + Vector3(stick_x * 0.22, fist_y, 0.24), _cheer)
				var c_top := hips + Vector3(-stick_x * 0.46, 0.18, 0.34)
				var c_heel := c_top + Vector3(-stick_x * 0.88, -0.32, 0.36).normalized() * TOP_GRIP
				top = top.lerp(c_top, _cheer)
				heel = heel.lerp(c_heel, _cheer)
			2:
				# Two-handed stick wave salute high above the face toward the crowd.
				var wave := sin(celly_t * 8.6) * 0.14
				heel = heel.lerp(Vector3(stick_x * 0.78, 2.48 + wave, 0.42), _cheer)
				top = top.lerp(Vector3(-stick_x * 0.46, 2.02 - wave * 0.25, 0.44), _cheer)
			3:
				# Airplane / wing spread glide.
				release = maxf(release, _cheer)
				var wing := sin(celly_t * 5.2) * 0.16
				free_hand = free_hand.lerp(low_shoulder + Vector3(stick_x * 0.56, 0.08 + wing, -0.04), _cheer)
				var w_top := top_shoulder + Vector3(-stick_x * 0.46, 0.08 - wing, 0.06)
				var w_heel := w_top + Vector3(-stick_x * 0.95, 0.18 - wing * 0.4, -0.25).normalized() * TOP_GRIP
				top = top.lerp(w_top, _cheer)
				heel = heel.lerp(w_heel, _cheer)

	var spacing := 0.375 + 0.13 * _load - 0.11 * backhand - 0.04 * _finish + 0.04 * _pass_load
	var horizontal := ((top - heel) / TOP_GRIP).slide(Vector3.UP).limit_length(cos(STICK_LIE))
	var planted := horizontal + Vector3.UP * sqrt(1.0 - horizontal.length_squared())
	var lift := maxf(maxf(_one_hand, maxf(_fall_sprawl, _cheer)), smoothstep(0.0, 0.30, heel.y - HEEL_HEIGHT))
	var along := planted.slerp((top - heel).normalized(), lift)
	var both := along
	var top_reach := UPPER_ARM + FOREARM - 0.01 - 0.06 * backhand
	var low_reach := ARM_REACH - 0.06 * backhand
	for step in 4:
		both = _reach_axis(heel, both, low_shoulder, TOP_GRIP - spacing + 0.10, low_reach)
		both = _reach_axis(heel, both, top_shoulder, TOP_GRIP, top_reach)
	var single := _reach_axis(heel, along, top_shoulder, TOP_GRIP, top_reach)
	along = both.lerp(single, release).normalized()
	var square := Vector3.UP.slide(along)
	if square.length_squared() < 0.001:
		square = toe.slide(along)
	square = square.normalized()
	var frame := Basis(along.cross(square), along, square)
	var toe_dir := square * sin(STICK_LIE) - along * cos(STICK_LIE)
	heel.y += maxf(0.0, -toe_dir.y * 0.27)
	_shaft.transform = Transform3D(frame, heel)

	var center := (low_shoulder - heel).dot(along)
	var radial := low_shoulder - (heel + along * center)
	var span := sqrt(maxf(0.0, ARM_REACH * ARM_REACH - radial.length_squared()))
	var slide := clampf(TOP_GRIP - spacing, center - span, center + span)
	var on_shaft := heel + along * clampf(slide, TOP_GRIP - 0.58, TOP_GRIP - 0.23)
	free_hand = low_shoulder + (free_hand - low_shoulder).limit_length(ARM_REACH - 0.02)
	var lower_hand := on_shaft.lerp(free_hand, release)

	var top_index := 0 if stick_x < 0 else 1
	_pose_top_hand(dt, top_index, -stick_x, top_shoulder, -along)
	_pose_lower_hand(dt, 1 - top_index, stick_x, low_shoulder, lower_hand, along, release)


## Seat the knob in the palm. Keep the elbow low and out to the side, align
## the cuff with the forearm, and roll the back of the glove up and forward.
func _pose_top_hand(dt: float, i: int, side: float, shoulder: Vector3, down: Vector3) -> void:
	var contact := _shaft.transform * (Vector3.UP * TOP_EXIT)
	var raised := smoothstep(-0.10, 0.25, contact.y - shoulder.y)
	var pole := Vector3(side * 1.0, lerpf(0.14, -0.52, raised), -0.58)
	var pre_elbow := _solve_joint(shoulder, contact, UPPER_ARM, FOREARM + WRIST_TO_GRIP, pole)
	var reach := (contact - pre_elbow).normalized()
	var bend := minf(reach.angle_to(down) * 0.40, deg_to_rad(28.0))
	var bend_axis := reach.cross(down)
	var knuck := reach.rotated(bend_axis.normalized(), bend) if bend_axis.length_squared() > 0.0001 else reach
	var back := _wrist_roll(dt, i, knuck, Vector3(-side * 0.05, 0.70, 0.70))
	var gx := back * side
	var gy := knuck.cross(gx).normalized()
	var grip := Basis(gx, gy, knuck)
	var hand := contact - grip * Vector3(GLOVE_V.x * side, GLOVE_V.y, GLOVE_V.z)
	_pose_arm(i, side, shoulder, hand, grip, pole)


## The lower hand slides on the shaft, with the thumb toward the knob.
func _pose_lower_hand(dt: float, i: int, side: float, shoulder: Vector3, hand: Vector3, axis: Vector3, release: float) -> void:
	var pole := Vector3(side * 0.72, -0.35, -0.78)
	var elbow := _solve_joint(shoulder, hand, UPPER_ARM, FOREARM + WRIST_TO_GRIP, pole)
	var reach := (hand - elbow).normalized()
	var forward := _wrist_roll(dt, i, axis, reach + FORWARD * 0.35)
	var grip := Basis(axis.cross(forward), axis, forward)
	if release > 0.0:
		var thumb := Vector3.UP.slide(reach).normalized()
		if thumb.length_squared() < 0.001:
			thumb = FORWARD.slide(reach).normalized()
		grip = grip.slerp(Basis(thumb.cross(reach), thumb, reach), release)
	_pose_arm(i, side, shoulder, hand, grip, pole)


func _wrist_roll(dt: float, i: int, axis: Vector3, target: Vector3) -> Vector3:
	var forward := target.slide(axis).normalized()
	var last := _wrist_forward[i].slide(axis).normalized()
	if last != Vector3.ZERO:
		var turn := last.signed_angle_to(forward, axis)
		forward = last.rotated(axis, clampf(turn, -12.0 * dt, 12.0 * dt))
	elif forward == Vector3.ZERO:
		forward = _basis_along(axis).z
	_wrist_forward[i] = forward
	return forward


func _pose_arm(i: int, side: float, shoulder: Vector3, hand: Vector3, grip: Basis, pole: Vector3) -> void:
	_gloves[i].transform = Transform3D(grip, hand)
	var wrist := hand - grip.z * WRIST_TO_GRIP + grip.x * side * 0.012
	var reach := wrist - shoulder
	shoulder += reach.normalized() * clampf(reach.length() - UPPER_ARM - FOREARM, 0.0, 0.04)
	var elbow := _solve_joint(shoulder, wrist, UPPER_ARM, FOREARM, pole)
	_place(_upper_arms[i], shoulder, elbow, UPPER_ARM)
	_place(_forearms[i], elbow, wrist, FOREARM)


func _reach_axis(heel: Vector3, along: Vector3, shoulder: Vector3, distance: float, reach: float) -> Vector3:
	var delta := shoulder - heel
	var length := delta.length()
	if length < 0.001:
		return along
	var axis := delta / length
	var cosine := (length * length + distance * distance - reach * reach) / (2 * length * distance)
	if along.dot(axis) >= cosine:
		return along
	if cosine >= 1:
		return axis
	var tangent := along.slide(axis)
	if tangent.length_squared() < 0.0001:
		tangent = _basis_along(axis).z
	return axis * cosine + tangent.normalized() * sqrt(1.0 - cosine * cosine)


func _apply_down() -> void:
	if skater.down <= 0.0:
		return
	var axis := Vector3.UP.cross(Vector3(skater.fall.x, 0.0, skater.fall.y))
	if axis.length() > 0.01:
		# Torso already flattens during sprawl, so keep root tilt right at horizontal (~82 deg)
		# so shoulders, helmet and toque rest cleanly on top of the ice sheet.
		var turn := 1.40 + (0.04 if _fall_back > 0.0 else 0.16) * _fall_back
		global_basis = Basis(axis.normalized(), _fall_sprawl * turn) * global_basis
		global_position.y += _fall_sprawl * (0.21 + 0.15 * maxf(0.0, _fall_back)) + maxf(0.0, _fall_bounce) * 0.06


func _update_spray(speed: float) -> void:
	var fall_puff := skater.down > 0.0 and _fall_since > 0.12 and _fall_since < 0.36
	var spraying := (skater.scrape > 0.25 and speed > 1.0) or fall_puff
	_spray.emitting = spraying
	if spraying:
		if fall_puff:
			var fall_dir := Vector3(skater.fall.x, 0.0, skater.fall.y)
			if fall_dir.length_squared() > 0.01:
				_spray.global_basis = Basis.looking_at(fall_dir.normalized(), Vector3.UP)
			_spray.initial_velocity_max = 3.2
			_spray.spread = 52.0
		else:
			_spray.global_basis = Basis.looking_at(-skater.velocity.normalized(), Vector3.UP)
			_spray.initial_velocity_max = 2.0 + speed * 0.6
			_spray.spread = 18.0 + 26.0 * skater.scrape


func _update_breath(dt: float, skill: SkateSkills) -> void:
	var step := minf(dt, 0.05)
	if skater.down <= 0.0 and skater.iced <= 0.0 and is_instance_valid(_head):
		var effort := clampf(1.0 - skill.energy, 0.0, 1.0) + (0.45 if skill.tired or skater.intent_hustle else 0.0)
		_breath_cd -= step * (1.0 + effort * 0.85)
		if _breath_cd <= 0.0:
			_breath_cd = lerpf(2.35, 1.15, clampf(effort, 0.0, 1.0))
			for puff: Dictionary in _breath_puffs:
				if puff.age >= puff.life:
					var fwd := _head.global_basis.z.normalized()
					puff.pos = _head.global_position + fwd * 0.17 + Vector3(0.0, -0.02, 0.0)
					puff.vel = skater.velocity * 0.30 + fwd * 0.78 + Vector3(0.0, 0.34, 0.0)
					puff.age = 0.0
					puff.life = lerpf(0.72, 0.96, clampf(effort, 0.0, 1.0))
					puff.peak = lerpf(0.32, 0.48, clampf(effort, 0.0, 1.0))
					break
	for puff: Dictionary in _breath_puffs:
		var node: MeshInstance3D = puff.node
		if puff.age >= puff.life:
			node.visible = false
			continue
		puff.age += step
		if puff.age >= puff.life:
			node.visible = false
			continue
		var vel: Vector3 = puff.vel * exp(-2.8 * step) + Vector3(0.0, 0.34 * step, 0.0)
		puff.vel = vel
		puff.pos = (puff.pos as Vector3) + vel * step
		var t := clampf(puff.age / puff.life, 0.0, 1.0)
		var sz := lerpf(0.11, 0.38, sqrt(t))
		node.visible = true
		node.global_position = puff.pos
		node.scale = Vector3(sz, sz, sz)
		var alpha := sin(PI * clampf(t * 1.15, 0.0, 1.0)) * (1.0 - t) * float(puff.peak)
		node.set_instance_shader_parameter(&"puff_alpha", alpha)


func _update_aim_line() -> void:
	_aim_line.visible = skater.is_human and skater.is_charging() and skater.puck != null
	if not _aim_line.visible:
		return
	var from := skater.puck.render_position()
	from.y = 0.03
	var reach := 1.8 + 5.4 * skater.charge
	var dir := skater.aim_direction()
	var x := Vector3.UP.cross(dir)
	_aim_line.global_transform = Transform3D(Basis(x, Vector3.UP, dir * reach), from + dir * (reach * 0.5 + 0.22))
	var mat := _aim_line.material_override as ShaderMaterial
	if mat != null:
		mat.set_shader_parameter(&"charge", skater.charge)
		mat.set_shader_parameter(&"phase", Time.get_ticks_msec() * 0.001)


func _leave_mark(i: int, on_ice: bool) -> void:
	var p := _skates[i].global_position
	p.y = 0.0
	var moved := p.distance_to(_last_mark[i])
	if skater.frozen or not on_ice or moved > 2.0:
		_last_mark[i] = p
	elif moved > 0.22:
		if _marks != null:
			_marks.add_mark(_last_mark[i], p, 0.05 + 0.3 * skater.scrape, 0.55 + 0.35 * skater.scrape)
		_last_mark[i] = p


func _solve_joint(from: Vector3, to: Vector3, upper: float, lower: float, bend: Vector3) -> Vector3:
	var span := to - from
	var dist := clampf(span.length(), 0.05, upper + lower - 0.002)
	var dir := span.normalized()
	var cos_a := (upper * upper + dist * dist - lower * lower) / (2.0 * upper * dist)
	var angle := acos(clampf(cos_a, -1.0, 1.0))
	var out := bend - dir * bend.dot(dir)
	if out.length_squared() < 0.0001:
		out = Vector3.RIGHT
	return from + dir * (upper * cos(angle)) + out.normalized() * (upper * sin(angle))


func _place(part: Node3D, a: Vector3, b: Vector3, rest_length: float) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.001:
		return
	var basis := _basis_along(-d / length)
	basis.y *= length / rest_length
	part.transform = Transform3D(basis, a)


func _basis_along(up: Vector3) -> Basis:
	var z := FORWARD - up * FORWARD.dot(up)
	if z.length_squared() < 0.0001:
		z = Vector3.UP - up * up.y
	z = z.normalized()
	return Basis(up.cross(z), up, z)


func _build() -> void:
	_lean = Node3D.new()
	add_child(_lean)
	_upper = Node3D.new()
	_lean.add_child(_upper)

	var model := MODEL.instantiate()
	var parts := {}
	for node in model.find_children("*", "MeshInstance3D", true, false):
		parts[String(node.name)] = node

	_adopt(parts, "torso", _upper)
	for label: Label3D in [_numeral, _crest]:
		label.font = lettering()
		label.pixel_size = 0.0028
		label.outline_size = 9
		_upper.add_child(label)
	_numeral.position = Vector3(0, 0.352, -0.187)
	_numeral.rotation.y = PI
	_numeral.font_size = 64
	_crest.position = Vector3(0, 0.356, 0.201)
	_crest.font_size = 44
	_head = _adopt(parts, "head", _upper)
	_head.position = Vector3(0.0, NECK_UP, 0.02)
	var contact := PlaneMesh.new()
	contact.size = Vector2(0.37, 0.63)
	contact.center_offset.z = 0.035
	var shade := ShaderMaterial.new()
	shade.shader = preload("res://shaders/skate_contact.gdshader")
	contact.material = shade
	for suffix: String in ["L", "R"]:
		_thighs.append(_adopt(parts, "thigh_" + suffix, self))
		_shins.append(_adopt(parts, "shin_" + suffix, self))
		_skates.append(_adopt(parts, "skate_" + suffix, self))
		var shadow := MeshInstance3D.new()
		shadow.mesh = contact
		shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_skates.back().add_child(shadow)
		_upper_arms.append(_adopt(parts, "upper_arm_" + suffix, self))
		_forearms.append(_adopt(parts, "forearm_" + suffix, self))
		_gloves.append(_adopt(parts, "glove_" + suffix, self))
	_shaft = Node3D.new()
	add_child(_shaft)
	_stick_mesh = _adopt(parts, "stick", _shaft)
	for gear: String in SkaterLook.HEAD_GEAR:
		_gear[gear] = _adopt(parts, gear, _head)
	for gear: String in SkaterLook.BODY_GEAR:
		_gear[gear] = _adopt(parts, gear, _upper)
	model.free()
	apply_look()

	var ring_mesh := PlaneMesh.new()
	ring_mesh.size = Vector2(2.30, 2.30)
	var ring_mat := ShaderMaterial.new()
	ring_mat.shader = RING_SHADER
	ring_mat.set_shader_parameter(&"ring_color", Color(1.0, 1.0, 1.0, 0.85))
	_ring = MeshInstance3D.new()
	_ring.mesh = ring_mesh
	_ring.material_override = ring_mat
	_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ring.visible = false
	add_child(_ring)

	_badge.position = Vector3.UP * 2.14
	_badge.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_badge.no_depth_test = true
	_badge.fixed_size = true
	_badge.pixel_size = 0.00038
	_badge.font_size = 54
	_badge.outline_size = 18
	_badge.outline_modulate = Color("081727")
	_badge.visible = false
	add_child(_badge)

	_action.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_action.fixed_size = true
	_action.no_depth_test = true
	_action.font_size = 38
	_action.pixel_size = 0.00034
	_action.modulate = Color("ffdc74")
	_action.outline_size = 14
	_action.outline_modulate = Color("081727")
	_action.visible = false
	add_child(_action)

	var line_mesh := PlaneMesh.new()
	line_mesh.size = Vector2(0.36, 1.0)
	var line_mat := ShaderMaterial.new()
	line_mat.shader = AIM_SHADER
	_aim_line = MeshInstance3D.new()
	_aim_line.mesh = line_mesh
	_aim_line.material_override = line_mat
	_aim_line.top_level = true
	_aim_line.visible = false
	_aim_line.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_aim_line)

	var flake := SphereMesh.new()
	flake.radius = 0.026
	flake.height = 0.045
	flake.radial_segments = 6
	flake.rings = 3
	var flake_mat := StandardMaterial3D.new()
	flake_mat.albedo_color = Color(0.96, 0.98, 1.0)
	flake_mat.roughness = 1.0
	flake.material = flake_mat
	_spray = CPUParticles3D.new()
	_spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_spray.mesh = flake
	_spray.amount = 135
	_spray.lifetime = 0.55
	_spray.local_coords = false
	_spray.emitting = false
	_spray.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	_spray.emission_sphere_radius = 0.25
	_spray.direction = Vector3(0.0, 0.45, 1.0)
	_spray.spread = 26.0
	_spray.initial_velocity_min = 1.5
	_spray.initial_velocity_max = 5.0
	_spray.gravity = Vector3(0.0, -9.0, 0.0)
	_spray.scale_amount_min = 0.4
	_spray.scale_amount_max = 1.3
	_spray.position = Vector3(0.0, 0.08, 0.0)
	add_child(_spray)

	if _breath_mesh == null:
		_breath_mesh = QuadMesh.new()
		_breath_mesh.size = Vector2.ONE
		var bmat := ShaderMaterial.new()
		bmat.shader = BREATH_SHADER
		_breath_mesh.material = bmat
	for i in 3:
		var puff := MeshInstance3D.new()
		puff.mesh = _breath_mesh
		puff.top_level = true
		puff.visible = false
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(puff)
		_breath_puffs.append({"node": puff, "pos": Vector3.ZERO, "vel": Vector3.ZERO, "age": 1.0, "life": 1.0, "peak": 0.35})


func _adopt(parts: Dictionary, part_name: String, parent: Node3D) -> Node3D:
	var part := parts.get(part_name) as MeshInstance3D
	assert(part != null, "skater.glb is missing the part '%s'" % part_name)
	part.get_parent().remove_child(part)
	part.owner = null
	parent.add_child(part)
	part.transform = Transform3D.IDENTITY
	for surface in part.mesh.get_surface_count():
		var material := part.mesh.surface_get_material(surface)
		if material == null or not PAINTED.has(String(material.resource_name)):
			continue
		var key := String(material.resource_name)
		if not _paint.has(key):
			_paint[key] = material.duplicate()
		part.set_surface_override_material(surface, _paint[key])
	return part


func apply_look() -> void:
	var look := skater.look
	if _stick_mesh.basis.x.x != skater.stick_side:
		_pose_id = -1
		_stick_mesh.basis = Basis.from_scale(Vector3(skater.stick_side, 1, 1))
	var colours := Team.kit_colours(skater.kit, skater.jersey_color, skater.trim_color)
	colours["sock"] = skater.sock_color
	colours["sock_stripe"] = skater.trim_color
	colours["pants_stripe"] = skater.trim_color
	colours.merge(look.colours(skater.jersey_color, skater.trim_color, skater.toque_color))
	for key: String in colours:
		if _paint.has(key):
			(_paint[key] as StandardMaterial3D).albedo_color = colours[key]
	var worn := look.worn()
	for key: String in _gear:
		(_gear[key] as Node3D).visible = worn.has(key)
	_numeral.text = str(skater.number)
	_crest.text = skater.team.name.left(1) if skater.team != null else ""
	for label: Label3D in [_numeral, _crest]:
		label.modulate = skater.trim_color
		label.outline_modulate = skater.jersey_color.darkened(0.72)


func gear_showing() -> Array[String]:
	var showing: Array[String] = []
	for key: String in _gear:
		if (_gear[key] as Node3D).visible:
			showing.append(key)
	return showing


func paint_colour(material: String) -> Color:
	return (_paint[material] as StandardMaterial3D).albedo_color


static var _lettering: SystemFont

static func lettering() -> Font:
	if _lettering == null:
		_lettering = SystemFont.new()
		_lettering.font_names = PackedStringArray(["Impact", "Arial Black", "Helvetica Neue"])
		_lettering.font_weight = 900
	return _lettering


func pose_nodes() -> Array[Node3D]:
	var nodes: Array[Node3D] = [self, _lean, _upper, _head, _shaft]
	for parts in [_thighs, _shins, _skates, _upper_arms, _forearms, _gloves]:
		nodes.append_array(parts)
	return nodes


func set_replay(active: bool) -> void:
	set_process(not active)
	_badge.visible = false
	_action.visible = false
	_ring.visible = false
	_aim_line.visible = false
	_spray.emitting = false
	for puff: Dictionary in _breath_puffs:
		puff.age = puff.life
		(puff.node as MeshInstance3D).visible = false
