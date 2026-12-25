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
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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


## Many copies of one mesh, drawn a patch at a time. A batch of copies is
## drawn whole or not at all, so one batch spread around the pond is always
## drawn in full. Patches `cell` metres square let the camera, and each shadow
## pass, skip the ones it cannot see.
static func patches(parent: Node3D, node_name: String, mesh: Mesh, spots: Array, cell: float, shadows := true) -> Node3D:
	var by_cell: Dictionary[Vector2i, Array] = {}
	for spot: Transform3D in spots:
		var key := Vector2i((Vector2(spot.origin.x, spot.origin.z) / cell).floor())
		if not by_cell.has(key):
			by_cell[key] = []
		by_cell[key].append(spot)
	var holder := group(parent, node_name)
	for part: Array in by_cell.values():
		copies(holder, "Patch", mesh, part, shadows)
	return holder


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


static var _baked_flat_mats: Dictionary = {}


static func _baked_flat_mat(rough_bucket: int) -> StandardMaterial3D:
	if not _baked_flat_mats.has(rough_bucket):
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.vertex_color_is_srgb = true
		mat.roughness = float(rough_bucket) * 0.1
		_baked_flat_mats[rough_bucket] = mat
	return _baked_flat_mats[rough_bucket]


static func _can_vcol_merge(mesh: Mesh, mat: Material) -> bool:
	if not (mesh is PrimitiveMesh) or not (mat is StandardMaterial3D):
		return false
	var sm := mat as StandardMaterial3D
	return sm.albedo_texture == null and not sm.normal_enabled and not sm.emission_enabled \
		and sm.transparency == BaseMaterial3D.TRANSPARENCY_DISABLED and sm.metallic < 0.05 \
		and not sm.clearcoat_enabled and not sm.vertex_color_use_as_albedo


## Collapse static MeshInstance3D children of `group` into at most two merged
## meshes (shadow-casting body + no-shadow fine detail), merging plain flat
## primitives by vertex colour so a 100-piece building renders in 1-3 draws.
## Preserves Lights, Labels, MultiMeshes, Particles and the group node itself.
static func bake_group(group: Node3D, cast_shadows := true, min_shadow_diag := 0.55) -> void:
	var items: Array = []  # [{node, xf}]
	var stack: Array = [[group, Transform3D.IDENTITY]]
	while not stack.is_empty():
		var pair: Array = stack.pop_back()
		var parent_node: Node3D = pair[0]
		var parent_xf: Transform3D = pair[1]
		for child in parent_node.get_children():
			if child is MeshInstance3D and child.visible and child.mesh != null:
				items.append({"node": child, "xf": parent_xf * (child as Node3D).transform})
			elif child.get_class() == "Node3D":
				stack.append([child, parent_xf * (child as Node3D).transform])
	if items.size() < 2:
		return

	var shdw_vcol: Dictionary = {}  # rough_bucket -> SurfaceTool
	var trim_vcol: Dictionary = {}
	var shdw_mats: Dictionary = {}  # Material -> SurfaceTool
	var trim_mats: Dictionary = {}

	for entry: Dictionary in items:
		var mi: MeshInstance3D = entry.node
		var xf: Transform3D = entry.xf
		var mesh: Mesh = mi.mesh
		var diag := (xf * mesh.get_aabb()).size.length()
		var wants_shadow := cast_shadows \
			and mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF \
			and diag >= min_shadow_diag
		var flip := xf.basis.determinant() < 0.0
		var nrm_basis := xf.basis.inverse().transposed()
		for s in mesh.get_surface_count():
			var mat := mi.get_active_material(s)
			if _can_vcol_merge(mesh, mat):
				var sm := mat as StandardMaterial3D
				var rb := clampi(roundi(sm.roughness * 10.0), 0, 10)
				var dict := shdw_vcol if wants_shadow else trim_vcol
				var st: SurfaceTool
				if dict.has(rb):
					st = dict[rb]
				else:
					st = SurfaceTool.new()
					st.begin(Mesh.PRIMITIVE_TRIANGLES)
					dict[rb] = st
				var arrays := mesh.surface_get_arrays(s)
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var nrms: Variant = arrays[Mesh.ARRAY_NORMAL]
				var idx: Variant = arrays[Mesh.ARRAY_INDEX]
				var count: int = idx.size() if idx != null else verts.size()
				st.set_color(sm.albedo_color)
				for k in range(0, count, 3):
					var i0: int = idx[k] if idx != null else k
					var i1: int = idx[k + (2 if flip else 1)] if idx != null else (k + (2 if flip else 1))
					var i2: int = idx[k + (1 if flip else 2)] if idx != null else (k + (1 if flip else 2))
					for vi: int in [i0, i1, i2]:
						if nrms != null:
							st.set_normal((nrm_basis * (nrms as PackedVector3Array)[vi]).normalized())
						st.add_vertex(xf * verts[vi])
			else:
				var dict := shdw_mats if wants_shadow else trim_mats
				var st: SurfaceTool
				if dict.has(mat):
					st = dict[mat]
				else:
					st = SurfaceTool.new()
					st.begin(Mesh.PRIMITIVE_TRIANGLES)
					dict[mat] = st
				st.append_from(mesh, s, xf)

	for entry: Dictionary in items:
		var mi: MeshInstance3D = entry.node
		mi.get_parent().remove_child(mi)
		mi.free()

	for pass_i in 2:
		var is_shdw := pass_i == 0
		var vcol_dict := shdw_vcol if is_shdw else trim_vcol
		var mat_dict := shdw_mats if is_shdw else trim_mats
		if vcol_dict.is_empty() and mat_dict.is_empty():
			continue
		var merged := ArrayMesh.new()
		for rb: int in vcol_dict:
			var st: SurfaceTool = vcol_dict[rb]
			st.index()
			st.set_material(_baked_flat_mat(rb))
			st.commit(merged)
		for mat: Variant in mat_dict:
			var st: SurfaceTool = mat_dict[mat]
			st.index()
			if mat != null:
				st.set_material(mat)
			st.commit(merged)
		var out := MeshInstance3D.new()
		out.name = "BakedBody" if is_shdw else "BakedDetail"
		out.mesh = merged
		if not is_shdw:
			out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		group.add_child(out)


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
