class_name SkaterVisual
extends Node3D
## Draws a skater using the Blender model (art/models/skater.glb) and animates
## it entirely in code: striding legs, body lean, arms on the stick, snow spray
## and the cuts left in the ice.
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
var _cheer := 0.0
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
var _one_hand := 0.0     ## 0 both hands on the stick .. 1 bottom hand off, arms pumping
var _one_ramp := 0.0
var _grip := Vector3.ZERO   ## top hand, relative to the hips
var _fore := 1.0
var _blade_pos := Vector3(-0.4, 0.0, 0.9)
var _last_mark: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]


func _ready() -> void:
	top_level = true
	scale = Vector3.ONE * visual_scale
	_marks = get_tree().get_first_node_in_group(&"ice_marks") as IceMarks
	_build()
	global_position = skater.global_position
	for i in 2:
		_last_mark[i] = skater.global_position


func _process(dt: float) -> void:
	global_position = skater.render_position()
	rotation = Vector3(0.0, skater.render_yaw() + spin, 0.0)

	var skill := skater.skills
	var stick_x := -skater.stick_side
	var arc := sin(PI * skill.progress) if skill.move != SkateSkills.Move.NONE else 0.0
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
		_body_tilt = 0
		_one_hand = 0
		_one_ramp = 0
		_grip = Vector3(-stick_x * 0.23, 0.085, 0.40)
		_wrist_forward.fill(Vector3.ZERO)
		_fore = 1.0
		_blade_pos = skater.blade_local() / visual_scale
		for i in 2:
			_last_mark[i] = global_position
	_stride = skater.render_stride()
	_cheer = move_toward(_cheer, float(skater.celebrating), dt * 3.5)
	global_position.y += sin(_cheer * PI) * 0.38

	# Everything below is in the skater's own space: +Z forward, +X left.
	var travel := skater.velocity.rotated(Vector3.UP, -rotation.y)
	var speed := travel.length()
	# Direction of travel, fading out as the skater comes to rest.
	var travel_dir := travel / maxf(speed, 0.01) * smoothstep(0.2, 1.6, speed)
	var force := skater.accel.rotated(Vector3.UP, -rotation.y)
	var quick := 1.0 - exp(-13.0 * dt)
	var easy := 1.0 - exp(-7.0 * dt)

	_block_pose = lerpf(_block_pose, float(skill.blocking), quick)
	_cross_step = lerpf(_cross_step, skill.crossover, easy)
	_back = lerpf(_back, skill.backstride, easy)
	_handling = lerpf(_handling, skater.deke, 1.0 - exp(-25.0 * dt))
	_load = lerpf(_load, maxf(skater.charge, arc if skill.move == SkateSkills.Move.FAKE_SHOT else 0.0), quick)
	_finish = lerpf(_finish, skill.shot_follow, 1.0 - exp(-21.0 * dt))
	_power = lerpf(_power, float(skater.intent_hustle and not skill.tired), 1.0 - exp(-4.0 * dt))
	var open := atan2(travel.x, absf(travel.z) + 0.35) if skill.vision else 0.0
	_hip_turn = lerpf(_hip_turn, open * 0.65, easy)

	# Hockey stop: the skates turn across the direction of travel. A hard carve
	# also shaves ice, but only a real slide (or the brake) turns the feet.
	var sliding := smoothstep(0.35, 0.8, absf(travel.x) / maxf(speed, 0.5))
	var stopping := skater.scrape * maxf(float(skater.intent_brake), sliding)
	_stop = lerpf(_stop, stopping, quick)
	var slide_angle := atan2(travel.x, travel.z)
	if _stop < 0.05 or speed < 0.4:
		_stop_side = 0.0
	elif _stop_side == 0.0:
		var left := absf(wrapf(slide_angle + PI * 0.5, -PI, PI))
		var right := absf(wrapf(slide_angle - PI * 0.5, -PI, PI))
		# Given the choice, turn so the stick side leads into the stop.
		_stop_side = -stick_x if absf(left - right) < 0.35 else (1.0 if left < right else -1.0)
	var turn_target := 0.0
	if _stop_side != 0.0:
		turn_target = clampf(wrapf(slide_angle + _stop_side * PI * 0.5, -PI, PI), -1.5, 1.5)
	turn_target *= smoothstep(0.05, 0.55, _stop)
	# Two stages, so the feet ease into the turn and ease back out of it.
	_stop_aim = lerpf(_stop_aim, turn_target, 1.0 - exp(-(12.0 if absf(turn_target) > absf(_stop_aim) else 5.0) * dt))
	_stop_turn = lerpf(_stop_turn, _stop_aim, 1.0 - exp(-12.0 * dt))

	# Lean with the forces on the body: into a turn, forward under a hard
	# stride, back against a stop.
	_edge = lerpf(_edge, clampf(force.x * 0.024, -0.44, 0.44), easy)
	_body_tilt = lerpf(_body_tilt, clampf(force.z * 0.013, -0.2, 0.17), easy)

	# How much the legs are striding. Ease out slowly so a skater who lets off
	# settles into a two-foot glide instead of snapping to it.
	var want_drive := smoothstep(0.04, 0.42, skater.thrust) * (1.0 - 0.9 * _stop)
	_drive = lerpf(_drive, want_drive, 1.0 - exp(-(8.0 if want_drive > _drive else 3.4) * dt))

	# One stride cycle is a push from each leg. The left leg carries the
	# weight for the first half while the right pushes, then they swap.
	var cycle := _stride / TAU
	var weight := sin(TAU * cycle) * _drive * (1.0 - _back)   # + over the left skate
	var fake := arc if skill.move == SkateSkills.Move.FAKE else 0.0

	var hip_y := lerpf(0.885, 0.83 - 0.02 * _power, _drive)
	hip_y -= 0.018 * _drive * cos(2.0 * TAU * (cycle - 0.14))   # sink into each push
	hip_y -= 0.15 * _stop + 0.05 * _load + 0.185 * _block_pose + 0.038 * arc + 0.05 * _back
	hip_y -= 0.11 * absf(_edge)
	var hips := Vector3(0.07 * weight + _edge * 0.36, hip_y, -0.06 - 0.07 * _drive)
	hips -= travel_dir * 0.17 * _stop
	_lean.position = hips
	var pelvis := _hip_turn + _stop_turn * 0.75
	_lean.rotation.y = pelvis - 0.11 * weight

	var pitch := lerpf(0.36, 0.56 + 0.08 * _power, _drive) + 0.10 * _load + _body_tilt
	pitch += 0.05 * minf(speed / 9.0, 1.0) + 0.06 * _stop - 0.14 * _back
	pitch += -_cheer * 0.52 + skill.bumped * 0.45
	# The bottom-hand shoulder rides lower and further forward. The chest
	# counters the hips through each stride and turns with the hands.
	var twist := stick_x * (-0.17 + 0.60 * _load - 0.58 * _finish) * (1.0 - 0.6 * _one_hand)
	twist += -0.42 * _handling + skill.side * fake * 0.36 + weight * (0.13 + 0.14 * _one_hand)
	_upper.rotation = Vector3(pitch, twist - _hip_turn * 0.7 - _stop_turn * 0.4,
		-_edge * 0.50 + fake * skill.side * 0.21 + skill.bump * 0.7
		- stick_x * 0.09 * (1.0 - _one_hand) - weight * 0.04)
	_head.rotation = Vector3(-pitch * 0.84, -twist * 0.7 - _stop_turn * 0.3, _edge * 0.35)

	var heading := _hip_turn + _stop_turn
	for i in 2:
		_pose_leg(i, cycle, heading, travel_dir, arc)
	_update_stick_and_arms(dt, stick_x, weight, speed, _stop_turn * 0.35 + _hip_turn * 0.3)
	_update_spray(speed)
	_update_aim_line()
	_ring.visible = skater.is_human
	_badge.visible = skater.is_human and skater.player.device != LocalPlayer.SOLO
	if _ring.visible:
		var color := Color("56ffde") if skater.puck != null else Color.WHITE
		if _badge.visible:
			color = LocalPlayer.COLORS[skater.player.slot]
			_badge.text = skater.player.badge() + (" •" if skater.puck != null else "")
			_badge.modulate = color
		var ring_mat := _ring.material_override as ShaderMaterial
		ring_mat.set_shader_parameter("ring_color", color)
		ring_mat.set_shader_parameter("meter", skill.pass_load if skill.pass_held else skill.energy)
		ring_mat.set_shader_parameter("loading", skill.pass_held)
		ring_mat.set_shader_parameter("tired", skill.tired)
	_action.visible = _ring.visible and (skill.note_time > 0 or skill.pass_held or skater.frozen)
	if _action.visible:
		_action.position.y = 2.62 if _badge.visible else 2.18
		_action.text = skill.note if skill.note_time > 0 else SkateSkills.ROLES[skill.role]
		if skill.pass_held:
			_action.text = "PASS   %d%%" % roundi(skill.pass_load * 100)


## One leg of the stride. Through its own cycle a leg glides under the body
## carrying the weight (0 to 0.5), pushes out and back to full extension
## (0.5 to 0.78), then lifts and swings back in under the hip (0.78 to 1).
func _pose_leg(i: int, cycle: float, heading: float, travel_dir: Vector3, arc: float) -> void:
	var side := 1.0 if i == 0 else -1.0
	var c := fposmod(cycle + 0.5 * i, 1.0)
	var glide := smoothstep(0.0, 0.5, c)
	var home := smoothstep(0.78, 1.0, c)
	var extend := smoothstep(0.5, 0.78, c) * (1.0 - home)
	var swing := sin(PI * clampf((c - 0.78) / 0.22, 0.0, 1.0))
	# In a crossover the outside skate steps over in front of the inside one,
	# and the inside leg pushes through underneath.
	var outside := maxf(0.0, side * _cross_step)
	var inside := maxf(0.0, -side * _cross_step)
	var reach := 0.88 + 0.12 * _power

	# Where the skate is set down, where it is when the push starts and where
	# the push ends, as (out from the midline, forward).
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

	# Two-foot glide. Through a turn the inside skate leads.
	var stance := Vector2(0.20 + 0.20 * _block_pose + 0.09 * _stop,
		side * _edge * 0.36 * (1.0 - _stop))
	spot = stance.lerp(spot, _drive)
	lift *= _drive
	extend *= _drive
	if skater.skills.move == SkateSkills.Move.KICK and side == -skater.skills.side:
		spot.y += 0.27 * arc
		lift += 0.055 * arc

	var toe_out := side * (0.07 + 0.50 * extend) - _cross_step * 0.20 * _drive
	var yaw := heading + toe_out
	var foot := Vector3(side * spot.x, 0.0, spot.y).rotated(Vector3.UP, heading)
	# Stopping, the skates get out in front of the body.
	foot += travel_dir * 0.17 * _stop
	foot.y = lift
	var hip := _lean.transform * Vector3(side * HIP_HALF_WIDTH, 0, 0)
	# At a deep lean shorten the push, never stretch the planted leg.
	var horizontal := (foot - hip).slide(Vector3.UP)
	var dy := hip.y - ANKLE - lift
	var max_reach := sqrt(maxf(0.0, pow(THIGH + SHIN - 0.004, 2) - dy * dy))
	foot += horizontal.limit_length(max_reach) - horizontal

	var skate := _skates[i]
	skate.position = foot
	# Roll onto the inside edge to push, lean with the body through a turn
	# and dig both edges in against the slide when stopping.
	var across := travel_dir.rotated(Vector3.UP, -yaw).x
	var roll := side * 0.30 * extend - _edge * 0.55 + across * 0.36 * _stop
	skate.rotation = Vector3(0.55 * swing * _drive * (1.0 - _back), yaw, roll)
	var ankle := skate.transform * (Vector3.UP * ANKLE)
	var knee_yaw := heading + toe_out * 0.7 + side * (0.10 + _block_pose * 0.65) + _edge * 0.5
	var knee := _solve_joint(hip, ankle, THIGH, SHIN, FORWARD.rotated(Vector3.UP, knee_yaw))
	_place(_thighs[i], hip, knee, THIGH)
	_place(_shins[i], knee, ankle, SHIN)
	_leave_mark(i, lift < 0.012)


func _update_stick_and_arms(dt: float, stick_x: float, weight: float, speed: float, chest_yaw: float) -> void:
	var skill := skater.skills
	var carrying := skater.puck != null
	var target := skater.blade_local() / visual_scale
	if carrying:
		# Match the rendered puck on the ice rather than following it
		# with a second spring. Ease into a catch from the previous pose.
		target = to_local(skater.puck.render_position())
	if skill.move == SkateSkills.Move.KICK:
		target = target.lerp(Vector3(skill.side * 0.63, 0, 0.65), sin(PI * skill.progress))
	# A big wind-up takes the blade up and back off the ice.
	var slap := smoothstep(0.6, 1.0, _load)
	target.y = maxf(skill.lift, skill.stick_lock) * 1.25 + _finish * 0.48 + slap * 0.5
	target.x += stick_x * (0.16 * slap - _finish * 0.55)
	target.z -= 0.3 * slap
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
	var grip := Vector3(
		-stick_x * (0.23 - 0.22 * backhand + 0.12 * _load) + 0.025 * weight,
		0.085 + 0.07 * backhand + 0.14 * _load + 0.16 * _finish - 0.08 * _block_pose + 0.12 * close,
		0.40 + 0.12 * backhand + 0.08 * _drive + 0.085 * _finish)
	# The hands trail the blade a touch, so a quick deke is led by the stick.
	_grip = _grip.lerp(grip, 1.0 - exp(-16.0 * dt))
	var top := hips + _grip.rotated(Vector3.UP, chest_yaw)

	# The toe of the blade points away from the hands, turned square to the
	# play so the puck sits in front of the face that is carrying it.
	var reach_out := (_blade_pos - top).slide(Vector3.UP)
	var natural := reach_out.normalized() if reach_out.length() > 0.05 else FORWARD
	_fore = lerpf(_fore, clampf(stick_x * (_blade_pos.x - top.x) / 0.3, -1.0, 1.0), 1.0 - exp(-18.0 * dt))
	var toe := (natural + Vector3(stick_x * _fore * 0.14, 0, 0)).normalized()
	toe = toe.lerp(FORWARD, 0.6 * _finish).normalized()
	var face := Vector3.UP.cross(toe) * (-stick_x * _fore)
	var heel := _blade_pos - toe * 0.13 - face * (0.09 if carrying else 0.0)
	heel.y += HEEL_HEIGHT

	# Skating hard without the puck the bottom hand comes off. The top hand
	# carries the stick out in front and both arms pump against the legs.
	var near_puck := true
	var loose := skater._free_puck
	if loose != null:
		near_puck = loose.pass_target == skater or \
			loose.global_position.distance_to(skater.global_position) < 5.0
	var pumping := not carrying and not near_puck and not skater.is_charging() and not skater.frozen \
		and skater._poke_time <= 0.0 and not skill.blocking and not skill.vision \
		and skill.defend.length() < 0.3 and skill.lift <= 0.0 and skill.stick_lock <= 0.0 \
		and _drive > 0.5 and speed > 3.0 and _cheer < 0.01
	_one_ramp = move_toward(_one_ramp, float(pumping), dt * (2.6 if pumping else 4.5))
	_one_hand = smoothstep(0.0, 1.0, _one_ramp)
	var top_swing := stick_x * weight
	var top_free := hips + Vector3(-stick_x * 0.48, 0.03 + 0.05 * top_swing, 0.44 + 0.18 * top_swing).rotated(Vector3.UP, chest_yaw)
	var hover := Vector3(stick_x * 0.12, 0.20 - 0.10 * top_swing, 1.15)
	var heel_free := top_free + (hover - top_free).normalized() * TOP_GRIP
	var free_hand := hips + Vector3(stick_x * 0.34, 0.07 + 0.10 * maxf(-top_swing, 0.0), 0.10 - 0.30 * top_swing).rotated(Vector3.UP, chest_yaw)
	heel = heel.lerp(heel_free, _one_hand)
	top = top.lerp(top_free, _one_hand)

	heel = heel.lerp(Vector3(stick_x * 0.96, 2.18, 0.34), _cheer)
	top = top.lerp(Vector3(-stick_x * 0.43, 1.84, 0.42), _cheer)

	# Constrain the stick itself before posing the hands. A hand may slide
	# along the handle to gain reach, but never sideways off the handle.
	var release := _one_hand
	if skill.move == SkateSkills.Move.TUCK:
		release = sin(skill.progress * PI)
		free_hand = low_shoulder + Vector3(stick_x * 0.29, -0.37, -0.17)
	var spacing := 0.375 + 0.12 * _load - 0.11 * backhand - 0.04 * _finish
	# A planted stick rests at its natural lie. Lift the handle and
	# blade together into a wind-up, follow-through or one-handed carry.
	var horizontal := ((top - heel) / TOP_GRIP).slide(Vector3.UP).limit_length(cos(STICK_LIE))
	var planted := horizontal + Vector3.UP * sqrt(1.0 - horizontal.length_squared())
	var lift := maxf(_one_hand, smoothstep(0.0, 0.30, heel.y - HEEL_HEIGHT))
	var along := planted.slerp((top - heel).normalized(), lift)
	var both := along
	# The top wrist lies along the handle, so the stick sits closer to
	# that shoulder. Reserve room for both wrists to turn on the backhand.
	var top_reach := UPPER_ARM + FOREARM - 0.01 - 0.06 * backhand
	var low_reach := ARM_REACH - 0.06 * backhand
	for step in 4:
		both = _reach_axis(heel, both, low_shoulder, TOP_GRIP - spacing + 0.10, low_reach)
		both = _reach_axis(heel, both, top_shoulder, TOP_GRIP, top_reach)
	var single := _reach_axis(heel, along, top_shoulder, TOP_GRIP, top_reach)
	along = both.lerp(single, release).normalized()
	# Roll the whole stick about the shaft. When reach steepens the lie,
	# rock onto the toe instead of driving it through the ice.
	var square := Vector3.UP.slide(along)
	if square.length_squared() < 0.001:
		square = toe.slide(along)
	square = square.normalized()
	var frame := Basis(along.cross(square), along, square)
	var toe_dir := square * sin(STICK_LIE) - along * cos(STICK_LIE)
	heel.y += maxf(0.0, -toe_dir.y * 0.27)
	_shaft.transform = Transform3D(frame, heel)

	# Intersect the shaft line with the lower arm's reach sphere. Choose
	# the closest reachable point to the desired spacing for this shot.
	var center := (low_shoulder - heel).dot(along)
	var radial := low_shoulder - (heel + along * center)
	var span := sqrt(maxf(0.0, ARM_REACH * ARM_REACH - radial.length_squared()))
	var slide := clampf(TOP_GRIP - spacing, center - span, center + span)
	var on_shaft := heel + along * clampf(slide, TOP_GRIP - 0.58, TOP_GRIP - 0.23)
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
	# Follow the forearm into the glove with a gentle bend toward the shaft,
	# capped at a natural wrist angle so backhands and wind-ups never kink.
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
		# Let the freed lower hand follow the arm swing during a sprint or tuck.
		var thumb := Vector3.UP.slide(reach).normalized()
		if thumb.length_squared() < 0.001:
			thumb = FORWARD.slide(reach).normalized()
		grip = grip.slerp(Basis(thumb.cross(reach), thumb, reach), release)
	_pose_arm(i, side, shoulder, hand, grip, pole)


# Transport the previous wrist roll onto the current shaft before turning
# about it. This keeps a straightening elbow from flipping the glove.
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
	# At full extension let the shoulder move inside the pad, e.g. when
	# raising the stick after a goal.
	var reach := wrist - shoulder
	shoulder += reach.normalized() * clampf(reach.length() - UPPER_ARM - FOREARM, 0.0, 0.04)
	var elbow := _solve_joint(shoulder, wrist, UPPER_ARM, FOREARM, pole)
	_place(_upper_arms[i], shoulder, elbow, UPPER_ARM)
	_place(_forearms[i], elbow, wrist, FOREARM)


# Closest shaft direction whose grip point is within arm's reach. The
# required projection on the heel-to-shoulder axis follows the cosine rule.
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


func _update_spray(speed: float) -> void:
	var spraying := skater.scrape > 0.25 and speed > 1.0
	_spray.emitting = spraying
	if spraying:
		# Snow is thrown the way the skater is travelling.
		_spray.global_basis = Basis.looking_at(-skater.velocity.normalized(), Vector3.UP)
		_spray.initial_velocity_max = 2.0 + speed * 0.6
		_spray.spread = 18.0 + 26.0 * skater.scrape


func _update_aim_line() -> void:
	_aim_line.visible = skater.is_human and skater.is_charging() and skater.puck != null
	if not _aim_line.visible:
		return
	var from := skater.puck.render_position()
	from.y = 0.03
	var reach := 1.5 + 5.0 * skater.charge
	var dir := skater.aim_direction()
	var x := Vector3.UP.cross(dir)
	_aim_line.global_transform = Transform3D(Basis(x, Vector3.UP, dir * reach), from + dir * (reach * 0.5 + 0.2))


func _leave_mark(i: int, on_ice: bool) -> void:
	var p := _skates[i].global_position
	p.y = 0.0
	var moved := p.distance_to(_last_mark[i])
	# Turning the locker model or placing a skater for a faceoff isn't a stride.
	if skater.frozen or not on_ice or moved > 2.0:
		_last_mark[i] = p
	elif moved > 0.22:
		if _marks != null:
			_marks.add_mark(_last_mark[i], p, 0.05 + 0.3 * skater.scrape, 0.55 + 0.35 * skater.scrape)
		_last_mark[i] = p


## Two-bone limb: given both ends, find the middle joint (knee or elbow).
## `bend` is the rough direction the joint should point.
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


## Hang a part from joint a so it reaches joint b. Parts are modelled pointing
## straight down from their origin, `rest_length` long.
func _place(part: Node3D, a: Vector3, b: Vector3, rest_length: float) -> void:
	var d := b - a
	var length := d.length()
	if length < 0.001:
		return
	var basis := _basis_along(-d / length)
	basis.y *= length / rest_length
	part.transform = Transform3D(basis, a)


## A basis whose Y axis is `up`, with its front (Z) kept as close to forward as it can be.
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
	# Number on the back, crest on the chest.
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
	# Mirror the mesh only. The parent carries a pure rotation for replays.
	_shaft = Node3D.new()
	add_child(_shaft)
	_stick_mesh = _adopt(parts, "stick", _shaft)
	# Hats, hair and the rest ride on the part they are worn on.
	for gear: String in SkaterLook.HEAD_GEAR:
		_gear[gear] = _adopt(parts, gear, _head)
	for gear: String in SkaterLook.BODY_GEAR:
		_gear[gear] = _adopt(parts, gear, _upper)
	model.free()
	apply_look()

	# Ring under the skater the player is controlling.
	var ring_mesh := PlaneMesh.new()
	ring_mesh.size = Vector2(1.9, 1.9)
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

	var line_mesh := BoxMesh.new()
	line_mesh.size = Vector3(0.07, 0.01, 1.0)
	var line_mat := StandardMaterial3D.new()
	line_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	line_mat.albedo_color = Color(1.0, 0.86, 0.3, 0.6)
	line_mesh.material = line_mat
	_aim_line = MeshInstance3D.new()
	_aim_line.mesh = line_mesh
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


## Take one part out of the imported model and put it in our own rig.
func _adopt(parts: Dictionary, part_name: String, parent: Node3D) -> Node3D:
	var part := parts.get(part_name) as MeshInstance3D
	assert(part != null, "skater.glb is missing the part '%s'" % part_name)
	part.get_parent().remove_child(part)
	part.owner = null
	parent.add_child(part)
	part.transform = Transform3D.IDENTITY
	# Surfaces that carry team or personal colours get this skater's own material.
	for surface in part.mesh.get_surface_count():
		var material := part.mesh.surface_get_material(surface)
		if material == null or not PAINTED.has(String(material.resource_name)):
			continue
		var key := String(material.resource_name)
		if not _paint.has(key):
			_paint[key] = material.duplicate()
		part.set_surface_override_material(surface, _paint[key])
	return part


## Dress the model: the club's jersey, then the skater's own look on top.
## Safe to call again whenever either changes.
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


## Names of the optional parts currently showing. For the tests.
func gear_showing() -> Array[String]:
	var showing: Array[String] = []
	for key: String in _gear:
		if (_gear[key] as Node3D).visible:
			showing.append(key)
	return showing


func paint_colour(material: String) -> Color:
	return (_paint[material] as StandardMaterial3D).albedo_color


static var _lettering: SystemFont

## Block lettering for numbers and crests.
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
