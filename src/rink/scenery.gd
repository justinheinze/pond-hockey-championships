class_name Scenery
extends Node3D
## Everything around the rink that isn't played on: the low winter sun and sky,
## the pines on the far shore, the warming house, hay-bale benches, string
## lights and falling snow. Placeholder art built in code, to be replaced
## piece by piece with Blender models.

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
	env.ambient_light_energy = 1.0
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 4.0
	env.fog_enabled = true
	env.fog_light_color = Color(0.86, 0.88, 0.95)
	env.fog_density = 0.0015
	env.fog_sky_affect = 0.1
	env.glow_enabled = true
	env.glow_intensity = 0.5
	env.glow_hdr_threshold = 1.1
	env.ssao_enabled = true
	env.ssao_intensity = 1.5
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
	sun.directional_shadow_max_distance = 110.0
	sun.shadow_blur = 1.5
	add_child(sun)


## A snow-dusted pine as one low-poly mesh: three stacked cones on a trunk.
func _make_pine() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var needles := Color(0.07, 0.2, 0.13)
	var frost := Color(0.82, 0.9, 0.92)
	var bark := Color(0.2, 0.13, 0.09)
	var sides := 7
	# [base height, radius, cone height]
	var tiers := [[1.0, 1.7, 2.7], [2.3, 1.3, 2.5], [3.6, 0.9, 2.4]]
	for tier: Array in tiers:
		var base: float = tier[0]
		var radius: float = tier[1]
		var apex := Vector3(0.0, base + (tier[2] as float), 0.0)
		for i in sides:
			var a0 := TAU * i / sides
			var a1 := TAU * (i + 1) / sides
			var p0 := Vector3(cos(a0) * radius, base, sin(a0) * radius)
			var p1 := Vector3(cos(a1) * radius, base, sin(a1) * radius)
			st.set_color(frost)
			st.add_vertex(apex)
			st.set_color(needles)
			st.add_vertex(p0)
			st.add_vertex(p1)
			# Underside of the tier.
			st.add_vertex(Vector3(0.0, base, 0.0))
			st.add_vertex(p1)
			st.add_vertex(p0)
	for i in 4:
		var a0 := TAU * i / 4.0
		var a1 := TAU * (i + 1) / 4.0
		var b0 := Vector3(cos(a0) * 0.22, 0.0, sin(a0) * 0.22)
		var b1 := Vector3(cos(a1) * 0.22, 0.0, sin(a1) * 0.22)
		var up := Vector3(0.0, 1.2, 0.0)
		st.set_color(bark)
		st.add_vertex(b0 + up)
		st.add_vertex(b0)
		st.add_vertex(b1)
		st.add_vertex(b0 + up)
		st.add_vertex(b1)
		st.add_vertex(b1 + up)
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	st.set_material(mat)
	return st.commit()


func _build_pines() -> void:
	var spots: Array[Transform3D] = []
	var attempts := 0
	while spots.size() < tree_count and attempts < tree_count * 20:
		attempts += 1
		var p := Vector3(_rng.randf_range(-130.0, 130.0), 0.1, _rng.randf_range(-120.0, 45.0))
		# The pond is open; the woods start on the shore beyond it.
		var on_pond := absf(p.x) < 40.0 and p.z > -25.0
		var near_house := p.distance_to(Vector3(-10.0, 0.0, -19.5)) < 7.0
		if on_pond or near_house:
			continue
		var s := _rng.randf_range(0.8, 1.7)
		var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.9, 1.25), s))
		spots.append(Transform3D(basis, p))

	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = _make_pine()
	multimesh.instance_count = spots.size()
	for i in spots.size():
		multimesh.set_instance_transform(i, spots[i])
	var pines := MultiMeshInstance3D.new()
	pines.name = "Pines"
	pines.multimesh = multimesh
	add_child(pines)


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
	glow.emission_energy_multiplier = 2.5

	_add(house, _box_mesh(Vector3(6.0, 2.6, 4.0)), Vector3(0.0, 1.3, 0.0), siding)
	var roof := PrismMesh.new()
	roof.size = Vector3(6.6, 1.5, 4.6)
	_add(house, roof, Vector3(0.0, 3.35, 0.0), _flat(Color(0.2, 0.17, 0.16)))
	var roof_snow := PrismMesh.new()
	roof_snow.size = Vector3(6.5, 1.45, 4.7)
	_add(house, roof_snow, Vector3(0.0, 3.5, 0.0), snow)
	_add(house, _box_mesh(Vector3(0.5, 1.2, 0.5)), Vector3(1.9, 4.0, -0.6), _flat(Color(0.3, 0.28, 0.27)))
	# Door and lit windows on the side facing the rink.
	_add(house, _box_mesh(Vector3(1.0, 2.0, 0.08)), Vector3(-1.6, 1.0, 2.02), _flat(Color(0.16, 0.12, 0.1)))
	for x: float in [0.3, 1.9]:
		_add(house, _box_mesh(Vector3(1.0, 0.8, 0.08)), Vector3(x, 1.6, 2.02), glow)


## Hay bales along the far bank, where the teams sit between shifts.
func _build_benches() -> void:
	var hay := _flat(Color(0.78, 0.63, 0.3))
	for cluster: float in [-9.0, 9.0]:
		for i in 5:
			var bale := _add(self, _box_mesh(Vector3(1.1, 0.5, 0.55)),
				Vector3(cluster + (i - 2) * 1.2, 0.35, -13.6 + _rng.randf_range(-0.1, 0.1)), hay)
			bale.rotation.y = _rng.randf_range(-0.12, 0.12)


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
	bulb.radial_segments = 6
	bulb.rings = 3
	var bulb_mat := StandardMaterial3D.new()
	bulb_mat.albedo_color = Color(1.0, 0.85, 0.55)
	bulb_mat.emission_enabled = true
	bulb_mat.emission = Color(1.0, 0.75, 0.4)
	bulb_mat.emission_energy_multiplier = 3.0
	bulb.material = bulb_mat

	var spots: Array[Vector3] = []
	for i in tops.size() - 1:
		for j in 16:
			var t := (j + 0.5) / 16.0
			var p := tops[i].lerp(tops[i + 1], t)
			p.y -= sin(t * PI) * 0.9
			spots.append(p)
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
	var mat := StandardMaterial3D.new()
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
	var gold := _flat(Color("ffb527"))
	var cream := _flat(Color("fff2db"))
	var coats := [navy, red, gold, cream, _flat(Color("18796a")), _flat(Color("457eaa"))]
	# Four small groups leave open sight lines to the hut and the bonfires.
	for cluster in [-19, -9, -4, 5, 10, 19]:
		for i in 5:
			var spectator := Node3D.new()
			add_child(spectator)
			spectator.position = Vector3(cluster + (i - 2) * 0.85, 0.1, _rng.randf_range(-15.3, -14.35))
			spectator.rotation.y = _rng.randf_range(-0.5, 0.5)
			spectator.scale = Vector3.ONE * _rng.randf_range(0.76, 1.09)
			var coat: Material = coats[_rng.randi_range(0, 5)]
			var hat: Material = coats[_rng.randi_range(0, 5)]
			for side in [-1, 1]:
				_add(spectator, _box_mesh(Vector3(0.17, 0.75, 0.22)), Vector3(0.115 * side, 0.38, 0), navy)
				var arm := _add(spectator, _box_mesh(Vector3(0.16, 0.52, 0.19)), Vector3(0.30 * side, 1.14, 0.11), coat)
				arm.rotation.x = -0.52
				arm.rotation.z = side * 0.17
			_add(spectator, _box_mesh(Vector3(0.49, 0.74, 0.36)), Vector3(0, 1.04, 0), coat)
			_add(spectator, _box_mesh(Vector3(0.32, 0.36, 0.32)), Vector3(0, 1.58, 0), _flat(Color("a36345").lerp(Color("f3bc92"), _rng.randf())))
			_add(spectator, _box_mesh(Vector3(0.39, 0.2, 0.39)), Vector3(0, 1.77, 0), hat)
			_add(spectator, _box_mesh(Vector3(0.15, 0.14, 0.15)), Vector3(0, 1.93, 0), cream)
			_add(spectator, _box_mesh(Vector3(0.43, 0.15, 0.44)), Vector3(0, 1.43, 0), hat)
	for x in [-18, 9, 18]:
		var canopy := PrismMesh.new()
		canopy.size = Vector3(5.8, 1.6, 4.0)
		var canvas := red if x == 9 else navy
		_add(self, canopy, Vector3(x, 3.69, -19), canvas)
		_add(self, _box_mesh(Vector3(5.8, 0.43, 4.0)), Vector3(x, 2.76, -19), canvas)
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
		drum.radial_segments = 10
		_add(self, drum, pit, navy)
		var ember := _flat(Color("ff7222"))
		ember.emission_enabled = true
		ember.emission = Color("ff7c19")
		ember.emission_energy_multiplier = 5.0
		var fire := CPUParticles3D.new()
		fire.mesh = _box_mesh(Vector3(0.15, 0.34, 0.15))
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
