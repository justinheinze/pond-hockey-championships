class_name SkaterVisual
extends Node3D
## Draws a skater using the Blender model (art/models/skater.glb) and animates
## it entirely in code: striding legs, body lean, dekes, passing, shot profiles,
## checks, pokes, multi-stage knockdowns, varied goal celebrations, snow spray
## and skate cuts in the ice.
##
## The pose controls below drive a single full-body skeleton. The replay
## records these controls so the same joint solve runs at any playback speed.
## It only reads the Skater's state, so the look can change without touching
## how the game plays.
##
## Local space matches the skater: +Z is forward, +X is the skater's left.

const MODEL := preload("res://art/models/skater.glb")
const RING_SHADER := preload("res://shaders/puck_halo.gdshader")
const AIM_SHADER := preload("res://shaders/aim_sight.gdshader")
const BREATH_SHADER := preload("res://shaders/breath_puff.gdshader")
const SKIN_SHADER := preload("res://shaders/skater_skin.gdshader")
const EYE_SHADER := preload("res://shaders/skater_eye.gdshader")
const HAIR_SHADER := preload("res://shaders/skater_hair.gdshader")
const CLOTH_SHADER := preload("res://shaders/skater_cloth.gdshader")
const GEAR_SHADER := preload("res://shaders/skater_gear.gdshader")
const FACE_DETAIL := preload("res://art/textures/face_detail.png")
const FACE_MASKS := preload("res://art/textures/face_masks.png")
const FACE_PBR := preload("res://art/textures/face_pbr.png")
const FACE_NORMAL := preload("res://art/textures/face_normal.png")
const HAIR_STRAND := preload("res://art/textures/hair_strand.png")
const HAIR_NORMAL := preload("res://art/textures/hair_normal.png")
const JERSEY_WEAVE := preload("res://art/textures/jersey_weave.png")
const JERSEY_NORMAL := preload("res://art/textures/jersey_normal.png")
const GEAR_LEATHER := preload("res://art/textures/gear_leather.png")
const GEAR_LEATHER_NORMAL := preload("res://art/textures/gear_leather_normal.png")
const GEAR_WOOD := preload("res://art/textures/gear_wood.png")
const GEAR_WOOD_NORMAL := preload("res://art/textures/gear_wood_normal.png")
const GEAR_CARBON := preload("res://art/textures/gear_carbon.png")
const GEAR_CARBON_NORMAL := preload("res://art/textures/gear_carbon_normal.png")
const GEAR_TAPE_NORMAL := preload("res://art/textures/gear_tape_normal.png")
const DENIM_WEAVE := preload("res://art/textures/denim_weave.png")
const DENIM_NORMAL := preload("res://art/textures/denim_normal.png")
const FLANNEL_PLAID := preload("res://art/textures/flannel_plaid.png")
const CLOTH_PARTS := ["jersey", "yoke", "band", "hem", "armband", "cuff", "collar", "hood", "flannel",
	"pants", "pants_stripe", "sock", "sock_stripe"]
const HEAD_CLOTH := ["toque", "hat_trim"]
const GEAR_PARTS := ["glove", "glove_trim", "palm", "skate", "quarter", "holder", "steel",
	"shaft", "shaft_accent", "blade", "tape", "grip"]

static var _target_frame := -1
static var ELBOW_COS := PackedFloat32Array()
static var ELBOW_SIN := PackedFloat32Array()
static var _pass_targets := {}
static var _incoming_target: Skater = null
static var _breath_mesh: QuadMesh

# Joint layout. Must match art/blender/build_skater.py.
const THIGH := 0.44
const SHIN := 0.44
const ANKLE := 0.15
const HIP_HALF_WIDTH := 0.118
const SHOULDER_UP := 0.50
const SHOULDER_HALF_WIDTH := 0.268
const NECK_UP := 0.60
const UPPER_ARM := 0.34
const FOREARM := 0.25
const WRIST_TO_GRIP := 0.09
## Where the top hand's wrist sits in its glove's own frame (x across, y down
## the shaft, z out through the back of the glove): a ball over the butt end
## of the stick. Must match TOP_WRIST in art/blender/build_skater.py.
const TOP_WRIST := Vector3(0.012, -0.090, 0.020)
## The way the forearm leaves that wrist when the hand is at rest, in the same
## frame: up past the knob, leaning out over the fingers.
const TOP_CUFF := Vector3(-0.589, -0.768, -0.250)
const ARM_REACH := UPPER_ARM + FOREARM + WRIST_TO_GRIP - 0.012
const TOP_GRIP := 1.315
const HEEL_HEIGHT := 0.04
const STICK_LIE := deg_to_rad(53.0)
## The shaft may rock back onto the heel this far, which lets the knob ride down beside the hip.
const SHAFT_LOW := deg_to_rad(42.0)
## Standing easy, off the play, the hips come up this far and the back straightens this much.
const EASE_RISE := 0.07
const EASE_STRAIGHTEN := 0.17
## How far back toward the hip the knob rides while the stick is simply carried.
## Shots, pokes and the backhand bring it out in front again.
const TOP_HIP := 0.15
## How fast the top elbow may swing around the arm, in radians a second.
const TOP_ELBOW_RATE := 7.0
## A folded top arm draws its shoulder back this far.
const TOP_SHOULDER_BACK := 0.04
## The top elbow stays this far outside its shoulder, clear of the jersey.
const TOP_ELBOW_OUT := 0.13
## It stays at least this far below the shoulder, and between this far over and
## this far under the wrist, so the forearm drops into the knob and never climbs to it.
const TOP_ELBOW_DROP := 0.16
const TOP_ELBOW_OVER := 0.12
const TOP_ELBOW_UNDER := 0.03
## How strongly the elbow leans toward the way the glove's cuff opens.
const TOP_CUFF_PULL := 0.4
## Skating hard with one hand on the stick, the knob rides in front of the
## top-hand hip and inside the elbow, so the forearm meets the glove the way it
## does with both hands on. From the hips: out to the top-hand side (for
## shoulders of the usual width), up, ahead.
const ONE_HAND_KNOB := Vector3(0.30, 0.08, 0.54)
## How far a stride carries it as the arm swings forward: in toward the middle,
## up and ahead. It goes as far the other way as the arm swings back.
const ONE_HAND_SWING := Vector3(0.04, 0.06, 0.25)
## How much of the upper body's lean into a turn the knob goes with. Left
## upright over the hips, the hand ends up under or wide of a leaning shoulder.
const ONE_HAND_LEAN := 0.7
## Changing to one hand goes in order. The lower hand is off the stick by this
## far in, and only from this far in does the top hand start for its one-handed
## place. A hand that is leaving while it still holds the stick drags the knob
## after it.
const ONE_HAND_LET_GO := 0.45
const ONE_HAND_CARRY_FROM := 0.25
## The stick has had nothing to do for this long before the lower hand leaves
## it. Straight off a shot or a pass the arms are still on their way back.
const ONE_HAND_SETTLE := 0.35
## Striding hard with nothing for the stick to do, both hands carry it out in
## front, the way the body leans: the knob this much further ahead of the hips,
## the hands this much closer together, the shoulders turning this much less
## with each push, and the blade leading this much further.
const STRIDE_KNOB_AHEAD := 0.20
const STRIDE_HANDS_IN := 0.08
const STRIDE_TWIST_CUT := 0.12
const STRIDE_BLADE_AHEAD := 0.28
## The blade's lead fades out between these distances from the puck, the nearer
## first, so the blade is about where the game has it when the puck is in reach.
const STRIDE_BLADE_NEAR := Vector2(1.2, 2.6)
## How much of the shoulders' shift to one side in a lean the hands go with.
const STRIDE_LEAN := 1.0
## Rushing the puck, striding hard with it and both hands on the stick, the
## top hand hangs this far below its shoulder, and no further behind it than
## this. Its place is beside the hip: this much nearer the middle than it
## stands at rest, and this far behind the shoulder.
const RUSH_HANG := 0.28
const RUSH_BEHIND := 0.10
const RUSH_INSIDE := 0.03
const RUSH_HOME := 0.02
## The stick's length seldom lets the hand sit in its place, so it takes the
## nearest spot that length allows. Moving it across the body counts this many
## times as much as moving it fore and aft, which keeps it beside the hip
## until the puck is held out wide or across on the backhand.
const RUSH_ACROSS := 12.0
## The jersey at the height of that hand, as seen from above: half its width,
## half its depth, and how far ahead of the hips its middle is. The hand stays
## out of it.
const RUSH_BODY_WIDE := 0.265
const RUSH_BODY_DEEP := 0.24
const RUSH_BODY_AHEAD := 0.10
## With the puck in closer than the hand has room to draw back for, it sits
## this much nearer the heel of the blade.
const RUSH_SEAT := 0.08
## The shaft lies as flat as this, in degrees, which lets the hand hang low.
const RUSH_SHAFT_LOW := 33.0
## The elbow leans this much harder toward the way the glove's cuff opens.
const RUSH_CUFF_PULL := 1.5
## With the hand drawn back beside the hip the elbow points back behind the
## ribs, not out to the side, and may ride this much higher. That comes in
## over the 10 cm after the wrist is this far ahead of the shoulder.
const RUSH_ELBOW_OVER := 0.10
const RUSH_ELBOW_FROM := 0.05
## The shoulders turn this much less with each push, and stay opened this far
## to the top hand's side, which is what gives that hand room to hang.
const RUSH_TWIST_CUT := 0.18
const RUSH_OPEN := 0.20
## Turning toward the puck brings it in under the body. For each unit of lean
## the chest opens this much more, the back straightens this much, and the
## hips ride this much less far into the turn.
const RUSH_TURN_OPEN := 0.3
const RUSH_TURN_UPRIGHT := 0.5
const RUSH_TURN_HIPS := 0.25
## The blade skims this far over the ice, pointed at a spot this far across to
## the stick side and this far ahead.
const ONE_HAND_BLADE_UP := 0.03
const ONE_HAND_BLADE_AIM := Vector2(0.30, 1.8)
## How many places round the arm the top elbow is tried in, and how many times
## the search then halves the gap around the best of them.
const ELBOW_STEPS := 16
const ELBOW_NARROW := 6
const FORWARD := Vector3(0.0, 0.0, 1.0)

## Materials the game recolours, by their name in Blender. Each skater gets
## its own copy; apply_look() sets the colours.
const PAINTED := ["jersey", "yoke", "band", "hem", "armband", "cuff", "collar", "hood", "flannel",
	"pants_stripe", "sock", "sock_stripe", "skin", "iris", "hair", "toque", "hat_trim", "visor",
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
var _sliding_gloves: Array[Node3D] = []
var _knob_glove: Node3D
var _grip_roll: Array[float] = [0.0, 0.0]
var _top_pole := Vector3.ZERO   ## which way the top elbow bent last frame
var _shaft: Node3D
var _stick_mesh: Node3D
var _aim_line: MeshInstance3D
var _ring: MeshInstance3D
var _paint := {}         ## material name -> this skater's own Material (ShaderMaterial or StandardMaterial3D)
var _cloth_mats: Array[ShaderMaterial] = []
var _head_cloth_mats: Array[ShaderMaterial] = []
var _hair_mat: ShaderMaterial
var _scenery: Scenery
var _cloth_pos := Vector3.ZERO
var _cloth_vel := Vector3.ZERO
var _flow_pos := Vector3.ZERO
var _flow_vel := Vector3.ZERO
var _cloth_phase := 0.0
var _cloth_twist := 0.0
var _cloth_twist_vel := 0.0
var _prev_cloth_yaw := 0.0
var _prev_hip_y := 0.88
var _prev_replay_pos := Vector3.INF
var _prev_replay_yaw := 0.0
var _gear := {}          ## optional part name -> MeshInstance3D
var _numeral := Label3D.new()
var _nameplate := Label3D.new()
var _captain := Label3D.new()
var _crest := Label3D.new()
var _patch := Sprite3D.new()
var _shoulder_patches: Array[Sprite3D] = []
var _sleeves: Array[Label3D] = []
var _badge := Label3D.new()
var _action := Label3D.new()
var _block_pose := 0.0
var _hip_turn := 0.0
var _spray: CPUParticles3D
var _shavings: CPUParticles3D
var _shedding := false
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
var _scan := 0.0
var _gaze_down := 0.0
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
var _breath_phase := 0.0
## Slow idle motion reads this instead of the breath, which wraps every few
## seconds and would make anything slower than a breath jump. It wraps only
## where every rate used with it (hundredths) comes back to the same place.
var _idle_time := 0.0
var _ease := 0.0         ## 0 set in the ready crouch .. 1 standing easy, off the play
var _blink_in := 0.0
var _blink_key := -1
var _exhale_keys: Dictionary[MeshInstance3D, int] = {}
var _cheer_keys: Dictionary[MeshInstance3D, int] = {}
var _grimace_keys: Dictionary[MeshInstance3D, int] = {}
var _strain_keys: Dictionary[MeshInstance3D, int] = {}
var _smirk_keys: Dictionary[MeshInstance3D, int] = {}
var _exhale := 0.0
var _expr_cheer := 0.0
var _expr_grimace := 0.0
var _expr_strain := 0.0
var _expr_smirk := 0.0
var _head_whip := Vector2.ZERO
var _head_whip_vel := Vector2.ZERO
var _prev_bumped := 0.0
var _previous_foot: Array[Vector3] = [Vector3.INF, Vector3.INF]
var _tracking := Vector2.ZERO
var _coast := 0.0
var _one_ramp := 0.0
var _stick_out := 0.0    ## 0 .. 1 striding hard with a free stick, carried out in front
var _stick_idle := 0.0   ## seconds since the stick last had a job to do
var _rush := 0.0         ## 0 .. 1 rushing the puck: striding hard with it, both hands on the stick
var _rush_fore := 0.0    ## the same, with the puck on the forehand
var _rush_tight := 0.0   ## 0 .. 1 the puck is in closer than the top hand has room to draw back for
var _stick_ring := 0.0   ## 0 .. 1 stick grounded on ice: top hand rides on the stick-length ring
var _elbow_pull := 0.0   ## 0 .. 1 active two-handed pose wanting strong cuff alignment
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
	if ELBOW_COS.is_empty():
		for step in ELBOW_STEPS:
			ELBOW_COS.append(cos(TAU * step / ELBOW_STEPS))
			ELBOW_SIN.append(sin(TAU * step / ELBOW_STEPS))
	scale = Vector3.ONE * visual_scale
	_marks = get_tree().get_first_node_in_group(&"ice_marks") as IceMarks
	_puck = get_tree().get_first_node_in_group(&"puck") as Puck
	if get_tree().current_scene != null:
		_scenery = get_tree().current_scene.get_node_or_null("Scenery") as Scenery
	_breath_cd = 0.35 + float(posmod(skater.number * 7 + int(absf(skater.global_position.x) * 3.0), 11)) * 0.18
	_cloth_phase = float(posmod(skater.number * 13, 37)) * 0.41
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
		_previous_foot.fill(Vector3.INF)
		_tracking = Vector2.ZERO
		_coast = 0.0
		_exhale = 0.0
		_expr_cheer = 0.0
		_expr_grimace = 0.0
		_expr_strain = 0.0
		_expr_smirk = 0.0
		_head_whip = Vector2.ZERO
		_head_whip_vel = Vector2.ZERO
		_prev_bumped = 0.0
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
		_scan = 0.0
		_gaze_down = 0.0
		_body_tilt = 0
		_one_hand = 0
		_one_ramp = 0
		_stick_out = 0
		_stick_idle = 0
		_rush = 0
		_rush_fore = 0
		_rush_tight = 0
		_stick_ring = 0
		_elbow_pull = 0
		_cheer = 0
		_cheer_time = 0
		_grip = Vector3(-stick_x * 0.30, 0.085, 0.28)
		_grip_roll.fill(0.0)
		_ease = 0.0
		_top_pole = Vector3.ZERO
		_fore = 1.0
		_blade_pos = skater.blade_local() / visual_scale
		_cloth_pos = Vector3.ZERO
		_cloth_vel = Vector3.ZERO
		_flow_pos = Vector3.ZERO
		_flow_vel = Vector3.ZERO
		_cloth_twist = 0.0
		_cloth_twist_vel = 0.0
		_prev_cloth_yaw = rotation.y
		_prev_hip_y = 0.88
		for i in 2:
			_last_mark[i] = global_position

	_stride = skater.render_stride()
	_breath_phase = fmod(_breath_phase + dt * (1.7 + 0.065 * (skater.number % 7) + _drive), TAU)
	_idle_time = fmod(_idle_time + dt * (1.7 + 0.065 * (skater.number % 7)), TAU * 100.0)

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
	# Local X points left. Sustained cornering needs crossovers even
	# once the input stick has caught up with the skater's facing.
	var carve := -signf(force.x) * smoothstep(5.0, 15.0, absf(force.x)) * smoothstep(2.6, 6.0, speed)
	if skill.vision or skater.intent_brake or move == SkateSkills.Move.SPIN:
		carve = 0.0
	var cross_target := skill.crossover if absf(skill.crossover) > absf(carve) else carve
	_cross_step = lerpf(_cross_step, cross_target, easy)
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
	# Set the feet for a windup and carry the shot off a planted skate.
	var plant := maxf(_load, maxf(_finish, _pass_load * 0.7))
	var want_drive := smoothstep(0.07, 0.48, skater.thrust) * active_skate * (1.0 - plant * 0.88)
	_drive = lerpf(_drive, want_drive, 1.0 - exp(-(8.0 if want_drive > _drive else 3.4) * dt))
	# A skater who is not pushing and has no part in the play comes up out of
	# the crouch, the way players glide between shifts of effort. It is slow to
	# settle and quick to get back down.
	var away := 1.0
	if is_instance_valid(_puck):
		away = smoothstep(6.0, 10.0, _puck.render_position().distance_to(skater.global_position))
	var idle := skater.puck == null and not skater.frozen and not skater.celebrating and skater.down <= 0.0 \
		and not skater.is_charging() and not skill.blocking and skater._poke_time <= 0.0
	var want_ease := away * (1.0 - smoothstep(0.05, 0.35, _drive)) * (1.0 - _stop) * float(idle)
	_ease = lerpf(_ease, want_ease, 1.0 - exp(-(1.5 if want_ease > _ease else 6.0) * dt))

	var cycle := _stride / TAU
	# Peak pressure arrives early, before the loaded leg extends.
	var pressure := sin(TAU * (cycle + 0.065))
	var weight := (1.20 * pressure - 0.20 * pressure * pressure * pressure) * _drive * (1.0 - _back * 0.64)
	# Let the last supporting leg lead a glide instead of snapping the
	# feet together. Settle onto two feet for a stop or a shot.
	var glide := (1.0 - _drive) * smoothstep(1.6, 4.4, speed) * active_skate * (1.0 - plant)
	_coast = lerpf(_coast, pressure * glide, easy)
	var pump := sin(TAU * (cycle - 0.022)) * _drive * (1.0 - _back)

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
	var hip_y := lerpf(0.886, 0.817 - 0.044 * _power, _drive) + EASE_RISE * _ease
	# Compress after touchdown and rise as the knee opens into the push.
	var compression := cos(2.0 * TAU * (cycle - 0.13)) * _drive
	hip_y -= 0.039 * compression + 0.022 * absf(_cross_step) * _drive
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

	# Nobody stands dead still on skates. The weight drifts from one foot to the other.
	var shift := sin(_idle_time * 0.21 + skater.number) * (1.0 - smoothstep(0.3, 1.6, speed)) \
		* (1.0 - _drive) * (1.0 - maxf(_cheer, maxf(_fall_sprawl, _fall_pushup)))
	var hips := Vector3(0.138 * weight + _edge * 0.43 + 0.055 * _coast + 0.014 * shift, hip_y, -0.067 - 0.091 * _drive)
	hips -= travel_dir * 0.17 * _stop
	# Rushing the puck through a turn toward it, the body gives the stick room.
	var rush_turn := maxf(0.0, stick_x * _edge) * _rush_fore
	hips.x -= stick_x * RUSH_TURN_HIPS * rush_turn
	# Weight shift on shots, passes, dekes, pokes, and physical hits.
	hips.x += coil_sign * 0.055 * _load - stick_x * float(shot_prof["side"]) * 0.085 * _finish
	hips.z += float(shot_prof["lunge"]) * _finish - 0.035 * _load + 0.055 * _pass_follow + 0.14 * _poke - 0.035 * _catch
	hips.x += skill.side * (0.15 * fake - 0.11 * toe_drag - 0.15 * loose_arc - 0.14 * tuck_arc + 0.09 * kick_arc) - 0.06 * _handling * (1.0 - _finish)
	hips.x += -signf(skater.deke) * 0.08 * _protect if absf(skater.deke) > 0.1 else stick_x * 0.06 * _protect
	hips += local_hit * (0.12 * _bump + 0.13 * _bumped)
	if _fall_sprawl > 0.0:
		hips = hips.lerp(Vector3(0.0, 0.86, 0.0), _fall_sprawl)
	_lean.position = hips

	var pelvis := _hip_turn + _stop_turn * 0.75
	pelvis += -stick_x * 0.24 * _protect + skill.side * (0.16 * thru_legs + 0.22 * spin_arc)
	pelvis *= (1.0 - _fall_sprawl)
	_lean.rotation = Vector3(0, pelvis - 0.16 * weight - 0.10 * _coast, -0.055 * weight)

	# --------------------------------------------------------- torso & head --
	# A slow breath lifts the collar on the turntable and between strides.
	var breath := sin(_breath_phase) * (1.0 - _drive)
	var pitch := lerpf(0.36, 0.56 + 0.115 * _power, _drive) + 0.15 * _load + _body_tilt - 0.014 * breath
	pitch -= EASE_STRAIGHTEN * _ease
	pitch += 0.034 * compression - 0.015 * absf(_coast)
	pitch += 0.05 * minf(speed / 9.0, 1.0) + 0.06 * _stop - 0.14 * _back
	pitch -= RUSH_TURN_UPRIGHT * rush_turn
	pitch += 0.05 * _pass_load + 0.06 * _catch + 0.12 * _protect + 0.24 * _poke + 0.25 * _bump
	pitch += -0.10 * _lift - 0.08 * _stick_lock + 0.07 * _pass_follow * (1.0 if skill.pass_kind != Skater.Pass.SAUCER else -0.4)
	pitch += -0.06 * toe_drag + 0.06 * thru_legs + 0.12 * spin_arc + 0.18 * tuck_arc + 0.12 * loose_arc + 0.10 * fake_shot_abort
	# Directional body-bump recoil: hit from front snaps chest back, hit from behind pitches forward.
	pitch += local_hit.z * 0.44 * _bumped

	# Chest twist counters the hips and rotates cleanly with shots, passes, dekes and contact.
	var twist: float = stick_x * (-0.17 * (1.0 - _finish) + 0.42 * _load * (1.0 if not charging_bh else -0.65) - float(shot_prof["twist"]) * _finish) * (1.0 - 0.6 * _one_hand)
	twist += -0.42 * _handling * (1.0 - _finish) + pump * (0.276 + 0.14 * _one_hand - (STRIDE_TWIST_CUT * _stick_out + RUSH_TWIST_CUT * _rush) * (1.0 - _one_hand))
	twist += stick_x * (0.24 * _pass_load - 0.30 * _pass_follow - 0.32 * _poke + 0.24 * _stick_lock)
	twist -= stick_x * (RUSH_OPEN * _rush_fore + RUSH_TURN_OPEN * rush_turn)
	twist += skill.side * (0.40 * fake - 0.38 * toe_drag + 0.48 * thru_legs + 0.42 * spin_arc - 0.44 * tuck_arc - 0.22 * kick_arc)
	twist += -stick_x * 0.42 * _protect * (1.0 - 0.65 * clampf(-skater.deke * skater.stick_side, 0.0, 1.0))
	var hit_side := -signf(local_hit.x) if absf(local_hit.x) > 0.2 else stick_x
	twist += hit_side * 0.32 * _bump + local_hit.x * 0.26 * _bumped

	var roll := -_edge * 0.78 - stick_x * 0.09 * (1.0 - _one_hand) - weight * 0.046 - 0.012 * shift
	roll += -_cross_step * 0.14 * _drive - stick_x * float(shot_prof["side"]) * 0.13 * _finish
	roll += skill.side * (0.28 * fake - 0.16 * toe_drag + 0.22 * loose_arc - 0.20 * tuck_arc + 0.18 * kick_arc)
	roll += hit_side * 0.46 * _bump - local_hit.x * 0.42 * _bumped

	# Goal celebration upper body accents.
	var head_pitch_add := -0.17 * _finish + 0.14 * _load
	var head_yaw_add := skill.side * 0.34 * fake
	if skater.frozen and _cheer <= 0.01 and _fall_sprawl <= 0.01:
		# Subtle living head glance on the locker-room turntable.
		head_yaw_add += sin(_idle_time * 0.37) * 0.085
		head_pitch_add += sin(_idle_time * 0.52) * 0.028
	if _cheer > 0.0:
		match celly:
			0:
				pitch = lerpf(pitch, -0.14 - 0.14 * celly_hop, _cheer)
				head_pitch_add = (-0.28 - 0.08 * celly_hop) * _cheer
			1:
				pitch = lerpf(pitch, 0.14, _cheer)
				twist = lerpf(twist, -stick_x * 0.30, _cheer)
				roll = lerpf(roll, stick_x * 0.18 + sin(celly_t * 11.0) * 0.06, _cheer)
				head_pitch_add = -0.32 * _cheer
			2:
				pitch = lerpf(pitch, -0.08, _cheer)
				roll = lerpf(roll, sin(celly_t * 4.3) * 0.22, _cheer)
				twist = lerpf(twist, sin(celly_t * 4.3) * 0.28, _cheer)
				head_pitch_add = -0.32 * _cheer
				head_yaw_add += sin(celly_t * 4.3) * 0.24 * _cheer
			3:
				pitch = lerpf(pitch, 0.24, _cheer)
				roll = lerpf(roll, sin(celly_t * 5.2) * 0.30, _cheer)
				twist = lerpf(twist, sin(celly_t * 5.2) * 0.18, _cheer)
				head_pitch_add = -0.22 * _cheer

	# Secondary head-whiplash spring driven by body-check impacts and knockdown bounce.
	var bump_impulse := maxf(0.0, _bumped - _prev_bumped)
	_prev_bumped = _bumped
	if bump_impulse > 0.08:
		_head_whip_vel += Vector2(-local_hit.z * 5.2, -local_hit.x * 4.4) * bump_impulse
	if absf(_fall_bounce) > 0.05:
		_head_whip_vel.x += _fall_bounce * 1.4
	var w_step := minf(dt, 0.05)
	_head_whip_vel += (-180.0 * _head_whip - 18.0 * _head_whip_vel) * w_step
	_head_whip = (_head_whip + _head_whip_vel * w_step).clamp(Vector2(-0.42, -0.45), Vector2(0.42, 0.45))

	# Fall & get-up upper body posture.
	if _fall_sprawl > 0.0 or _fall_pushup > 0.0:
		var flat_pitch := lerpf(0.20, -0.14, smoothstep(-0.3, 0.3, _fall_back))
		pitch = lerpf(pitch, flat_pitch, _fall_sprawl) + 0.30 * _fall_pushup
		twist = lerpf(twist, stick_x * 0.20, _fall_sprawl)
		roll = lerpf(roll, -stick_x * 0.14, _fall_sprawl)
		head_pitch_add += lerpf(-0.18, 0.24, smoothstep(-0.3, 0.3, _fall_back)) * _fall_sprawl
		head_yaw_add += stick_x * 0.36 * _fall_sprawl

	_upper.rotation = Vector3(pitch, twist - _hip_turn * 0.7 - _stop_turn * 0.4, roll)
	# Track nearby play with the eyes and head, without turning the
	# skater's actual aim. On a rush look up through the next turn.
	var glance := clampf(force.x * 0.021, -0.36, 0.36)
	var down := 0.055 + 0.22 * _load
	if is_instance_valid(_puck) and skater.puck == null:
		var local_puck := to_local(_puck.render_position())
		var attention := 1.0 - smoothstep(4.0, 14.0, local_puck.length())
		attention *= smoothstep(-1.0, 0.0, local_puck.normalized().z)
		glance = lerpf(glance, clampf(atan2(local_puck.x, local_puck.z), -0.84, 0.84), attention)
		down += 0.30 * attention * (1.0 - smoothstep(1.0, 5.0, local_puck.length()))
	var looking := 1.0 - maxf(_cheer, _fall_sprawl)
	_scan = lerpf(_scan, glance * looking, easy)
	_gaze_down = lerpf(_gaze_down, down * looking, quick)
	_head.rotation = Vector3(-pitch * 0.96 + _gaze_down + head_pitch_add - local_hit.z * 0.18 * _bumped + _head_whip.x,
		-twist * 0.86 + weight * 0.13 - _stop_turn * 0.3 + head_yaw_add + _scan + _head_whip.y,
		_edge * 0.58 + weight * 0.082)

	_shedding = false
	var heading := (_hip_turn + _stop_turn) * (1.0 - _fall_sprawl)
	for i in 2:
		_pose_leg(i, dt, cycle, heading, travel_dir, arc, stick_x, shot_prof, celly, celly_hop)
	_shavings.emitting = _shedding
	_update_stick_and_arms(dt, stick_x, pump, speed, _stop_turn * 0.35 + _hip_turn * 0.3, shot_prof, celly, celly_t)
	_apply_down()
	pose_body()
	_update_cloth(dt, skater.velocity if not skater.frozen else Vector3.ZERO, skater.accel if not skater.frozen else Vector3.ZERO)
	_update_spray(speed)
	_blink_in -= dt
	if _blink_in <= 0.0:
		_blink_in = 3.65 + 0.68 * sin(_breath_phase + skater.number)
	_update_breath(dt, skill)
	_update_expressions(dt, quick, snappy, move, arc, celly_t)
	_update_aim_line()
	_update_ring(skill)


func _update_expressions(dt: float, quick: float, snappy: float, move: int, arc: float, celly_t: float) -> void:
	var open_jaw := (0.18 + 0.45 * _drive + 0.30 * _power) * (1.0 - smoothstep(0.0, 0.55, _breath_cd))
	var want_cheer := _cheer * (0.78 + 0.22 * sin(celly_t * 7.2))
	var raw_bumped := clampf(skater.skills.bumped / 0.28, 0.0, 1.0)
	var want_grimace := clampf(maxf(maxf(raw_bumped, _bumped) * 1.15, maxf(_fall_sprawl, maxf(_fall_pushup * 0.58, _stick_lock * 0.35))), 0.0, 1.0)
	var suppress := clampf(maxf(want_cheer, want_grimace), 0.0, 1.0)
	var raw_load := maxf(skater.charge, _load)
	var want_strain := clampf(maxf(raw_load * 1.12, maxf(_bump * 0.95, maxf(_stop * 0.68, maxf(_finish * 0.58, _power * _drive * 0.52)))), 0.0, 1.0) * (1.0 - suppress * 0.85)
	var deke_grin := arc * 0.78 if move in [SkateSkills.Move.FAKE, SkateSkills.Move.TOE, SkateSkills.Move.LEGS, SkateSkills.Move.SPIN, SkateSkills.Move.TUCK, SkateSkills.Move.FAKE_SHOT] else 0.0
	var idle_smirk := (0.20 + 0.24 * maxf(0.0, sin(_idle_time * 0.45))) if (skater.frozen and _cheer <= 0.01) else 0.0
	var want_smirk := maxf(deke_grin, idle_smirk) * (1.0 - maxf(suppress, want_strain * 0.8))

	var impact_attack := 1.0 - exp(-36.0 * dt)
	_exhale = lerpf(_exhale, open_jaw * (1.0 - maxf(want_cheer, want_grimace) * 0.75), quick)
	_expr_cheer = lerpf(_expr_cheer, want_cheer, quick)
	_expr_grimace = lerpf(_expr_grimace, want_grimace, impact_attack if want_grimace > _expr_grimace else quick)
	_expr_strain = lerpf(_expr_strain, want_strain, snappy if want_strain > _expr_strain else quick)
	_expr_smirk = lerpf(_expr_smirk, want_smirk, 1.0 - exp(-6.0 * dt))

	if _blink_key >= 0:
		var closed := smoothstep(0, 0.115, _blink_in) * (1.0 - smoothstep(0.115, 0.18, _blink_in))
		_face_mesh.set_blend_shape_value(_blink_key, closed * (1.0 - _expr_grimace * 0.72))
	apply_expressions(expression_state())


func expression_state() -> Dictionary:
	return {
		"exhale": _exhale,
		"cheer": _expr_cheer,
		"grimace": _expr_grimace,
		"strain": _expr_strain,
		"smirk": _expr_smirk,
	}


func apply_expressions(state: Dictionary) -> void:
	for part: MeshInstance3D in _exhale_keys:
		part.set_blend_shape_value(_exhale_keys[part], float(state.get("exhale", 0.0)))
	for part: MeshInstance3D in _cheer_keys:
		part.set_blend_shape_value(_cheer_keys[part], float(state.get("cheer", 0.0)))
	for part: MeshInstance3D in _grimace_keys:
		part.set_blend_shape_value(_grimace_keys[part], float(state.get("grimace", 0.0)))
	for part: MeshInstance3D in _strain_keys:
		part.set_blend_shape_value(_strain_keys[part], float(state.get("strain", 0.0)))
	for part: MeshInstance3D in _smirk_keys:
		part.set_blend_shape_value(_smirk_keys[part], float(state.get("smirk", 0.0)))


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
			return {"y": 0.56, "x": 0.48, "z": 0.42, "twist": 0.66 * shot_side, "lunge": 0.10, "back_lift": 0.08, "side": shot_side}
		"SNAP":
			return {"y": 0.34, "x": 0.38, "z": 0.24, "twist": 0.46 * shot_side, "lunge": 0.05, "back_lift": 0.0, "side": shot_side}
		"BACKHAND":
			return {"y": 0.40, "x": 0.52, "z": 0.58, "twist": 0.42 * shot_side, "lunge": 0.06, "back_lift": 0.0, "side": shot_side}
		"FLIP":
			return {"y": 0.52, "x": 0.26, "z": 0.24, "twist": 0.32 * shot_side, "lunge": 0.04, "back_lift": 0.0, "side": shot_side}
		_:
			return {"y": 0.44, "x": 0.46, "z": 0.24, "twist": 0.54 * shot_side, "lunge": 0.07, "back_lift": 0.02, "side": shot_side}


## The profile is the bottom of the steel in build_skate(), in metres.
## Rock around the toe on release instead of swinging it through the ice.
const RUNNER := [Vector3(0, 0.010, -0.142), Vector3(0, 0, -0.112),
	Vector3(0, 0, 0.186), Vector3(0, 0.012, 0.211)]


static func runner_drop(frame: Basis) -> float:
	var drop := 0.0
	for point: Vector3 in RUNNER:
		drop = maxf(drop, -(frame * point).y)
	return drop + absf(frame.x.y) * 0.005


## Each foot lands just ahead of the body. The trailing foot finishes its
## push after the opposite blade lands, then folds back under the hip.
func _pose_leg(i: int, dt: float, cycle: float, heading: float, travel_dir: Vector3, arc: float,
		stick_x: float, shot_prof: Dictionary, celly: int, celly_hop: float) -> void:
	var side := 1.0 if i == 0 else -1.0
	var skill := skater.skills
	var c := fposmod(cycle + 0.5 * i, 1.0)
	var outside := maxf(0.0, side * _cross_step)
	var inside := maxf(0.0, -side * _cross_step)
	var opening := 1.0 - smoothstep(1.2, 6.2, skater.velocity.length())
	var reach := (0.88 + 0.12 * _power) * (1.0 - 0.22 * opening)
	# The first strides are shorter and leave the ice sooner. At
	# cruising speed a long ride on one edge precedes the push.
	var push := smoothstep(0.225 - 0.13 * opening, 0.555 - 0.035 * opening, c)
	var release := smoothstep(0.52, 0.67, c)
	var swing := smoothstep(0.605, 0.935, c)
	var land := smoothstep(0.81, 1.0, c)
	var extend := push * (1.0 - swing)
	# The outside skate crosses in front, the inside skate pushes under
	# and behind. Separate their paths in depth even at full lean.
	var plant := Vector2(0.082 - 0.285 * outside, 0.102 + 0.14 * outside)
	var load := Vector2(0.11 - 0.19 * outside, -0.045)
	var thrust := Vector2(0.63 - 0.93 * inside, -0.54 - 0.095 * inside) * reach
	var recovery := Vector2(0.035 - 0.17 * outside, -0.025 + 0.175 * outside)
	var spot := plant.lerp(load, smoothstep(0, 0.27, c)).lerp(thrust, push)
	spot.y -= 0.105 * release
	# Keep the recovering blade tucked in behind the knee until it
	# clears the load-bearing boot, then bring it through toe first.
	spot.x -= 0.085 * release * (1.0 - inside)
	spot = spot.lerp(recovery, swing).lerp(plant, land)
	# Raise heel first. Swing the knee forward only after the push is over.
	var air := smoothstep(0.56, 0.76, c) * (1.0 - smoothstep(0.76, 1.0, c))
	var toe_flex := smoothstep(0.46, 0.68, c) * (1.0 - smoothstep(0.68, 0.91, c))
	var lift := air * (0.085 + 0.052 * _power + 0.10 * outside + 0.025 * opening)

	# Alternate supporting and sculling legs on backward C cuts.
	var cut := sin(PI * c)
	var sweep := cut * cut
	spot = spot.lerp(Vector2(0.145 + 0.31 * sweep, 0.145 * sin(TAU * c)), _back)
	lift *= 1.0 - _back
	extend *= 1.0 - _back
	toe_flex *= (1.0 - _back) * _drive

	# Two-foot glide stance widened for blocks, stops, through-the-legs, protect, hits, and salutes.
	var stance_w := 0.20 + 0.20 * _block_pose + 0.09 * _stop + 0.10 * _protect + 0.09 * _bump
	if skill.move == SkateSkills.Move.LEGS:
		stance_w += 0.16 * arc
	elif skill.move == SkateSkills.Move.SPIN:
		stance_w -= 0.05 * arc
	if _cheer > 0.0 and celly == 2:
		stance_w += 0.10 * _cheer
	var stance := Vector2(stance_w, side * (_edge * 0.36 + 0.125 * _coast) * (1.0 - _stop))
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

	# Open the toe through the power stroke, then close it before landing.
	# Roll onto the inside edge for a push and both edges for a turn.
	var splay := 0.38 + 0.24 * opening
	var toe_arc := smoothstep(0.17 - opening * 0.12, 0.40, c) * (1.0 - smoothstep(0.43, 0.685, c))
	var toe_out := side * (0.055 + splay * toe_arc * _drive * (1.0 - _back) * (1.0 - 1.38 * inside))
	toe_out += side * (_back * sin(TAU * c) * 0.35 - air * 0.13 * (1.0 - _back)) * _drive
	toe_out += -_cross_step * 0.18 * _drive + extra_yaw
	var yaw := heading + toe_out
	var across := travel_dir.rotated(Vector3.UP, -yaw).x
	var roll := side * 0.37 * extend * (1.0 - 1.65 * inside) - _edge * 0.80
	roll += across * 0.36 * _stop + extra_roll
	var pitch := toe_flex * (0.38 + 0.23 * _power) + extra_pitch
	var skate := _skates[i]
	skate.rotation = Vector3(pitch, yaw, roll)
	var foot := Vector3(side * spot.x, 0.0, spot.y).rotated(Vector3.UP, heading)
	foot += travel_dir * 0.17 * _stop
	foot.y = lift + runner_drop(skate.basis)
	# Solve reach with the actual rotated ankle. Clamping the sole instead
	# stretches the shin when the boot rolls or rises onto its toe.
	var hip := _lean.transform * Vector3(side * HIP_HALF_WIDTH, 0, 0)
	var offset := skate.basis * (Vector3.UP * ANKLE)
	var span := foot + offset - hip
	var horizontal := span.slide(Vector3.UP)
	var max_reach := sqrt(maxf(0.0, pow(THIGH + SHIN - 0.004, 2) - span.y * span.y))
	foot += horizontal.limit_length(max_reach) - horizontal

	# Steer the running edge along its actual track, including rotation of
	# the whole body. A hockey stop deliberately skids across the track.
	var world := to_global(foot)
	var target := 0.0
	if _previous_foot[i].is_finite() and dt > 0.0 and dt < 0.1:
		var velocity := (global_basis.inverse() * (world - _previous_foot[i]) / dt).slide(Vector3.UP)
		var along := velocity.rotated(Vector3.UP, -yaw)
		var steady := smoothstep(1.0, 3.8, absf(along.z)) * (1.0 - smoothstep(13, 19, velocity.length()))
		# A blade can run backwards on the same edge.
		target = clampf(atan2(along.x * signf(along.z), absf(along.z)), -0.44, 0.44) * steady
	var loaded := (1.0 - smoothstep(0.0, 0.045, lift)) * (1.0 - smoothstep(0.02, 0.34, _stop))
	loaded *= (1.0 - _fall_sprawl) * (1.0 - _cheer) * smoothstep(1.0, 3.5, skater.velocity.length())
	_tracking[i] = lerpf(_tracking[i], target * loaded, 1.0 - exp(-52.0 * dt))
	var correction := _tracking[i]
	skate.rotation.y = yaw + correction
	offset = skate.basis * (Vector3.UP * ANKLE)
	horizontal = (foot + offset - hip).slide(Vector3.UP)
	foot += horizontal.limit_length(max_reach) - horizontal
	skate.position = foot
	_previous_foot[i] = skate.global_position
	var ankle := foot + offset
	var knee_yaw := heading + (toe_out + correction) * 0.74 + side * (0.09 + _block_pose * 0.65) + _edge * 0.55
	var knee := _solve_joint(hip, ankle, THIGH, SHIN, FORWARD.rotated(Vector3.UP, knee_yaw))
	_place(_thighs[i], hip, knee, THIGH)
	_place(_shins[i], knee, ankle, SHIN)
	var cutting := lift < 0.005 and skater.down <= 0.0 and celly_hop < 0.01
	_leave_mark(i, cutting)
	# Only the loaded edge sheds chips. Leave them in world space after
	# the blade rolls onto its toe so they settle into the carved track.
	if cutting and extend > 0.73 and _stop < 0.1 and not skater.frozen:
		var edge := foot + skate.basis.z * 0.13
		_shavings.position = Vector3(edge.x, 0.014, edge.z)
		_shavings.direction = Vector3(side * (1.0 - 2.0 * inside), 0.68, -0.55).rotated(Vector3.UP, heading)
		_shedding = true


func _update_stick_and_arms(dt: float, stick_x: float, weight: float, speed: float, chest_yaw: float,
		shot_prof: Dictionary, celly: int, celly_t: float) -> void:
	var skill := skater.skills
	var carrying := skater.puck != null
	# Striding hard with nothing else for the stick to do, it is carried out in front.
	var quiet := not skater.is_charging() and not skater.frozen \
		and skater._poke_time <= 0.0 and not skill.blocking and not skill.vision \
		and skill.defend.length() < 0.3 and skill.lift <= 0.0 and skill.stick_lock <= 0.0 \
		and _cheer < 0.01 and skater.down <= 0.0
	var free := quiet and not carrying
	var busy := maxf(maxf(_load, _finish), maxf(_pass_load, maxf(_pass_follow, _catch)))
	var hard := (1.0 - smoothstep(0.05, 0.4, busy)) * smoothstep(0.25, 0.85, _drive) * (1.0 - _back)
	_stick_out = lerpf(_stick_out, float(free) * hard, 1.0 - exp(-12.0 * dt))
	var with_puck := quiet and carrying and skill.move == SkateSkills.Move.NONE
	_rush = lerpf(_rush, float(with_puck) * hard * (1.0 - _protect), 1.0 - exp(-12.0 * dt))
	_stick_idle = _stick_idle + dt if free and busy < 0.1 else 0.0
	# How far off the puck is. Nothing when it is on its way to this skater.
	var puck_away := 0.0
	var loose := skater._free_puck
	if loose != null and loose.pass_target != skater:
		puck_away = loose.global_position.distance_to(skater.global_position)
	var target := skater.blade_local() / visual_scale
	# The blade rides with the hips and leads. The lead is gone by the time the
	# puck is in reach, so the blade is about where the game has it.
	var lead := STRIDE_BLADE_AHEAD * smoothstep(STRIDE_BLADE_NEAR.x, STRIDE_BLADE_NEAR.y, puck_away)
	target += Vector3(_lean.position.x, 0, lead) * _stick_out
	if carrying:
		target = to_local(skater.puck.render_position())
	if skill.move == SkateSkills.Move.KICK:
		target = target.lerp(Vector3(skill.side * 0.52, 0, 1.08), sin(PI * skill.progress))

	# Distinct shot wind-up, follow-through, pass sweep, saucer scoop, catch give, poke & stick lift.
	var charging_bh := skater.is_charging() and skater.deke * skater.stick_side < -0.35
	var slap := 0.0 if charging_bh else smoothstep(0.55, 1.0, _load)
	var is_slap := skill.shot in ["SLAP", "ONE-TIMER", "CANNON"]
	var is_saucer := skill.pass_kind == Skater.Pass.SAUCER
	var pass_y := (0.28 if is_saucer else 0.08) * _pass_follow
	var shot_y := _finish * float(shot_prof["y"]) + slap * 0.46
	var lift_y := maxf(_lift * 0.85, _stick_lock * 1.15)
	target.y = maxf(lift_y, maxf(shot_y, pass_y))
	target.x += stick_x * (0.22 * slap - _finish * float(shot_prof["x"]) * float(shot_prof["side"]))
	target.x += stick_x * (0.09 * _pass_load - 0.22 * _pass_follow - 0.26 * _stick_lock)
	target.z += -0.14 * slap + float(shot_prof["z"]) * _finish - 0.16 * _pass_load + 0.30 * _pass_follow
	target.z += -0.14 * _catch + 0.22 * _poke + 0.14 * _lift
	# Stay tight to a carried puck, without ever snapping onto it.
	var blade_rate := 48.0 if carrying else (40.0 if _finish > 0.15 else 21.0)
	_blade_pos = _blade_pos.lerp(target, 1.0 - exp(-blade_rate * dt))

	var hips := _lean.position
	var body := _lean.transform * _upper.transform
	var reach := stick_x * weight * _one_hand
	var roll := 0.043 * reach + 0.045 * _finish - 0.031 * _load
	var top_shoulder := body * Vector3(-stick_x * _shoulder_width, SHOULDER_UP + 0.014 * reach, roll)
	var low_shoulder := body * Vector3(stick_x * _shoulder_width, SHOULDER_UP - 0.014 * reach, -roll)

	# Carry the knob in front of the top-hand hip. Bring it across the body
	# on the backhand, and out in front of the jersey to shoot.
	var backhand := smoothstep(-0.10, 0.60, -stick_x * _blade_pos.x)
	var close := 1.0 - smoothstep(0.5, 0.95, Vector2(_blade_pos.x, _blade_pos.z).length())
	var thru_legs := sin(PI * skill.progress) if skill.move == SkateSkills.Move.LEGS else 0.0
	var shooting := smoothstep(0.0, 0.35, maxf(_load, _finish))
	var slap_fin := _finish if is_slap else 0.0
	var grip := Vector3(
		-stick_x * (0.30 - 0.07 * shooting + 0.12 * backhand * (1.0 - _finish) * (1.0 - _rush) - 0.08 * slap - 0.04 * slap_fin + 0.08 * _poke - RUSH_INSIDE * _rush) + 0.025 * weight,
		0.085 + 0.07 * backhand + 0.10 * _load + 0.24 * slap + 0.12 * _finish + 0.18 * slap_fin - 0.08 * _block_pose + 0.12 * close
			- 0.10 * thru_legs + 0.14 * _lift + 0.10 * _stick_lock + 0.05 * _pass_follow,
		0.28 - TOP_HIP * (1.0 - shooting) * (1.0 - backhand) * (1.0 - _poke)
			+ 0.12 * shooting + 0.08 * backhand + 0.08 * _drive + 0.08 * slap + 0.085 * _finish - 0.06 * slap_fin - 0.05 * _catch + 0.16 * _poke - 0.08 * thru_legs
			+ STRIDE_KNOB_AHEAD * _stick_out)
	_grip = _grip.lerp(grip, 1.0 - exp(-16.0 * dt))
	var top := hips + _grip.rotated(Vector3.UP, chest_yaw)
	# Leaning into a turn carries the shoulders off to one side of the hips, and
	# the hands go with them.
	var across := Vector3.RIGHT.rotated(Vector3.UP, chest_yaw)
	top += across * ((top_shoulder + low_shoulder) * 0.5 - hips).dot(across) * STRIDE_LEAN * _stick_out
	# Any grounded two-handed puck-handling pose (rushing, backhand, puck
	# protect, or grounded dekes) keeps the top hand on the ring the stick's
	# length allows around the blade, instead of letting the shaft go vertical
	# and drive the knob up above the head.
	_rush_fore = _rush * (1.0 - backhand)
	_rush_tight = 0.0
	var in_deke := float(skill.move != SkateSkills.Move.NONE and skill.move != SkateSkills.Move.FAKE_SHOT)
	var want_ring := maxf(_rush, maxf(backhand, maxf(_protect, in_deke)))
	want_ring *= float(carrying and not skater.frozen and _cheer < 0.01 and _fall_sprawl < 0.01 and _poke < 0.05)
	want_ring *= 1.0 - smoothstep(0.06, 0.24, _blade_pos.y)
	want_ring *= 1.0 - maxf(_finish, maxf(slap, _pass_follow))
	var ring_rate := 18.0 if want_ring > _stick_ring else 10.0
	_stick_ring = lerpf(_stick_ring, want_ring, 1.0 - exp(-ring_rate * dt))
	_elbow_pull = maxf(_stick_ring, maxf(maxf(_load, _finish), _pass_follow))
	if _stick_ring > 0.001:
		var ahead := FORWARD.rotated(Vector3.UP, chest_yaw)
		var aim := (_blade_pos - top).slide(Vector3.UP).normalized()
		var seat := _blade_pos - aim * 0.13 - hips
		var seat_x := seat.dot(across)
		var seat_z := seat.dot(ahead)
		# Standing upright the shoulder sits higher; cap hang so the stick still
		# lies at a natural angle instead of standing vertically on a backhand.
		var hang := minf(top_shoulder.y - RUSH_HANG - HEEL_HEIGHT, lerpf(0.95, 1.05, _drive))
		var flat := sqrt(maxf(0.04, TOP_GRIP * TOP_GRIP - hang * hang))
		var chest_mid := (top_shoulder + low_shoulder) * 0.5 - hips
		var body_x := chest_mid.dot(across)
		var shoulder_x := (top_shoulder - hips).dot(across)
		var shoulder_z := (top_shoulder - hips).dot(ahead)
		var back := shoulder_z - RUSH_BEHIND - 0.10 * _protect * backhand
		var home_x := (top - hips).dot(across)
		# Follow the leaning shoulder inward when turning into a wide forehand
		# carry, shifting the jersey clearance check with the leaning chest.
		var wide_in := clampf(stick_x * _edge, 0.0, 1.0) * smoothstep(0.25, 0.75, skater.deke * skater.stick_side)
		home_x = lerpf(home_x, shoulder_x - stick_x * 0.04, wide_in * 0.90)
		var home_z := shoulder_z - RUSH_HOME
		_rush_tight = clampf((flat - Vector2(home_x - seat_x, home_z - seat_z).length() - 0.10) / 0.10, 0.0, 1.0) * _stick_ring
		# The spots the stick's length allows lie on a ring round the blade.
		# Try them a step at a time either side of the one straight toward
		# the hand's place, then close in on the best by halves.
		var best := atan2(home_z - seat_z, home_x - seat_x)
		var middle := best
		var low := INF
		for step in 21:
			var at := middle + (step - 10) * 0.1
			var cost := _rush_spot_cost(seat_x + cos(at) * flat - body_x * wide_in, seat_z + sin(at) * flat, home_x - body_x * wide_in, home_z)
			if cost < low:
				low = cost
				best = at
		var swing := 0.1
		for narrowing in 6:
			swing *= 0.5
			middle = best
			for way in 2:
				var at := middle + swing * (2.0 * way - 1.0)
				var cost := _rush_spot_cost(seat_x + cos(at) * flat - body_x * wide_in, seat_z + sin(at) * flat, home_x - body_x * wide_in, home_z)
				if cost < low:
					low = cost
					best = at
		# Stopped short of going behind the shoulder, the hand is nearer the
		# blade than the stick is long, and the knob rises to make up for it.
		var spot := hips + across * (seat_x + cos(best) * flat) + ahead * maxf(seat_z + sin(best) * flat, back)
		top = top.lerp(Vector3(spot.x, top.y, spot.z), _stick_ring)
	# Keep the knob down beside the hip on a backhand follow-through so the
	# stick spans forward to the lifted blade instead of standing vertically.
	if skill.shot == "BACKHAND":
		top += Vector3(0.0, -0.06, -0.06) * _finish

	var reach_out := (_blade_pos - top).slide(Vector3.UP)
	var natural := reach_out.normalized() if reach_out.length() > 0.05 else FORWARD
	_fore = lerpf(_fore, clampf(stick_x * (_blade_pos.x - top.x) / 0.3, -1.0, 1.0), 1.0 - exp(-18.0 * dt))
	var toe := (natural + Vector3(stick_x * _fore * 0.14, 0, 0)).normalized()
	toe = toe.lerp(FORWARD, 0.6 * _finish).normalized()
	var face := Vector3.UP.cross(toe) * (-stick_x * _fore)
	var heel := _blade_pos - toe * (0.13 - RUSH_SEAT * _rush_tight) - face * (0.09 if carrying else 0.0)
	heel.y += HEEL_HEIGHT
	# Carried out in front, the stick rides where the hands hold it. The blade
	# slides out and back as the hips sink and rise through the stride. Held to
	# one spot on the ice it would shove the top hand up into the shoulder.
	var ride_drop := top.y - HEEL_HEIGHT
	var ride_out := (heel - top).slide(Vector3.UP).normalized() * sqrt(maxf(0.0, TOP_GRIP * TOP_GRIP - ride_drop * ride_drop))
	var ride := top + ride_out + Vector3.DOWN * ride_drop
	var riding := _stick_out * (1.0 - smoothstep(0.0, 0.08, heel.y - HEEL_HEIGHT))
	heel = heel.lerp(ride, riding)

	# Skating hard without the puck the bottom hand comes off.
	var pumping := free and _stick_idle > ONE_HAND_SETTLE and puck_away >= 5.0 and _drive > 0.5 and speed > 3.0
	_one_ramp = move_toward(_one_ramp, float(pumping), dt * (2.6 if pumping else 4.5))
	_one_hand = smoothstep(ONE_HAND_CARRY_FROM, 1.0, _one_ramp)
	var top_swing := stick_x * weight
	var knob_free := ONE_HAND_KNOB + ONE_HAND_SWING * Vector3(-top_swing, top_swing, top_swing)
	knob_free.x *= _shoulder_width / SHOULDER_HALF_WIDTH
	# The hand leans into a turn with the body, about the same line the body rolls on.
	var top_free := hips + Vector3(-stick_x * knob_free.x, knob_free.y, knob_free.z).rotated(Vector3.UP, chest_yaw) \
		.rotated(body.basis.z.normalized(), _upper.rotation.z * ONE_HAND_LEAN)
	# The blade skims the ice out in front and slides ahead and back with the
	# hand. Held to one spot it would lift and dip as the hand swung.
	var aim := Vector3(stick_x * ONE_HAND_BLADE_AIM.x, 0.0, ONE_HAND_BLADE_AIM.y) - top_free
	var drop := top_free.y - HEEL_HEIGHT - ONE_HAND_BLADE_UP
	var heel_free := top_free + aim.slide(Vector3.UP).normalized() * sqrt(maxf(0.0, TOP_GRIP * TOP_GRIP - drop * drop)) + Vector3.DOWN * drop
	var free_hand := hips + Vector3(stick_x * 0.35 + 0.08 * top_swing, 0.035 + 0.22 * top_swing * top_swing, 0.205 - 0.47 * top_swing).rotated(Vector3.UP, chest_yaw)
	heel = heel.lerp(heel_free, _one_hand)
	top = top.lerp(top_free, _one_hand)

	var release := smoothstep(0.0, ONE_HAND_LET_GO, _one_ramp)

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

	var spacing := 0.375 + 0.13 * _load - 0.11 * backhand - 0.04 * _finish + 0.04 * _pass_load - STRIDE_HANDS_IN * _stick_out
	# A stick that rides with the hands lies as flat as they hold it.
	var flattest := lerpf(SHAFT_LOW, minf(SHAFT_LOW, asin(clampf(ride_drop / TOP_GRIP, 0.0, 1.0))), riding)
	flattest = lerpf(flattest, deg_to_rad(RUSH_SHAFT_LOW), maxf(_stick_ring, maxf(_finish, _pass_follow)))
	var horizontal := ((top - heel) / TOP_GRIP).slide(Vector3.UP).limit_length(cos(flattest))
	# Let the knob travel out to the top-hand side when the puck moves in.
	# A vertical shaft lifts the heel and drives the upper glove into the chin.
	var carry := _drive * (1.0 - backhand) * (1.0 - smoothstep(0.0, 0.25, maxf(_load, _finish)))
	carry *= 1.0 - maxf(_one_hand, maxf(_cheer, _fall_sprawl))
	var spread := sqrt(maxf(0.0, pow(cos(STICK_LIE), 2) - horizontal.z * horizontal.z))
	spread = maxf(spread, -stick_x * horizontal.x)
	horizontal.x = lerpf(horizontal.x, -stick_x * spread, carry * smoothstep(0.05, 0.32, -stick_x * horizontal.x))
	var planted := horizontal + Vector3.UP * sqrt(1.0 - horizontal.length_squared())
	var lift := maxf(maxf(_one_hand, maxf(_fall_sprawl, _cheer)), smoothstep(0.0, 0.30, heel.y - HEEL_HEIGHT))
	var along := planted.slerp((top - heel).normalized(), lift)
	var both := along
	var top_reach := UPPER_ARM + FOREARM - 0.01 - 0.02 * backhand - 0.08 * _fall_sprawl
	var low_reach := ARM_REACH - 0.02 * backhand - 0.07 * thru_legs
	for step in 4:
		both = _clear_axis(heel, both, top_shoulder, TOP_GRIP, 0.26, Vector3(stick_x, -0.4, 0.5))
		both = _reach_axis(heel, both, low_shoulder, TOP_GRIP - spacing + 0.10, low_reach)
		both = _reach_axis(heel, both, top_shoulder, TOP_GRIP, top_reach)
	var single := _clear_axis(heel, along, top_shoulder, TOP_GRIP, 0.26, Vector3(stick_x, -0.4, 0.5))
	single = _clear_axis(heel, single, top_shoulder, TOP_GRIP + 0.08, 0.20, Vector3(stick_x, -0.4, 0.5))
	single = _reach_axis(heel, single, top_shoulder, TOP_GRIP, top_reach)
	along = both.lerp(single, release).normalized()
	if _fall_sprawl > 0.0:
		along = _clear_axis(heel, along, top_shoulder, TOP_GRIP + 0.08, 0.18, Vector3(stick_x, -0.4, 0.5))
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
	_pose_top_hand(dt, top_index, -stick_x, top_shoulder)
	_pose_lower_hand(dt, 1 - top_index, stick_x, low_shoulder, lower_hand, release)


## Real pro / foosball top-hand grip: wrist enters the knob end at an ulnar
## tilt (~52 deg), padded back of the glove faces forward/out (palm hidden
## behind/on top of the knob), fingers wrap over the front and curl under,
## and the thumb runs down the shaft toward the blade.
func _pose_top_hand(dt: float, i: int, side: float, shoulder: Vector3) -> void:
	var hand := _shaft.transform * (Vector3.UP * TOP_GRIP)
	# A folded arm draws its shoulder back and a little up, as a real one does,
	# which leaves the elbow room behind the ribs.
	var folded := 1.0 - smoothstep(0.30, 0.46, shoulder.distance_to(hand))
	shoulder += (_lean.basis * _upper.basis) * (Vector3(0.0, 0.3, -1.0).normalized() * TOP_SHOULDER_BACK * folded)
	var target := _overhand_angle(side, shoulder, hand)
	var angle := move_toward(_grip_roll[i], target, 18.0 * dt)
	_grip_roll[i] = angle
	var grip := _overhand_basis(angle)
	var wrist_local := Vector3(side * TOP_WRIST.x, TOP_WRIST.y, TOP_WRIST.z)
	var wrist := Transform3D(grip, hand) * wrist_local
	var pole := _top_elbow(side, shoulder, wrist, grip * Vector3(side * TOP_CUFF.x, TOP_CUFF.y, TOP_CUFF.z)).normalized()
	# A folded arm can ask for the elbow on the other side from one frame to the
	# next. Swing it there instead of letting it jump.
	var line := (wrist - shoulder).normalized()
	var last := _top_pole.slide(line)
	if last.length_squared() > 0.01:
		last = last.normalized()
		var turn := last.angle_to(pole)
		if turn > TOP_ELBOW_RATE * dt:
			pole = last.slerp(pole, TOP_ELBOW_RATE * dt / turn).normalized()
	_top_pole = pole
	_pose_arm_at(i, shoulder, hand, grip, wrist_local, pole)


## How badly a spot suits the top hand when rushing the puck: how far across
## the body from its place beside the hip, how far ahead of or behind it, and
## how deep in the jersey. Across and ahead are measured from the hips.
func _rush_spot_cost(x: float, z: float, home_x: float, home_z: float) -> float:
	var inside := maxf(0.0, 1.0 - Vector2(x / RUSH_BODY_WIDE, (z - RUSH_BODY_AHEAD) / RUSH_BODY_DEEP).length()) * 0.25
	return RUSH_ACROSS * (x - home_x) * (x - home_x) + (z - home_z) * (z - home_z) + 400.0 * inside * inside


## Which way the top elbow bends. It hangs behind the ribs, out far enough to
## clear the jersey and low enough that the forearm drops into the knob. It
## leans toward the way the glove's cuff opens, so the wrist is not asked to
## bend further than a wrist can.
func _top_elbow(side: float, shoulder: Vector3, wrist: Vector3, cuff: Vector3) -> Vector3:
	var span := wrist - shoulder
	var hang := Vector3(side * 0.55, -0.45, -0.75)
	var dist := minf(span.length(), UPPER_ARM + FOREARM - 0.002)
	if dist < 0.05:
		return hang
	var dir := span / span.length()
	var foot := (UPPER_ARM * UPPER_ARM + dist * dist - FOREARM * FOREARM) / (2.0 * dist)
	var radius := sqrt(maxf(0.0, UPPER_ARM * UPPER_ARM - foot * foot))
	var rest := hang.slide(dir)
	if radius < 0.02 or rest.length_squared() < 0.0001:
		return rest
	rest = rest.normalized()
	# The elbow can sit anywhere on a ring around the line from shoulder to
	# wrist. Weigh places all the way round it and take the best, so no rule
	# can flip the elbow across the arm as the hand moves. A straighter arm
	# has less elbow to place, and is asked for less room.
	#
	# A place on the ring is rest * cos + turned * sin, so everything weighed
	# is a number times cos plus a number times sin. Work those numbers out
	# once: this runs for every skater on every frame.
	var turned := dir.cross(rest)
	var centre := shoulder + dir * foot
	var aim := (wrist + cuff * FOREARM - centre).slide(dir).normalized()
	var across := (_lean.basis * _upper.basis).x * side
	var pull := TOP_CUFF_PULL + RUSH_CUFF_PULL * _elbow_pull
	var lean_c := 1.0 + pull * aim.dot(rest)
	var lean_s := pull * aim.dot(turned)
	var out_0 := (centre - shoulder).dot(across) - TOP_ELBOW_OUT * minf(radius / 0.22, 1.0)
	var out_c := radius * rest.dot(across)
	var out_s := radius * turned.dot(across)
	# When a shot, pass or high carry lifts the hand toward shoulder height,
	# let the elbow rise with it instead of pinning it underneath the wrist.
	var hand_up := smoothstep(shoulder.y - TOP_ELBOW_DROP - 0.05, shoulder.y - 0.02, wrist.y)
	var drop_cap := lerpf(shoulder.y - TOP_ELBOW_DROP, shoulder.y + 0.08, hand_up)
	var ceiling := minf(drop_cap, wrist.y + TOP_ELBOW_OVER)
	# Rushing the puck with the hand drawn back beside the hip, the elbow
	# points back behind the ribs, where it may ride higher.
	var heading := (_lean.basis * _upper.basis).z.slide(Vector3.UP).normalized()
	ceiling += RUSH_ELBOW_OVER * clampf((RUSH_ELBOW_FROM - span.dot(heading)) / 0.10, 0.0, 1.0) * _stick_ring
	var floor_y := minf(wrist.y - TOP_ELBOW_UNDER, ceiling)
	var up_c := radius * rest.y
	var up_s := radius * turned.y
	var best := 0
	var low := INF
	for step in ELBOW_STEPS:
		var c := ELBOW_COS[step]
		var n := ELBOW_SIN[step]
		var jammed := minf(0.0, out_0 + out_c * c + out_s * n)
		var height := centre.y + up_c * c + up_s * n
		var off := maxf(0.0, height - ceiling) + maxf(0.0, floor_y - height)
		var cost := 900.0 * (jammed * jammed + off * off) - lean_c * c - lean_s * n
		if cost < low:
			low = cost
			best = step
	# The true best lies between the places tried, and often hard against one of
	# the limits, where the cost turns a corner. Close in on it by halves, so the
	# elbow rests on the limit and moves smoothly as the hand does.
	var angle := TAU * best / ELBOW_STEPS
	var reach := TAU / ELBOW_STEPS
	for narrowing in ELBOW_NARROW:
		reach *= 0.5
		var middle := angle
		for way in 2:
			var at := middle + reach * (2.0 * way - 1.0)
			var c := cos(at)
			var n := sin(at)
			var jammed := minf(0.0, out_0 + out_c * c + out_s * n)
			var height := centre.y + up_c * c + up_s * n
			var off := maxf(0.0, height - ceiling) + maxf(0.0, floor_y - height)
			var cost := 900.0 * (jammed * jammed + off * off) - lean_c * c - lean_s * n
			if cost < low:
				low = cost
				angle = at
	return rest * cos(angle) + turned * sin(angle)


## Keep the sliding hand on the same side of the shaft as the top palm.
func _pose_lower_hand(dt: float, i: int, side: float, shoulder: Vector3, hand: Vector3, release: float) -> void:
	var pole := Vector3(side * 0.72, -0.35, -0.78)
	var elbow := _solve_joint(shoulder, hand, UPPER_ARM, FOREARM + WRIST_TO_GRIP, pole)
	var span := hand - elbow
	var reach := span.normalized() if span.length_squared() > 0.000001 else FORWARD
	var grip := _palm_up(dt, i, side, reach, false)
	if release > 0.0:
		var thumb := Vector3.UP.slide(reach)
		if thumb.length_squared() < 0.001:
			thumb = FORWARD.slide(reach)
		thumb = thumb.normalized()
		var across := -side * reach
		var free_grip := Basis(across, thumb, across.cross(thumb)).orthonormalized()
		grip = grip.slerp(free_grip, release)
	_pose_arm(i, side, shoulder, hand, grip, pole)


## Overhand / foosball roll around the shaft for the top hand.
## At angle = 0 the back of the glove faces +shaft.z (up/forward). Positive
## side * angle rolls the back of the glove outward toward the top-hand side
## (opening the blade on a backhand); rolling toward 0 closes the blade on a
## forehand shot follow-through.
func _overhand_angle(side: float, shoulder := Vector3.ZERO, hand := Vector3.ZERO) -> float:
	var shaft := _shaft.basis
	var back := 1.0 - smoothstep(-0.20, 0.28, shaft.y.x * side)
	var base := lerpf(0.60, 0.32, back) - 0.28 * _finish * (1.0 - back)
	if _elbow_pull > 0.001 and shoulder != hand:
		# Sample legal overhand roll angles around the shaft and pick the one
		# whose cuff lines up best with the constrained forearm.
		var wrist_local := Vector3(side * TOP_WRIST.x, TOP_WRIST.y, TOP_WRIST.z)
		var cuff_local := Vector3(side * TOP_CUFF.x, TOP_CUFF.y, TOP_CUFF.z).normalized()
		var best_a := base
		var best_dot := -INF
		for step in 5:
			var a := -0.25 + step * 0.27
			var ang := side * a
			var b_dir := shaft.z * cos(ang) + shaft.x * sin(ang)
			if b_dir.y < 0.24 or b_dir.dot(shaft.z) < 0.56:
				continue
			var grip := _overhand_basis(ang)
			var w := Transform3D(grip, hand) * wrist_local
			var c_world := grip * cuff_local
			var pole := _top_elbow(side, shoulder, w, c_world).normalized()
			var elb := _solve_joint(shoulder, w, UPPER_ARM, FOREARM, pole)
			var d := (elb - w).normalized().dot(c_world)
			if d > best_dot:
				best_dot = d
				best_a = a
		base = lerpf(base, best_a, _elbow_pull)
	return side * base


func _overhand_basis(angle: float) -> Basis:
	var shaft := _shaft.basis
	var back := shaft.z * cos(angle) + shaft.x * sin(angle)
	var across := -shaft.x * cos(angle) + shaft.z * sin(angle)
	return Basis(across, -shaft.y, back)


## The shaft frame's +Z is the projection of up onto the cross section.
## Start the lower glove with its palm on that axis and roll toward the
## forearm within the lower half of the shaft, keeping knuckles below it.
func _palm_up_angle(hand_side: float, reach: Vector3, top: bool) -> float:
	var shaft := _shaft.basis
	var shot := hand_side if top else -hand_side
	var back := 1.0 - smoothstep(-0.20 if top else -0.40, 0.28 if top else 0.35, shaft.y.x * shot)
	var lim := lerpf(0.96, 1.24, back)
	return clampf(atan2(hand_side * shaft.z.dot(reach), -hand_side * shaft.x.dot(reach)), -lim, lim)


func _palm_up_basis(angle: float) -> Basis:
	var shaft := _shaft.basis
	var across := shaft.x * cos(angle) - shaft.z * sin(angle)
	return Basis(across, -shaft.y, across.cross(-shaft.y))


func _palm_up(dt: float, i: int, hand_side: float, reach: Vector3, top: bool) -> Basis:
	var target := _palm_up_angle(hand_side, reach, top)
	var angle := move_toward(_grip_roll[i], target, 18.0 * dt)
	_grip_roll[i] = angle
	return _palm_up_basis(angle)


func _pose_arm(i: int, hand_side: float, shoulder: Vector3, hand: Vector3, grip: Basis, pole: Vector3) -> void:
	_pose_arm_at(i, shoulder, hand, grip, Vector3(hand_side * WRIST_TO_GRIP, -0.005, 0.030), pole)


func _pose_arm_at(i: int, shoulder: Vector3, hand: Vector3, grip: Basis, wrist_local: Vector3, pole: Vector3) -> void:
	_gloves[i].transform = Transform3D(grip, hand)
	var wrist := _gloves[i].transform * wrist_local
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


## Keep the knob from jamming straight back into the shoulder socket when a
## follow-through brings the blade up close to the body.
func _clear_axis(heel: Vector3, along: Vector3, shoulder: Vector3, distance: float, clearance: float, fallback: Vector3) -> Vector3:
	var delta := shoulder - heel
	var length := delta.length()
	if length < 0.001:
		return along
	var axis := delta / length
	var cosine := (length * length + distance * distance - clearance * clearance) / (2.0 * length * distance)
	if along.dot(axis) <= cosine or cosine <= -1.0:
		return along
	if cosine >= 1.0:
		return along
	var tangent := along.slide(axis)
	if tangent.length_squared() < 0.0004:
		tangent = fallback.slide(axis)
	if tangent.length_squared() < 0.0001:
		tangent = _basis_along(axis).z
	return (axis * cosine + tangent.normalized() * sqrt(maxf(0.0, 1.0 - cosine * cosine))).normalized()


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
			_spray.position = Vector3(0, 0.08, 0)
			var fall_dir := Vector3(skater.fall.x, 0.0, skater.fall.y)
			if fall_dir.length_squared() > 0.01:
				_spray.global_basis = Basis.looking_at(fall_dir.normalized(), Vector3.UP)
			_spray.initial_velocity_max = 3.2
			_spray.spread = 52.0
		else:
			var leading := 0 if skater.velocity.dot(_skates[0].global_position - _skates[1].global_position) > 0 else 1
			var foot := _skates[leading].position
			_spray.position = Vector3(foot.x, 0.055, foot.z)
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
					puff.pos = _head.to_global(Vector3(0.0, 0.08, 0.127))
					puff.vel = skater.velocity * 0.30 + fwd * 0.99 + Vector3(0.0, 0.34, 0.0)
					puff.age = 0.0
					puff.life = lerpf(0.72, 0.96, clampf(effort, 0.0, 1.0))
					puff.peak = lerpf(0.15, 0.32, clampf(effort, 0.0, 1.0))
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
	var boot := _skates[i]
	var rock := smoothstep(0.0, 0.24, absf(boot.rotation.x))
	var contact := lerpf(0.04, 0.186 if boot.rotation.x > 0 else -0.112, rock)
	var p := boot.to_global(Vector3(-0.005 * signf(boot.basis.x.y), 0, contact))
	p.y = 0.0
	var moved := p.distance_to(_last_mark[i])
	if skater.frozen or not on_ice or moved > 2.0:
		_last_mark[i] = p
	elif moved > 0.125:
		if _marks != null:
			_marks.add_mark(_last_mark[i], p, 0.025 + 0.21 * skater.scrape, 0.41 + 0.43 * skater.scrape)
		_last_mark[i] = p


func _solve_joint(from: Vector3, to: Vector3, upper: float, lower: float, bend: Vector3) -> Vector3:
	var span := to - from
	var min_dist := maxf(absf(upper - lower) + 0.02, 0.05)
	var dist := clampf(span.length(), min_dist, upper + lower - 0.002)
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


var rig := SkaterRig.new()
var _face_mesh: MeshInstance3D
var _shoulder_width := SHOULDER_HALF_WIDTH
var _original_scale := 1.0


func pose_body() -> void:
	rig.solve(self)


func _control(parent: Node3D) -> Node3D:
	var joint := Node3D.new()
	parent.add_child(joint)
	return joint


func _skin(parts: Dictionary, key: String, origin: int, joints: Array, kind: String) -> Node3D:
	rig.bind(parts[key], origin, joints, kind)
	return _adopt(parts, key, rig)


func _build() -> void:
	_lean = Node3D.new()
	add_child(_lean)
	_upper = Node3D.new()
	_lean.add_child(_upper)

	var model := MODEL.instantiate()
	var parts := {}
	for node in model.find_children("*", "MeshInstance3D", true, false):
		parts[String(node.name)] = node

	_original_scale = visual_scale
	add_child(rig)
	_skin(parts, "torso", SkaterRig.PELVIS, [SkaterRig.PELVIS, SkaterRig.SPINE, SkaterRig.CHEST], "torso")
	var skull := rig.socket(SkaterRig.HEAD)
	_face_mesh = _adopt(parts, "head", skull) as MeshInstance3D
	for label: Label3D in [_numeral, _crest, _nameplate, _captain]:
		label.font = lettering()
		label.pixel_size = 0.0028
		label.outline_size = 9
		label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_upper.add_child(label)
	_numeral.position = Vector3(0, 0.352, -0.159)
	_numeral.rotation.y = PI
	_numeral.font_size = 82
	_nameplate.position = Vector3(0, 0.482, -0.157)
	_nameplate.rotation.y = PI
	_nameplate.font_size = 36
	_nameplate.pixel_size = 0.00215
	_nameplate.outline_size = 8
	_captain.position = Vector3(0.106, 0.466, 0.166)
	_captain.rotation = Vector3(-0.18, 0.24, 0.0)
	_captain.font_size = 40
	_captain.pixel_size = 0.0021
	_captain.outline_size = 8
	_crest.position = Vector3(0, 0.361, 0.169)
	_crest.font_size = 48
	_patch.position = _crest.position
	_patch.pixel_size = 0.00051
	_patch.shaded = true
	_patch.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_patch.double_sided = false
	_patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_upper.add_child(_patch)
	_blink_key = _face_mesh.find_blend_shape_by_name("Blink")
	_blink_in = 1.25 + 0.21 * (skater.number % 11)
	_head = _control(_upper)
	_head.position = Vector3(0.0, NECK_UP, 0.02)
	var contact := PlaneMesh.new()
	contact.size = Vector2(0.37, 0.63)
	contact.center_offset.z = 0.035
	var shade := ShaderMaterial.new()
	shade.shader = preload("res://shaders/skate_contact.gdshader")
	contact.material = shade
	for suffix: String in ["L", "R"]:
		var offset := _thighs.size() * SkaterRig.SIDE
		var thigh := SkaterRig.THIGH + offset
		var shin := SkaterRig.SHIN + offset
		var boot := SkaterRig.BOOT + offset
		var arm := SkaterRig.ARM + offset
		var elbow := SkaterRig.ELBOW + offset
		_thighs.append(_control(self))
		_shins.append(_control(self))
		_skates.append(_control(self))
		_upper_arms.append(_control(self))
		_forearms.append(_control(self))
		_gloves.append(_control(self))
		_skin(parts, "thigh_" + suffix, thigh, [SkaterRig.PELVIS, thigh], "thigh")
		_skin(parts, "shin_" + suffix, shin, [thigh, shin, boot], "shin")
		_skin(parts, "upper_arm_" + suffix, arm, [SkaterRig.CLAVICLE + offset, arm, elbow, SkaterRig.BEND + offset], "arm")
		_adopt(parts, "skate_" + suffix, rig.socket(boot))
		_adopt(parts, "forearm_" + suffix, rig.socket(elbow))
		_sliding_gloves.append(_adopt(parts, "glove_" + suffix, rig.socket(SkaterRig.HAND + offset)))
		var shadow := MeshInstance3D.new()
		shadow.mesh = contact
		shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_skates.back().add_child(shadow)
		var number := Label3D.new()
		number.font = lettering()
		number.font_size = 64
		number.pixel_size = 0.00125
		number.outline_size = 6
		number.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		number.position = Vector3(0.088 if suffix == "L" else -0.088, -0.086, 0)
		number.rotation.y = PI * 0.5 if suffix == "L" else -PI * 0.5
		_upper_arms.back().add_child(number)
		_sleeves.append(number)
		var badge := Sprite3D.new()
		badge.pixel_size = 0.00022
		badge.shaded = true
		badge.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		badge.double_sided = false
		badge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		badge.position = Vector3(0.097 if suffix == "L" else -0.097, -0.016, 0.0)
		badge.rotation = Vector3(0.0, PI * 0.5 if suffix == "L" else -PI * 0.5, 0.0)
		_upper_arms.back().add_child(badge)
		_shoulder_patches.append(badge)
	_shaft = Node3D.new()
	add_child(_shaft)
	_stick_mesh = _adopt(parts, "stick", _shaft)
	_knob_glove = _adopt(parts, "glove_top", _sliding_gloves[0].get_parent())
	for gear: String in SkaterLook.HEAD_GEAR:
		_gear[gear] = _adopt(parts, gear, skull)
	for gear: String in SkaterLook.BODY_GEAR:
		if gear == "flannel":
			_gear[gear] = _skin(parts, gear, SkaterRig.PELVIS, [SkaterRig.PELVIS, SkaterRig.SPINE, SkaterRig.CHEST], "torso")
		else:
			_gear[gear] = _adopt(parts, gear, _upper)
	for part: MeshInstance3D in [_face_mesh, _gear["beard"], _gear["mustache"]]:
		for map_pair: Array in [
			["Exhale", _exhale_keys], ["Cheer", _cheer_keys],
			["Grimace", _grimace_keys], ["Strain", _strain_keys], ["Smirk", _smirk_keys],
		]:
			var key := part.find_blend_shape_by_name(map_pair[0])
			if key >= 0:
				(map_pair[1] as Dictionary)[part] = key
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
	_badge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
	_action.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
	flake.radius = 0.014
	flake.height = 0.027
	flake.radial_segments = 6
	flake.rings = 3
	var flake_mat := StandardMaterial3D.new()
	flake_mat.albedo_color = Color(0.96, 0.98, 1.0)
	flake_mat.roughness = 1.0
	flake.material = flake_mat
	_spray = CPUParticles3D.new()
	_spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_spray.mesh = flake
	_spray.amount = 245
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
	_spray.scale_amount_min = 0.18
	_spray.scale_amount_max = 1.3
	_spray.position = Vector3(0.0, 0.08, 0.0)
	add_child(_spray)
	_shavings = CPUParticles3D.new()
	_shavings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shavings.mesh = flake
	_shavings.amount = 32
	_shavings.lifetime = 0.27
	_shavings.local_coords = false
	_shavings.emitting = false
	_shavings.spread = 21.0
	_shavings.initial_velocity_min = 0.65
	_shavings.initial_velocity_max = 2.15
	_shavings.gravity = Vector3(0, -9.8, 0)
	_shavings.scale_amount_min = 0.12
	_shavings.scale_amount_max = 0.47
	add_child(_shavings)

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
	var cloth := false
	for surface in part.mesh.get_surface_count():
		var material := part.mesh.surface_get_material(surface)
		if material == null:
			continue
		var key := String(material.resource_name)
		cloth = cloth or key in CLOTH_PARTS or key in HEAD_CLOTH
		if not PAINTED.has(key) and key not in ["pants", "eye", "palm", "steel", "quarter"]:
			continue
		if not _paint.has(key):
			_paint[key] = _make_material(key, material)
		part.set_surface_override_material(surface, _paint[key])
	# Bound cloth already knows which way each vertex is pushed; a hat does not.
	# (A mesh with shape keys is left alone: rebuilding it would drop them.)
	if cloth and part.skin == null and part.mesh.get_blend_shape_count() == 0:
		SkaterRig.seamless(part)
	return part


func _make_material(key: String, source: Material) -> Material:
	if key == "skin":
		var skin_mat := ShaderMaterial.new()
		skin_mat.shader = SKIN_SHADER
		skin_mat.set_shader_parameter(&"detail_map", FACE_DETAIL)
		skin_mat.set_shader_parameter(&"masks_map", FACE_MASKS)
		skin_mat.set_shader_parameter(&"pbr_map", FACE_PBR)
		skin_mat.set_shader_parameter(&"normal_map", FACE_NORMAL)
		return skin_mat
	if key == "eye" or key == "iris":
		var eye_mat := ShaderMaterial.new()
		eye_mat.shader = EYE_SHADER
		eye_mat.set_shader_parameter(&"is_iris", key == "iris")
		return eye_mat
	if key == "hair":
		var hair_mat := ShaderMaterial.new()
		hair_mat.shader = HAIR_SHADER
		hair_mat.set_shader_parameter(&"strand_tex", HAIR_STRAND)
		hair_mat.set_shader_parameter(&"strand_normal", HAIR_NORMAL)
		_hair_mat = hair_mat
		return hair_mat
	if key == "visor":
		var visor_mat := StandardMaterial3D.new()
		visor_mat.albedo_color = Color(0.86, 0.94, 1.0, 0.13)
		visor_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		visor_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		visor_mat.roughness = 0.03
		visor_mat.metallic = 0.02
		visor_mat.metallic_specular = 0.96
		visor_mat.clearcoat_enabled = true
		visor_mat.clearcoat = 1.0
		visor_mat.clearcoat_roughness = 0.03
		visor_mat.rim_enabled = true
		visor_mat.rim = 0.24
		visor_mat.rim_tint = 0.90
		return visor_mat
	if key in CLOTH_PARTS or key in HEAD_CLOTH:
		var cloth_mat := ShaderMaterial.new()
		cloth_mat.shader = CLOTH_SHADER
		var is_flannel := key == "flannel"
		cloth_mat.set_shader_parameter(&"weave_tex", FLANNEL_PLAID if is_flannel else JERSEY_WEAVE)
		cloth_mat.set_shader_parameter(&"weave_normal", JERSEY_NORMAL)
		var is_pants := key == "pants" or key == "pants_stripe"
		var is_knit := key in HEAD_CLOTH or key == "hood" or key == "sock" or key == "sock_stripe" or is_flannel
		cloth_mat.set_shader_parameter(&"weave_scale", 4.4 if is_flannel else (5.8 if is_pants else (2.8 if key in HEAD_CLOTH else 4.7)))
		cloth_mat.set_shader_parameter(&"normal_strength", 0.34 if is_flannel else (0.30 if is_pants else (0.58 if is_knit else 0.42)))
		cloth_mat.set_shader_parameter(&"fabric_roughness", 0.90 if is_flannel else (0.62 if is_pants else (0.90 if is_knit else 0.78)))
		cloth_mat.set_shader_parameter(&"sheen", 0.22 if is_flannel else (0.14 if is_pants else (0.20 if is_knit else 0.16)))
		if key == "pants":
			cloth_mat.set_shader_parameter(&"albedo_color", Color(0.035, 0.04, 0.06))
		if key in HEAD_CLOTH:
			_head_cloth_mats.append(cloth_mat)
		else:
			_cloth_mats.append(cloth_mat)
		return cloth_mat
	if key in GEAR_PARTS:
		var gear_mat := ShaderMaterial.new()
		gear_mat.shader = GEAR_SHADER
		if key in ["glove", "glove_trim", "palm"]:
			gear_mat.set_shader_parameter(&"gear_tex", GEAR_LEATHER)
			gear_mat.set_shader_parameter(&"gear_normal", GEAR_LEATHER_NORMAL)
			gear_mat.set_shader_parameter(&"tex_scale", 11.0 if key == "palm" else 8.2)
			gear_mat.set_shader_parameter(&"tex_amount", 0.88)
			gear_mat.set_shader_parameter(&"normal_strength", 0.56 if key == "palm" else 0.50)
			gear_mat.set_shader_parameter(&"roughness_val", 0.88 if key == "palm" else (0.68 if key == "glove_trim" else 0.54))
			gear_mat.set_shader_parameter(&"clearcoat_val", 0.0 if key == "palm" else 0.14)
			gear_mat.set_shader_parameter(&"scuff_amount", 0.38 if key == "palm" else 0.28)
			if key == "palm":
				gear_mat.set_shader_parameter(&"albedo_color", Color(0.42, 0.32, 0.21))
		elif key in ["skate", "quarter"]:
			gear_mat.set_shader_parameter(&"gear_tex", GEAR_CARBON)
			gear_mat.set_shader_parameter(&"gear_normal", GEAR_CARBON_NORMAL)
			gear_mat.set_shader_parameter(&"tex_scale", 12.0)
			gear_mat.set_shader_parameter(&"tex_amount", 0.78)
			gear_mat.set_shader_parameter(&"normal_strength", 0.44)
			gear_mat.set_shader_parameter(&"roughness_val", 0.36)
			gear_mat.set_shader_parameter(&"metallic_val", 0.22 if key == "quarter" else 0.05)
			gear_mat.set_shader_parameter(&"clearcoat_val", 0.48)
			gear_mat.set_shader_parameter(&"scuff_amount", 0.36)
			if key == "quarter":
				gear_mat.set_shader_parameter(&"albedo_color", Color(0.055, 0.062, 0.078))
		elif key == "holder":
			gear_mat.set_shader_parameter(&"gear_tex", GEAR_CARBON)
			gear_mat.set_shader_parameter(&"gear_normal", GEAR_LEATHER_NORMAL)
			gear_mat.set_shader_parameter(&"tex_scale", 6.0)
			gear_mat.set_shader_parameter(&"tex_amount", 0.12)
			gear_mat.set_shader_parameter(&"normal_strength", 0.12)
			gear_mat.set_shader_parameter(&"roughness_val", 0.30)
			gear_mat.set_shader_parameter(&"clearcoat_val", 0.36)
			gear_mat.set_shader_parameter(&"scuff_amount", 0.34)
		elif key == "steel":
			gear_mat.set_shader_parameter(&"gear_tex", GEAR_WOOD)
			gear_mat.set_shader_parameter(&"gear_normal", GEAR_WOOD_NORMAL)
			gear_mat.set_shader_parameter(&"tex_scale", 9.0)
			gear_mat.set_shader_parameter(&"tex_amount", 0.14)
			gear_mat.set_shader_parameter(&"normal_strength", 0.16)
			gear_mat.set_shader_parameter(&"roughness_val", 0.18)
			gear_mat.set_shader_parameter(&"metallic_val", 0.94)
			gear_mat.set_shader_parameter(&"clearcoat_val", 0.20)
			gear_mat.set_shader_parameter(&"scuff_amount", 0.42)
			gear_mat.set_shader_parameter(&"albedo_color", Color(0.80, 0.84, 0.88))
		elif key in ["shaft", "shaft_accent", "blade"]:
			gear_mat.set_shader_parameter(&"gear_tex", GEAR_WOOD)
			gear_mat.set_shader_parameter(&"gear_normal", GEAR_WOOD_NORMAL)
			gear_mat.set_shader_parameter(&"tex_scale", 5.5)
			gear_mat.set_shader_parameter(&"tex_amount", 0.86)
			gear_mat.set_shader_parameter(&"normal_strength", 0.38)
			gear_mat.set_shader_parameter(&"roughness_val", 0.42)
			gear_mat.set_shader_parameter(&"clearcoat_val", 0.36)
			gear_mat.set_shader_parameter(&"scuff_amount", 0.28)
		else:
			# Woven cotton friction tape on blade & top knob grip.
			gear_mat.set_shader_parameter(&"gear_tex", JERSEY_WEAVE)
			gear_mat.set_shader_parameter(&"gear_normal", GEAR_TAPE_NORMAL)
			gear_mat.set_shader_parameter(&"tex_scale", 14.0)
			gear_mat.set_shader_parameter(&"tex_amount", 0.20)
			gear_mat.set_shader_parameter(&"normal_strength", 0.62)
			gear_mat.set_shader_parameter(&"roughness_val", 0.90)
			gear_mat.set_shader_parameter(&"scuff_amount", 0.34)
		return gear_mat
	var paint := source.duplicate() as StandardMaterial3D
	paint.vertex_color_use_as_albedo = true
	return paint


func _pond_wind() -> Vector3:
	if _scenery == null and get_tree().current_scene != null:
		_scenery = get_tree().current_scene.get_node_or_null("Scenery") as Scenery
	if _scenery != null and _scenery.pond != null:
		var p := _scenery.pond
		return Vector3(p.snow_wind.x * 2.2 + p.wind * 10.5, 0.0, p.snow_wind.z * 2.2 + p.wind * 3.4)
	return Vector3(1.1, 0.0, 0.35)


func _update_cloth(dt: float, world_vel: Vector3, world_accel: Vector3) -> void:
	var step := clampf(dt, 0.001, 0.05)
	var wind := _pond_wind()
	var rel_air := wind - world_vel
	var airflow := rel_air.length()
	var flow_dir := rel_air / maxf(airflow, 0.001) if airflow > 0.001 else -global_basis.z

	var hip_y := _lean.position.y if _lean != null else 0.88
	var hip_vy := clampf((hip_y - _prev_hip_y) / step, -3.5, 3.5)
	_prev_hip_y = hip_y

	# Critically-tuned spring-damper for torso jersey/sleeves/hood/breezers.
	var target_cloth := (rel_air * 0.0115 - world_accel * 0.0044 + Vector3.UP * (-hip_vy * 0.022)).limit_length(0.095)
	var omega_c := 10.5
	var zeta_c := 0.56
	_cloth_vel += ((target_cloth - _cloth_pos) * (omega_c * omega_c) - _cloth_vel * (2.0 * zeta_c * omega_c)) * step
	_cloth_pos = (_cloth_pos + _cloth_vel * step).limit_length(0.115)

	# Livelier spring for toque pom, beanie slouch, trapper ear flaps and hockey flow.
	var target_flow := (rel_air * 0.0148 - world_accel * 0.0054 + Vector3.UP * (-hip_vy * 0.036)).limit_length(0.125)
	var omega_f := 13.0
	var zeta_f := 0.44
	_flow_vel += ((target_flow - _flow_pos) * (omega_f * omega_f) - _flow_vel * (2.0 * zeta_f * omega_f)) * step
	_flow_pos = (_flow_pos + _flow_vel * step).limit_length(0.145)

	# Angular follow-through lag on slapshots, dekes, turns and turntable spins.
	var cur_yaw := rotation.y + (_upper.rotation.y if _upper != null else 0.0)
	var yaw_rate := clampf(angle_difference(_prev_cloth_yaw, cur_yaw) / step, -12.0, 12.0)
	_prev_cloth_yaw = cur_yaw
	var target_twist := clampf(-yaw_rate * 0.14, -0.85, 0.85)
	var omega_t := 11.0
	var zeta_t := 0.50
	_cloth_twist_vel += ((target_twist - _cloth_twist) * (omega_t * omega_t) - _cloth_twist_vel * (2.0 * zeta_t * omega_t)) * step
	_cloth_twist = clampf(_cloth_twist + _cloth_twist_vel * step, -0.95, 0.95)

	_cloth_phase = fmod(_cloth_phase + step * (2.5 + airflow * 2.1), TAU * 100.0)
	var root_pos := global_position

	for mat in _cloth_mats:
		mat.set_shader_parameter(&"cloth_lag", _cloth_pos)
		mat.set_shader_parameter(&"flow_dir", flow_dir)
		mat.set_shader_parameter(&"skater_root", root_pos)
		mat.set_shader_parameter(&"airflow", airflow)
		mat.set_shader_parameter(&"flutter_phase", _cloth_phase)
		mat.set_shader_parameter(&"twist_lag", _cloth_twist)
	for mat in _head_cloth_mats:
		mat.set_shader_parameter(&"cloth_lag", _flow_pos)
		mat.set_shader_parameter(&"flow_dir", flow_dir)
		mat.set_shader_parameter(&"skater_root", root_pos)
		mat.set_shader_parameter(&"airflow", airflow)
		mat.set_shader_parameter(&"flutter_phase", _cloth_phase * 1.15)
		mat.set_shader_parameter(&"twist_lag", _cloth_twist * 0.7)
	if _hair_mat != null:
		_hair_mat.set_shader_parameter(&"flow_lag", _flow_pos)
		_hair_mat.set_shader_parameter(&"flow_dir", flow_dir)
		_hair_mat.set_shader_parameter(&"airflow", airflow)
		_hair_mat.set_shader_parameter(&"flutter_phase", _cloth_phase)


func step_replay_cloth(replay_dt: float) -> void:
	if replay_dt <= 0.0001:
		return
	var pos := global_position
	var vel := Vector3.ZERO
	if _prev_replay_pos.is_finite():
		vel = ((pos - _prev_replay_pos) / replay_dt).limit_length(16.0)
	_prev_replay_pos = pos
	_update_cloth(replay_dt, vel, Vector3.ZERO)


func cloth_lag() -> Vector3:
	return _cloth_pos


func apply_look() -> void:
	var look := skater.look
	var build: Vector3 = SkaterLook.BUILDS[look.build]
	visual_scale = _original_scale * build.x
	scale = Vector3.ONE * visual_scale
	_shoulder_width = SHOULDER_HALF_WIDTH * build.y
	rig.fit(build)
	for sleeve in _sleeves:
		sleeve.position.x = signf(sleeve.position.x) * 0.088 * build.z
	for badge in _shoulder_patches:
		badge.position.x = signf(badge.position.x) * 0.097 * build.z
	for part: MeshInstance3D in [_face_mesh, _gear["beard"], _gear["mustache"]]:
		for i in part.get_blend_shape_count():
			part.set_blend_shape_value(i, float(i + 1 == look.profile))
	if _stick_mesh.basis.x.x != skater.stick_side:
		_pose_id = -1
		_stick_mesh.basis = Basis.from_scale(Vector3(skater.stick_side, 1, 1))
	var top_i := 0 if skater.stick_side > 0.0 else 1
	var top_socket := _sliding_gloves[top_i].get_parent()
	if _knob_glove.get_parent() != top_socket:
		_knob_glove.reparent(top_socket, false)
	_knob_glove.basis = Basis.from_scale(Vector3(skater.stick_side, 1, 1))
	_knob_glove.show()
	_sliding_gloves[top_i].hide()
	_sliding_gloves[1 - top_i].show()
	var colours := Team.kit_colours(skater.kit, skater.jersey_color, skater.trim_color)
	colours["sock"] = skater.sock_color
	colours["sock_stripe"] = skater.trim_color
	colours["pants_stripe"] = skater.trim_color
	colours.merge(look.colours(skater.jersey_color, skater.trim_color, skater.toque_color))
	for key: String in colours:
		if _paint.has(key):
			var mat: Material = _paint[key]
			if mat is ShaderMaterial:
				(mat as ShaderMaterial).set_shader_parameter(&"albedo_color", colours[key])
			else:
				(mat as StandardMaterial3D).albedo_color = colours[key]
	if _paint.has("skin"):
		var skin_mat := _paint["skin"] as ShaderMaterial
		skin_mat.set_shader_parameter(&"hair_color", colours["hair"])
		var stubble := 0.72 if look.face == SkaterLook.Face.BEARD else (0.36 if look.face == SkaterLook.Face.MUSTACHE else (0.10 + 0.055 * float((skater.number + look.profile) % 4)))
		var buzz := 0.70 if look.hair == SkaterLook.Hair.SHAVED else 0.16
		var flush := 0.78 + 0.06 * float((skater.number * 3 + look.skin) % 4)
		skin_mat.set_shader_parameter(&"stubble_amount", stubble)
		skin_mat.set_shader_parameter(&"buzz_amount", buzz)
		skin_mat.set_shader_parameter(&"winter_flush", flush)
	for key in HEAD_CLOTH:
		var shell := _paint[key] as ShaderMaterial
		var hard := look.hat == SkaterLook.Hat.HELMET
		shell.set_shader_parameter(&"cloth_scale", 0.0 if hard else 1.0)
		shell.set_shader_parameter(&"weave_amount", 0.0 if hard else 1.0)
		shell.set_shader_parameter(&"normal_strength", 0.0 if hard else 0.68)
		shell.set_shader_parameter(&"fabric_roughness", 0.24 if hard else 0.91)
		shell.set_shader_parameter(&"sheen", 0.06 if hard else 0.22)
		shell.set_shader_parameter(&"weave_scale", 2.5)
	# Switch stick PBR maps between varnished ash wood grain and diagonal carbon twill.
	var is_wood := look.stick == 0
	for skey: String in ["shaft", "shaft_accent", "blade"]:
		if _paint.has(skey):
			var smat := _paint[skey] as ShaderMaterial
			smat.set_shader_parameter(&"gear_tex", GEAR_WOOD if is_wood else GEAR_CARBON)
			smat.set_shader_parameter(&"gear_normal", GEAR_WOOD_NORMAL if is_wood else GEAR_CARBON_NORMAL)
			smat.set_shader_parameter(&"tex_scale", 5.2 if is_wood else 11.5)
			smat.set_shader_parameter(&"roughness_val", 0.44 if is_wood else 0.30)
			smat.set_shader_parameter(&"clearcoat_val", 0.34 if is_wood else 0.56)
	# Switch skate boot between classic brown leather grain (VINTAGE) and pro carbon composite.
	var is_vintage := look.skates == 2
	if _paint.has("skate"):
		var bmat := _paint["skate"] as ShaderMaterial
		bmat.set_shader_parameter(&"gear_tex", GEAR_LEATHER if is_vintage else GEAR_CARBON)
		bmat.set_shader_parameter(&"gear_normal", GEAR_LEATHER_NORMAL if is_vintage else GEAR_CARBON_NORMAL)
		bmat.set_shader_parameter(&"tex_scale", 9.0 if is_vintage else 12.0)
		bmat.set_shader_parameter(&"roughness_val", 0.52 if is_vintage else 0.34)
		bmat.set_shader_parameter(&"clearcoat_val", 0.16 if is_vintage else 0.48)
	# Casual Minnesota pond-hockey bottoms: denim jeans or snow pants override hockey breezers & socks.
	var casual := look.bottoms > 0
	var is_denim := look.bottoms in [1, 2, 4]
	var leg_col := Color(SkaterLook.BOTTOMS_COLOURS[look.bottoms]) if casual else Color(0.035, 0.04, 0.06)
	for bkey: String in ["pants", "pants_stripe", "sock", "sock_stripe"]:
		if not _paint.has(bkey):
			continue
		var pmat := _paint[bkey] as ShaderMaterial
		if casual:
			pmat.set_shader_parameter(&"albedo_color", leg_col)
			pmat.set_shader_parameter(&"weave_tex", DENIM_WEAVE if is_denim else JERSEY_WEAVE)
			pmat.set_shader_parameter(&"weave_normal", DENIM_NORMAL if is_denim else JERSEY_NORMAL)
			pmat.set_shader_parameter(&"weave_scale", 5.4 if is_denim else 4.2)
			pmat.set_shader_parameter(&"weave_amount", 1.0 if is_denim else 0.25)
			pmat.set_shader_parameter(&"normal_strength", 0.48 if is_denim else 0.20)
			pmat.set_shader_parameter(&"fabric_roughness", 0.84 if is_denim else 0.54)
			pmat.set_shader_parameter(&"sheen", 0.15 if is_denim else 0.22)
		else:
			var is_pant_part := bkey == "pants" or bkey == "pants_stripe"
			pmat.set_shader_parameter(&"albedo_color", Color(0.035, 0.04, 0.06) if bkey == "pants" else (skater.trim_color if bkey != "sock" else skater.sock_color))
			pmat.set_shader_parameter(&"weave_tex", JERSEY_WEAVE)
			pmat.set_shader_parameter(&"weave_normal", JERSEY_NORMAL)
			pmat.set_shader_parameter(&"weave_scale", 5.8 if is_pant_part else 4.7)
			pmat.set_shader_parameter(&"weave_amount", 1.0)
			pmat.set_shader_parameter(&"normal_strength", 0.30 if is_pant_part else 0.58)
			pmat.set_shader_parameter(&"fabric_roughness", 0.62 if is_pant_part else 0.90)
			pmat.set_shader_parameter(&"sheen", 0.14 if is_pant_part else 0.20)
	var worn := look.worn()
	for key: String in _gear:
		(_gear[key] as Node3D).visible = worn.has(key)
	_patch.texture = Team.CRESTS.get(skater.team.name) if skater.team != null else null
	_patch.visible = _patch.texture != null
	_crest.visible = not _patch.visible
	# Shoulder patches: the game emblem on the right shoulder, the club mark on the left.
	if _shoulder_patches.size() == 2:
		_shoulder_patches[0].texture = _patch.texture if _patch.texture != null else Team.EVENT_PATCH
		_shoulder_patches[1].texture = Team.EVENT_PATCH
		for badge: Sprite3D in _shoulder_patches:
			badge.visible = skater.team != null
			if badge.texture != null:
				var span := 0.104 if badge.texture == Team.EVENT_PATCH else 0.11264
				badge.pixel_size = span / float(maxi(1, badge.texture.get_width()))
	for sleeve in _sleeves:
		sleeve.text = str(skater.number)
		sleeve.modulate = skater.trim_color
		sleeve.outline_modulate = skater.jersey_color.darkened(0.72)
	_numeral.text = str(skater.number)
	_nameplate.text = skater.team.nameplate_for(skater) if skater.team != null else ""
	_nameplate.visible = not _nameplate.text.is_empty()
	_captain.text = skater.team.captain_letter(skater) if skater.team != null else ""
	_captain.visible = not _captain.text.is_empty()
	_crest.text = skater.team.name.left(1) if skater.team != null else ""
	for label: Label3D in [_numeral, _crest]:
		label.modulate = skater.trim_color
		label.outline_modulate = skater.jersey_color.darkened(0.72)
	# Nameplate and captain letter sit on the upper yoke, so invert colour on trimmed-yoke kits.
	var yoke_trimmed: bool = "yoke" in Team.KIT_TRIM[clampi(skater.kit, 0, Team.KIT_TRIM.size() - 1)]
	var yoke_ink := skater.jersey_color if yoke_trimmed else skater.trim_color
	var yoke_bg := skater.trim_color if yoke_trimmed else skater.jersey_color
	for label: Label3D in [_nameplate, _captain]:
		label.modulate = yoke_ink
		label.outline_modulate = yoke_bg.darkened(0.72)


func face_center() -> Vector3:
	return _head.to_global(Vector3(0, 0.14, 0.055))


func gear_showing() -> Array[String]:
	var showing: Array[String] = []
	for key: String in _gear:
		if (_gear[key] as Node3D).visible:
			showing.append(key)
	return showing


func paint_colour(material: String) -> Color:
	var mat: Material = _paint[material]
	if mat is ShaderMaterial:
		return (mat as ShaderMaterial).get_shader_parameter(&"albedo_color") as Color
	return (mat as StandardMaterial3D).albedo_color




static func lettering() -> Font:
	return preload("res://art/fonts/BarlowCondensed-Bold.ttf")


func pose_nodes() -> Array[Node3D]:
	var nodes: Array[Node3D] = [self, _lean, _upper, _head, _shaft]
	for parts in [_thighs, _shins, _skates, _upper_arms, _forearms, _gloves]:
		nodes.append_array(parts)
	return nodes


func set_replay(active: bool) -> void:
	set_process(not active)
	_previous_foot.fill(Vector3.INF)
	_prev_replay_pos = Vector3.INF
	_tracking = Vector2.ZERO
	_badge.visible = false
	_action.visible = false
	_ring.visible = false
	_aim_line.visible = false
	_spray.emitting = false
	_shavings.emitting = false
	for puff: Dictionary in _breath_puffs:
		puff.age = puff.life
		(puff.node as MeshInstance3D).visible = false
