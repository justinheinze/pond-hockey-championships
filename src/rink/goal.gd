class_name Goal
extends StaticBody3D
## A pond hockey goal: a low wooden box with a small mouth at each end and no
## goalie. The front of the box faces local +X.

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

var _puck: Puck
var _wood: StandardMaterial3D
var _paint: StandardMaterial3D


func _ready() -> void:
	process_physics_priority = 20  # After the puck moves, before the clock expires.
	collision_layer = Layers.GOALS
	collision_mask = 0
	add_to_group(&"goals")

	_wood = StandardMaterial3D.new()
	_wood.albedo_color = Color(0.63, 0.45, 0.27)
	_wood.roughness = 0.85
	_paint = StandardMaterial3D.new()
	_paint.albedo_color = Color(0.78, 0.12, 0.1)
	_paint.roughness = 0.7

	# A painted strip over each pocket makes the two targets legible from above.
	for side in [-1.0, 1.0]:
		_detail(Vector3(-0.094, HEIGHT + 0.004, side * MOUTH_OFFSET), Vector3(0.19, 0.008, MOUTH_WIDTH), _paint)
	var seam := StandardMaterial3D.new()
	seam.albedo_color = Color("56371e")
	for i in [1, 2]:
		_detail(Vector3(-DEPTH * i / 3, HEIGHT + 0.003, 0), Vector3(0.012, 0.006, WIDTH), seam)
	for x in [-0.48, -0.28, -0.07]:
		for z in [-1.16, 1.16]:
			_detail(Vector3(x, HEIGHT + 0.005, z), Vector3(0.028, 0.01, 0.028), seam)

	var inner := MOUTH_OFFSET - MOUTH_WIDTH * 0.5  # where each mouth ends toward the middle
	_plank(Vector3(-DEPTH + PLANK * 0.5, HEIGHT * 0.5, 0.0), Vector3(PLANK, HEIGHT, WIDTH), _wood)             # back
	_plank(Vector3(-DEPTH * 0.5, HEIGHT - PLANK * 0.5, 0.0), Vector3(DEPTH, PLANK, WIDTH), _wood)              # top
	_plank(Vector3(-PLANK * 0.5, HEIGHT * 0.5, 0.0), Vector3(PLANK, HEIGHT, inner * 2.0), _wood)               # front, between the mouths
	for side: float in [-1.0, 1.0]:
		_plank(Vector3(-DEPTH * 0.5, HEIGHT * 0.5, side * (WIDTH - END_CAP) * 0.5), Vector3(DEPTH, HEIGHT, END_CAP), _wood)  # end
		_plank(Vector3(-DEPTH * 0.5, HEIGHT * 0.5, side * (inner - PLANK * 0.5)), Vector3(DEPTH, HEIGHT, PLANK), _wood)      # pocket wall
		_plank(Vector3(-PLANK * 0.5, (HEIGHT + MOUTH_HEIGHT) * 0.5, side * MOUTH_OFFSET),
			Vector3(PLANK + 0.01, HEIGHT - MOUTH_HEIGHT, MOUTH_WIDTH), _paint)                                               # painted lintel over the mouth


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


func _detail(center: Vector3, size: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = center
	add_child(visual)


func _plank(center: Vector3, size: Vector3, material: Material) -> void:
	_detail(center, size, material)
	var box := BoxShape3D.new()
	box.size = size
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position = center
	add_child(shape)
