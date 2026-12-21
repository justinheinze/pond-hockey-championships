class_name Goal
extends StaticBody3D
## A pond hockey goal: a low weathered wooden box with a small mouth at each end
## and no goalie. The front of the box faces local +X.

signal scored(goal: Goal)

const WIDTH := 2.4
const DEPTH := 0.55
const HEIGHT := 0.30
const MOUTH_WIDTH := 0.6
const MOUTH_HEIGHT := 0.2
const PLANK := 0.04
const END_CAP := 0.05
## Distance from the middle of the box to the middle of each mouth.
const MOUTH_OFFSET := WIDTH * 0.5 - END_CAP - MOUTH_WIDTH * 0.5

## Turned off by the match after a goal so one shot can't count twice.
var armed := true

static var _shared_wood: StandardMaterial3D
static var _shared_paint: StandardMaterial3D
static var _shared_iron: StandardMaterial3D
static var _shared_cavity: StandardMaterial3D
static var _shared_seam: StandardMaterial3D

var _puck: Puck
var _wood: StandardMaterial3D
var _paint: StandardMaterial3D


static func _ensure_materials() -> void:
	if _shared_wood != null:
		return
	var grain := FastNoiseLite.new()
	grain.seed = 412
	grain.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	grain.frequency = 0.06
	grain.fractal_octaves = 4

	var wood_tex := NoiseTexture2D.new()
	wood_tex.width = 256
	wood_tex.height = 256
	wood_tex.noise = grain
	wood_tex.seamless = true
	wood_tex.color_ramp = Gradient.new()
	wood_tex.color_ramp.offsets = PackedFloat32Array([0.0, 0.35, 0.68, 1.0])
	wood_tex.color_ramp.colors = PackedColorArray([
		Color(0.46, 0.31, 0.18),
		Color(0.60, 0.43, 0.25),
		Color(0.68, 0.50, 0.30),
		Color(0.55, 0.40, 0.24),
	])

	var wood_bump := NoiseTexture2D.new()
	wood_bump.width = 256
	wood_bump.height = 256
	wood_bump.noise = grain
	wood_bump.seamless = true
	wood_bump.as_normal_map = true
	wood_bump.bump_strength = 2.6

	_shared_wood = StandardMaterial3D.new()
	_shared_wood.albedo_texture = wood_tex
	_shared_wood.normal_enabled = true
	_shared_wood.normal_texture = wood_bump
	_shared_wood.roughness = 0.84
	_shared_wood.uv1_triplanar = true
	_shared_wood.uv1_scale = Vector3(3.8, 3.8, 0.55)

	var scuff := FastNoiseLite.new()
	scuff.seed = 909
	scuff.noise_type = FastNoiseLite.TYPE_PERLIN
	scuff.frequency = 0.09
	var paint_tex := NoiseTexture2D.new()
	paint_tex.width = 128
	paint_tex.height = 128
	paint_tex.noise = scuff
	paint_tex.seamless = true
	paint_tex.color_ramp = Gradient.new()
	paint_tex.color_ramp.offsets = PackedFloat32Array([0.0, 0.16, 0.28, 0.85, 1.0])
	paint_tex.color_ramp.colors = PackedColorArray([
		Color(0.14, 0.10, 0.10),   # dark rubber puck scuff marks
		Color(0.62, 0.10, 0.09),
		Color(0.79, 0.13, 0.11),
		Color(0.84, 0.17, 0.14),
		Color(0.72, 0.46, 0.32),   # faint chipped timber grain
	])

	_shared_paint = StandardMaterial3D.new()
	_shared_paint.albedo_texture = paint_tex
	_shared_paint.roughness = 0.64
	_shared_paint.uv1_triplanar = true
	_shared_paint.uv1_scale = Vector3(2.8, 2.8, 1.8)

	_shared_iron = StandardMaterial3D.new()
	_shared_iron.albedo_color = Color("2a313a")
	_shared_iron.metallic = 0.68
	_shared_iron.roughness = 0.46

	_shared_cavity = StandardMaterial3D.new()
	_shared_cavity.albedo_color = Color(0.16, 0.11, 0.07)
	_shared_cavity.roughness = 0.96

	_shared_seam = StandardMaterial3D.new()
	_shared_seam.albedo_color = Color("462c17")
	_shared_seam.roughness = 0.92


func _ready() -> void:
	process_physics_priority = 20  # After the puck moves, before the clock expires.
	collision_layer = Layers.GOALS
	collision_mask = 0
	add_to_group(&"goals")

	_ensure_materials()
	_wood = _shared_wood
	_paint = _shared_paint

	# Contact shadow beneath the overhang, also visible on overcast ponds.
	var shade := Kit.flat(Color("26313e"))
	shade.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shade.albedo_color.a = 0.58
	var shadow := PlaneMesh.new()
	shadow.size = Vector2(DEPTH, WIDTH - 0.01)
	Kit.add(self, shadow, Vector3(-0.5*DEPTH, 0.003, 0), shade).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# A painted strip over each pocket makes the two targets legible from above.
	for side: float in [-1.0, 1.0]:
		_detail(Vector3(-0.094, HEIGHT + 0.004, side * MOUTH_OFFSET), Vector3(0.19, 0.008, MOUTH_WIDTH), _paint)
		# Darkened interior backplate inside each pocket so mouths pop cleanly from broadcast view.
		_detail(Vector3(-DEPTH + PLANK + 0.006, MOUTH_HEIGHT * 0.5, side * MOUTH_OFFSET),
			Vector3(0.01, MOUTH_HEIGHT - 0.01, MOUTH_WIDTH - 0.01), _shared_cavity)
	for i in [1, 2]:
		_detail(Vector3(-DEPTH * i / 3.0, HEIGHT + 0.003, 0.0), Vector3(0.012, 0.006, WIDTH), _shared_seam)
	# Forged corner brackets and lag bolts holding the carpenter box together.
	for side: float in [-1.0, 1.0]:
		var z_end := side * (WIDTH * 0.5 - 0.012)
		_detail(Vector3(-DEPTH + 0.055, HEIGHT + 0.006, z_end), Vector3(0.11, 0.010, 0.045), _shared_iron)
		_detail(Vector3(-0.055, HEIGHT + 0.006, z_end), Vector3(0.11, 0.010, 0.045), _shared_iron)
		_detail(Vector3(-DEPTH - 0.004, HEIGHT * 0.5, side * (WIDTH * 0.5 - 0.04)), Vector3(0.012, HEIGHT - 0.03, 0.06), _shared_iron)
	for x in [-0.48, -0.28, -0.07]:
		for z in [-1.16, 1.16]:
			_detail(Vector3(x, HEIGHT + 0.007, z), Vector3(0.026, 0.012, 0.026), _shared_iron)

	var inner := MOUTH_OFFSET - MOUTH_WIDTH * 0.5  # where each mouth ends toward the middle
	_plank(Vector3(-DEPTH + PLANK * 0.5, HEIGHT * 0.5, 0.0), Vector3(PLANK, HEIGHT, WIDTH), _wood)             # back
	_plank(Vector3(-DEPTH * 0.5, HEIGHT - PLANK * 0.5, 0.0), Vector3(DEPTH, PLANK, WIDTH), _wood)              # top
	_plank(Vector3(-PLANK * 0.5, HEIGHT * 0.5, 0.0), Vector3(PLANK, HEIGHT, inner * 2.0), _wood)               # front, between the mouths
	for side: float in [-1.0, 1.0]:
		_plank(Vector3(-DEPTH * 0.5, HEIGHT * 0.5, side * (WIDTH - END_CAP) * 0.5), Vector3(DEPTH, HEIGHT, END_CAP), _wood)  # end
		_plank(Vector3(-DEPTH * 0.5, HEIGHT * 0.5, side * (inner - PLANK * 0.5)), Vector3(DEPTH, HEIGHT, PLANK), _wood)      # pocket wall
		_plank(Vector3(-PLANK * 0.5, (HEIGHT + MOUTH_HEIGHT) * 0.5, side * MOUTH_OFFSET),
			Vector3(PLANK + 0.01, HEIGHT - MOUTH_HEIGHT, MOUTH_WIDTH), _paint)                                               # painted lintel over the mouth

	# Puck rubs on the face and the return boards. Keep the mouths open.
	var rubs := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 7302 + int(position.x * 27)
	for i in 28:
		var side := 1.0 if i % 2 == 0 else -1.0
		var mark := Vector3(0.001, rng.randf_range(0.03, 0.155), rng.randf_range(-0.49, 0.49))
		if i < 12:
			mark = Vector3(-DEPTH - 0.001, rng.randf_range(0.09,0.24), side * rng.randf_range(0.43,1.025))
		var scale_mark := Vector3(0.005, rng.randf_range(0.007,0.022),rng.randf_range(0.03,0.089))
		rubs.append(Transform3D(Basis(Vector3.RIGHT, rng.randf_range(-0.32,0.32)).scaled_local(scale_mark), mark))
	var scuffs := Kit.ball(0.5,1.0,6)
	scuffs.material = _shared_seam
	Kit.copies(self,"RubberScuffs",scuffs,rubs,false)
	_build_snow_tuck()


## Sculpted windblown snowdrift apron nestled cleanly behind the wooden back plank.
func _build_snow_tuck() -> void:
	var drift := FastNoiseLite.new()
	drift.seed = 2026
	drift.frequency = 1.6
	drift.fractal_octaves = 3
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Cross-section profile stepping back from the rear plank (-DEPTH) out onto the ice.
	var profile := [
		Vector2(0.00, 0.00),   # bottom flush against back plank
		Vector2(0.00, 0.145),  # crest tucked right up against the weathered wood
		Vector2(0.08, 0.125),
		Vector2(0.19, 0.072),
		Vector2(0.32, 0.024),
		Vector2(0.44, -0.010), # feathers cleanly below ice plane
	]
	var steps := 28
	var half_w := WIDTH * 0.5 + 0.14
	for i in steps + 1:
		var t := float(i) / float(steps)
		var z := lerpf(-half_w, half_w, t)
		# Taper height and reach smoothly to zero around both outer ends of the box.
		var end_fade := sin(t * PI)
		end_fade = pow(clampf(end_fade, 0.0, 1.0), 0.55)
		var n := drift.get_noise_2d(z * 1.4, 0.5)
		var h_scale := end_fade * (0.88 + 0.28 * n)
		var d_scale := end_fade * (0.90 + 0.22 * drift.get_noise_2d(z * 1.1, 4.2))
		for pt: Vector2 in profile:
			var x := -DEPTH - 0.003 - pt.x * d_scale
			var y := pt.y * h_scale if pt.y > 0.0 else pt.y
			st.add_vertex(Vector3(x, y, z))
	var stride := profile.size()
	for i in steps:
		var a := i * stride
		var b := (i + 1) * stride
		for j in stride - 1:
			st.add_index(a + j)
			st.add_index(b + j)
			st.add_index(a + j + 1)
			st.add_index(a + j + 1)
			st.add_index(b + j)
			st.add_index(b + j + 1)
	st.generate_normals()
	st.set_material(Rink.make_snow_material())
	var berm := MeshInstance3D.new()
	berm.mesh = st.commit()
	berm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(berm)


func _physics_process(_dt: float) -> void:
	if not armed:
		return
	if _puck == null:
		_puck = get_tree().get_first_node_in_group(&"puck") as Puck
		if _puck == null:
			return
	if _puck.state == Puck.State.BURIED:
		return
	# In: the whole puck is past the front face, inside one of the two pockets.
	var p := to_local(_puck.global_position)
	if p.x < -Puck.RADIUS and p.x > -DEPTH and p.y < HEIGHT:
		if absf(absf(p.z) - MOUTH_OFFSET) < MOUTH_WIDTH * 0.5:
			scored.emit(self)


## Direction the goal faces (world space).
func front_normal() -> Vector3:
	return global_basis.x.normalized()


## The middle of each mouth on the goal's front face (world space).
func mouth_targets() -> Array[Vector3]:
	return [
		to_global(Vector3(0.0, 0.0, MOUTH_OFFSET)),
		to_global(Vector3(0.0, 0.0, -MOUTH_OFFSET)),
	]


func _detail(center: Vector3, size: Vector3, material: Material, cast_shadow := false) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = center
	if not cast_shadow:
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(visual)


func _plank(center: Vector3, size: Vector3, material: Material) -> void:
	_detail(center, size, material, true)
	var box := BoxShape3D.new()
	box.size = size
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position = center
	add_child(shape)
