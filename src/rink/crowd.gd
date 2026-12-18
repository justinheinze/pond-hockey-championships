extends MultiMeshInstance3D
## The bundled-up spectators share a single rounded mesh, including their
## scarves and mittens. Pose and colour each piece once when the pond loads.

## Where each knot of people stands along the bank, and how many are in it.
## Set these before the crowd is added to the scene.
var clusters: Array = [-19, -9, -4, 5, 10, 19]
var per_cluster := 5
var near_z := -14.35
var far_z := -15.3
var ground := 0.1

var _pieces: Array[Transform3D] = []
var _colors: Array[Color] = []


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
			_fan(pose, coats[rng.randi_range(0, 5)], coats[rng.randi_range(0, 5)], skin, rng.randi_range(0, 4))

	var mesh := CapsuleMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.5
	mesh.radial_segments = 10
	mesh.rings = 3
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.9
	mesh.material = mat
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = mesh
	multimesh.instance_count = _pieces.size()
	for i in _pieces.size():
		multimesh.set_instance_transform(i, _pieces[i])
		multimesh.set_instance_color(i, _colors[i])
	_pieces.clear()
	_colors.clear()


func _piece(pose: Transform3D, center: Vector3, size: Vector3, color: Color, pitch := 0.0, roll := 0.0) -> void:
	var basis := Basis.from_euler(Vector3(pitch, 0, roll))
	var scale_factor := Vector3(size.x, size.y / 1.5, size.z)
	_pieces.append(pose * Transform3D(basis.scaled_local(scale_factor), center))
	_colors.append(color.srgb_to_linear())


func _fan(pose: Transform3D, coat: Color, hat: Color, skin: Color, style: int) -> void:
	var boots := Color("231d20")
	var pants := Color("1d2c42")
	for side: float in [-1.0, 1.0]:
		_piece(pose, Vector3(side * 0.12, 0.45, 0), Vector3(0.18, 0.91, 0.21), pants, 0, side * 0.04)
		_piece(pose, Vector3(side * 0.14, 0.10, 0.045), Vector3(0.19, 0.23, 0.32), boots)
		# Some clap or wave. The others have their hands tucked in their pockets.
		var wave := style == 0 and side > 0
		if wave:
			_piece(pose, Vector3(0.37, 1.46, 0.07), Vector3(0.18, 0.65, 0.2), coat, 0.18, -0.48)
			_piece(pose, Vector3(0.5, 1.73, 0.13), Vector3(0.15, 0.22, 0.16), pants)
		else:
			var clap := style == 1
			_piece(pose, Vector3(side * 0.285, 1.17, 0.04), Vector3(0.18, 0.48, 0.21), coat, -0.27, side * 0.16)
			_piece(pose, Vector3(side * 0.23, 1.14 if clap else 0.98, 0.215),
				Vector3(0.17, 0.37, 0.17), coat, 0.86 if clap else 2.2, side * 0.78)
			_piece(pose, Vector3(side * 0.097, 1.26 if clap else 0.9, 0.325 if clap else 0.21),
				Vector3(0.155, 0.19, 0.15), pants)
		_piece(pose, Vector3(0.056 * side, 1.602, 0.156), Vector3(0.024, 0.028, 0.02), boots)
	_piece(pose, Vector3(0, 1.05, 0), Vector3(0.52, 0.85, 0.42), coat)
	_piece(pose, Vector3(0, 0.78, 0), Vector3(0.54, 0.23, 0.44), coat.darkened(0.1))
	_piece(pose, Vector3(0, 1.58, 0), Vector3(0.295, 0.37, 0.33), skin)
	_piece(pose, Vector3(0, 1.555, 0.16), Vector3(0.055, 0.065, 0.055), skin)
	_piece(pose, Vector3(0, 1.415, 0), Vector3(0.45, 0.18, 0.46), hat, 0, 0.1)
	_piece(pose, Vector3(0.1, 1.25, 0.207), Vector3(0.125, 0.37, 0.065), hat, -0.16, 0.16)
	_piece(pose, Vector3(0, 1.752, -0.02), Vector3(0.345, 0.275, 0.37), hat)
	_piece(pose, Vector3(0, 1.689, 0), Vector3(0.36, 0.10, 0.39), hat.lightened(0.24))
	if style != 2:
		_piece(pose, Vector3(0, 1.905, -0.04), Vector3(0.125, 0.13, 0.125), Color("fbe6c9"))
