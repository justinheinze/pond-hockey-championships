class_name Scenery
extends Node3D
## Everything around the rink that isn't played on: the low winter sun and sky,
## the pines on the far shore, the warming house, hay-bale benches, string
## lights and falling snow.

@export var tree_count := 520
@export var snowfall := 260

var _rng := RandomNumberGenerator.new()
var _flurries: CPUParticles3D


func _ready() -> void:
	_rng.seed = 612
	_build_sky_and_sun()
	_build_pines()
	_build_warming_house(Vector3(-10.0, 0.1, -19.5))
	_build_benches()
	_build_string_lights()
	_build_flurries()
	_build_festival()


func _process(_dt: float) -> void:
	# Keep the snowfall over whatever the camera is looking at.
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		# Kept over the rink and well short of the lens, where a flake would look huge.
		_flurries.global_position = Vector3(cam.global_position.x, 15.0, -4.0)


func _build_sky_and_sun() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.2, 0.38, 0.66)
	sky_mat.sky_horizon_color = Color(0.98, 0.8, 0.66)
	sky_mat.sky_curve = 0.12
	sky_mat.ground_bottom_color = Color(0.75, 0.8, 0.88)
	sky_mat.ground_horizon_color = Color(0.98, 0.8, 0.66)
	sky_mat.sun_angle_max = 12.0
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.78
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 4.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.86, 0.88, 0.95)
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 6.0
	env.fog_depth_end = 155.0
	env.fog_depth_curve = 1.7
	env.fog_density = 0.65
	env.fog_sky_affect = 0.1
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_hdr_threshold = 1.1
	env.ssao_enabled = true
	env.ssao_radius = 0.48
	env.ssao_intensity = 2.1
	env.ssao_light_affect = 0.35
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)

	# Late-afternoon sun, low over the far-left shore: long blue shadows across the snow.
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.basis = Basis.looking_at(Vector3(0.75, -0.3, 0.45).normalized(), Vector3.UP)
	sun.light_color = Color(1.0, 0.81, 0.60)
	sun.light_energy = 1.85
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 86.0
	sun.directional_shadow_blend_splits = true
	sun.shadow_blur = 1.35
	sun.shadow_bias = 0.045
	sun.shadow_normal_bias = 0.65
	add_child(sun)

	# Cool light bounced off the snow gives shaded faces and jerseys some shape.
	var bounce := DirectionalLight3D.new()
	bounce.basis = Basis.looking_at(Vector3(-0.65, -0.45, -0.8).normalized(), Vector3.UP)
	bounce.light_color = Color("d1e6ff")
	bounce.light_energy = 0.38
	bounce.light_specular = 0.15
	add_child(bounce)


## Staggered layers of branches. Each drooping tip has an exposed fringe
## below the snow. All the trees reuse this mesh with different spins and scales.
func _make_pine() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 317
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var needles := Color("13392b")
	var frost := Color("d4e3ec")
	var bark := Color("493c36")
	for tier in 10:
		var base := 0.65 + 0.50 * tier
		var radius := 1.65 - 0.15 * tier
		var top := Vector3.UP * minf(base + 1.55, 6.2)
		var count := 12 - tier
		for i in count:
			var angle := TAU * i / count + tier * 2.4 + rng.randf_range(-0.08, 0.08)
			var out := Vector3(cos(angle), 0, sin(angle))
			var across := out.cross(Vector3.UP)
			var tip := out * radius * rng.randf_range(0.75, 1.14)
			tip.y = base + rng.randf_range(-0.14, 0.16)
			var snow := needles.lerp(frost, rng.randf_range(0.14, 0.77))
			var ridge := tip.lerp(top, 0.36) + Vector3.UP * 0.16
			# Fan of twig tips, longest at the centre of the bough.
			var previous := top
			for j in range(-4, 5):
				var t := j * 0.25
				var edge := tip.lerp(top, absf(t) * 0.32 + rng.randf_range(-0.05, 0.08))
				edge += across * t * radius * 4.8 / count
				if j % 2 != 0:
					edge = edge.lerp(ridge, 0.34)
				st.set_color(snow)
				st.add_vertex(ridge)
				st.set_color(needles)
				st.add_vertex(previous)
				st.add_vertex(edge)
				previous = edge
			st.add_vertex(previous)
			st.add_vertex(top)
			st.set_color(snow)
			st.add_vertex(ridge)
	st.set_color(bark)
	for i in 7:
		var a := Vector3.RIGHT.rotated(Vector3.DOWN, TAU * i / 7.0) * 0.15
		var b := a.rotated(Vector3.DOWN, TAU / 7.0)
		var up := Vector3.UP * 1.8
		st.add_vertex(a + up)
		st.add_vertex(a)
		st.add_vertex(b)
		st.add_vertex(a + up)
		st.add_vertex(b)
		st.add_vertex(b + up)
	st.index()
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 1.0
	st.set_material(mat)
	return st.commit()


func _build_pines() -> void:
	# Cull whole patches of forest when they fall outside the camera's view.
	var patches: Dictionary[Vector2i, Array] = {}
	var placed := 0
	var attempts := 0
	while placed < tree_count and attempts < tree_count * 20:
		attempts += 1
		var p := Vector3(_rng.randf_range(-130.0, 130.0), 0.1, _rng.randf_range(-120.0, 45.0))
		# The pond is open; the woods start on the shore beyond it.
		var on_pond := absf(p.x) < 40.0 and p.z > -25.0
		var near_house := p.distance_to(Vector3(-10.0, 0.0, -19.5)) < 7.0
		if on_pond or near_house:
			continue
		var s := _rng.randf_range(0.8, 1.7)
		var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.9, 1.25), s))
		var cell := Vector2i((Vector2(p.x, p.z) / 32.0).floor())
		if not patches.has(cell):
			patches[cell] = []
		patches[cell].append(Transform3D(basis, p))
		placed += 1

	var pine := _make_pine()
	var pines := Node3D.new()
	pines.name = "Pines"
	add_child(pines)
	for spots: Array in patches.values():
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = pine
		multimesh.instance_count = spots.size()
		for i in spots.size():
			multimesh.set_instance_transform(i, spots[i])
		var patch := MultiMeshInstance3D.new()
		patch.multimesh = multimesh
		pines.add_child(patch)


func _build_warming_house(at: Vector3) -> void:
	var house := Node3D.new()
	house.name = "WarmingHouse"
	house.position = at
	house.rotation.y = 0.12
	add_child(house)
	var siding := _flat(Color(0.45, 0.13, 0.1))
	var snow := Rink.make_snow_material()
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(1.0, 0.8, 0.45)
	glow.emission_enabled = true
	glow.emission = Color(1.0, 0.72, 0.35)
	glow.emission_energy_multiplier = 1.85

	_add(house, _box_mesh(Vector3(6.0, 2.6, 4.0)), Vector3(0.0, 1.3, 0.0), siding)
	var timber := _flat(Color("48342a"))
	var trim := _flat(Color("d6bd92"))
	var chimney := _flat(Color("653b32"))
	var cut := _flat(Color("5a1915"))
	for row in range(1, 13):
		_add(house, _box_mesh(Vector3(6.0, 0.018, 0.02)), Vector3(0, row * 0.2, 2.0), cut)
	for side: float in [-1.0, 1.0]:
		_add(house, _box_mesh(Vector3(0.12, 2.6, 0.1)), Vector3(side * 2.95, 1.3, 2.0), trim)
		# Sloping timber eaves with a thicker blanket of snow on top.
		var slope := side * 0.52
		var eave := Vector3(0.0, 3.21, side * 1.16)
		_add(house, _box_mesh(Vector3(6.65, 0.18, 2.78)), eave, timber).rotation.x = slope
		_add(house, _box_mesh(Vector3(6.72, 0.2, 2.83)), eave + Vector3.UP * 0.19, snow).rotation.x = slope
	var gable := PrismMesh.new()
	gable.size = Vector3(4.0, 1.22, 6.0)
	_add(house, gable, Vector3(0, 3.2, 0), siding).rotation.y = PI / 2
	_add(house, _box_mesh(Vector3(0.5, 1.3, 0.5)), Vector3(1.9, 4.0, -0.6), chimney)
	_add(house, _box_mesh(Vector3(0.62, 0.14, 0.62)), Vector3(1.9, 4.65, -0.6), timber)
	_add(house, _box_mesh(Vector3(0.64, 0.08, 0.64)), Vector3(1.9, 4.76, -0.6), snow)
	_add(house, _box_mesh(Vector3(1.2, 2.14, 0.12)), Vector3(-1.6, 1.07, 2.03), trim)
	_add(house, _box_mesh(Vector3(1.0, 2.04, 0.08)), Vector3(-1.6, 1.02, 2.08), timber)
	for x: float in [0.3, 1.9]:
		_add(house, _box_mesh(Vector3(1.22, 1.02, 0.1)), Vector3(x, 1.6, 2.05), trim)
		_add(house, _box_mesh(Vector3(1.05, 0.85, 0.08)), Vector3(x, 1.6, 2.10), glow)
		_add(house, _box_mesh(Vector3(1.10, 0.056, 0.08)), Vector3(x, 1.6, 2.15), timber)
		_add(house, _box_mesh(Vector3(0.056, 0.90, 0.08)), Vector3(x, 1.6, 2.15), timber)
		_add(house, _box_mesh(Vector3(1.35, 0.09, 0.32)), Vector3(x, 1.1, 2.16), snow)


## Hay bales along the far bank, where the teams sit between shifts.
func _build_benches() -> void:
	var hay := _flat(Color("b4894b"))
	var rope := _flat(Color("664528"))
	for cluster: float in [-9.0, 9.0]:
		for i in 5:
			var bale := _add(self, _box_mesh(Vector3(1.1, 0.5, 0.55)),
				Vector3(cluster + (i - 2) * 1.2, 0.35, -13.6 + _rng.randf_range(-0.1, 0.1)), hay)
			bale.rotation.y = _rng.randf_range(-0.12, 0.12)
			for x: float in [-0.32, 0.32]:
				_add(bale, _box_mesh(Vector3(0.033, 0.51, 0.56)), Vector3(x, 0, 0), rope)


## Poles along the far bank with a sagging line of warm bulbs between them.
func _build_string_lights() -> void:
	var pole_mat := _flat(Color(0.25, 0.18, 0.12))
	var pole := CylinderMesh.new()
	pole.top_radius = 0.06
	pole.bottom_radius = 0.08
	pole.height = 4.6
	pole.radial_segments = 6
	var tops: Array[Vector3] = []
	for x: float in [-24.0, -12.0, 0.0, 12.0, 24.0]:
		_add(self, pole, Vector3(x, 2.3, -12.9), pole_mat)
		tops.append(Vector3(x, 4.5, -12.9))

	var bulb := SphereMesh.new()
	bulb.radius = 0.09
	bulb.height = 0.18
	bulb.radial_segments = 10
	bulb.rings = 6
	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.albedo_color = Color(1.0, 0.85, 0.55)
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color(1.0, 0.75, 0.4)
	bulb_mat.emission_energy_multiplier = 3.0
	bulb.material = bulb_mat

	var wire := SurfaceTool.new()
	wire.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var spots: Array[Vector3] = []
	for i in tops.size() - 1:
		for j in 32:
			var t := j / 32.0
			var p := tops[i].lerp(tops[i + 1], t)
			p.y -= sin(t * PI) * 0.9
			wire.add_vertex(p + Vector3.UP * 0.085)
			wire.add_vertex(p + Vector3.UP * 0.057)
			if j % 2 == 1:
				spots.append(p)
	wire.add_vertex(tops[-1] + Vector3.UP * 0.085)
	wire.add_vertex(tops[-1] + Vector3.UP * 0.057)
	var cord := _flat(Color("27211e"))
	cord.cull_mode = BaseMaterial3D.CULL_DISABLED
	_add(self, wire.commit(), Vector3.ZERO, cord).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = bulb
	multimesh.instance_count = spots.size()
	for i in spots.size():
		multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, spots[i]))
	var lights := MultiMeshInstance3D.new()
	lights.name = "StringLights"
	lights.multimesh = multimesh
	lights.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lights)


func _build_flurries() -> void:
	var flake := QuadMesh.new()
	flake.size = Vector2.ONE * 0.05
	var falloff := GradientTexture2D.new()
	falloff.gradient = Gradient.new()
	falloff.gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
	falloff.fill = GradientTexture2D.FILL_RADIAL
	falloff.fill_from = Vector2(0.5, 0.5)
	falloff.fill_to = Vector2(1.0, 0.5)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = falloff
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.albedo_color = Color(1.0, 1.0, 1.0, 0.9)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	flake.material = mat
	_flurries = CPUParticles3D.new()
	_flurries.name = "Flurries"
	_flurries.mesh = flake
	_flurries.amount = snowfall
	_flurries.lifetime = 8.0
	_flurries.preprocess = 8.0
	_flurries.local_coords = false
	_flurries.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_flurries.emission_box_extents = Vector3(42.0, 0.5, 17.0)
	_flurries.direction = Vector3(0.25, -1.0, 0.1)
	_flurries.spread = 12.0
	_flurries.initial_velocity_min = 1.6
	_flurries.initial_velocity_max = 2.6
	_flurries.gravity = Vector3(0.3, -0.15, 0.0)
	_flurries.scale_amount_min = 0.6
	_flurries.scale_amount_max = 1.5
	_flurries.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_flurries)


func _box_mesh(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


func _flat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	return mat


func _add(parent: Node3D, mesh: Mesh, at: Vector3, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.position = at
	parent.add_child(node)
	return node


func _build_festival() -> void:
	var navy := _flat(Color("122741"))
	var red := _flat(Color("b32232"))
	var cream := _flat(Color("fff2db"))
	var crowd := preload("res://src/rink/crowd.gd").new()
	crowd.name = "Crowd"
	add_child(crowd)
	for x in [-18, 9, 18]:
		var canopy := PrismMesh.new()
		canopy.size = Vector3(5.8, 1.6, 4.0)
		var canvas := red if x == 9 else navy
		_add(self, canopy, Vector3(x, 3.69, -19), canvas)
		_add(self, _box_mesh(Vector3(5.8, 0.43, 4.0)), Vector3(x, 2.76, -19), canvas)
		_add(self, _box_mesh(Vector3(5.84, 0.055, 4.04)), Vector3(x, 2.55, -19), cream)
		for side in [-1, 1]:
			for z in [-17.2, -20.8]:
				_add(self, _box_mesh(Vector3(0.09, 2.6, 0.09)), Vector3(x + side * 2.6, 1.32, z), cream)
		_add(self, _box_mesh(Vector3(4.9, 1.1, 0.76)), Vector3(x, 0.65, -18), canvas)
		_add(self, _box_mesh(Vector3(5.1, 0.07, 0.86)), Vector3(x, 1.24, -18), cream)
		_sign("HOT COCOA" if x == 9 else "NOKOMIS CUP", Vector3(x, 2.76, -16.97), 0.005)
	for x in [-15.0, 2.7, 15.0]:
		var pit := Vector3(x, 0.36, -16.4)
		var drum := CylinderMesh.new()
		drum.height = 0.52
		drum.top_radius = 0.57
		drum.bottom_radius = 0.36
		drum.radial_segments = 24
		_add(self, drum, pit, navy)
		var ember := _flat(Color("ff7222"))
		ember.emission_enabled = true
		ember.emission = Color("ff7c19")
		ember.emission_energy_multiplier = 5.0
		var fire := CPUParticles3D.new()
		var flame := SphereMesh.new()
		flame.radius = 0.115
		flame.height = 0.57
		flame.radial_segments = 8
		flame.rings = 4
		fire.mesh = flame
		fire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fire.scale_amount_curve = Curve.new()
		fire.scale_amount_curve.add_point(Vector2(0.0, 1.0))
		fire.scale_amount_curve.add_point(Vector2(0.65, 0.75))
		fire.scale_amount_curve.add_point(Vector2(1.0, 0.0))
		fire.material_override = ember
		fire.position = pit + Vector3.UP * 0.27
		fire.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		fire.emission_sphere_radius = 0.29
		fire.amount = 27
		fire.lifetime = 0.55
		fire.preprocess = 1.0
		fire.direction = Vector3.UP
		fire.gravity = Vector3(0.4, 1.6, 0)
		fire.initial_velocity_min = 0.5
		fire.initial_velocity_max = 1.2
		fire.scale_amount_min = 0.3
		fire.scale_amount_max = 1.1
		add_child(fire)
		var light := OmniLight3D.new()
		light.position = pit + Vector3.UP
		light.light_color = Color("ff8a31")
		light.light_energy = 6.0
		light.omni_range = 5.5
		add_child(light)
	for x in [-17.0, 0.0, 17.0]:
		_add(self, _box_mesh(Vector3(5.2, 0.87, 0.14)), Vector3(x, 0.85, -12.64), navy)
		_sign("LAKE NOKOMIS" if x == 0 else "POND HOCKEY", Vector3(x, 0.86, -12.55), 0.007)


func _sign(words: String, at: Vector3, pixel: float) -> void:
	var label := Label3D.new()
	label.position = at
	label.text = words
	label.font_size = 56
	label.pixel_size = pixel
	label.modulate = Color("fff3db")
	label.outline_size = 0
	add_child(label)
