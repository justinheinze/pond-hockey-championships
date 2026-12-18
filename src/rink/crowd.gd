extends MultiMeshInstance3D
## The bundled-up spectators share a single rounded mesh, including their
## scarves and mittens. Pose and colour each piece once when the pond loads,
## then animate sway, mitten waves, and goal cheers on the GPU.

const CROWD_SHADER := preload("res://shaders/crowd.gdshader")

## Where each knot of people stands along the bank, and how many are in it.
## Set these before the crowd is added to the scene.
var clusters: Array = [-19, -9, -4, 5, 10, 19]
var per_cluster := 5
var near_z := -14.35
var far_z := -15.3
var ground := 0.1

var _pieces: Array[Transform3D] = []
var _colors: Array[Color] = []
var _customs: Array[Color] = []
var _mat: ShaderMaterial
var _cheer := 0.0
var _cheer_left := 0.0
var _cheer_target := 0.0


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 612
	var coats := [Color("14243b"), Color("a72334"), Color("eaaa27"), Color("eedbc1"),
		Color("16695f"), Color("396a97")]
	for cluster: float in clusters:
		for i in per_cluster:
			var at := Vector3(cluster + (i - 2) * 0.85, ground, rng.randf_range(far_z, near_z))
			var turn := -at.x * 0.023 + rng.randf_range(-0.35, 0.35)
			var size := rng.randf_range(0.78, 1.08)
			var pose := Transform3D(Basis(Vector3.UP, turn).scaled(Vector3.ONE * size), at)
			var skin := Color("8e5034").lerp(Color("f3bc92"), rng.randf())
			var fan_phase := rng.randf() * TAU
			var fan_seed := rng.randf()
			_fan(pose, coats[rng.randi_range(0, 5)], coats[rng.randi_range(0, 5)], skin, rng.randi_range(0, 4),
				fan_phase, at.y, fan_seed)

	var mesh := CapsuleMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.5
	mesh.radial_segments = 10
	mesh.rings = 3
	_mat = ShaderMaterial.new()
	_mat.shader = CROWD_SHADER
	_mat.set_shader_parameter(&"cheer", 0.0)
	mesh.material = _mat
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = mesh
	multimesh.instance_count = _pieces.size()
	for i in _pieces.size():
		multimesh.set_instance_transform(i, _pieces[i])
		multimesh.set_instance_color(i, _colors[i])
		multimesh.set_instance_custom_data(i, _customs[i])
	extra_cull_margin = 1.0
	_pieces.clear()
	_colors.clear()
	_customs.clear()


func trigger_cheer(duration := 2.6, strength := 1.0) -> void:
	_cheer_left = maxf(_cheer_left, duration)
	_cheer_target = maxf(_cheer_target, clampf(strength, 0.0, 1.25))


func _process(dt: float) -> void:
	if _mat == null:
		return
	if _cheer_left > 0.0:
		_cheer_left = maxf(0.0, _cheer_left - dt)
		var want := _cheer_target * smoothstep(0.0, 0.45, _cheer_left)
		_cheer = lerpf(_cheer, want, 1.0 - exp(-10.0 * dt))
	elif _cheer > 0.002:
		_cheer = lerpf(_cheer, 0.0, 1.0 - exp(-5.0 * dt))
		if _cheer <= 0.002:
			_cheer = 0.0
			_cheer_target = 0.0
	_mat.set_shader_parameter(&"cheer", _cheer)


func _piece(pose: Transform3D, center: Vector3, size: Vector3, color: Color,
		pitch := 0.0, roll := 0.0, custom := Color.BLACK) -> void:
	var basis := Basis.from_euler(Vector3(pitch, 0, roll))
	var scale_factor := Vector3(size.x, size.y / 1.5, size.z)
	_pieces.append(pose * Transform3D(basis.scaled_local(scale_factor), center))
	_colors.append(color.srgb_to_linear())
	_customs.append(custom)


func _fan(pose: Transform3D, coat: Color, hat: Color, skin: Color, style: int,
		fan_phase: float, base_y: float, fan_seed: float) -> void:
	var body_meta := Color(fan_phase, base_y, 0.0, fan_seed)
	var arm_meta := Color(fan_phase, base_y, 1.0, fan_seed)
	var boots := Color("231d20")
	var pants := Color("1d2c42")
	for side: float in [-1.0, 1.0]:
		_piece(pose, Vector3(side * 0.12, 0.45, 0), Vector3(0.18, 0.91, 0.21), pants, 0, side * 0.04, body_meta)
		_piece(pose, Vector3(side * 0.14, 0.10, 0.045), Vector3(0.19, 0.23, 0.32), boots, 0, 0, body_meta)
		# Some clap or wave. The others have their hands tucked in their pockets.
		var wave := style == 0 and side > 0
		if wave:
			_piece(pose, Vector3(0.37, 1.46, 0.07), Vector3(0.18, 0.65, 0.2), coat, 0.18, -0.48, arm_meta)
			_piece(pose, Vector3(0.5, 1.73, 0.13), Vector3(0.15, 0.22, 0.16), pants, 0, 0, arm_meta)
		else:
			var clap := style == 1
			var limb_meta := arm_meta if clap else body_meta
			_piece(pose, Vector3(side * 0.285, 1.17, 0.04), Vector3(0.18, 0.48, 0.21), coat, -0.27, side * 0.16, limb_meta)
			_piece(pose, Vector3(side * 0.23, 1.14 if clap else 0.98, 0.215),
				Vector3(0.17, 0.37, 0.17), coat, 0.86 if clap else 2.2, side * 0.78, limb_meta)
			_piece(pose, Vector3(side * 0.097, 1.26 if clap else 0.9, 0.325 if clap else 0.21),
				Vector3(0.155, 0.19, 0.15), pants, 0, 0, limb_meta)
		_piece(pose, Vector3(0.056 * side, 1.602, 0.156), Vector3(0.024, 0.028, 0.02), boots, 0, 0, body_meta)
	_piece(pose, Vector3(0, 1.05, 0), Vector3(0.52, 0.85, 0.42), coat, 0, 0, body_meta)
	_piece(pose, Vector3(0, 0.78, 0), Vector3(0.54, 0.23, 0.44), coat.darkened(0.1), 0, 0, body_meta)
	_piece(pose, Vector3(0, 1.58, 0), Vector3(0.295, 0.37, 0.33), skin, 0, 0, body_meta)
	_piece(pose, Vector3(0, 1.555, 0.16), Vector3(0.055, 0.065, 0.055), skin, 0, 0, body_meta)
	_piece(pose, Vector3(0, 1.415, 0), Vector3(0.45, 0.18, 0.46), hat, 0, 0.1, body_meta)
	_piece(pose, Vector3(0.1, 1.25, 0.207), Vector3(0.125, 0.37, 0.065), hat, -0.16, 0.16, body_meta)
	_piece(pose, Vector3(0, 1.752, -0.02), Vector3(0.345, 0.275, 0.37), hat, 0, 0, body_meta)
	_piece(pose, Vector3(0, 1.689, 0), Vector3(0.36, 0.10, 0.39), hat.lightened(0.24), 0, 0, body_meta)
	if style != 2:
		_piece(pose, Vector3(0, 1.905, -0.04), Vector3(0.125, 0.13, 0.125), Color("fbe6c9"), 0, 0, body_meta)
