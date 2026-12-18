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
var _shadow: MeshInstance3D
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
	_update_ground_cues(p)


func _update_ground_cues(p: Vector3) -> void:
	var height := maxf(0.0, p.y - REST_Y)
	_shadow.visible = state != State.BURIED
	if _shadow.visible:
		_shadow.global_position = Vector3(p.x, 0.012, p.z)
		var sc := 1.0 + height * 0.58
		_shadow.scale = Vector3(sc, 1.0, sc)
		var smat := _shadow.material_override as ShaderMaterial
		smat.set_shader_parameter(&"opacity", clampf(0.48 - height * 0.10, 0.16, 0.48))
		smat.set_shader_parameter(&"softness", clampf(0.28 + height * 0.22, 0.28, 0.72))
	var hmat := _halo.material_override as ShaderMaterial
	var t := Time.get_ticks_msec() * 0.001
	if state == State.BURIED:
		_halo.visible = true
		_halo.global_position = Vector3(p.x, maxf(p.y + 0.14, 0.44), p.z)
		_halo.scale = Vector3(1.85, 1.0, 1.85)
		hmat.set_shader_parameter(&"mode", 4)
		hmat.set_shader_parameter(&"pulse", 0.5 + 0.5 * sin(t * 10.0))
		hmat.set_shader_parameter(&"phase", t)
	elif state != State.HELD:
		_halo.visible = true
		_halo.global_position = Vector3(p.x, 0.0, p.z)
		var hs := 1.0 + clampf(height * 0.26, 0.0, 0.45)
		_halo.scale = Vector3(hs, 1.0, hs)
		hmat.set_shader_parameter(&"mode", 0)
		hmat.set_shader_parameter(&"pulse", 0.0)
		hmat.set_shader_parameter(&"ring_color", Color(1.0, 0.86, 0.26, clampf(0.95 - height * 0.16, 0.52, 0.95)))
	else:
		_halo.visible = false


func set_replay(active: bool) -> void:
	set_process(not active)
	if active:
		clear_trail()
		_halo.visible = false
	else:
		clear_trail()


func sync_replay_shadow(at: Vector3) -> void:
	var height := maxf(0.0, at.y - REST_Y)
	_shadow.visible = true
	_shadow.global_position = Vector3(at.x, 0.012, at.z)
	var sc := 1.0 + height * 0.58
	_shadow.scale = Vector3(sc, 1.0, sc)
	var smat := _shadow.material_override as ShaderMaterial
	smat.set_shader_parameter(&"opacity", clampf(0.48 - height * 0.10, 0.16, 0.48))
	smat.set_shader_parameter(&"softness", clampf(0.28 + height * 0.22, 0.28, 0.72))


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
	clear_trail()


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
	clear_trail()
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

	var shadow_quad := PlaneMesh.new()
	shadow_quad.size = Vector2(0.44, 0.44)
	var shadow_mat := ShaderMaterial.new()
	shadow_mat.shader = preload("res://shaders/puck_shadow.gdshader")
	_shadow = MeshInstance3D.new()
	_shadow.mesh = shadow_quad
	_shadow.material_override = shadow_mat
	_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shadow.top_level = true
	add_child(_shadow)


const TRAIL_POINTS := 14
const TRAIL_MIN_SPEED := 10.5

var _trail_mesh: ImmediateMesh
var _trail_node: MeshInstance3D
var _history: Array[Vector3] = []
var _trail_speed := 0.0


func _build_trail() -> void:
	_trail_mesh = ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.vertex_color_use_as_albedo = true
	_trail_node = MeshInstance3D.new()
	_trail_node.mesh = _trail_mesh
	_trail_node.material_override = mat
	_trail_node.top_level = true
	_trail_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_trail_node.extra_cull_margin = 30.0
	_trail_node.visible = false
	add_child(_trail_node)


func clear_trail() -> void:
	_history.clear()
	_trail_speed = 0.0
	if _trail_mesh != null:
		_trail_mesh.clear_surfaces()
	if _trail_node != null:
		_trail_node.visible = false


func _update_trail(p: Vector3) -> void:
	var spd := velocity.length()
	if state == State.FREE and spd >= TRAIL_MIN_SPEED:
		if not _history.is_empty() and _history[0].distance_to(p) > 4.5:
			_history.clear()
		if _history.is_empty() or _history[0].distance_to(p) > 0.04:
			_history.push_front(p)
			while _history.size() > TRAIL_POINTS:
				_history.pop_back()
		_trail_speed = maxf(_trail_speed * 0.92, spd)
	elif not _history.is_empty():
		_history.pop_back()
		if state != State.FREE and not _history.is_empty():
			_history.pop_back()

	if _trail_mesh == null:
		return
	_trail_mesh.clear_surfaces()
	var n := _history.size()
	if n < 2:
		_trail_node.visible = false
		return
	_trail_node.visible = true

	var cam := get_viewport().get_camera_3d()
	var cam_pos := cam.global_position if cam != null else (p + Vector3(0.0, 12.0, 20.0))
	var hard := clampf((_trail_speed - 16.0) / 14.0, 0.0, 1.0)
	var tip_col: Color
	var mid_col: Color
	var tail_col: Color
	var base_w: float
	if blaze > 0.0:
		tip_col = Color(1.0, 0.95, 0.45, 0.92)
		mid_col = Color(1.0, 0.46, 0.08, 0.65)
		tail_col = Color(0.95, 0.14, 0.03, 0.0)
		base_w = 0.13 + blaze * 0.09
	else:
		tip_col = Color(0.86, 0.95, 1.0, 0.42).lerp(Color(1.0, 0.93, 0.64, 0.82), hard)
		mid_col = Color(0.78, 0.91, 1.0, 0.24).lerp(Color(0.92, 0.96, 1.0, 0.50), hard)
		tail_col = Color(0.72, 0.88, 1.0, 0.0)
		base_w = lerpf(0.068, 0.112, hard)

	_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for i in n:
		var pt := _history[i]
		var t := float(i) / float(n - 1)
		var tang: Vector3
		if i == 0:
			tang = _history[0] - _history[1]
		elif i == n - 1:
			tang = _history[n - 2] - _history[n - 1]
		else:
			tang = _history[i - 1] - _history[i + 1]
		var side := tang.cross(cam_pos - pt)
		if side.length_squared() < 0.00001:
			side = Vector3.RIGHT
		else:
			side = side.normalized()
		var w := base_w * pow(1.0 - t, 1.35)
		var c := tip_col.lerp(mid_col, t * 2.0) if t < 0.5 else mid_col.lerp(tail_col, (t - 0.5) * 2.0)
		c.a *= (1.0 - t * t)
		_trail_mesh.surface_set_color(c)
		_trail_mesh.surface_add_vertex(pt + side * w)
		_trail_mesh.surface_set_color(c)
		_trail_mesh.surface_add_vertex(pt - side * w)
	_trail_mesh.surface_end()
