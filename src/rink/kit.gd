class_name Kit
extends RefCounted
## Small helpers for building scenery out of simple shapes in code.


static func box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


static func cyl(top: float, bottom: float, height: float, sides := 12) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = sides
	mesh.rings = 1
	return mesh


static func ball(radius: float, height := -1.0, sides := 12) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0 if height < 0.0 else height
	mesh.radial_segments = sides
	mesh.rings = maxi(4, sides / 2)
	return mesh


static func prism(size: Vector3) -> PrismMesh:
	var mesh := PrismMesh.new()
	mesh.size = size
	return mesh


static func flat(color: Color, roughness := 0.9) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	return mat


## Something that gives off its own light: a window, a bulb, a flame.
static func lit(color: Color, energy: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = energy
	return mat


static func add(parent: Node3D, mesh: Mesh, at: Vector3, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = at
	parent.add_child(node)
	return node


static func group(parent: Node3D, node_name: String, at := Vector3.ZERO, turn := 0.0) -> Node3D:
	var node := Node3D.new()
	node.name = node_name
	node.position = at
	node.rotation.y = turn
	parent.add_child(node)
	return node


## A warm or cool pool of light with no shadows.
static func lamp(parent: Node3D, at: Vector3, color: Color, energy: float, reach: float) -> OmniLight3D:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = color
	light.light_energy = energy
	light.omni_range = reach
	parent.add_child(light)
	return light


static func words(parent: Node3D, text: String, at: Vector3, pixel: float, color := Color("fff3db")) -> Label3D:
	var label := Label3D.new()
	label.position = at
	label.text = text
	label.font_size = 56
	label.pixel_size = pixel
	label.modulate = color
	label.outline_size = 0
	parent.add_child(label)
	return label


## Many copies of one mesh drawn together.
static func copies(parent: Node3D, node_name: String, mesh: Mesh, spots: Array, shadows := true) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = spots.size()
	for i in spots.size():
		multimesh.set_instance_transform(i, spots[i])
	var node := MultiMeshInstance3D.new()
	node.name = node_name
	node.multimesh = multimesh
	if not shadows:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return node


static func snow_shadows(parent: Node3D, spots: Array) -> void:
	var ground := PlaneMesh.new()
	ground.size = Vector2.ONE
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/snow_contact.gdshader")
	ground.material = mat
	copies(parent, "ContactShadows", ground, spots, false)


## Vertex-coloured, matte, and visible from both sides: for trees and rocks
## built with a SurfaceTool.
static func painted(two_sided := true) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = 1.0
	if two_sided:
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


## A tapered limb from a to b with `sides` faces, added to a SurfaceTool.
static func limb(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float, sides := 5) -> void:
	var along := (b - a).normalized()
	var across := along.cross(Vector3.UP if absf(along.y) < 0.95 else Vector3.RIGHT).normalized()
	var other := along.cross(across)
	for i in sides:
		var a0 := TAU * i / sides
		var a1 := TAU * (i + 1) / sides
		var d0 := across * cos(a0) + other * sin(a0)
		var d1 := across * cos(a1) + other * sin(a1)
		st.add_vertex(a + d0 * ra)
		st.add_vertex(b + d0 * rb)
		st.add_vertex(a + d1 * ra)
		st.add_vertex(a + d1 * ra)
		st.add_vertex(b + d0 * rb)
		st.add_vertex(b + d1 * rb)
