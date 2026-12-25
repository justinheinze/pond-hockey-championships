class_name SkaterRig
extends Skeleton3D
## The solver supplies joint frames in skater space. Convert these to
## parent-relative poses so the same rig handles live play and replay.
enum { PELVIS, SPINE, CHEST, NECK, HEAD, THIGH, SHIN, BOOT, CLAVICLE, ARM, ELBOW, HAND, BEND }
const SIDE := 8
## Vertices closer together than a twentieth of a millimetre count as one place.
const PUSH_GRID := 20000.0
static var _meshes: Dictionary[String, ArrayMesh] = {}
var _fits: Array[Dictionary] = []
var _frames: Array[Transform3D] = []


func _joint(label: String, parent: int, offset: Vector3) -> void:
	var index := get_bone_count()
	add_bone(label)
	set_bone_parent(index, parent)
	set_bone_rest(index, Transform3D(Basis.IDENTITY, offset))
	_frames.append(Transform3D.IDENTITY)


func _init() -> void:
	name = "SkaterRig"
	_joint("Pelvis", -1, Vector3.UP * 1.03)
	_joint("Spine", PELVIS, Vector3.UP * 0.14)
	_joint("Chest", SPINE, Vector3.UP * 0.19)
	_joint("Neck", CHEST, Vector3.UP * 0.23)
	_joint("Head", NECK, Vector3(0, 0.04, 0.02))
	for i in 2:
		var side := 1.0 if i == 0 else -1.0
		var suffix := "_L" if i == 0 else "_R"
		var offset := SIDE * i
		_joint("Thigh" + suffix, PELVIS, Vector3.RIGHT * side * SkaterVisual.HIP_HALF_WIDTH)
		_joint("Shin" + suffix, THIGH + offset, Vector3.DOWN * SkaterVisual.THIGH)
		_joint("Boot" + suffix, SHIN + offset, Vector3.DOWN * (SkaterVisual.SHIN + SkaterVisual.ANKLE))
		_joint("Clavicle" + suffix, CHEST, Vector3(0.08 * side, 0.17, 0))
		_joint("UpperArm" + suffix, CLAVICLE + offset, Vector3.RIGHT * side * (SkaterVisual.SHOULDER_HALF_WIDTH - 0.08))
		_joint("Forearm" + suffix, ARM + offset, Vector3.DOWN * SkaterVisual.UPPER_ARM)
		_joint("Hand" + suffix, ELBOW + offset, Vector3.DOWN * SkaterVisual.FOREARM)
		_joint("ElbowBend" + suffix, ARM + offset, Vector3.DOWN * SkaterVisual.UPPER_ARM)
	reset_bone_poses()


func _pose(index: int, frame: Transform3D) -> void:
	var parent := get_bone_parent(index)
	_frames[index] = frame
	set_bone_pose(index, _frames[parent].affine_inverse() * frame if parent >= 0 else frame)


func solve(v: SkaterVisual) -> void:
	var hips := v._lean.transform
	var body := hips * v._upper.transform
	var head := body * v._head.transform
	_pose(PELVIS, hips)
	_pose(SPINE, Transform3D(hips.basis.slerp(body.basis, 0.57), hips.origin + hips.basis.y.lerp(body.basis.y, 0.57) * 0.14))
	_pose(CHEST, body.translated_local(Vector3.UP * 0.33))
	_pose(NECK, Transform3D(body.basis.slerp(head.basis, 0.43), body * (Vector3.UP * 0.56)))
	_pose(HEAD, head)
	for i in 2:
		var offset := SIDE * i
		_pose(THIGH + offset, v._thighs[i].transform)
		_pose(SHIN + offset, v._shins[i].transform)
		_pose(BOOT + offset, v._skates[i].transform)
		var arm := v._upper_arms[i].transform
		var side := 1.0 if i == 0 else -1.0
		var collar := body * Vector3(0.08 * side, SkaterVisual.SHOULDER_UP, 0)
		var axis := (arm.origin - collar).normalized() * side
		var swing := Quaternion(body.basis.x, axis)
		_pose(CLAVICLE + offset, Transform3D(Basis(swing) * body.basis, collar))
		_pose(ARM + offset, arm)
		# Transport the sleeve along the forearm without inheriting wrist roll.
		var fore := v._forearms[i].transform
		var bend := Quaternion(arm.basis.y.normalized(), fore.basis.y.normalized())
		fore.basis = Basis(bend) * arm.basis.orthonormalized()
		fore.basis.y *= v._forearms[i].basis.y.length()
		_pose(ELBOW + offset, fore)
		# A joint at the elbow that takes half the bend. The sleeve round the
		# elbow hangs on it, so a deep fold turns the cloth in two steps and
		# the sleeve keeps its width instead of pinching flat.
		_pose(BEND + offset, Transform3D(Basis(Quaternion.IDENTITY.slerp(bend, 0.5)) * arm.basis.orthonormalized(), fore.origin))
		_pose(HAND + offset, v._gloves[i].transform)


func socket(index: int) -> BoneAttachment3D:
	var mount := BoneAttachment3D.new()
	add_child(mount)
	mount.bone_idx = index
	return mount


## Each source mesh has a joint-local origin. Inverse binds express that
## origin in each influencing bone's rest space. Each kit keeps its colours.
func bind(part: MeshInstance3D, origin: int, joints: Array, kind: String) -> void:
	var key := String(part.name)
	if not _meshes.has(key):
		_meshes[key] = _rebuilt(part.mesh, kind, joints.size())
	part.mesh = _meshes[key]
	var skin := Skin.new()
	for joint: int in joints:
		skin.add_bind(joint, get_bone_global_rest(joint).affine_inverse() * get_bone_global_rest(origin))
	part.skin = skin
	part.skeleton = NodePath("..")
	_fits.append({"skin": skin, "origin": origin, "torso": kind == "torso"})


## For cloth that rides on one joint and so is never bound, a toque or a cap:
## gives it the same shared push directions the bound cloth gets.
static func seamless(part: MeshInstance3D) -> void:
	var key := "seamless:" + String(part.name)
	if not _meshes.has(key):
		_meshes[key] = _rebuilt(part.mesh, "", 0)
	part.mesh = _meshes[key]


## A copy of a part's mesh with what the game adds to it: for a bound part the
## bones and weights of each vertex, and for cloth the way each vertex is pushed.
static func _rebuilt(source: Mesh, kind: String, joint_count: int) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var push := _cloth_push(source)
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if joint_count > 0:
			var bones := PackedInt32Array()
			var weights := PackedFloat32Array()
			bones.resize(vertices.size() * 4)
			weights.resize(vertices.size() * 4)
			for i in vertices.size():
				var p := vertices[i]
				var w := Vector4(1, 0, 0, 0)
				match kind:
					"torso":
						w.x = 1.0 - smoothstep(-0.035, 0.155, p.y)
						w.z = smoothstep(0.10, 0.27, p.y)
						w.y = 1.0 - w.x - w.z
					"arm":
						# Round the elbow the upper arm hands over to the joint
						# that takes half the bend, and that to the forearm.
						var past := smoothstep(-0.09, 0.09, -p.y - SkaterVisual.UPPER_ARM)
						w.x = 0.58 * smoothstep(-0.055, 0.065, p.y)
						w.z = maxf(0.0, 2.0 * past - 1.0)
						w.w = 1.0 - absf(2.0 * past - 1.0)
						w.y = 1.0 - w.x - w.z - w.w
					"thigh":
						w.x = 0.67 * smoothstep(-0.12, 0.05, p.y)
						w.y = 1.0 - w.x
					"shin":
						w.x = smoothstep(-0.085, 0.085, p.y)
						w.z = 0.35 * smoothstep(0.36, 0.45, -p.y)
						w.y = 1.0 - w.x - w.z
				for j in joint_count:
					bones[i * 4 + j] = j
					weights[i * 4 + j] = w[j]
			arrays[Mesh.ARRAY_BONES] = bones
			arrays[Mesh.ARRAY_WEIGHTS] = weights
		if not push[surface].is_empty():
			arrays[Mesh.ARRAY_TANGENT] = push[surface]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], _lods(source, surface))
		mesh.surface_set_material(surface, source.surface_get_material(surface))
	return mesh


## The way loose cloth is pushed, for each surface of a mesh that is cloth (and
## nothing for the others): per vertex, the average normal of every vertex at
## that place, kept where a tangent would be so the rig turns it with the cloth.
## A crease splits one place into vertices with different normals. The cloth
## shader used to move each along its own, so they came apart and the cloth
## tore open along every crease; moved along this they stay together.
static func _cloth_push(source: Mesh) -> Array[PackedFloat32Array]:
	var push: Array[PackedFloat32Array] = []
	var cloth: Array[bool] = []
	for surface in source.get_surface_count():
		var material := source.surface_get_material(surface)
		var key := String(material.resource_name) if material != null else ""
		push.append(PackedFloat32Array())
		cloth.append(key in SkaterVisual.CLOTH_PARTS or key in SkaterVisual.HEAD_CLOTH)
	if true not in cloth:
		return push
	# Vertices of every surface count: a stripe is a surface of its own, and
	# its edge is as much a place the cloth can part as a crease is.
	var sums: Dictionary[Vector3i, Vector3] = {}
	var places: Array[PackedVector3Array] = []
	var normals: Array[PackedVector3Array] = []
	for surface in source.get_surface_count():
		var arrays := source.surface_get_arrays(surface)
		places.append(arrays[Mesh.ARRAY_VERTEX])
		normals.append(arrays[Mesh.ARRAY_NORMAL])
		for i in places[surface].size():
			var cell := Vector3i((places[surface][i] * PUSH_GRID).round())
			sums[cell] = sums.get(cell, Vector3.ZERO) + normals[surface][i]
	for surface in source.get_surface_count():
		if not cloth[surface]:
			continue
		push[surface].resize(places[surface].size() * 4)
		for i in places[surface].size():
			var shared: Vector3 = sums[Vector3i((places[surface][i] * PUSH_GRID).round())]
			var way := shared.normalized() if shared.length_squared() > 0.0001 else normals[surface][i]
			push[surface][i * 4] = way.x
			push[surface][i * 4 + 1] = way.y
			push[surface][i * 4 + 2] = way.z
			push[surface][i * 4 + 3] = 1.0
	return push


## The simpler index lists Godot made for this surface on import, keyed by the
## size of error each one allows. Rebuilding a mesh from its arrays drops them,
## and every skater would then draw at full detail from any distance.
static func _lods(source: Mesh, surface: int) -> Dictionary:
	var lods := {}
	var packed := RenderingServer.mesh_get_surface(source.get_rid(), surface)
	var wide := int(packed.get("vertex_count", 0)) > 0xFFFF
	for lod: Dictionary in packed.get("lods", []):
		var bytes: PackedByteArray = lod.index_data
		var indices := bytes.to_int32_array() if wide else PackedInt32Array()
		if not wide:
			indices.resize(bytes.size() >> 1)
			for i in indices.size():
				indices[i] = bytes.decode_u16(i << 1)
		lods[float(lod.edge_length)] = indices
	return lods


func fit(build: Vector3) -> void:
	for item in _fits:
		var skin: Skin = item.skin
		var width := build.y if item.torso else build.z
		var size := Basis.from_scale(Vector3(width, 1.0, 1.0 if item.torso else width))
		var rest := get_bone_global_rest(item.origin)
		rest.basis *= size
		for j in skin.get_bind_count():
			skin.set_bind_pose(j, get_bone_global_rest(skin.get_bind_bone(j)).affine_inverse() * rest)
