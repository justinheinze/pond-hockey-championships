class_name Scenery
extends Node3D
## Everything around the rink that isn't played on: the sky and the light, the
## weather, and whatever stands on the shore. `show_pond` tears the lot down and
## builds another pond's. Each pond has a `_dress_...` function below; the
## numbers for its light and weather are in pond.gd and its one-off landmarks
## in landmarks.gd.
##
## The broadcast camera looks down from the near side, so in play only a strip
## of the far bank is in frame, out to about 30 m past the boards and 4 m high.
## What a pond wants seen during a game goes there.

@export var tree_count := 520

var pond: Pond

var _rng := RandomNumberGenerator.new()
var _flurries: CPUParticles3D
var _pine: ArrayMesh
var _fire_lights: Array = []
var _crowds: Array = []

## Snow starts this high, over a patch this far in front of the camera.
const SNOW_CEILING := 13.0
const SNOW_AHEAD := 19.0
const NAVY := Color("122741")
const RED := Color("b32232")
const CREAM := Color("fff2db")


func _ready() -> void:
	if pond == null:
		show_pond(Pond.Id.NOKOMIS)


## Replace the scenery with another pond's. Does nothing if it is already up.
func show_pond(which: int) -> void:
	which = posmod(which, Pond.COUNT)
	if pond != null and pond.id == which:
		return
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_flurries = null
	_fire_lights.clear()
	_crowds.clear()
	pond = Pond.named(which)
	_rng.seed = 612
	_build_sky_and_light()
	match pond.id:
		Pond.Id.NOKOMIS: _dress_nokomis()
		Pond.Id.ISLES: _dress_isles()
		Pond.Id.GULL: _dress_gull()
		Pond.Id.BEMIDJI: _dress_bemidji()
		Pond.Id.DULUTH: _dress_duluth()
		Pond.Id.GUNFLINT: _dress_gunflint()
	_build_flurries()


func _process(_dt: float) -> void:
	# Keep the snowfall over whatever the camera is looking at.
	var cam := get_viewport().get_camera_3d()
	if cam != null and _flurries != null:
		# The snow falls on the patch of pond in front of the lens, wherever
		# that is, so every flake is one the camera can see.
		var ahead := -cam.global_basis.z
		ahead.y = 0.0
		var over := cam.global_position + ahead.normalized() * SNOW_AHEAD
		_flurries.global_position = Vector3(over.x, SNOW_CEILING, over.z)
	if not _fire_lights.is_empty():
		var t := Time.get_ticks_msec() * 0.001
		for item: Dictionary in _fire_lights:
			var light: OmniLight3D = item.light
			if not is_instance_valid(light):
				continue
			var ph: float = item.phase
			var flick := 1.0 + 0.16 * sin(t * 7.3 + ph) + 0.09 * sin(t * 17.1 + ph * 2.3) + 0.05 * cos(t * 29.0 + ph)
			light.light_energy = item.base * flick
			var warm := clampf(0.5 + 0.5 * sin(t * 9.1 + ph * 1.4), 0.0, 1.0)
			light.light_color = Color("ff8028").lerp(Color("ffaa4c"), warm)
			light.position = (item.origin as Vector3) + Vector3(sin(t * 6.2 + ph) * 0.025, cos(t * 8.7 + ph) * 0.02, 0.0)


func cheer_goal(duration := 2.6, strength := 1.0) -> void:
	for crowd: Node in _crowds:
		if is_instance_valid(crowd) and crowd.has_method("trigger_cheer"):
			crowd.trigger_cheer(duration, strength)


# ------------------------------------------------------------------ the six ponds --

## Minneapolis, late afternoon: the pond hockey festival with its tents, fires
## and warming house in front of the pines.
func _dress_nokomis() -> void:
	var house := Vector3(-10.0, 0.1, -19.5)
	_scatter("Pines", _pine_mesh(), tree_count, Rect2(-130.0, -120.0, 260.0, 165.0),
		func(p: Vector3) -> bool: return (absf(p.x) < 40.0 and p.z > -25.0) or p.distance_to(Vector3(-10.0, 0.0, -19.5)) < 7.0)
	Landmarks.cabin(self, house, 0.12, Color(0.45, 0.13, 0.1))
	_build_benches()
	_build_string_lights()
	_crowd()
	for x: float in [-18.0, 9.0, 18.0]:
		_tent(x, RED if x == 9.0 else NAVY, "HOT COCOA" if x == 9.0 else "NOKOMIS CUP")
	for x: float in [-15.0, 2.7, 15.0]:
		_fire_pit(Vector3(x, 0.36, -16.4))
	_banners(["POND HOCKEY", "LAKE NOKOMIS", "POND HOCKEY"])


## Minneapolis after dark: floodlights over the rink, candles in ice along
## the banks, old houses on the parkway and downtown beyond the bare trees.
func _dress_isles() -> void:
	var on_pond := func(p: Vector3) -> bool:
		return (absf(p.x) < 46.0 and p.z > -28.0) or (p.z < -43.0 and p.z > -63.0) or p.distance_to(Vector3(-10.0, 0.0, -19.5)) < 7.0
	_scatter("ShadeTrees", Landmarks.bare_tree_mesh(11), 170, Rect2(-150.0, -105.0, 300.0, 150.0), on_pond, Vector2(0.9, 1.6))
	_scatter("Pines", _pine_mesh(), 150, Rect2(-150.0, -125.0, 300.0, 170.0), on_pond)
	var sidings := [Color("d9cfc0"), Color("7a3b30"), Color("55606b"), Color("6f7d66"), Color("e7e4dc"), Color("8a6a4a")]
	for i in 11:
		var x := -125.0 + i * 25.0 + _rng.randf_range(-3.0, 3.0)
		Landmarks.house(self, Vector3(x, 0.1, -53.0 + _rng.randf_range(-3.0, 3.0)), _rng.randf_range(-0.12, 0.12), sidings[i % sidings.size()], _rng)
	Landmarks.skyline(self, Vector3(60.0, -4.0, -440.0), 1858)
	Landmarks.cabin(self, Vector3(-10.0, 0.1, -19.5), 0.12, Color(0.45, 0.13, 0.1))
	_build_benches()
	_build_string_lights()
	_crowd()
	_tent(9.0, RED, "HOT COCOA")
	_tent(-19.0, NAVY, "SKATE RENTAL")
	for x: float in [-15.0, 2.7, 15.0]:
		_fire_pit(Vector3(x, 0.36, -16.4))
	_banners(["POND HOCKEY", "LAKE OF THE ISLES", "POND HOCKEY"])
	for x: float in [-13.5, 13.5]:
		Landmarks.flood_tower(self, Vector3(x, 0.1, -13.25), Vector3(x * 0.4, 0.0, 0.0))

	# Candles in ice along the far bank and both ends, and out across the snow.
	var candles: Array = []
	for i in 23:
		candles.append(Vector3(-22.0 + i * 2.0, 0.34, -11.5))
	for side: float in [-1.0, 1.0]:
		for i in 10:
			candles.append(Vector3(side * 22.5, 0.34, -9.0 + i * 2.0))
		# A path of them from each end of the rink away to the shore.
		for i in 14:
			candles.append(Vector3(side * (26.0 + i * 2.3), 0.1, -15.5 - i * 1.5 + sin(i * 0.9) * 0.8))
	for i in 46:
		var p := Vector3(_rng.randf_range(-60.0, 60.0), 0.1, _rng.randf_range(-42.0, -23.0))
		candles.append(p)
	Landmarks.luminaries(self, candles)
	for x: float in [-20.0, -10.0, 0.0, 10.0, 20.0]:
		Kit.lamp(self, Vector3(x, 0.9, -12.4), Color("ffab52"), 1.1, 4.2)


## Brainerd at noon: a village of fish houses, trucks and sleds out on the
## open ice, with the shore a long way off.
func _dress_gull() -> void:
	_scatter("Pines", _pine_mesh(), 420, Rect2(-300.0, -215.0, 600.0, 250.0),
		func(p: Vector3) -> bool: return absf(p.x) < 185.0 and p.z > -118.0, Vector2(1.2, 2.3))
	var paints := [Color("b5332b"), Color("1f7c78"), Color("e3b23c"), Color("3b6fb5"), Color("ece7da"),
		Color("b98a57"), Color("2f5d3a"), Color("d9662b"), Color("6d4a7d")]
	var near := [Vector3(-28.0, 0.1, -22.0), Vector3(-19.0, 0.1, -26.5), Vector3(-2.5, 0.1, -24.0), Vector3(5.0, 0.1, -27.5),
		Vector3(13.5, 0.1, -22.5), Vector3(24.0, 0.1, -19.5), Vector3(34.0, 0.1, -22.0), Vector3(-37.0, 0.1, -19.0)]
	var taken: Array[Vector3] = []
	for i in near.size():
		var shack := Landmarks.fish_house(self, near[i], _rng.randf_range(-0.5, 0.5), paints[i % paints.size()], _rng)
		taken.append(near[i])
		if i % 2 == 0:
			Landmarks.smoke(shack, Vector3(0.6, 3.3, -0.7))
	var tries := 0
	while taken.size() < 46 and tries < 600:
		tries += 1
		var p := Vector3(_rng.randf_range(-120.0, 120.0), 0.1, _rng.randf_range(-100.0, -31.0))
		var crowded := false
		for other in taken:
			crowded = crowded or other.distance_to(p) < 8.0
		if crowded:
			continue
		taken.append(p)
		Landmarks.fish_house(self, p, _rng.randf() * TAU, paints[_rng.randi_range(0, paints.size() - 1)], _rng)
	# The bait shop stands where the warming house does on the city lakes.
	var shop := Landmarks.cabin(self, Vector3(-10.0, 0.1, -19.5), 0.12, Color("1f6f6b"))
	Kit.words(shop, "LIVE BAIT", Vector3(0.9, 2.42, 2.06), 0.0045)
	Landmarks.truck(self, Vector3(28.5, 0.0, -27.5), 0.35, Color("a3262a"))
	Landmarks.truck(self, Vector3(-30.5, 0.0, -27.0), -2.8, Color("d8dbdd"))
	Landmarks.truck(self, Vector3(44.0, 0.0, -32.0), 1.9, Color("27405f"))
	Landmarks.sled(self, Vector3(10.2, 0.1, -18.2), 0.4, Color("f0c020"))
	Landmarks.sled(self, Vector3(-23.5, 0.1, -17.6), 2.6, Color("c0262c"))
	_build_benches()
	_crowd()
	_tent(18.0, Color("1d5c46"), "FISH FRY")
	for x: float in [-15.0, 2.7]:
		_fire_pit(Vector3(x, 0.36, -16.4))
	_banners(["POND HOCKEY", "GULL LAKE", "BRAINERD LAKES"])
	var tops := _poles([-24.0, -12.0, 0.0, 12.0, 24.0], -12.9)
	Landmarks.bunting(self, tops, [Color("c8262c"), Color("f2f0e8"), Color("e8b12d"), Color("2a5fae"), Color("1f8a7c")])


## Bemidji in a snowstorm: birch and pine close around the rink, a log
## warming house, and the two statues from the waterfront.
func _dress_bemidji() -> void:
	var cabin_at := Vector3(10.0, 0.1, -19.8)
	var on_pond := func(p: Vector3) -> bool:
		return (absf(p.x) < 38.0 and p.z > -24.5) or p.distance_to(cabin_at) < 7.0 or (absf(p.x + 8.5) < 9.0 and p.z > -29.0)
	_scatter("Pines", _pine_mesh(), 620, Rect2(-125.0, -110.0, 250.0, 152.0), on_pond)
	_scatter("Birches", Landmarks.birch_mesh(5), 190, Rect2(-80.0, -62.0, 160.0, 46.0), on_pond, Vector2(0.8, 1.35))
	Landmarks.paul(self, Vector3(-12.0, 0.1, -20.8), 0.1).scale = Vector3.ONE * 0.86
	Landmarks.babe(self, Vector3(-6.2, 0.1, -20.4), 0.12).scale = Vector3.ONE * 0.86
	var cabin := Landmarks.cabin(self, cabin_at, -0.1, Color("6b4a32"), true)
	Landmarks.smoke(cabin, Vector3(1.9, 4.9, -0.6), Vector3(1.4, 0.0, 0.2))
	_build_benches()
	_build_string_lights()
	_crowd()
	_tent(21.0, RED, "HOT DISH")
	_tent(-22.0, Color("1d4a36"), "WILD RICE SOUP")
	for x: float in [-17.0, 2.7, 16.0]:
		_fire_pit(Vector3(x, 0.36, -16.4))
	_banners(["POND HOCKEY", "LAKE BEMIDJI", "NORTH WOODS"])


## Duluth at sunrise: the rink is tucked in beside the ship-canal pier, with
## open water, a freighter and the Aerial Lift Bridge out past the light.
func _dress_duluth() -> void:
	Landmarks.pier(self, -78.0, 29.5, -19.5)
	Landmarks.lighthouse(self, Vector3(27.3, 1.1, -19.5))
	var lamp_index := 0
	for x: float in [-57.0, -45.0, -33.0, -21.0, -9.0, 3.0, 15.0]:
		Landmarks.street_lamp(self, Vector3(x, 1.1, -18.1), lamp_index % 2 == 1)
		lamp_index += 1
	var crowd := _crowd(false)
	crowd.ground = 1.18
	crowd.near_z = -18.6
	crowd.far_z = -19.6
	add_child(crowd)
	Landmarks.lift_bridge(self, Vector3(-18.0, 0.0, -150.0), 0.1)
	Landmarks.laker(self, Vector3(48.0, -0.6, -92.0), -0.12)
	Landmarks.cabin(self, Vector3(-34.0, 0.1, -14.6), 0.5, Color("24463c"))

	# Open water past the pier, with pans of ice drifting on it.
	var water := PlaneMesh.new()
	water.size = Vector2(900.0, 420.0)
	var sea := StandardMaterial3D.new()
	sea.albedo_color = Color(0.05, 0.1, 0.17)
	sea.roughness = 0.16
	sea.metallic = 0.3
	var lake := Kit.add(self, water, Vector3(0.0, 0.13, -231.5), sea)
	lake.name = "OpenWater"
	lake.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var floes: Array = []
	for i in 210:
		var far := pow(_rng.randf(), 1.6)
		var p := Vector3(_rng.randf_range(-150.0, 150.0), 0.15, -22.5 - far * 150.0)
		var size := _rng.randf_range(0.8, 4.6) * (1.0 + far)
		floes.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(size, 1.0, size * _rng.randf_range(0.5, 1.0))), p))
	Kit.copies(self, "IceFloes", Kit.cyl(0.92, 1.0, 0.09, 7), floes, false).material_override = Kit.flat(Landmarks.SNOW, 0.8)
	_sea_smoke()

	# Riprap around the end of the pier and along the shore beside the rink.
	var rocks: Array = []
	for i in 70:
		var along := _rng.randf()
		var p := Vector3(lerpf(30.0, 64.0, along) + _rng.randf_range(-1.5, 1.5), 0.05, -21.5 + along * 26.0 + _rng.randf_range(-2.0, 2.0))
		if i % 3 == 0:
			p = Vector3(_rng.randf_range(-78.0, 30.0), 0.05, -21.7 + _rng.randf_range(-0.5, 0.4))
		var size := _rng.randf_range(0.5, 1.5)
		rocks.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(size, size * _rng.randf_range(0.6, 1.0), size)), p))
	Kit.copies(self, "Riprap", Landmarks.rock_mesh(3), rocks)
	_scatter("Pines", _pine_mesh(), 90, Rect2(60.0, -40.0, 120.0, 90.0), func(_p: Vector3) -> bool: return false)

	_build_benches()
	_build_string_lights()
	for x: float in [-15.0, 2.7, 15.0]:
		_fire_pit(Vector3(x, 0.36, -15.9))
	_banners(["POND HOCKEY", "DULUTH HARBOR", "CANAL PARK"])


## The Gunflint Trail at night: a cabin and a few lanterns at the edge of the
## woods, granite along the shore, and the northern lights overhead.
func _dress_gunflint() -> void:
	var cabin_at := Vector3(-10.0, 0.1, -19.8)
	var on_pond := func(p: Vector3) -> bool:
		return (absf(p.x) < 42.0 and p.z > -25.0 and p.distance_to(Vector3(36.0, 0.0, -30.0)) > 9.0) or p.distance_to(cabin_at) < 7.0
	_scatter("Pines", _pine_mesh(), 700, Rect2(-150.0, -135.0, 300.0, 180.0), on_pond, Vector2(0.9, 2.0))
	var rocks: Array = []
	for i in 64:
		var p := Vector3(_rng.randf_range(-70.0, 70.0), 0.0, _rng.randf_range(-31.0, -21.5))
		if i < 14:
			p = Vector3(36.0, 0.0, -30.0) + Vector3(_rng.randf_range(-7.0, 7.0), 0.0, _rng.randf_range(-4.0, 4.0))
		if p.distance_to(cabin_at) < 5.5:
			continue
		var size := _rng.randf_range(0.8, 2.6)
		rocks.append(Transform3D(Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(size * _rng.randf_range(1.0, 1.8), size * _rng.randf_range(0.6, 1.0), size)), p))
	Kit.copies(self, "Granite", Landmarks.rock_mesh(9), rocks)
	var cabin := Landmarks.cabin(self, cabin_at, 0.12, Color("5a3c28"), true)
	Landmarks.smoke(cabin, Vector3(1.9, 4.9, -0.6), Vector3(0.3, 0.0, 0.1), true)
	Landmarks.canoe(self, Vector3(4.6, 0.1, -18.9), 0.18, Color("9c2b22"))
	for x: float in [-24.0, -12.0, 0.0, 12.0, 24.0]:
		Landmarks.lantern_post(self, Vector3(x, 0.1, -12.95))
	_build_benches()
	var crowd := _crowd(false)
	crowd.clusters = [-13.0, 5.0, 17.0]
	crowd.per_cluster = 4
	add_child(crowd)
	for x: float in [-15.0, 2.7, 15.0]:
		_fire_pit(Vector3(x, 0.36, -16.4))
	_banners(["POND HOCKEY", "GUNFLINT LAKE", "BOUNDARY WATERS"], Color("3d2c22"))
	Landmarks.aurora(self)


# ------------------------------------------------------------------ light and sky --

func _build_sky_and_light() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = pond.sky_top
	sky_mat.sky_horizon_color = pond.sky_horizon
	sky_mat.sky_curve = pond.sky_curve
	sky_mat.sky_energy_multiplier = pond.sky_energy
	sky_mat.ground_bottom_color = pond.ground
	sky_mat.ground_horizon_color = pond.sky_horizon
	sky_mat.sun_angle_max = maxf(pond.sun_disc, 1.0)
	if pond.stars > 0.0:
		sky_mat.sky_cover = Landmarks.star_field(pond.stars)
	var sky := Sky.new()
	sky.sky_material = sky_mat

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	if pond.ambient_color.a > 0.0:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(pond.ambient_color, 1.0)
	env.ambient_light_energy = pond.ambient
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_white = 4.0
	env.tonemap_exposure = pond.exposure
	env.fog_enabled = true
	env.fog_light_color = pond.fog_color
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = pond.fog_begin
	env.fog_depth_end = pond.fog_end
	env.fog_depth_curve = pond.fog_curve
	env.fog_density = pond.fog_density
	env.fog_sky_affect = pond.fog_sky
	env.glow_enabled = true
	env.glow_intensity = pond.glow
	env.glow_hdr_threshold = 1.1
	env.ssao_enabled = true
	env.ssao_radius = 0.48
	env.ssao_intensity = 2.1
	env.ssao_light_affect = 0.35
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)

	# The main light: a low sun by day, the moon or the floodlights by night.
	# It comes from the far side, so shadows fall across the ice toward the camera.
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.basis = Basis.looking_at(pond.sun_dir.normalized(), Vector3.UP)
	sun.light_color = pond.sun_color
	sun.light_energy = pond.sun_energy
	sun.light_specular = pond.sun_gloss
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 86.0
	sun.directional_shadow_blend_splits = true
	sun.shadow_blur = pond.shadow_blur
	sun.shadow_bias = 0.045
	sun.shadow_normal_bias = 0.65
	if pond.sun_disc <= 0.0:
		sun.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	add_child(sun)

	# By day, cool light bounced off the snow gives shaded faces and jerseys
	# some shape.
	if pond.fill_energy > 0.0:
		var bounce := DirectionalLight3D.new()
		bounce.name = "Fill"
		bounce.basis = Basis.looking_at(pond.fill_dir.normalized(), Vector3.UP)
		bounce.light_color = pond.fill_color
		bounce.light_energy = pond.fill_energy
		bounce.light_specular = 0.15
		if pond.stars > 0.0:
			bounce.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
			# The ice is a mirror at night, and this light faces the camera.
			bounce.light_specular = 0.0
		add_child(bounce)

	for flood: Array in pond.floods:
		var beam := SpotLight3D.new()
		beam.name = "Flood"
		beam.position = flood[0]
		beam.light_color = pond.flood_color
		beam.light_energy = flood[2]
		beam.spot_range = 95.0
		# Floodlights are a long way off, so their light hardly thins across the rink.
		beam.spot_attenuation = 0.2
		beam.spot_angle = flood[3]
		beam.spot_angle_attenuation = 0.7
		beam.shadow_enabled = flood[4]
		# Lights that face the camera would put a white glare on the ice.
		beam.light_specular = 0.3 if flood[4] else 0.0
		beam.shadow_blur = pond.shadow_blur
		beam.shadow_bias = 0.08
		beam.shadow_normal_bias = 1.2
		add_child(beam)
		beam.look_at(flood[1], Vector3.UP)


# ---------------------------------------------------------------- shared pieces --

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


## A row of poles along the far bank. Returns where their tops are.
func _poles(xs: Array, z: float) -> Array[Vector3]:
	var pole_mat := _flat(Color(0.25, 0.18, 0.12))
	var pole := CylinderMesh.new()
	pole.top_radius = 0.06
	pole.bottom_radius = 0.08
	pole.height = 4.6
	pole.radial_segments = 6
	var tops: Array[Vector3] = []
	for x: float in xs:
		_add(self, pole, Vector3(x, 2.3, z), pole_mat)
		tops.append(Vector3(x, 4.5, z))
	return tops


## Poles along the far bank with a sagging line of warm bulbs between them.
func _build_string_lights() -> void:
	var tops := _poles([-24.0, -12.0, 0.0, 12.0, 24.0], -12.9)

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
	if pond.snowfall <= 0:
		return
	var flake := QuadMesh.new()
	flake.size = Vector2.ONE * pond.flake
	var falloff := GradientTexture2D.new()
	falloff.gradient = Gradient.new()
	falloff.gradient.offsets = PackedFloat32Array([0.0, 0.4, 1.0])
	falloff.gradient.colors = PackedColorArray([Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)])
	falloff.fill = GradientTexture2D.FILL_RADIAL
	falloff.fill_from = Vector2(0.5, 0.5)
	falloff.fill_to = Vector2(1.0, 0.5)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = falloff
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.albedo_color = Color(1.0, 1.0, 1.0, 0.9)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	# Fog would paint a flake the colour of the ice behind it.
	mat.disable_fog = true
	flake.material = mat
	_flurries = CPUParticles3D.new()
	_flurries.name = "Flurries"
	_flurries.mesh = flake
	_flurries.amount = pond.snowfall
	# Long enough to reach the ice and no longer: a flake under it is wasted.
	_flurries.lifetime = clampf(SNOW_CEILING / pond.flake_speed, 3.0, 9.0)
	_flurries.preprocess = _flurries.lifetime
	_flurries.local_coords = false
	_flurries.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_flurries.emission_box_extents = Vector3(24.0, 0.5, 13.0)
	_flurries.direction = Vector3(0.25, -1.0, 0.1)
	_flurries.spread = 12.0
	_flurries.initial_velocity_min = pond.flake_speed - 0.5
	_flurries.initial_velocity_max = pond.flake_speed + 0.5
	_flurries.gravity = pond.snow_wind
	_flurries.scale_amount_min = 0.6
	_flurries.scale_amount_max = 1.5
	_flurries.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_flurries)


## Low fog that smokes off open water on a bitterly cold morning.
func _sea_smoke() -> void:
	var wisp := QuadMesh.new()
	wisp.size = Vector2(9.0, 3.2)
	var falloff := GradientTexture2D.new()
	falloff.gradient = Gradient.new()
	falloff.gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
	falloff.fill = GradientTexture2D.FILL_RADIAL
	falloff.fill_from = Vector2(0.5, 0.5)
	falloff.fill_to = Vector2(1.0, 0.5)
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = falloff
	mat.albedo_color = Color(1.0, 0.86, 0.82, 0.2)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wisp.material = mat
	var smoke := CPUParticles3D.new()
	smoke.name = "SeaSmoke"
	smoke.mesh = wisp
	smoke.position = Vector3(0.0, 1.3, -52.0)
	smoke.amount = 60
	smoke.lifetime = 14.0
	smoke.preprocess = 14.0
	smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	smoke.emission_box_extents = Vector3(110.0, 0.4, 28.0)
	smoke.direction = Vector3(1.0, 0.15, 0.0)
	smoke.spread = 10.0
	smoke.gravity = Vector3(0.0, 0.05, 0.0)
	smoke.initial_velocity_min = 0.5
	smoke.initial_velocity_max = 1.2
	smoke.scale_amount_min = 0.6
	smoke.scale_amount_max = 1.7
	smoke.color_ramp = Gradient.new()
	smoke.color_ramp.offsets = PackedFloat32Array([0.0, 0.25, 1.0])
	smoke.color_ramp.colors = PackedColorArray([Color(1, 1, 1, 0), Color.WHITE, Color(1, 1, 1, 0)])
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(smoke)


func _pine_mesh() -> ArrayMesh:
	if _pine == null:
		_pine = _make_pine()
	return _pine


## Stand copies of a tree mesh at random spots in `area` (x and z), skipping
## anywhere `blocked` says no. Trees are grouped into patches so the ones
## outside the camera's view are culled together.
func _scatter(node_name: String, mesh: Mesh, count: int, area: Rect2, blocked: Callable, sizes := Vector2(0.8, 1.7)) -> void:
	var patches: Dictionary[Vector2i, Array] = {}
	var placed := 0
	var attempts := 0
	while placed < count and attempts < count * 20:
		attempts += 1
		var p := Vector3(_rng.randf_range(area.position.x, area.end.x), 0.1, _rng.randf_range(area.position.y, area.end.y))
		if blocked.call(p):
			continue
		var s := _rng.randf_range(sizes.x, sizes.y)
		var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.9, 1.25), s))
		var cell := Vector2i((Vector2(p.x, p.z) / 32.0).floor())
		if not patches.has(cell):
			patches[cell] = []
		patches[cell].append(Transform3D(basis, p))
		placed += 1
	var grove := Kit.group(self, node_name)
	for spots: Array in patches.values():
		Kit.copies(grove, "Patch", mesh, spots)


## The bundled-up spectators along the far bank. Pass false to change where
## they stand before adding them to the scene yourself.
func _crowd(add := true) -> Node3D:
	var crowd := preload("res://src/rink/crowd.gd").new()
	crowd.name = "Crowd"
	_crowds.append(crowd)
	if add:
		add_child(crowd)
	return crowd


## A canvas tent with a counter out front and a sign on its valance.
func _tent(x: float, canvas_color: Color, words: String) -> void:
	var canvas := _flat(canvas_color)
	var cream := _flat(CREAM)
	var canopy := PrismMesh.new()
	canopy.size = Vector3(5.8, 1.6, 4.0)
	_add(self, canopy, Vector3(x, 3.69, -19), canvas)
	_add(self, _box_mesh(Vector3(5.8, 0.43, 4.0)), Vector3(x, 2.76, -19), canvas)
	_add(self, _box_mesh(Vector3(5.84, 0.055, 4.04)), Vector3(x, 2.55, -19), cream)
	for side in [-1, 1]:
		for z in [-17.2, -20.8]:
			_add(self, _box_mesh(Vector3(0.09, 2.6, 0.09)), Vector3(x + side * 2.6, 1.32, z), cream)
	_add(self, _box_mesh(Vector3(4.9, 1.1, 0.76)), Vector3(x, 0.65, -18), canvas)
	_add(self, _box_mesh(Vector3(5.1, 0.07, 0.86)), Vector3(x, 1.24, -18), cream)
	_sign(words, Vector3(x, 2.76, -16.97), 0.005)


## An oil drum with a fire in it, and the light it throws on the snow.
func _fire_pit(pit: Vector3) -> void:
	var drum := CylinderMesh.new()
	drum.height = 0.52
	drum.top_radius = 0.57
	drum.bottom_radius = 0.36
	drum.radial_segments = 24
	_add(self, drum, pit, _flat(NAVY))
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
	_fire_lights.append({
		"light": light, "base": 6.0, "phase": _fire_lights.size() * 2.17 + pit.x * 0.13,
		"origin": light.position,
	})


## Three boards on the far bank. The middle one names the pond.
func _banners(words: Array, board := NAVY) -> void:
	var xs := [-17.0, 0.0, 17.0]
	for i in 3:
		_add(self, _box_mesh(Vector3(5.2, 0.87, 0.14)), Vector3(xs[i], 0.85, -12.64), _flat(board))
		var text: String = words[i]
		# Long names are set a little smaller so they stay on the board.
		_sign(text, Vector3(xs[i], 0.86, -12.55), 0.007 * minf(1.0, 13.5 / text.length()))


func _box_mesh(size: Vector3) -> BoxMesh:
	return Kit.box(size)


func _flat(color: Color) -> StandardMaterial3D:
	return Kit.flat(color)


func _add(parent: Node3D, mesh: Mesh, at: Vector3, material: Material) -> MeshInstance3D:
	return Kit.add(parent, mesh, at, material)


func _sign(words: String, at: Vector3, pixel: float) -> void:
	Kit.words(self, words, at, pixel)
