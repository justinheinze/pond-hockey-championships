extends MultiMeshInstance3D
## The bundled-up spectators are built from one rounded shape, including their
## scarves and mittens. Pose and colour each piece once when the pond loads,
## then animate sway, mitten waves, and goal cheers on the GPU.
##
## The pieces go in two batches. Coats, limbs and hoods are the body: they
## cast the shadows. Mittens, boots, brims and the rest are trim, too small to
## show in a shadow from the bank, so they stay out of the shadow passes.

const FACE := preload("res://art/models/spectator.glb")
const CROWD_SHADER := preload("res://shaders/crowd.gdshader")
static var _face_mesh: Mesh

## Where each knot of people stands along the bank, and how many are in it.
## Set these before the crowd is added to the scene.
var clusters: Array = [-19, -9, -4, 5, 10, 19]
var per_cluster := 5
var near_z := -14.35
var far_z := -15.3
var ground := 0.1
var club_colors: Array[Color] = [Color("b5192a"), Color("f4b822"), Color("40bce9"), Color("11704b")]

var _heads: Array[Transform3D] = []
var _skin: Array[Color] = []
var _head_meta: Array[Color] = []
var _pieces: Array[Transform3D] = []
var _colors: Array[Color] = []
var _customs: Array[Color] = []
var _trim_pieces: Array[Transform3D] = []
var _trim_colors: Array[Color] = []
var _trim_customs: Array[Color] = []
var _mat: ShaderMaterial
var _breath: CPUParticles3D
var _cheer := 0.0
var _cheer_left := 0.0
var _cheer_target := 0.0


func _ready() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 612 + int(absf(far_z)*173.0)
	var shadows := []
	var coats := [Color("14243b"), Color("892034"), Color("b47832"), Color("dbcebc"),
		Color("173f3f"), Color("365274"), Color("783124"), Color("2f4a32")]
	for cluster: float in clusters:
		for i in per_cluster:
			var at := Vector3(cluster + (i - 2) * 0.87 + rng.randf_range(-0.12, 0.12), ground, rng.randf_range(far_z, near_z))
			var turn := -at.x * 0.023 + rng.randf_range(-0.35, 0.35)
			var size := rng.randf_range(0.85, 1.07)
			var pose := Transform3D(Basis(Vector3.UP, turn).scaled_local(Vector3(rng.randf_range(0.86, 1.07), 1, 0.95) * size), at)
			var shadow := pose.scaled_local(Vector3(0.95,1.0,0.65))
			shadow.origin.y = 0.102
			shadows.append(shadow)
			var skin := Color("784228").lerp(Color("f3bc92"), rng.randf())
			var fan_phase := rng.randf() * TAU
			var fan_seed := rng.randf()
			var coat: Color = club_colors[rng.randi_range(0, club_colors.size() - 1)] if rng.randf() < 0.32 else coats[rng.randi_range(0, coats.size() - 1)]
			var hat_col: Color = club_colors[rng.randi_range(0, club_colors.size() - 1)] if rng.randf() < 0.40 else coats[rng.randi_range(0, coats.size() - 1)]
			_fan(pose, coat, hat_col, skin, rng.randi_range(0, 5), fan_phase, at.y, fan_seed)

	Kit.snow_shadows(self, shadows)
	_mat = ShaderMaterial.new()
	_mat.shader = CROWD_SHADER
	_mat.set_shader_parameter(&"cheer", 0.0)
	# The nearest a camera gets to the bank is about 15 m, where a coat is
	# some 60 pixels across and a mitten 20: eight sides read as round.
	multimesh = _batch(_capsule(8, 2), _pieces, _colors, _customs)
	var trim := MultiMeshInstance3D.new()
	trim.name = "Trim"
	trim.multimesh = _batch(_capsule(8, 1), _trim_pieces, _trim_colors, _trim_customs)
	trim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trim.extra_cull_margin = 1.0
	add_child(trim)
	# The low-resolution heads share one extra draw per row. Feed them
	# the exact same phase, animation seed and shader as the winter coats.
	# Coats, hoods and hats already cast the head shadow, so faces skip shadows.
	if _face_mesh == null:
		var source := FACE.instantiate()
		_face_mesh = (source.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
		source.free()
	var faces := MultiMeshInstance3D.new()
	faces.name = "Faces"
	faces.multimesh = _batch(_face_mesh, _heads, _skin, _head_meta)
	faces.material_override = _mat
	faces.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	faces.extra_cull_margin = 1.0
	add_child(faces)
	_add_crowd_breath()
	_heads.clear()
	_skin.clear()
	_head_meta.clear()
	extra_cull_margin = 1.0
	_pieces.clear()
	_colors.clear()
	_customs.clear()
	_trim_pieces.clear()
	_trim_colors.clear()
	_trim_customs.clear()


func _capsule(sides: int, rings: int) -> CapsuleMesh:
	var mesh := CapsuleMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.5
	mesh.radial_segments = sides
	mesh.rings = rings
	mesh.material = _mat
	return mesh


func _add_crowd_breath() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.42, 0.42)
	var falloff := GradientTexture2D.new()
	falloff.gradient = Gradient.new()
	falloff.gradient.colors = PackedColorArray([Color(0.92, 0.96, 1.0, 0.22), Color(0.92, 0.96, 1.0, 0.0)])
	falloff.fill = GradientTexture2D.FILL_RADIAL
	falloff.fill_from = Vector2(0.5, 0.5)
	falloff.fill_to = Vector2(1.0, 0.5)
	var bmat := StandardMaterial3D.new()
	bmat.albedo_texture = falloff
	bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	bmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	quad.material = bmat
	_breath = CPUParticles3D.new()
	_breath.name = "CrowdBreath"
	_breath.mesh = quad
	_breath.position = Vector3(0.0, ground + 1.56, (near_z + far_z) * 0.5 + 0.22)
	_breath.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_breath.emission_box_extents = Vector3(20.0, 0.14, 0.45)
	_breath.amount = clampi(clusters.size() * 3, 8, 28)
	_breath.lifetime = 1.55
	_breath.preprocess = 1.5
	_breath.direction = Vector3(0.0, 0.72, 0.55)
	_breath.spread = 24.0
	_breath.gravity = Vector3(0.18, 0.28, 0.0)
	_breath.initial_velocity_min = 0.22
	_breath.initial_velocity_max = 0.48
	_breath.scale_amount_min = 0.55
	_breath.scale_amount_max = 1.25
	_breath.color_ramp = Gradient.new()
	_breath.color_ramp.offsets = PackedFloat32Array([0.0, 0.35, 1.0])
	_breath.color_ramp.colors = PackedColorArray([Color(1, 1, 1, 0), Color.WHITE, Color(1, 1, 1, 0)])
	_breath.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_breath)


func _batch(shape: Mesh, poses: Array[Transform3D], colors: Array[Color], metadata: Array[Color]) -> MultiMesh:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = true
	batch.mesh = shape
	batch.instance_count = poses.size()
	for i in poses.size():
		batch.set_instance_transform(i, poses[i])
		batch.set_instance_color(i, colors[i])
		batch.set_instance_custom_data(i, metadata[i])
	return batch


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
	var at := pose * Transform3D(basis.scaled_local(scale_factor), center)
	# Body: a limb or a coat, or anything as broad as a hood.
	var girth := minf(size.x, size.z)
	if girth >= 0.3 or (girth >= 0.16 and size.y >= 0.3):
		_pieces.append(at)
		_colors.append(color.srgb_to_linear())
		_customs.append(custom)
	else:
		_trim_pieces.append(at)
		_trim_colors.append(color.srgb_to_linear())
		_trim_customs.append(custom)


func _fan(pose: Transform3D, coat: Color, hat: Color, skin: Color, style: int,
		fan_phase: float, base_y: float, fan_seed: float) -> void:
	var body_meta := Color(fan_phase, base_y, 0.0, fan_seed)
	var face_meta := Color(fan_phase, base_y, -1.0, fan_seed)
	var arm_meta := Color(fan_phase, base_y, 1.0, fan_seed)
	var boots := Color("231d20")
	var pants := Color("1d2c42").lerp(Color("54483e"), fan_seed)
	var head := pose * Transform3D(Basis(Vector3.UP, sin(fan_phase) * 0.21), Vector3(0,1.46,0.043))
	_heads.append(head)
	_skin.append(skin.srgb_to_linear())
	_head_meta.append(face_meta)
	for side: float in [-1.0, 1.0]:
		_piece(pose, Vector3(side * 0.12, 0.46, side*0.063), Vector3(0.167, 0.89, 0.19), pants, 0, side * 0.04, body_meta)
		_piece(pose, Vector3(side * 0.14, 0.078, side*0.063+0.044), Vector3(0.155, 0.165, 0.31), boots, 0, 0, body_meta)
		_piece(pose, Vector3(side*0.135,0.17,side*0.063), Vector3(0.17,0.22,0.20), boots, 0,0,body_meta)
		_piece(pose, Vector3(side*0.135,0.245,side*0.063), Vector3(0.174,0.066,0.205), pants.lightened(0.14), 0,0,body_meta)
		# Styles: 0 wave, 1 clap, 2 long-hair pocket stand, 3 cocoa mug/thermos, 4 stick holder, 5 mittens-in-pockets.
		var wave := style == 0 and side > 0
		var hold_stick := style == 4 and side > 0
		var hold_cocoa := style == 3
		if wave:
			_piece(pose, Vector3(0.37, 1.46, 0.07), Vector3(0.18, 0.65, 0.2), coat, 0.18, -0.48, arm_meta)
			_piece(pose, Vector3(0.5, 1.73, 0.13), Vector3(0.15, 0.22, 0.16), pants, 0, 0, arm_meta)
		elif hold_stick:
			_piece(pose, Vector3(0.31, 1.24, 0.12), Vector3(0.18, 0.50, 0.20), coat, 0.55, -0.22, arm_meta)
			_piece(pose, Vector3(0.33, 1.32, 0.30), Vector3(0.15, 0.18, 0.16), pants, 0, 0, arm_meta)
			# Wooden hockey stick pumped into the air on goals!
			_piece(pose, Vector3(0.35, 1.05, 0.33), Vector3(0.048, 1.85, 0.042), Color("8c5e35"), 0.05, -0.06, arm_meta)
			_piece(pose, Vector3(0.37, 1.92, 0.36), Vector3(0.055, 0.18, 0.052), Color("ece9df"), 0.05, -0.06, arm_meta)
			_piece(pose, Vector3(0.24, 0.16, 0.31), Vector3(0.34, 0.085, 0.036), Color("16181c"), 0.0, 0.22, body_meta)
		elif hold_cocoa:
			_piece(pose, Vector3(side * 0.27, 1.15, 0.08), Vector3(0.18, 0.46, 0.20), coat, -0.30, side * 0.18, body_meta)
			_piece(pose, Vector3(side * 0.16, 1.10, 0.26), Vector3(0.16, 0.34, 0.16), coat, 1.15, side * 0.62, body_meta)
			_piece(pose, Vector3(side * 0.08, 1.14, 0.34), Vector3(0.14, 0.17, 0.14), hat, 0, 0, body_meta)
		else:
			var clap := style == 1
			var limb_meta := arm_meta if clap else body_meta
			_piece(pose, Vector3(side * 0.285, 1.17, 0.04), Vector3(0.18, 0.48, 0.21), coat, -0.27, side * 0.16, limb_meta)
			_piece(pose, Vector3(side * 0.23, 1.14 if clap else 0.98, 0.215),
				Vector3(0.17, 0.37, 0.17), coat, 0.86 if clap else 2.2, side * 0.78, limb_meta)
			_piece(pose, Vector3(side * 0.097, 1.26 if clap else 0.9, 0.325 if clap else 0.21),
				Vector3(0.155, 0.19, 0.15), pants, 0, 0, limb_meta)
	if style == 3:
		# Steaming hot cocoa cup cradled between both mittens!
		_piece(pose, Vector3(0.0, 1.16, 0.37), Vector3(0.115, 0.165, 0.115), Color("d62828") if fan_seed > 0.5 else Color("ece7dc"), 0, 0, body_meta)
		_piece(pose, Vector3(0.0, 1.24, 0.37), Vector3(0.125, 0.032, 0.125), Color("f7f6f2"), 0, 0, body_meta)
	# Shape the parka with a high shoulder, body core and heavy hem; the
	# fragment shader adds quilted baffle stitching without extra capsules.
	_piece(pose, Vector3(0, 1.12, 0), Vector3(0.49, 0.78, 0.39), coat, 0, 0, body_meta)
	_piece(pose, Vector3(0, 0.84, 0), Vector3(0.505, 0.30, 0.415), coat.darkened(0.14), 0, 0, body_meta)
	_piece(pose, Vector3(0, 1.08, 0.205), Vector3(0.013, 0.64, 0.014), boots, 0, 0, body_meta)
	# Fur-trimmed parka hood collar behind the neck on half of fans.
	_piece(pose, Vector3(0,1.396,-0.094), Vector3(0.435,0.25,0.31), Color("c4b192") if fan_seed > 0.52 else coat.darkened(0.12), -0.13,0,body_meta)
	_piece(pose, Vector3(0,1.461,0.025), Vector3(0.345,0.13,0.337), hat, 0,0.12,body_meta)
	if style != 2:
		_piece(pose, Vector3(0.091,1.29,0.205), Vector3(0.104,0.365,0.048), hat, -0.16,0.16,body_meta)
	var hair := Color("251c18").lerp(Color("986440"), fan_seed)
	_piece(head, Vector3(0,0.112,-0.056), Vector3(0.181,0.196,0.14), hair, 0,0,body_meta)
	if style == 2:
		_piece(head, Vector3(0,0.019,-0.097), Vector3(0.214,0.314,0.112), hair, 0.24,0,body_meta)
	_piece(head, Vector3(0,0.219,-0.014), Vector3(0.218,0.168,0.245), hat, -0.16,0,body_meta)
	_piece(head, Vector3(0,0.197,-0.004), Vector3(0.223,0.059,0.25), hat.lightened(0.16), 0,0,body_meta)
	if style in [0, 1, 4]:
		_piece(head, Vector3(0,0.314,-0.034), Vector3(0.078,0.084,0.078), Color("fbe6c9"), 0,0,body_meta)
	elif style == 3:
		# Trapper hat fur ear flaps!
		for side: float in [-1.0, 1.0]:
			_piece(head, Vector3(side * 0.118, 0.11, -0.01), Vector3(0.048, 0.14, 0.085), Color("d5c4a1"), 0, side * 0.12, body_meta)
