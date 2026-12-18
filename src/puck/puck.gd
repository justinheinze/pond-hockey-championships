class_name Puck
extends CharacterBody3D
## The puck. Moved by hand rather than by the physics engine so it behaves the
## same every time: it slides, slows, banks off snow and wood, and can be lifted.
## The ice itself is not a collider; the surface is handled here at REST_Y.

signal lost_in_snow
signal shot(speed: float)
signal passed(by: Skater)
signal banked(speed: float, wood: bool)
signal bounced_ice(speed: float)
## Someone picked the puck up (new_carrier is never null).
signal gained(new_carrier: Skater)

## HELD: sitting dead before a puck drop, can't be touched.
enum State { FREE, CARRIED, BURIED, HELD }

const RADIUS := 0.085
const HEIGHT := 0.04
const REST_Y := HEIGHT * 0.5

## Deceleration sliding on ice, m/s².
@export var ice_friction := 1.4
@export var gravity := 14.0
## Speed kept when bouncing off a snowbank or goal, 0..1.
@export_range(0.0, 1.0) var restitution := 0.4
## How tightly a carried puck follows the stick blade.
@export var carry_stiffness := 22.0
## A carried puck further than this from the blade is knocked loose.
@export var carry_break_distance := 1.5

var state := State.FREE
var carrier: Skater
var last_shooter: Skater
## The last skater to carry, shoot, deflect or poke the puck.
var last_touch: Skater
## Who a pass was meant for. Cleared when anyone picks the puck up.
var pass_target: Skater
var pass_bank := false
var pass_age := 0.0
## While set, only this team may pick the puck up (after the other side loses it in the snow).
var reserved_team: Team
## Arcade rules: a shot on fire. 0.5 is a hard one, 1 is a cannon nobody can stop.
var blaze := 0.0
## Half the rink's length and width, set by the match. Beyond it the puck is in the snow.
var rink_half := Vector2(22.0, 11.0)
## Surface normal of the last snowbank or goal collision (for impact spray direction).
var last_hit_normal := Vector3.UP

var _prev_pos := Vector3.ZERO
## Online: how far the drawn puck is from the real one, eased away.
var render_offset := Vector3.ZERO
var _mesh: MeshInstance3D
var _halo: MeshInstance3D
var _sink := 0.0
var _reserve_time := 0.0


func _ready() -> void:
	collision_layer = Layers.PUCK
	collision_mask = Layers.PUCK_BANKS | Layers.GOALS
	# Move after every skater has, so a carried puck follows this tick's blade.
	process_physics_priority = 10
	add_to_group(&"puck")
	_prev_pos = global_position
	_build_visual()
	_build_trail()


func _physics_process(dt: float) -> void:
	_prev_pos = global_position
	if reserved_team != null:
		_reserve_time -= dt
		if _reserve_time <= 0.0:
			reserved_team = null
	match state:
		State.FREE:
			_tick_free(dt)
		State.CARRIED:
			_tick_carried(dt)
		State.BURIED:
			_sink = minf(1.0, _sink + dt * 3.0)


func _process(dt: float) -> void:
	if render_offset != Vector3.ZERO:
		render_offset *= exp(-16.0 * dt)
		if render_offset.length_squared() < 0.000004:
			render_offset = Vector3.ZERO
	var p := render_position()
	_update_trail(p)
	_mesh.global_position = p - Vector3(0.0, _sink * 0.06, 0.0)
	_halo.global_position = Vector3(p.x, 0.0, p.z)
	_halo.visible = state != State.BURIED and state != State.HELD


func render_position() -> Vector3:
	return _prev_pos.lerp(global_position, Engine.get_physics_interpolation_fraction()) + render_offset


func attach(skater: Skater) -> void:
	release()
	blaze = 0.0
	state = State.CARRIED
	carrier = skater
	skater.puck = self
	last_touch = skater
	reserved_team = null
	gained.emit(skater)
	pass_target = null


func release() -> void:
	if carrier != null:
		carrier.lose_puck(0.0)
		carrier.puck = null
	carrier = null
	if state == State.CARRIED:
		state = State.FREE


func shoot(new_velocity: Vector3, by: Skater, is_pass := false) -> void:
	release()
	state = State.FREE
	pass_age = 0.0
	pass_bank = false
	blaze = 0.0
	velocity = new_velocity
	last_shooter = by
	last_touch = by
	pass_target = null
	if is_pass:
		passed.emit(by)
	else:
		shot.emit(new_velocity.length())


## Knocked off a stick by a poke check.
func knock_loose(new_velocity: Vector3, by: Skater) -> void:
	release()
	blaze = 0.0
	state = State.FREE
	velocity = new_velocity
	last_touch = by
	pass_target = null


## Only `team` may pick the puck up for the next few seconds.
func reserve_for(team: Team, seconds: float) -> void:
	reserved_team = team
	_reserve_time = seconds


## Park the puck dead on a spot until place() is called.
func hold(at: Vector3) -> void:
	place(at)
	state = State.HELD


## Drop the puck dead at a spot (faceoffs, resets).
func place(at: Vector3) -> void:
	release()
	state = State.FREE
	blaze = 0.0
	velocity = Vector3.ZERO
	_sink = 0.0
	last_touch = null
	last_shooter = null
	pass_target = null
	reserved_team = null
	global_position = Vector3(at.x, REST_Y, at.z)
	_prev_pos = global_position


func _tick_free(dt: float) -> void:
	if blaze > 0.0 and velocity.length() < 14.0:
		blaze = 0.0
	if pass_target != null:
		pass_age += dt
		if pass_age > 3.0 or velocity.length() < 4 or (not pass_bank and (pass_target.global_position - global_position).dot(velocity) < -12):
			pass_target = null
	var airborne := global_position.y > REST_Y + 0.005 or velocity.y > 0.01
	if airborne:
		velocity.y -= gravity * dt
	else:
		velocity.y = 0.0
		var flat := Vector2(velocity.x, velocity.z)
		var speed := flat.length()
		if speed > 0.0:
			flat *= maxf(0.0, speed - ice_friction * dt) / speed
			velocity.x = flat.x
			velocity.z = flat.y

	var hit := move_and_collide(velocity * dt)
	if hit != null:
		var n := hit.get_normal()
		if not pass_bank or hit.get_collider() is Goal:
			pass_target = null
		pass_bank = false
		var into := velocity.dot(n)
		if into < -2.0:
			last_hit_normal = n
			banked.emit(-into, hit.get_collider() is Goal)
		if into < 0.0:
			var along := velocity - n * into
			velocity = along * 0.92 - n * into * restitution
		var rest := hit.get_remainder().slide(n)
		if rest.length_squared() > 0.000001:
			move_and_collide(rest)

	# The ice surface.
	if global_position.y < REST_Y:
		global_position.y = REST_Y
		if velocity.y < -2.0:
			bounced_ice.emit(-velocity.y)
			velocity.y = -velocity.y * 0.25
			velocity.x *= 0.9
			velocity.z *= 0.9
		else:
			velocity.y = 0.0

	if absf(global_position.x) > rink_half.x + 0.25 or absf(global_position.z) > rink_half.y + 0.25:
		_bury()


func _tick_carried(dt: float) -> void:
	if carrier == null:
		release()
		return
	var to := carrier.get_blade_position() - global_position
	to.y = 0.0
	if to.length() > carry_break_distance:
		var loose := carrier.velocity * 0.6
		release()
		velocity = loose
		return
	velocity = to * carry_stiffness + carrier.velocity
	velocity.y = 0.0
	var hit := move_and_collide(velocity * dt)
	if hit != null:
		move_and_collide(hit.get_remainder().slide(hit.get_normal()))
	global_position.y = REST_Y


func _bury() -> void:
	release()
	state = State.BURIED
	blaze = 0.0
	velocity = Vector3.ZERO
	_sink = 0.0
	lost_in_snow.emit()


func _build_visual() -> void:
	var disc := CylinderMesh.new()
	disc.top_radius = RADIUS
	disc.bottom_radius = RADIUS
	disc.height = HEIGHT
	disc.radial_segments = 16
	disc.rings = 1
	var rubber := StandardMaterial3D.new()
	rubber.albedo_color = Color(0.03, 0.03, 0.035)
	rubber.roughness = 0.55
	disc.material = rubber
	_mesh = MeshInstance3D.new()
	_mesh.name = "Disc"
	_mesh.mesh = disc
	_mesh.scale = Vector3(1.4, 1, 1.4)
	_mesh.top_level = true
	add_child(_mesh)

	# A faint ring on the ice so the puck is easy to track from the camera.
	var quad := PlaneMesh.new()
	quad.size = Vector2(1.05, 1.05)
	var halo_mat := ShaderMaterial.new()
	halo_mat.shader = preload("res://shaders/puck_halo.gdshader")
	halo_mat.set_shader_parameter("ring_color", Color(1.0, 0.86, 0.26, 0.95))
	_halo = MeshInstance3D.new()
	_halo.mesh = quad
	_halo.material_override = halo_mat
	_halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_halo.top_level = true
	add_child(_halo)


var _trail: Array[MeshInstance3D] = []
var _trail_paint: Array[StandardMaterial3D] = []
var _trail_blaze := -1.0
var _history: Array[Vector3] = []


func _build_trail() -> void:
	for i in 7:
		var dot := SphereMesh.new()
		dot.radius = 0.085 - i * 0.009
		dot.height = dot.radius * 2.0
		dot.radial_segments = 8
		dot.rings = 3
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(1.0, 0.81, 0.28, 0.72 - i * 0.09)
		_trail_paint.append(mat)
		dot.material = mat
		var node := MeshInstance3D.new()
		node.mesh = dot
		node.top_level = true
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		_trail.append(node)


func _update_trail(p: Vector3) -> void:
	if blaze != _trail_blaze:
		# On fire: a fatter trail that runs from yellow at the puck to red.
		_trail_blaze = blaze
		for i in _trail.size():
			var fade := 0.72 - i * 0.09
			var hot := Color(1.0, 0.86, 0.3).lerp(Color(1.0, 0.16, 0.04), i / 6.0)
			_trail_paint[i].albedo_color = Color(hot, minf(1.0, fade + 0.2)) if blaze > 0.0 else Color(1.0, 0.81, 0.28, fade)
			_trail[i].basis = Basis.IDENTITY
	if state != State.FREE or velocity.length() < 12.0:
		_history.clear()
	for i in _trail.size():
		_trail[i].visible = i < _history.size()
		if _trail[i].visible:
			_trail[i].global_position = _history[i]
			if blaze > 0.0 and i + 1 < _history.size():
				# Stretch each piece back to the next, so the fire is one streak.
				var gap := _history[i] - _history[i + 1]
				var length := gap.length()
				if length > 0.05:
					var fat := 1.0 + blaze * 1.2
					var along := Basis.looking_at(gap / length, Vector3.RIGHT if absf(gap.y) > length * 0.9 else Vector3.UP)
					var reach := maxf(fat, length * 0.62 / (0.085 - i * 0.009))
					_trail[i].global_transform = Transform3D(along.scaled_local(Vector3(fat, fat, reach)), _history[i] - gap * 0.5)
	if state == State.FREE and velocity.length() >= 12.0:
		_history.push_front(p)
		if _history.size() > _trail.size():
			_history.pop_back()
