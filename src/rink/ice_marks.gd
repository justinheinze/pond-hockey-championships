class_name IceMarks
extends MultiMeshInstance3D
## Every cut and scrape the skates leave in the ice. Marks are quads in a
## fixed-size ring buffer: when it fills, the oldest are overwritten.

const CAPACITY := 16000

var _next := 0
var _count := 0


func _ready() -> void:
	add_to_group(&"ice_marks")
	var quad := PlaneMesh.new()
	quad.size = Vector2.ONE
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/ice_marks.gdshader")
	quad.material = mat
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = quad
	multimesh.instance_count = CAPACITY
	multimesh.visible_instance_count = 0
	custom_aabb = AABB(Vector3(-60.0, -1.0, -40.0), Vector3(120.0, 2.0, 80.0))
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Draw a mark on the ice from a to b (world space). strength is 0..1.
func add_mark(a: Vector3, b: Vector3, width: float, strength: float) -> void:
	var d := b - a
	d.y = 0.0
	var length := d.length()
	if length < 0.01:
		return
	var z := d / length
	var x := Vector3.UP.cross(z)
	var xform := Transform3D(Basis(x * width, Vector3.UP, z * length), (a + b) * 0.5)
	multimesh.set_instance_transform(_next, xform)
	multimesh.set_instance_color(_next, Color(1.0, 1.0, 1.0, clampf(strength, 0.0, 1.0)))
	_next = (_next + 1) % CAPACITY
	_count = mini(_count + 1, CAPACITY)
	multimesh.visible_instance_count = _count


func clear() -> void:
	_next = 0
	_count = 0
	multimesh.visible_instance_count = 0
