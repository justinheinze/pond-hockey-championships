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

var goals: Array[Goal] = []
var marks: IceMarks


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


## Shared snow material so the banks, the pond and the shore all match.
static func make_snow_material() -> StandardMaterial3D:
	var drift := FastNoiseLite.new()
	drift.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	drift.frequency = 0.02
	var bumps := NoiseTexture2D.new()
	bumps.noise = drift
	bumps.seamless = true
	bumps.as_normal_map = true
	bumps.bump_strength = 3.0
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.9, 0.93, 0.98)
	mat.roughness = 0.95
	mat.normal_enabled = true
	mat.normal_texture = bumps
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE * 0.12
	return mat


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


## Lumpy piles of shoveled snow around the ice. Purely visual.
func _build_banks() -> void:
	var lump := SphereMesh.new()
	lump.radius = 0.5
	lump.height = 1.0
	lump.radial_segments = 9
	lump.rings = 5
	lump.material = make_snow_material()

	var rng := RandomNumberGenerator.new()
	rng.seed = 1987
	var half := half_extents()
	var spots: Array[Transform3D] = []
	var step := 0.5
	# Walk the perimeter; `out` points away from the ice.
	var edges := [
		[Vector3(-half.x, 0, -half.y), Vector3(half.x, 0, -half.y), Vector3(0, 0, -1)],
		[Vector3(-half.x, 0, half.y), Vector3(half.x, 0, half.y), Vector3(0, 0, 1)],
		[Vector3(-half.x, 0, -half.y), Vector3(-half.x, 0, half.y), Vector3(-1, 0, 0)],
		[Vector3(half.x, 0, -half.y), Vector3(half.x, 0, half.y), Vector3(1, 0, 0)],
	]
	for edge: Array in edges:
		var a: Vector3 = edge[0]
		var b: Vector3 = edge[1]
		var out: Vector3 = edge[2]
		var count := int(a.distance_to(b) / step) + 3
		for i in count:
			var along := a.lerp(b, float(i - 1) / float(count - 3))
			for row in 2:
				var size := Vector3(
					rng.randf_range(0.9, 1.5),
					rng.randf_range(0.65, 1.05) * (1.0 if row == 0 else 0.7),
					rng.randf_range(0.9, 1.5))
				var offset := 0.62 + row * 0.75 + rng.randf_range(-0.08, 0.12)
				var origin := along + out * offset + Vector3(0.0, 0.08, 0.0)
				var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(size)
				spots.append(Transform3D(basis, origin))

	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = lump
	multimesh.instance_count = spots.size()
	for i in spots.size():
		multimesh.set_instance_transform(i, spots[i])
	var banks := MultiMeshInstance3D.new()
	banks.name = "Snowbanks"
	banks.multimesh = multimesh
	add_child(banks)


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
