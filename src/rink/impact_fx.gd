class_name ImpactFx
extends Node3D
## Tactile outdoor impact effects used across every mode (Pond Rules, Arcade,
## Free Skate, Skills, Online): snowbank slams, wooden goal-box clangs,
## slapshot/one-timer ice spray, body-check puffs, and goal-mouth pops.
##
## Uses a single MultiMeshInstance3D and a private RandomNumberGenerator so
## bursts render in one draw call, tumble and skitter on the ice, and never
## perturb Godot's global RNG.

const MAX_CHIPS := 320
const MAX_ACTIVE := 24
const SNOW_COLOR := Color(0.95, 0.98, 1.0)
const WOOD_COLOR := Color(0.76, 0.54, 0.30)

## Optional online host relay: called with (kind: String, args: Array) matching NetSession.Fx.
var relay: Callable

var _rng := RandomNumberGenerator.new()
var _chips: Array = []    # [{pos, vel, rot, spin, color, size, left, life, grav}]
var _active: Array = []   # [{node: Node3D, left: float, life: float, kind: String, ...}]
var _multi: MultiMesh
var _batch: MultiMeshInstance3D
var _ring_mesh: TorusMesh


func _ready() -> void:
	name = "ImpactFx"
	_rng.seed = 202601

	var box := BoxMesh.new()
	box.size = Vector3(1.0, 0.68, 1.0)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.80
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX
	box.material = mat

	_multi = MultiMesh.new()
	_multi.transform_format = MultiMesh.TRANSFORM_3D
	_multi.use_colors = true
	_multi.mesh = box
	_multi.instance_count = MAX_CHIPS
	_multi.visible_instance_count = 0

	_batch = MultiMeshInstance3D.new()
	_batch.multimesh = _multi
	_batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_batch.extra_cull_margin = 40.0
	add_child(_batch)

	_ring_mesh = TorusMesh.new()
	_ring_mesh.inner_radius = 0.24
	_ring_mesh.outer_radius = 0.34
	_ring_mesh.rings = 16
	_ring_mesh.ring_segments = 8


func clear() -> void:
	_chips.clear()
	if _multi != null:
		_multi.visible_instance_count = 0
	for item: Dictionary in _active:
		if is_instance_valid(item.node):
			item.node.queue_free()
	_active.clear()


func active_count() -> int:
	return _chips.size() + _active.size()


func _process(dt: float) -> void:
	var step := minf(dt, 0.05)
	for i in range(_chips.size() - 1, -1, -1):
		var c: Dictionary = _chips[i]
		c.left -= step
		if c.left <= 0.0:
			_chips.remove_at(i)
			continue
		var vel: Vector3 = c.vel
		vel.y -= c.grav * step
		vel *= exp(-1.15 * step)
		var pos: Vector3 = c.pos + vel * step
		# Skitter briefly off the frozen pond surface instead of falling through.
		if pos.y < 0.025 and vel.y < 0.0:
			pos.y = 0.025
			vel.y = -vel.y * 0.28
			vel.x *= 0.72
			vel.z *= 0.72
		c.pos = pos
		c.vel = vel
		c.rot = c.rot + c.spin * step

	if _multi != null:
		var n := mini(_chips.size(), MAX_CHIPS)
		_multi.visible_instance_count = n
		for i in n:
			var c: Dictionary = _chips[i]
			var frac := clampf(c.left / maxf(c.life, 0.001), 0.0, 1.0)
			var s: float = c.size * (0.25 + 0.75 * sqrt(frac))
			var basis := Basis.from_euler(c.rot).scaled(Vector3(s, s, s))
			_multi.set_instance_transform(i, Transform3D(basis, c.pos))
			_multi.set_instance_color(i, c.color)

	for i in range(_active.size() - 1, -1, -1):
		var item: Dictionary = _active[i]
		item.left -= step
		var node: Node3D = item.node
		if not is_instance_valid(node) or item.left <= 0.0:
			if is_instance_valid(node):
				node.queue_free()
			_active.remove_at(i)
			continue
		var frac := clampf(item.left / maxf(item.life, 0.001), 0.0, 1.0)
		if item.kind == "ring":
			var grow: float = lerpf(item.max_scale, 0.35, frac)
			node.scale = Vector3(grow, 0.45, grow)
			var mat := (node as MeshInstance3D).material_override as StandardMaterial3D
			if mat != null:
				mat.albedo_color.a = frac * item.alpha
		elif item.kind == "flash":
			(node as OmniLight3D).light_energy = item.energy * frac * frac


## Snow spray when a puck slams into or buries in a snowbank.
func snow_burst(at: Vector3, normal: Vector3, strength: float) -> void:
	var s := clampf(strength, 0.2, 1.5)
	var dir := (normal.normalized() * 0.82 + Vector3.UP * 0.62).normalized() if normal.length_squared() > 0.01 else Vector3.UP
	var count := int(lerpf(22.0, 52.0, clampf(s, 0.0, 1.0)))
	var spd := 2.6 + s * 3.6
	var life := 0.42 + s * 0.24
	_spawn_chips(at + Vector3.UP * 0.08, dir, SNOW_COLOR, count, spd, life, 0.092, 46.0, 9.2)
	_relay("burst", [at + Vector3.UP * 0.08, SNOW_COLOR, count, spd, life, 0.092, 9.2])


## Wood-dust + dislodged frost puff when a shot rings off a wooden goal box.
func wood_clang(at: Vector3, normal: Vector3, strength: float) -> void:
	var s := clampf(strength, 0.2, 1.5)
	var dir := (normal.normalized() * 0.8 + Vector3.UP * 0.55).normalized() if normal.length_squared() > 0.01 else Vector3.UP
	var chips := int(lerpf(14.0, 32.0, clampf(s, 0.0, 1.0)))
	var spd := 2.6 + s * 3.4
	_spawn_chips(at + Vector3.UP * 0.14, dir, WOOD_COLOR, chips, spd, 0.38 + s * 0.16, 0.072, 38.0, 11.2)
	_spawn_chips(at + Vector3.UP * 0.10, Vector3.UP, SNOW_COLOR, int(lerpf(12.0, 26.0, clampf(s, 0.0, 1.0))),
		1.9 + s * 2.2, 0.36, 0.078, 58.0, 9.0)
	_relay("burst", [at + Vector3.UP * 0.14, WOOD_COLOR, chips, spd, 0.42, 0.072, 11.2])
	if s > 0.45:
		var reach := 0.95 + s * 0.52
		_spawn_ring(Vector3(at.x, 0.06, at.z), Color(1.0, 0.82, 0.45), reach, 0.18, 0.72)
		flash(at + Vector3.UP * 0.65, Color(1.0, 0.86, 0.52), 1.6 * s)
		_relay("ring", [Vector3(at.x, 0.06, at.z), Color(1.0, 0.82, 0.45), reach, 0.18])
		_relay("flash", [at + Vector3.UP * 0.65, Color(1.0, 0.86, 0.52), 1.6 * s])


## Directional ice shavings kicked off the blade on hard shots and one-timers.
func shot_burst(at: Vector3, dir: Vector3, power: float, one_timer: bool) -> void:
	var p := clampf(power, 0.2, 1.2)
	var flat := Vector3(dir.x, 0.0, dir.z)
	var aim := (flat.normalized() * 0.85 + Vector3.UP * 0.48).normalized() if flat.length_squared() > 0.001 else Vector3.UP
	var count := int(lerpf(18.0, 48.0, clampf(p, 0.0, 1.0))) + (20 if one_timer else 0)
	var spd := 3.4 + p * 3.9 + (1.4 if one_timer else 0.0)
	var life := 0.34 + p * 0.16
	_spawn_chips(Vector3(at.x, 0.06, at.z), aim, SNOW_COLOR, count, spd, life, 0.078, 24.0 if one_timer else 32.0, 10.2)
	_relay("burst", [Vector3(at.x, 0.06, at.z), SNOW_COLOR, count, spd, life, 0.078, 10.2])
	if one_timer or p >= 0.72:
		var tint := Color(1.0, 0.88, 0.38) if one_timer else Color(0.88, 0.96, 1.0)
		var reach := 1.80 if one_timer else 1.20
		var rlife := 0.20 if one_timer else 0.15
		_spawn_ring(Vector3(at.x, 0.04, at.z), tint, reach, rlife, 0.84 if one_timer else 0.56)
		_relay("ring", [Vector3(at.x, 0.04, at.z), tint, reach, rlife])
		if one_timer:
			flash(at + Vector3.UP * 0.75, Color(1.0, 0.90, 0.48), 2.4)
			_relay("flash", [at + Vector3.UP * 0.75, Color(1.0, 0.90, 0.48), 2.4])


## Crisp frost cloud and subtle contact pop on body checks and hard bumps.
func check_burst(at: Vector3, strength: float) -> void:
	var s := clampf(strength, 0.2, 1.4)
	var count := int(lerpf(16.0, 38.0, clampf(s, 0.0, 1.0)))
	var spd := 2.4 + s * 2.6
	var life := 0.40 + s * 0.16
	_spawn_chips(Vector3(at.x, 0.24, at.z), Vector3.UP, SNOW_COLOR, count, spd, life, 0.084, 65.0, 9.0)
	_spawn_ring(Vector3(at.x, 0.05, at.z), Color(0.92, 0.97, 1.0), 1.25 + s * 0.70, 0.18, 0.62)
	_relay("burst", [Vector3(at.x, 0.24, at.z), SNOW_COLOR, count, spd, life, 0.084, 9.0])
	_relay("ring", [Vector3(at.x, 0.05, at.z), Color(0.92, 0.97, 1.0), 1.25 + s * 0.70, 0.18])


## Tasteful snow + team-tinted frost pop out of the wooden goal mouth when a goal scores.
func goal_pop(at: Vector3, normal: Vector3, color: Color, send_net := true) -> void:
	var dir := (normal.normalized() * 0.58 + Vector3.UP * 0.84).normalized() if normal.length_squared() > 0.01 else Vector3.UP
	var tint := color.lightened(0.28)
	_spawn_chips(at + Vector3.UP * 0.18, dir, SNOW_COLOR, 52, 5.2, 0.62, 0.088, 48.0, 9.2)
	_spawn_chips(at + Vector3.UP * 0.22, dir, tint, 34, 5.5, 0.60, 0.084, 56.0, 9.2)
	_spawn_ring(Vector3(at.x, 0.06, at.z), tint, 2.75, 0.30, 0.82)
	flash(at + Vector3.UP * 0.95, color.lightened(0.35), 2.9)
	if send_net:
		_relay("burst", [at + Vector3.UP * 0.22, tint, 36, 5.0, 0.58, 0.084, 9.2])
		_relay("ring", [Vector3(at.x, 0.06, at.z), tint, 2.75, 0.30])
		_relay("flash", [at + Vector3.UP * 0.95, color.lightened(0.35), 2.9])


## Generic burst matching NetSession.Fx.BURST (Arcade.burst signature) for online guests.
func burst(at: Vector3, color: Color, count: int, speed: float, life := 0.55, size := 0.075, fall := 9.5) -> void:
	_spawn_chips(at, Vector3.UP, color, clampi(count, 4, 96), clampf(speed, 0.5, 18.0),
		clampf(life, 0.12, 1.5), clampf(size, 0.02, 0.24), 72.0, clampf(fall, 0.0, 28.0))


## Expanding ice ring matching NetSession.Fx.RING (Arcade.ring signature) for online guests.
func ring(at: Vector3, color: Color, reach: float, seconds: float) -> void:
	_spawn_ring(Vector3(at.x, 0.05, at.z), color, clampf(reach, 0.3, 6.0), clampf(seconds, 0.08, 1.5), 0.72)


## Brief light flash matching NetSession.Fx.FLASH.
func flash(at: Vector3, color: Color, energy: float) -> void:
	_trim_active()
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = clampf(energy, 0.1, 6.0)
	light.omni_range = 7.2
	light.light_specular = 0.08
	light.shadow_enabled = false
	light.position = at
	add_child(light)
	_active.append({"node": light, "left": 0.15, "life": 0.15, "kind": "flash", "energy": light.light_energy})


func _spawn_chips(at: Vector3, dir: Vector3, color: Color, count: int, speed: float,
		life: float, size: float, spread_deg: float, grav: float) -> void:
	var n := clampi(count, 2, 96)
	var axis := dir.normalized() if dir.length_squared() > 0.0001 else Vector3.UP
	var ref := Vector3.RIGHT if absf(axis.y) > 0.9 else Vector3.UP
	var t1 := axis.cross(ref).normalized()
	var t2 := axis.cross(t1).normalized()
	var max_rad := deg_to_rad(clampf(spread_deg, 4.0, 175.0))
	for i in n:
		if _chips.size() >= MAX_CHIPS:
			_chips.pop_front()
		var angle := _rng.randf_range(0.0, TAU)
		var cone := _rng.randf_range(0.0, max_rad)
		var vdir := (axis * cos(cone) + (t1 * cos(angle) + t2 * sin(angle)) * sin(cone)).normalized()
		var spd := _rng.randf_range(speed * 0.42, speed * 1.05)
		var chip_life := _rng.randf_range(life * 0.65, life * 1.15)
		var shade := _rng.randf_range(0.88, 1.05)
		var c := Color(clampf(color.r * shade, 0.0, 1.0), clampf(color.g * shade, 0.0, 1.0),
			clampf(color.b * shade, 0.0, 1.0), 1.0)
		_chips.append({
			"pos": at + Vector3(_rng.randf_range(-0.08, 0.08), _rng.randf_range(0.0, 0.06), _rng.randf_range(-0.08, 0.08)),
			"vel": vdir * spd,
			"rot": Vector3(_rng.randf_range(0.0, TAU), _rng.randf_range(0.0, TAU), _rng.randf_range(0.0, TAU)),
			"spin": Vector3(_rng.randf_range(-11.0, 11.0), _rng.randf_range(-11.0, 11.0), _rng.randf_range(-11.0, 11.0)),
			"color": c,
			"size": size * _rng.randf_range(0.65, 1.35),
			"left": chip_life,
			"life": chip_life,
			"grav": grav,
		})


func _spawn_ring(at: Vector3, color: Color, max_scale: float, life: float, alpha: float) -> void:
	_trim_active()
	var ring_node := MeshInstance3D.new()
	ring_node.mesh = _ring_mesh
	ring_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(color.r, color.g, color.b, alpha)
	ring_node.material_override = mat
	ring_node.position = at
	ring_node.scale = Vector3(0.35, 0.45, 0.35)
	add_child(ring_node)
	_active.append({
		"node": ring_node, "left": life, "life": life, "kind": "ring",
		"max_scale": max_scale, "alpha": alpha,
	})


func _trim_active() -> void:
	while _active.size() >= MAX_ACTIVE:
		var oldest: Dictionary = _active.pop_front()
		if is_instance_valid(oldest.node):
			oldest.node.queue_free()


func _relay(kind: String, args: Array) -> void:
	if relay.is_valid():
		relay.call(kind, args)
