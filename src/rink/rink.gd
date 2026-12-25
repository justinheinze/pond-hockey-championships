class_name Rink
extends Node3D
## The shoveled rink: an ice sheet on the pond, the snowbanks around it, the
## walls that keep play in, and a box goal at each end. Everything is built in
## code from the numbers below, so resizing the rink is a one-line change.
##
## The rink is centred on the origin with its length along X.

signal goal_scored(goal: Goal)

@export var length := 44.0
@export var width := 22.0
## Distance from each end bank to the front of the goal.
@export var goal_inset := 3.6
## Pucks lifted higher than this clear the snowbank and are lost.
@export var bank_height := 0.45

## The clods a shovel leaves on the banks are drawn in patches this wide, in
## metres, so only the stretch of bank in frame is drawn.
const CHIP_PATCH := 11.0

var goals: Array[Goal] = []
var marks: IceMarks
var _ice: ShaderMaterial


func _ready() -> void:
	_build_ice()
	_build_snowfield()
	_build_banks()
	_build_walls()
	_build_goals()
	marks = IceMarks.new()
	marks.name = "IceMarks"
	add_child(marks)


func half_extents() -> Vector2:
	return Vector2(length, width) * 0.5


func set_goals_armed(armed: bool) -> void:
	for goal in goals:
		goal.armed = armed


static var _snow: ShaderMaterial


## Shared snow material so the banks, the pond, goals and roofs all match.
static func make_snow_material() -> ShaderMaterial:
	if _snow != null:
		return _snow
	var drift := FastNoiseLite.new()
	drift.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	drift.frequency = 0.02
	var bumps := NoiseTexture2D.new()
	bumps.noise = drift
	bumps.seamless = true
	bumps.as_normal_map = true
	bumps.bump_strength = 3.2
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/snow.gdshader")
	mat.set_shader_parameter(&"drift_normal", bumps)
	mat.set_shader_parameter(&"drift_scale", 0.12)
	mat.set_shader_parameter(&"sparkle_strength", 0.55)
	_snow = mat
	return mat


## Adjust snow micro-crystal sparkle strength for sunny vs overcast ponds.
func set_snow_sparkle(strength: float) -> void:
	make_snow_material().set_shader_parameter(&"sparkle_strength", strength)


## Each pond has its own ice: clear and dark, or milky under blown snow.
func tint_ice(deep: Color, milky: Color) -> void:
	_ice.set_shader_parameter(&"deep_color", deep)
	_ice.set_shader_parameter(&"milky_color", milky)


func _build_ice() -> void:
	var cloud := FastNoiseLite.new()
	cloud.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	cloud.frequency = 0.012
	cloud.fractal_octaves = 4
	var cloud_tex := NoiseTexture2D.new()
	cloud_tex.noise = cloud
	cloud_tex.seamless = true

	# Cellular noise is near zero along cell borders, which reads as cracks.
	var cracks := FastNoiseLite.new()
	cracks.noise_type = FastNoiseLite.TYPE_CELLULAR
	cracks.cellular_return_type = FastNoiseLite.RETURN_DISTANCE2_SUB
	cracks.frequency = 0.02
	cracks.fractal_type = FastNoiseLite.FRACTAL_NONE
	var crack_tex := NoiseTexture2D.new()
	crack_tex.noise = cracks
	crack_tex.seamless = true

	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/ice.gdshader")
	mat.set_shader_parameter(&"rink_half", half_extents())
	mat.set_shader_parameter(&"cloud_noise", cloud_tex)
	mat.set_shader_parameter(&"crack_noise", crack_tex)
	mat.set_shader_parameter(&"grooves_map", preload("res://art/marks/grooves.png"))
	mat.set_shader_parameter(&"seal", preload("res://art/marks/seal.png"))
	mat.set_shader_parameter(&"goal_x", length*0.5 - goal_inset)
	_ice = mat

	var sheet := PlaneMesh.new()
	sheet.size = Vector2(length, width)
	sheet.material = mat
	var ice := MeshInstance3D.new()
	ice.name = "Ice"
	ice.mesh = sheet
	ice.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ice)


## The snow-covered pond around the rink: four slabs framing the ice.
func _build_snowfield() -> void:
	var snow := make_snow_material()
	var half := half_extents()
	var far := 400.0
	var depth := 0.1
	var slabs := [
		[Vector3(0.0, 0.0, -(half.y + far) * 0.5), Vector2(far * 2.0, far - half.y)],
		[Vector3(0.0, 0.0, (half.y + far) * 0.5), Vector2(far * 2.0, far - half.y)],
		[Vector3(-(half.x + far) * 0.5, 0.0, 0.0), Vector2(far - half.x, width)],
		[Vector3((half.x + far) * 0.5, 0.0, 0.0), Vector2(far - half.x, width)],
	]
	for slab: Array in slabs:
		var mesh := PlaneMesh.new()
		mesh.size = slab[1]
		mesh.material = snow
		var node := MeshInstance3D.new()
		node.mesh = mesh
		node.position = (slab[0] as Vector3) + Vector3(0.0, depth, 0.0)
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)


## One continuous snowdrift. A steep inside lip follows the puck wall, then
## the snow settles into a wider, lower slope on the unshoveled pond.
func _build_banks() -> void:
	var half := half_extents()
	var corners := [
		Vector2(-half.x, -half.y), Vector2(half.x, -half.y),
		Vector2(half.x, half.y), Vector2(-half.x, half.y),
	]
	# Distance out from the boards, height as a fraction of the bank.
	var profile := [
		Vector2(-0.14, -0.04), Vector2(-0.02, 0.22), Vector2(0.11, 0.61),
		Vector2(0.26, 0.87), Vector2(0.48, 1.0), Vector2(0.73, 0.94),
		Vector2(1.05, 0.75), Vector2(1.42, 0.54), Vector2(1.84, 0.33), Vector2(2.26, 0.1),
	]
	var drift := FastNoiseLite.new()
	drift.seed = 1987
	drift.frequency = 0.85
	drift.fractal_octaves = 3
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Packed blue faces, broken chunks and fresh powder on the rim.
	var chips := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 40518
	var rows := 0
	for i in corners.size():
		var a: Vector2 = corners[i - 1]
		var b: Vector2 = corners[i]
		var count := ceili(a.distance_to(b) / 0.14)
		for j in count:
			# Expand the outer rows around the corners so adjacent sides meet.
			var pos := a.lerp(b, float(j) / count)
			var out := pos / half
			var pile := drift.get_noise_2dv(pos)
			var ridge := drift.get_noise_2dv(pos * 4.3)
			var height := bank_height * (1.0 + 0.47 * pile + 0.22 * ridge)
			# A shovel pushes up a fan of clods at each stroke.
			if rng.randf() < 0.23:
				var size := rng.randf_range(0.055, 0.17)
				for k in rng.randi_range(3, 8):
					var r := size * rng.randf_range(0.28, 1.0)
					var center := pos + (b - a).normalized() * rng.randf_range(-0.29, 0.29)
					center += out * rng.randf_range(-0.14, 0.045)
					var basis := Basis(Vector3.UP, rng.randf_range(-PI, PI)) * Basis(Vector3.RIGHT, rng.randf_range(-0.6, 0.6))
					chips.append(Transform3D(basis.scaled_local(Vector3(r, r * 0.74, r * 1.28)), Vector3(center.x, r*0.26, center.y)))
			for sample: Vector2 in profile:
				var v := pos + out * sample.x
				var ripple := drift.get_noise_2dv(v * 2.7)
				v += out * (ripple * 0.145 + ridge * 0.046)
				var crust := drift.get_noise_2dv(v * 9.3)
				var y := height * sample.y * (1.0 + ripple * 0.37 + crust * 0.18)
				var cold := (1.0 - smoothstep(-0.05, 0.46, sample.x)) * (0.65 - crust * 0.45)
				st.set_color(Color.WHITE.lerp(Color(0.46, 0.63, 0.84), cold))
				st.add_vertex(Vector3(v.x, y, v.y))
			rows += 1
	var stride := profile.size()
	for i in rows:
		var a := i * stride
		var b := ((i + 1) % rows) * stride
		for j in stride - 1:
			st.add_index(a + j)
			st.add_index(a + j + 1)
			st.add_index(b + j)
			st.add_index(b + j)
			st.add_index(a + j + 1)
			st.add_index(b + j + 1)
	st.generate_normals()
	st.set_material(make_snow_material())
	var banks := MeshInstance3D.new()
	banks.name = "Snowbanks"
	banks.mesh = st.commit()
	add_child(banks)
	var clod := Kit.ball(1.0, 1.5, 6)
	clod.material = make_snow_material()
	Kit.patches(banks, "ShovelChips", clod, chips, CHIP_PATCH, false)


## Colliders: low banks stop a sliding puck, tall invisible walls stop skaters.
func _build_walls() -> void:
	var half := half_extents()
	var thick := 2.0
	var banks := StaticBody3D.new()
	banks.name = "PuckBanks"
	banks.collision_layer = Layers.PUCK_BANKS
	banks.collision_mask = 0
	add_child(banks)
	var walls := StaticBody3D.new()
	walls.name = "SkaterWalls"
	walls.collision_layer = Layers.SKATER_WALLS
	walls.collision_mask = 0
	add_child(walls)

	var sides := [
		[Vector3(0, 0, -(half.y + thick * 0.5)), Vector3(length + thick * 2.0, 1, thick)],
		[Vector3(0, 0, half.y + thick * 0.5), Vector3(length + thick * 2.0, 1, thick)],
		[Vector3(-(half.x + thick * 0.5), 0, 0), Vector3(thick, 1, width)],
		[Vector3(half.x + thick * 0.5, 0, 0), Vector3(thick, 1, width)],
	]
	for side: Array in sides:
		var center: Vector3 = side[0]
		var size: Vector3 = side[1]
		_add_box(banks, center + Vector3(0, bank_height * 0.5, 0), Vector3(size.x, bank_height, size.z))
		_add_box(walls, center + Vector3(0, 2.0, 0), Vector3(size.x, 4.0, size.z))


func _build_goals() -> void:
	var half := half_extents()
	for side: float in [-1.0, 1.0]:
		var goal := Goal.new()
		goal.name = "GoalWest" if side < 0.0 else "GoalEast"
		goal.position = Vector3(side * (half.x - goal_inset), 0.0, 0.0)
		# Each goal's front (+X) faces centre ice.
		goal.rotation.y = 0.0 if side < 0.0 else PI
		add_child(goal)
		goal.scored.connect(func(g: Goal) -> void: goal_scored.emit(g))
		goals.append(goal)


func _add_box(body: StaticBody3D, center: Vector3, size: Vector3) -> void:
	var box := BoxShape3D.new()
	box.size = size
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position = center
	body.add_child(shape)
