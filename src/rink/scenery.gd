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
## The graphics presets, lightest first, as the Settings row names them.
const QUALITY := ["LITE", "PERFORMANCE", "BALANCED", "CINEMATIC"]
enum Tier { LITE, PERFORMANCE, BALANCED, CINEMATIC }
## Lite is the Performance picture drawn by the engine's lighter renderer,
## which costs about half as much a pixel and has no reflections, ambient
## shading or fog passes to switch on. The engine picks its renderer as the
## game starts (see Locker.RENDERER_PATH), so a change to or from Lite takes a
## restart; `drawn_quality` says which picture is on screen until then.
const LITE_RENDERER := "mobile"
var _quality := Tier.BALANCED
## How many pixels the pond is drawn with. See render_scale.gd.
var resolution := RenderScale.new()

var _rng := RandomNumberGenerator.new()
var _flurries: CPUParticles3D
var _pine: ArrayMesh
var _spruce_cached: ArrayMesh
var _white_pine: ArrayMesh
var _fire_lights: Array = []
var _crowds: Array = []
var _sky_mat: ShaderMaterial
var _sky_time := 0.0
var _sky_lit_at := -INF
var _env: Environment
var _glow_layers := PackedFloat32Array()   ## how strong each layer of glow was designed
var _glow_fitted := 0.0                    ## the picture size the glow was last fitted to
var _sss_on := false                       ## whether full-screen subsurface scattering is active

const SKY_SHADER := preload("res://shaders/winter_sky.gdshader")
## Seconds between nudging the sky's incremental reflection update.
## The clouds cross the sky in minutes, so nothing they light changes faster.
const SKY_LIGHT_EVERY := 4.0
## Snow starts this high, over a patch this far in front of the camera.
const SNOW_CEILING := 13.0
const SNOW_AHEAD := 19.0
## How wide a patch of scattered trees is, in metres. See `_scatter`.
const TREE_PATCH := 24.0
const NAVY := Color("122741")
const RED := Color("b32232")
const CREAM := Color("fff2db")


## A test can say which renderer to behave as; empty asks the engine.
static var renderer_for_test := ""
static var _started_lite := -1   ## 1 or 0 once the engine has been asked


## True when the game started on the lighter renderer that draws Lite.
static func lite_renderer() -> bool:
	if renderer_for_test != "":
		return renderer_for_test == LITE_RENDERER
	if _started_lite < 0:
		# Run without a window there is no picture, whatever the save asked for.
		_started_lite = int(RenderingServer.get_current_rendering_method() == LITE_RENDERER
				and DisplayServer.get_name() != "headless")
	return _started_lite == 1


## The preset on screen. It is the one chosen unless the choice needs the other
## renderer, which waits for a restart: until then Performance stands in for
## Lite, and Lite for everything else.
func drawn_quality() -> int:
	return Tier.LITE if lite_renderer() else maxi(_quality, Tier.PERFORMANCE)


func set_quality(level: int) -> void:
	var changed := clampi(level, 0, QUALITY.size() - 1) != _quality
	_quality = clampi(level, 0, QUALITY.size() - 1)
	var drawn := drawn_quality()
	var viewport := get_viewport()
	viewport.use_taa = drawn == Tier.CINEMATIC
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if drawn == Tier.BALANCED else Viewport.SCREEN_SPACE_AA_DISABLED
	for child in get_children():
		if child is WorldEnvironment:
			var env: Environment = child.environment
			env.ssao_enabled = drawn >= Tier.BALANCED
			env.ssr_enabled = drawn >= Tier.BALANCED
			env.ssr_max_steps = 24 if drawn == Tier.BALANCED else 96
			env.glow_enabled = drawn >= Tier.BALANCED
			env.volumetric_fog_enabled = drawn >= Tier.BALANCED
			env.ssil_enabled = drawn == Tier.CINEMATIC
		elif child is DirectionalLight3D and child.name == &"Sun":
			child.directional_shadow_max_distance = [48.0, 48.0, 58.0, 96.0][drawn]
			child.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS if drawn == Tier.CINEMATIC else DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	RenderingServer.directional_shadow_atlas_set_size([1024, 1024, 2048, 4096][drawn], true)
	RenderingServer.directional_soft_shadow_filter_set_quality([
		RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_LOW,
		RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM,
	][drawn])
	# The lighter renderer has none of these passes to set up.
	if drawn != Tier.LITE:
		RenderingServer.environment_set_ssao_quality(
				RenderingServer.ENV_SSAO_QUALITY_MEDIUM if drawn == Tier.CINEMATIC else RenderingServer.ENV_SSAO_QUALITY_LOW,
				true, 0.5, 2, 50.0, 300.0)
		RenderingServer.environment_glow_set_use_bicubic_upscale(drawn == Tier.CINEMATIC)
		RenderingServer.environment_set_volumetric_fog_volume_size(64 if drawn == Tier.CINEMATIC else 32, 64 if drawn == Tier.CINEMATIC else 32)
	_sync_sss(true)
	# Skip MetalFX Spatial on 5K+ backing stores (>8M px) in Balanced where
	# upscaling to 11M pixels costs ~2 ms and pushes 3D pixels down instead of
	# up; Cinematic and <=4K Retina screens still use MetalFX Spatial.
	resolution.sharpen = drawn == Tier.CINEMATIC or (drawn == Tier.BALANCED and resolution._pixels() <= 8500000.0)
	if changed:
		resolution.reassess()


## Immediately refit glow and subsurface scattering for the current scale and
## camera (safe to call while paused in Pause -> Settings).
func sync_picture() -> void:
	var drawn := drawn_quality()
	var want_sharpen := drawn == Tier.CINEMATIC or (drawn == Tier.BALANCED and resolution._pixels() <= 8500000.0)
	if resolution.sharpen != want_sharpen:
		resolution.sharpen = want_sharpen
	if _env != null and not is_equal_approx(_glow_fitted, resolution.scale):
		_fit_glow()
	_sync_sss(false)


## Full-screen SSS runs over every pixel whenever any visible skin surface is
## drawn. On Balanced, skip it during wide broadcast play (where faces are ~10px
## tall) and turn it back on for portraits, celebrations and close-ups.
func _sync_sss(force: bool) -> void:
	var drawn := drawn_quality()
	var want := drawn == Tier.CINEMATIC
	if drawn == Tier.BALANCED and is_inside_tree():
		var cam := get_viewport().get_camera_3d() as BroadcastCamera
		want = cam != null and cam.is_closeup_view()
	if not force and want == _sss_on:
		return
	_sss_on = want
	if drawn == Tier.LITE:
		return
	RenderingServer.sub_surface_scattering_set_quality(
			RenderingServer.SUB_SURFACE_SCATTERING_QUALITY_LOW if want
			else RenderingServer.SUB_SURFACE_SCATTERING_QUALITY_DISABLED)


func _ready() -> void:
	resolution.setup(get_viewport())
	if pond == null:
		show_pond(Pond.Id.NOKOMIS)


## Each layer of glow is twice as wide as the one before, measured in drawn
## pixels. When the pond is drawn smaller than the window (see render_scale.gd)
## every halo would spread wider across the screen, so the layers slide down
## to keep the bulbs and the bonfires glowing the size they were designed.
func _fit_glow() -> void:
	_glow_fitted = resolution.scale
	var slide := -log(_glow_fitted) / log(2.0)
	for layer in 7:
		var designed := layer + slide
		var below := int(floor(designed))
		var above := _glow_layers[below + 1] if below + 1 < 7 else 0.0
		_env.set_glow_level(layer, lerpf(_glow_layers[below] if below < 7 else 0.0, above, designed - below))


## Replace the scenery with another pond's. Does nothing if it is already up.
func show_pond(which: int) -> void:
	which = posmod(which, Pond.COUNT)
	if pond != null and pond.id == which:
		return
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_flurries = null
	_sky_mat = null
	_env = null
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
	_near_bank()
	_winter_shore()
	_build_flurries()
	var switching := _sky_time > 0.0
	set_quality(_quality)
	sync_picture()
	if switching:
		resolution.reassess()


func _process(dt: float) -> void:
	var cam := get_viewport().get_camera_3d()
	# Don't let the brief DoF-blurred opening camera pan drop the match's frame-rate cadence.
	if not (cam is BroadcastCamera and (cam as BroadcastCamera).establishing()):
		resolution.tick()
	sync_picture()
	# Drift the clouds and twinkle the stars.
	_sky_time += dt
	RenderingServer.global_shader_parameter_set(&"sky_time", _sky_time)
	if _sky_mat != null and _sky_time - _sky_lit_at >= SKY_LIGHT_EVERY:
		_sky_lit_at = _sky_time
		_sky_mat.set_shader_parameter(&"reflection_tick", _sky_time)
	# Keep the snowfall over whatever the camera is looking at.
	if cam != null and _flurries != null:
		# The snow falls on the patch of pond in front of the lens, wherever
		# that is, so every flake is one the camera can see.
		var ahead := -cam.global_basis.z
		ahead.y = 0.0
		var over := cam.global_position + ahead.normalized() * SNOW_AHEAD
		_flurries.global_position = Vector3(over.x, SNOW_CEILING, over.z)
	if not _fire_lights.is_empty():
		var t := _sky_time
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

## Minneapolis, late afternoon: a busy day at the pond, with tents, fires and
## the warming house in front of the pines.
func _dress_nokomis() -> void:
	var house := Vector3(-10.0, 0.1, -19.5)
	_scatter("Pines", _pine_mesh(), tree_count, Rect2(-130.0, -120.0, 260.0, 165.0),
		func(p: Vector3) -> bool: return (absf(p.x) < 40.0 and p.z > -25.0) or p.distance_to(Vector3(-10.0, 0.0, -19.5)) < 7.0)
	_scatter("NearSpruce", _spruce_mesh(), 58, Rect2(-53, -40, 106, 17),
		func(p: Vector3) -> bool: return p.distance_to(house) < 7.0, Vector2(0.83, 1.6))
	_scatter("TallPines", _white_pine_mesh(), 34, Rect2(-115.0, -95.0, 230.0, 58.0),
		func(p: Vector3) -> bool: return absf(p.x) < 28.0 and p.z > -44.0, Vector2(0.95, 1.65), false)
	_shore_ridge(-62.0, 290.0, 5.2, 612)
	var warming := Landmarks.cabin(self, house, 0.12, Color(0.45, 0.13, 0.1))
	Landmarks.smoke(warming, Vector3(1.9, 5.1, -0.6), Vector3(0.45, 0.0, 0.12))
	Kit.lamp(self, house + Vector3(0.4, 1.8, 3.0), Color("ffaa4a"), 1.65, 7.5).light_specular = 0.10
	_build_benches()
	_build_string_lights()
	var front := _crowd(false)
	front.clusters = [-23, -18, -12, -7, -2, 4, 9, 14, 19, 24]
	front.per_cluster = 5
	add_child(front)
	var rear := _crowd(false)
	rear.clusters = [-21, -17, -9, -4, 0, 6, 11, 17, 23]
	rear.near_z = -15.60
	rear.far_z = -16.0
	rear.ground = 0.13
	add_child(rear)
	# A mix of bare deciduous trees, lake cabins and parked trucks.
	_scatter("Shoreline", Landmarks.bare_tree_mesh(193), 54, Rect2(-52, -49, 104, 26),
		func(p: Vector3) -> bool: return absf(p.x) < 5.0, Vector2(0.65, 1.3))
	for side: float in [-1.0, 1.0]:
		Landmarks.truck(self, Vector3(side * 26, 0.1, -18.5), side * 0.98, RED if side > 0 else NAVY)
		Landmarks.cabin(self, Vector3(side * 31, 0.1, -25), -side * 0.4, Color("684032"), true)
		Landmarks.flood_tower(self, Vector3(side * 22.8, 0.1, -17.7), Vector3.ZERO)
		Landmarks.bunting(self, [Vector3(side * 22.8, 4.4, -17.7), Vector3(side * 12.0, 3.9, -17.7), Vector3(side * 3.0, 4.2, -17.7)], [RED, CREAM, NAVY])
	var stalls := {-18.0: "SHARPENING", 9.0: "HOT COCOA", 18.0: "BRATS & CHILI"}
	for x: float in stalls:
		_tent(x, RED if x == 9.0 else NAVY, stalls[x])
	for x: float in [-15.0, 2.7, 15.0]:
		_fire_pit(Vector3(x, 0.36, -16.4))
	_banners(["MINNESOTA", "LAKE NOKOMIS", "WARMING HOUSE CUP"])
	for x in [-17, 0, 17]:
		for side in [-1, 1]:
			_add(self, Kit.box(Vector3(0.16, 0.87, 0.02)), Vector3(x + side * 2.4, 0.85, -12.55), _flat(RED))
			_add(self, Kit.box(Vector3(0.055, 0.87, 0.02)), Vector3(x + side * 2.24, 0.85, -12.55), _flat(CREAM))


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
	var isles_house := Landmarks.cabin(self, Vector3(-10.0, 0.1, -19.5), 0.12, Color(0.45, 0.13, 0.1))
	Landmarks.smoke(isles_house, Vector3(1.9, 5.1, -0.6), Vector3(0.25, 0.0, 0.08), true)
	Kit.lamp(self, Vector3(-9.6, 1.9, -16.5), Color("ffaa4a"), 2.1, 8.2).light_specular = 0.10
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
	_scatter("TallPines", _white_pine_mesh(), 54, Rect2(-260.0, -195.0, 520.0, 72.0),
		func(p: Vector3) -> bool: return absf(p.x) < 175.0 and p.z > -122.0, Vector2(1.4, 2.4), false)
	_shore_ridge(-140.0, 540.0, 9.5, 709)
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
	_scatter("TallPines", _white_pine_mesh(), 44, Rect2(-110.0, -96.0, 220.0, 62.0), on_pond, Vector2(1.0, 1.75), false)
	_scatter("Birches", Landmarks.birch_mesh(5), 190, Rect2(-80.0, -62.0, 160.0, 46.0), on_pond, Vector2(0.8, 1.35))
	_shore_ridge(-64.0, 260.0, 6.2, 811)
	Landmarks.paul(self, Vector3(-12.0, 0.1, -20.8), 0.1).scale = Vector3.ONE * 0.86
	Landmarks.babe(self, Vector3(-6.2, 0.1, -20.4), 0.12).scale = Vector3.ONE * 0.86
	var cabin := Landmarks.cabin(self, cabin_at, -0.1, Color("6b4a32"), true)
	Kit.lamp(self, cabin_at + Vector3(-0.3, 1.8, 3.0), Color("ffaa4a"), 2.1, 8.0).light_specular = 0.10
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
	_scatter("TallPines", _white_pine_mesh(), 58, Rect2(-135.0, -112.0, 270.0, 72.0), on_pond, Vector2(1.1, 2.15), false)
	_shore_ridge(-74.0, 340.0, 8.8, 923)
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
	Kit.lamp(self, cabin_at + Vector3(0.4, 1.8, 3.0), Color("ff9e3c"), 2.2, 8.5).light_specular = 0.10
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
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = SKY_SHADER
	sky_mat.set_shader_parameter(&"sky_top", pond.sky_top)
	sky_mat.set_shader_parameter(&"sky_horizon", pond.sky_horizon)
	sky_mat.set_shader_parameter(&"ground_bottom", pond.ground)
	sky_mat.set_shader_parameter(&"ground_horizon", pond.sky_horizon.lerp(pond.ground, 0.35))
	sky_mat.set_shader_parameter(&"sky_curve", pond.sky_curve)
	sky_mat.set_shader_parameter(&"sky_energy", pond.sky_energy)
	sky_mat.set_shader_parameter(&"cloud_lit", pond.cloud_lit)
	sky_mat.set_shader_parameter(&"cloud_shadow", pond.cloud_shadow)
	sky_mat.set_shader_parameter(&"cloud_cover", pond.cloud_cover)
	sky_mat.set_shader_parameter(&"cirrus_amount", pond.cirrus)
	sky_mat.set_shader_parameter(&"cloud_speed", pond.cloud_speed)
	sky_mat.set_shader_parameter(&"sun_disc_deg", pond.sun_disc)
	sky_mat.set_shader_parameter(&"sun_halo_color", pond.sun_halo_color)
	sky_mat.set_shader_parameter(&"sun_halo_strength", pond.sun_halo)
	sky_mat.set_shader_parameter(&"star_brightness", pond.stars)
	sky_mat.set_shader_parameter(&"milky_way", pond.milky_way)
	sky_mat.set_shader_parameter(&"city_glow", pond.city_glow)
	sky_mat.set_shader_parameter(&"aurora_glow", pond.aurora_glow)
	_sky_mat = sky_mat
	_sky_lit_at = -INF
	var sky := Sky.new()
	sky.sky_material = sky_mat
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sky.radiance_size = Sky.RADIANCE_SIZE_256

	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.85
	if pond.ambient_color.a > 0.0:
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(pond.ambient_color, 1.0)
	env.ambient_light_energy = pond.ambient
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_white = 6.0
	env.tonemap_exposure = pond.exposure
	env.adjustment_enabled = true
	env.adjustment_saturation = pond.saturation
	env.adjustment_contrast = pond.contrast
	env.fog_enabled = true
	env.fog_light_color = pond.fog_color
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = pond.fog_begin
	env.fog_depth_end = pond.fog_end
	env.fog_depth_curve = pond.fog_curve
	env.fog_density = pond.fog_density
	env.fog_sky_affect = pond.fog_sky
	env.volumetric_fog_enabled = not lite_renderer()
	env.volumetric_fog_density = pond.vfog_density
	env.volumetric_fog_albedo = pond.vfog_albedo
	env.volumetric_fog_emission = pond.vfog_emission
	env.volumetric_fog_anisotropy = pond.vfog_anisotropy
	env.volumetric_fog_length = pond.vfog_length
	env.volumetric_fog_sky_affect = pond.vfog_sky
	env.volumetric_fog_temporal_reprojection_enabled = true
	env.glow_enabled = true
	env.glow_normalized = true
	env.glow_bloom = 0.08
	env.glow_intensity = pond.glow
	env.glow_hdr_threshold = 1.05
	env.ssao_enabled = not lite_renderer()
	env.ssao_radius = 0.92
	env.ssao_intensity = 2.35
	env.ssao_light_affect = 0.28
	env.ssil_enabled = false
	env.ssil_radius = 2.8
	env.ssil_intensity = 0.55
	env.ssil_sharpness = 0.92
	_env = env
	_glow_layers.clear()
	for layer in 7:
		_glow_layers.append(env.get_glow_level(layer))
	_glow_fitted = 0.0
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
		# 56m covers the whole rink and far bank without dragging distant
		# parkway houses into the spotlight shadow passes.
		beam.spot_range = 56.0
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

## The end cameras see both banks. Keep the foot traffic outside
## the lip of the snow and the taller spectators back from the puck.
func _near_bank() -> void:
	var bank := Kit.group(self, "NearBank")
	var fans := _crowd(false)
	fans.rotation.y = PI
	fans.clusters = [-17, -7, 0, 8, 18] if pond.id != Pond.Id.GUNFLINT else [-7, 8]
	fans.per_cluster = 4 if pond.id == Pond.Id.NOKOMIS else 3
	fans.near_z = -14.3
	fans.far_z = -15.2
	bank.add_child(fans)
	var wood := _flat(Color("78513b"))
	var metal := _flat(Color("29313d"))
	for x in [-12, 12]:
		for dx in [-1.25, 1.25]:
			_add(bank, Kit.box(Vector3(0.16, 0.44, 0.49)), Vector3(x + dx, 0.32, 13.8), metal)
		for dz in [-0.13, 0.13]:
			_add(bank, Kit.box(Vector3(3.4, 0.082, 0.245)), Vector3(x, 0.58, 13.8 + dz), wood)
		# The team water cooler, its lid and a pair of bottles.
		_add(bank, Kit.box(Vector3(0.70, 0.40, 0.42)), Vector3(x, 0.30, 13.18), _flat(RED if x < 0 else NAVY))
		_add(bank, Kit.box(Vector3(0.73, 0.073, 0.44)), Vector3(x, 0.52, 13.18), _flat(CREAM))
		for dx in [-0.60, -0.43]:
			_add(bank, Kit.cyl(0.045, 0.055, 0.21, 10), Vector3(x + dx, 0.73, 13.8), _flat(RED))
			_add(bank, Kit.cyl(0.02, 0.044, 0.065, 10), Vector3(x + dx, 0.86, 13.8), _flat(CREAM))

	_bank_gear(bank, wood, metal)
	Kit.bake_group(bank, true, 0.55)
	var shadows := []
	for x in [-12.0, 12.0]:
		shadows.append(Transform3D(Basis.from_scale(Vector3(5.6,1,1.5)),Vector3(x,0.102,13.8)))
		shadows.append(Transform3D(Basis.from_scale(Vector3(1.45,1,0.93)),Vector3(x,0.102,13.18)))
	Kit.snow_shadows(bank, shadows)

	# Boot prints in the packed snow. Draw every sole in one instanced pass.
	var rng := RandomNumberGenerator.new()
	rng.seed = 800 + pond.id
	var prints := []
	for side in [-1, 1]:
		for path in 3:
			var z := 13.5 + path * 1.27
			for step in 83:
				var x := step * 0.56 - 23
				var foot := 1 if step % 2 else -1
				var p := Vector3(x, 0.104, side * (z + sin(x * 0.38 + path) * 0.38 + 0.135 * foot))
				var axis := Basis(Vector3.UP, 1.57 + rng.randf_range(-0.19, 0.19) + 0.12 * foot)
				prints.append(Transform3D(axis.scaled_local(Vector3(0.12, 1, 0.28)), p))
	var soles := Kit.copies(bank, "BootTracks", Kit.cyl(0.5, 0.5, 0.004, 8), prints, false)
	soles.material_override = _flat(Color("b9c6d5"))


## Spare sticks rest against the team benches. Shovels and their wear strips
## stay beyond the end of the playing surface, clear of the shooting lanes.
func _bank_gear(bank: Node3D, wood: Material, metal: Material) -> void:
	for side: float in [-1.0, 1.0]:
		var paint := _flat(RED if side < 0 else NAVY)
		var tape := _flat(CREAM)
		for i in 2:
			var rack := Kit.group(bank, "SpareStick", Vector3(12*side + 0.48 + i*0.26,0.14,13.46))
			rack.rotation.x = 0.42
			rack.rotation.z = -0.28 + 0.075*i
			_add(rack, Kit.box(Vector3(0.032,1.41,0.025)), Vector3(0,0.705,0), wood if i == 0 else metal)
			_add(rack, Kit.box(Vector3(0.038,0.16,0.03)), Vector3(0,1.38,0), tape)
			_add(rack, Kit.box(Vector3(0.034,0.21,0.027)), Vector3(0,0.43,0), paint)
			_add(rack, Kit.box(Vector3(0.29,0.065,0.016)), Vector3(-0.13,0.058,0), metal).rotation.z = -0.28
		for z in [-13.03, 12.94]:
			var shovel := Kit.group(bank,"SnowPusher",Vector3(6.1*side,0.12,z),0.46*side)
			shovel.rotation.x = -signf(z)*0.23
			shovel.rotation.z = 0.17*side
			_add(shovel, Kit.box(Vector3(0.69,0.305,0.038)), Vector3(0,0.15,0), paint)
			_add(shovel, Kit.box(Vector3(0.705,0.034,0.053)), Vector3(0,0.026,0), metal)
			for dx in [-0.28,-0.14,0.0,0.14,0.28]:
				_add(shovel, Kit.box(Vector3(0.017,0.225,0.056)),Vector3(dx,0.17,0),paint)
			_add(shovel, Kit.cyl(0.018,0.02,1.04),Vector3(0,0.81,0),wood)
			for direction in [-1,1]:
				_add(shovel, Kit.cyl(0.014,0.016,0.142),Vector3(direction*0.04,1.362,0),metal).rotation.z = -direction*0.54
			_add(shovel, Kit.cyl(0.02,0.02,0.18), Vector3(0,1.42,0),paint).rotation.z = PI/2


## Snow-coated willows and mottled birches break the regular spruce tiers.
func _winter_shore() -> void:
	if pond.id in [Pond.Id.GULL, Pond.Id.DULUTH]:
		return
	var blocked := func(p: Vector3) -> bool:
		return absf(p.x) < 4 or (pond.id == Pond.Id.ISLES and absf(p.x) < 18)
	_scatter("ShoreBirch", Landmarks.birch_mesh(62), 31, Rect2(-56, -35, 112, 10), blocked, Vector2(0.63, 1.26))
	var rng := RandomNumberGenerator.new()
	rng.seed = 144
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in 21:
		var root := Vector3(rng.randf_range(-0.4, 0.4), 0, rng.randf_range(-0.4, 0.4))
		var tip := root + Vector3(rng.randf_range(-0.8, 0.8), rng.randf_range(0.6, 1.9), rng.randf_range(-0.7, 0.7))
		var fork := root.lerp(tip, 0.54)
		st.set_color(Color("6b4134"))
		Kit.limb(st, root, tip, 0.023, 0.005, 4)
		for side in [-1, 1]:
			var end := tip + Vector3(side * rng.randf_range(0.25, 0.55), -0.15, 0.12)
			Kit.limb(st, fork, end, 0.013, 0.003, 3)
			st.set_color(Color("dae4ed"))
			Kit.limb(st, fork + Vector3.UP * 0.013, end, 0.018, 0.003, 3)
			st.set_color(Color("80503a"))
	st.index()
	st.generate_normals()
	st.set_material(Kit.painted())
	_scatter("Willows", st.commit(), 39, Rect2(-50, -29, 100, 6), blocked, Vector2(0.55, 1.25), false)


func _spruce_mesh() -> ArrayMesh:
	if _spruce_cached == null:
		_spruce_cached = _spruce()
	return _spruce_cached


func _spruce() -> ArrayMesh:
	# Snow collects on top of the branches, with dark, drooping tips
	# breaking up the silhouette against the backlit shore.
	var rng := RandomNumberGenerator.new()
	rng.seed = 746
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_color(Color("3b2c23"))
	Kit.limb(st, Vector3.ZERO, Vector3.UP * 8.6, 0.16, 0.025, 6)
	for tier in 13:
		var f := tier / 13.0
		var base := Vector3.UP * (0.72 + 8.03 * f)
		for j in 7:
			var angle := tier * 2.4 + j * TAU/7.0 + rng.randf_range(-0.22, 0.22)
			var out := Vector3(cos(angle), 0, sin(angle))
			var side := out.cross(Vector3.UP)
			var span := (2.68 - f * 2.4)*rng.randf_range(0.68, 1.12)
			var shade := Color("102e2e").lerp(Color("476260"), rng.randf())
			var snow := Color("98adbe").lerp(Color("f7fbff"), rng.randf())
			var tip := base + out * span - Vector3.UP * span * rng.randf_range(0.09, 0.38)
			tip.y += rng.randf_range(-0.19, 0.14)
			for k in 5:
				var t := k/5.0
				var root := base.lerp(tip, t) - Vector3.UP * sin(PI * t) * 0.24
				var reach := span*(0.44 - 0.28 * t)
				for sign_value: float in [-1.0, 1.0]:
					var end := root + reach*(out + side * sign_value * rng.randf_range(0.49, 0.90))
					end.y -= rng.randf_range(0.1, 0.36)
					st.set_color(shade)
					st.add_vertex(root)
					st.add_vertex(end)
					st.add_vertex(root + out * span * 0.36-Vector3.UP * 0.16)
					st.set_color(snow)
					st.add_vertex(root + Vector3.UP * 0.065)
					st.add_vertex(end.lerp(root, 0.21)+Vector3.UP * 0.045)
					st.add_vertex(root + out * span * 0.34-Vector3.UP * 0.08)
	st.index()
	st.generate_normals()
	st.set_material(Kit.painted())
	return st.commit()


## Jagged, asymmetric Northwoods spruce mesh for the distant forest silhouettes.
func _make_pine() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 317
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var deep_needles := Color("0d2b22")
	var mid_needles := Color("194132")
	var frost := Color("d6e5ef")
	var bark := Color("3e3028")
	var lean := Vector3(rng.randf_range(-0.18, 0.18), 0.0, rng.randf_range(-0.18, 0.18))
	st.set_color(bark)
	Kit.limb(st, Vector3.ZERO, Vector3.UP * 6.9 + lean, 0.16, 0.018, 6)
	for tier in 13:
		var f := float(tier) / 12.0
		var base := 0.55 + 5.75 * f
		var radius := (1.88 * pow(1.0 - f * 0.88, 0.92)) * rng.randf_range(0.84, 1.18)
		var center := lean * f
		var top := center + Vector3.UP * minf(base + lerpf(1.45, 0.92, f), 7.45)
		var count := maxi(4, int(round(lerpf(11.0, 4.0, f))))
		for i in count:
			# Skip occasional boughs on mid/upper tiers so wind gaps break up the cone.
			if tier > 3 and tier < 11 and rng.randf() < 0.14:
				continue
			var angle := TAU * i / count + tier * 2.399 + rng.randf_range(-0.24, 0.24)
			var out := Vector3(cos(angle), 0, sin(angle))
			var across := out.cross(Vector3.UP)
			var reach := radius * rng.randf_range(0.68, 1.24)
			var droop := reach * rng.randf_range(0.14, 0.34)
			var tip := center + out * reach + Vector3.UP * (base - droop + rng.randf_range(-0.16, 0.14))
			var bough_col := deep_needles.lerp(mid_needles, rng.randf())
			var snow := bough_col.lerp(frost, clampf(rng.randf_range(0.18, 0.84) + f * 0.12, 0.0, 0.92))
			var ridge := tip.lerp(top, 0.34) + Vector3.UP * 0.16
			var previous := top
			for j in range(-4, 5):
				var t := j * 0.25
				var edge := tip.lerp(top, absf(t) * 0.34 + rng.randf_range(-0.07, 0.11))
				edge += across * t * reach * 4.4 / count
				if j % 2 != 0:
					edge = edge.lerp(ridge, 0.42)
				st.set_color(snow)
				st.add_vertex(ridge)
				st.set_color(bough_col)
				st.add_vertex(previous)
				st.add_vertex(edge)
				previous = edge
			st.add_vertex(previous)
			st.add_vertex(top)
			st.set_color(snow)
			st.add_vertex(ridge)
	# Slender ragged leader spire at the very top of the tree.
	var apex := lean + Vector3.UP * 7.65
	for i in 5:
		var a := TAU * i / 5.0
		var b := a + TAU / 5.0
		var r := 0.20 + 0.06 * sin(i * 3.1)
		st.set_color(frost)
		st.add_vertex(apex)
		st.set_color(deep_needles)
		st.add_vertex(lean + Vector3(cos(a) * r, 6.45, sin(a) * r))
		st.add_vertex(lean + Vector3(cos(b) * r, 6.45, sin(b) * r))
	st.set_color(bark)
	st.index()
	st.generate_normals()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 1.0
	st.set_material(mat)
	return st.commit()


## Tall wind-sculpted Minnesota Eastern White Pine: bare weathered lower trunk
## rising above the spruces with horizontal snow-laden asymmetric cloud tiers.
func _make_white_pine() -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 919
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bark := Color("433025")
	var dark_pine := Color("0f2d23")
	var mid_pine := Color("1c4534")
	var snow := Color("dce8f2")
	var mid_bend := Vector3(rng.randf_range(-0.35, 0.35), 4.8, rng.randf_range(-0.25, 0.25))
	var crown_top := mid_bend + Vector3(rng.randf_range(-0.3, 0.45), 4.9, rng.randf_range(-0.2, 0.2))
	st.set_color(bark)
	Kit.limb(st, Vector3.ZERO, mid_bend, 0.22, 0.14, 6)
	Kit.limb(st, mid_bend, crown_top, 0.14, 0.04, 6)
	# Sweeping horizontal upper limbs with layered snow pads.
	for tier in 7:
		var f := float(tier) / 6.0
		var origin := mid_bend.lerp(crown_top, 0.05 + 0.92 * f)
		var boughs := 5 if tier < 5 else 4
		for j in boughs:
			var ang := tier * 2.15 + j * TAU / boughs + rng.randf_range(-0.32, 0.32)
			var out := Vector3(cos(ang), 0.0, sin(ang))
			var side := out.cross(Vector3.UP)
			var span := lerpf(2.8, 1.05, f) * rng.randf_range(0.72, 1.25)
			var tip := origin + out * span + Vector3.UP * rng.randf_range(-0.18, 0.35)
			st.set_color(bark)
			Kit.limb(st, origin, tip.lerp(origin, 0.25), 0.065, 0.025, 4)
			# Broad flat needle-and-snow pad fanning along the horizontal limb.
			for p_idx in 4:
				var pt := 0.32 + 0.22 * p_idx
				var pad_c := origin.lerp(tip, pt)
				var pw := span * (0.34 - 0.04 * p_idx)
				var col := dark_pine.lerp(mid_pine, rng.randf())
				var pad_snow := col.lerp(snow, rng.randf_range(0.45, 0.88))
				for k in 6:
					var a0 := TAU * k / 6.0
					var a1 := TAU * (k + 1) / 6.0
					var r0 := pw * rng.randf_range(0.75, 1.15)
					var r1 := pw * rng.randf_range(0.75, 1.15)
					var v0 := pad_c + (out * cos(a0) + side * sin(a0)) * r0 - Vector3.UP * 0.22
					var v1 := pad_c + (out * cos(a1) + side * sin(a1)) * r1 - Vector3.UP * 0.22
					st.set_color(pad_snow)
					st.add_vertex(pad_c + Vector3.UP * 0.26)
					st.set_color(col)
					st.add_vertex(v0)
					st.add_vertex(v1)
	st.index()
	st.generate_normals()
	st.set_material(Kit.painted())
	return st.commit()


func _white_pine_mesh() -> ArrayMesh:
	if _white_pine == null:
		_white_pine = _make_white_pine()
	return _white_pine


## Gentle rolling snow-covered shoreline ridge behind the distant trees to break
## the flat lake horizon.
func _shore_ridge(z_back: float, span: float, height: float, seed_value: int) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = seed_value
	noise.frequency = 0.014
	noise.fractal_octaves = 3
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var cols := 56
	var rows := 5
	var depth := 56.0
	for r in rows:
		var v := float(r) / (rows - 1)
		var env_z := sin(v * PI)
		for c in cols:
			var u := float(c) / (cols - 1)
			var x := lerpf(-span * 0.5, span * 0.5, u)
			var z := z_back - v * depth
			var env_x := smoothstep(0.0, 0.14, u) * (1.0 - smoothstep(0.86, 1.0, u))
			var h := maxf(0.0, (0.52 + 0.58 * noise.get_noise_2d(x, z)) * height * env_z * env_x)
			var cool := clampf(1.0 - h / maxf(height, 1.0), 0.0, 1.0)
			st.set_color(Color.WHITE.lerp(Color(0.84, 0.90, 0.98), cool * 0.35))
			st.add_vertex(Vector3(x, 0.08 + h, z))
	for r in rows - 1:
		for c in cols - 1:
			var a := r * cols + c
			var b := a + 1
			var d := (r + 1) * cols + c
			var e := d + 1
			st.add_index(a)
			st.add_index(b)
			st.add_index(d)
			st.add_index(b)
			st.add_index(e)
			st.add_index(d)
	st.generate_normals()
	var node := Kit.add(self, st.commit(), Vector3.ZERO, Rink.make_snow_material())
	node.name = "ShoreRidge"
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## Hay bales along the far bank, where players and bundled-up fans sit between shifts.
func _build_benches() -> void:
	var hay := ShaderMaterial.new()
	hay.shader = preload("res://shaders/straw.gdshader")
	var bale_mesh := _box_mesh(Vector3(1.1, 0.5, 0.55))
	bale_mesh.material = hay
	var rope_mesh := _box_mesh(Vector3(0.018, 0.51, 0.56))
	rope_mesh.material = _flat(Color("503517"))
	var bale_poses: Array[Transform3D] = []
	var rope_poses: Array[Transform3D] = []
	var shadows := []
	for cluster: float in [-9.0, 9.0]:
		for i in 5:
			var xf := Transform3D(Basis(Vector3.UP, _rng.randf_range(-0.12, 0.12)),
				Vector3(cluster + (i - 2) * 1.2, 0.35, -13.6 + _rng.randf_range(-0.1, 0.1)))
			bale_poses.append(xf)
			var shadow := xf.scaled_local(Vector3(2.3, 1, 1.19))
			shadow.origin.y = 0.102
			shadows.append(shadow)
			for x: float in [-0.32, 0.32]:
				rope_poses.append(xf * Transform3D(Basis.IDENTITY, Vector3(x, 0, 0)))
	# Instanced rather than world-baked so straw.gdshader keeps each bale's local coordinates.
	Kit.copies(self, "HayBales", bale_mesh, bale_poses, true)
	Kit.copies(self, "HayRopes", rope_mesh, rope_poses, false)
	Kit.snow_shadows(self, shadows)
	# Bundled-up spectators / resting players seated casually on the hay bales.
	var bench_fans := Kit.group(self, "BenchSitters")
	var sitter_spots := [
		[Vector3(-10.1, 0.58, -13.55), 0.12, RED, NAVY],
		[Vector3(-7.7, 0.58, -13.55), -0.15, Color("173f3f"), CREAM],
		[Vector3(8.0, 0.58, -13.55), 0.10, Color("2a4d78"), Color("f4b822")],
		[Vector3(10.3, 0.58, -13.55), -0.14, Color("7c2d23"), CREAM],
	]
	var face_src := preload("res://art/models/spectator.glb").instantiate()
	var face_mesh := (face_src.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D).mesh
	face_src.free()
	var jeans := _flat(Color("1e304a"))
	var boots := _flat(Color("221c1e"))
	for idx in sitter_spots.size():
		var item: Array = sitter_spots[idx]
		var s := Kit.group(bench_fans, "Sitter_%d" % idx, item[0], item[1])
		var coat_mat := _flat(item[2])
		var hat_mat := _flat(item[3])
		var skin_mat := _flat(Color("b67452").lerp(Color("f2bc96"), 0.22 + 0.24 * idx))
		skin_mat.roughness = 0.58
		skin_mat.vertex_color_use_as_albedo = true
		# Seated torso, thighs jutting forward onto the bale edge, calves down to boots.
		_add(s, Kit.cyl(0.21, 0.24, 0.58, 10), Vector3(0.0, 0.32, -0.02), coat_mat)
		_add(s, Kit.cyl(0.15, 0.17, 0.10, 10), Vector3(0.0, 0.63, 0.01), hat_mat)
		_add(s, face_mesh, Vector3(0.0, 0.66, 0.04), skin_mat)
		_add(s, Kit.ball(0.132, 0.19, 10), Vector3(0.0, 0.825, -0.005), hat_mat)
		_add(s, Kit.ball(0.045, 0.09, 8), Vector3(0.0, 0.945, -0.025), _flat(CREAM))
		for side: float in [-1.0, 1.0]:
			_add(s, Kit.cyl(0.085, 0.095, 0.38, 8), Vector3(side * 0.12, 0.06, 0.20), jeans).rotation.x = PI * 0.48
			_add(s, Kit.cyl(0.075, 0.085, 0.44, 8), Vector3(side * 0.12, -0.18, 0.36), jeans)
			_add(s, Kit.box(Vector3(0.11, 0.11, 0.24)), Vector3(side * 0.12, -0.40, 0.42), boots)
			_add(s, Kit.cyl(0.075, 0.08, 0.36, 8), Vector3(side * 0.24, 0.34, 0.10), coat_mat).rotation = Vector3(-0.62, 0.0, side * 0.18)
			_add(s, Kit.ball(0.065, 0.12, 8), Vector3(side * 0.14, 0.18, 0.26), boots)
		if idx % 2 == 0:
			# Spare hockey stick resting across their lap/knees!
			var st := _add(s, Kit.box(Vector3(0.03, 1.32, 0.024)), Vector3(0.28, 0.26, 0.38), _flat(Color("8c5e35")))
			st.rotation = Vector3(-0.18, 0.0, -0.16)
		Kit.bake_group(s, true, 0.45)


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
	# Warm festoon pools light the spectators, banners and hay bales beneath the bulbs
	# on dark/overcast ponds; on sunny afternoon ponds the sun and emissive bulbs carry it.
	if pond.stars > 0.0 or pond.id in [Pond.Id.BEMIDJI, Pond.Id.DULUTH]:
		var festoon_energy := 2.1 if (pond.stars > 0.0 or pond.id == Pond.Id.BEMIDJI) else 1.25
		for x: float in [-14.0, 0.0, 14.0]:
			Kit.lamp(self, Vector3(x, 3.15, -13.3), Color("ffc070"), festoon_energy, 7.6).light_specular = 0.10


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
## outside the camera's view are culled together; distant patches skip shadow
## passes where their shadows cannot reach the rink or visible bank.
##
## A patch is drawn whole or not at all. The broadcast camera sees a strip of
## bank some 30 m deep, so a patch much bigger than that drags in trees a long
## way behind the ones in frame.
func _scatter(node_name: String, mesh: Mesh, count: int, area: Rect2, blocked: Callable, sizes := Vector2(0.8, 1.7), shadows := true) -> void:
	var near_patches: Dictionary[Vector2i, Array] = {}
	var far_patches: Dictionary[Vector2i, Array] = {}
	var placed := 0
	var attempts := 0
	while placed < count and attempts < count * 20:
		attempts += 1
		var p := Vector3(_rng.randf_range(area.position.x, area.end.x), 0.1, _rng.randf_range(area.position.y, area.end.y))
		if blocked.call(p):
			continue
		var s := _rng.randf_range(sizes.x, sizes.y)
		var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(s, s * _rng.randf_range(0.9, 1.25), s))
		var cell := Vector2i((Vector2(p.x, p.z) / TREE_PATCH).floor())
		var casts := shadows and absf(p.x) < 56.0 and p.z > -48.0
		var target := near_patches if casts else far_patches
		if not target.has(cell):
			target[cell] = []
		target[cell].append(Transform3D(basis, p))
		placed += 1
	var grove := Kit.group(self, node_name)
	for spots: Array in near_patches.values():
		Kit.copies(grove, "Patch", mesh, spots, true)
	for spots: Array in far_patches.values():
		Kit.copies(grove, "FarPatch", mesh, spots, false)


## The bundled-up spectators along the far bank. Pass false to change where
## they stand before adding them to the scene yourself.
func _crowd(add := true) -> Node3D:
	var crowd := preload("res://src/rink/crowd.gd").new()
	crowd.name = "Crowd"
	_crowds.append(crowd)
	if add:
		add_child(crowd)
	return crowd


## A canvas tent with snow-dusted ridge, counter urns and cups, and warm under-canopy light.
func _tent(x: float, canvas_color: Color, words: String) -> void:
	var tent := Kit.group(self, "Tent")
	var canvas := _flat(canvas_color)
	var cream := _flat(CREAM)
	var steel := _flat(Color("c4ccd4"))
	steel.roughness = 0.28
	steel.metallic = 0.72
	var canopy := PrismMesh.new()
	canopy.size = Vector3(5.8, 1.6, 4.0)
	_add(tent, canopy, Vector3(x, 3.69, -19), canvas)
	# Snow dusting settled along the canopy ridge & eaves.
	var ridge_snow := PrismMesh.new()
	ridge_snow.size = Vector3(5.65, 0.34, 3.85)
	_add(tent, ridge_snow, Vector3(x, 4.35, -19), Rink.make_snow_material())
	_add(tent, _box_mesh(Vector3(5.8, 0.43, 4.0)), Vector3(x, 2.76, -19), canvas)
	_add(tent, _box_mesh(Vector3(5.86, 0.06, 4.06)), Vector3(x, 2.55, -19), cream)
	for side in [-1, 1]:
		for z in [-17.2, -20.8]:
			_add(tent, _box_mesh(Vector3(0.09, 2.6, 0.09)), Vector3(x + side * 2.6, 1.32, z), cream)
		# Diagonal corner braces under the canopy eaves.
		var brace := _add(tent, _box_mesh(Vector3(0.06, 0.65, 0.06)), Vector3(x + side * 2.38, 2.38, -17.2), cream)
		brace.rotation.z = side * 0.72
	# Counter skirt, snow-brushed serving shelf, stainless cocoa/soup urn and stacked cups.
	_add(tent, _box_mesh(Vector3(4.9, 1.1, 0.76)), Vector3(x, 0.65, -18), canvas)
	_add(tent, _box_mesh(Vector3(5.1, 0.07, 0.86)), Vector3(x, 1.24, -18), cream)
	_add(tent, Kit.cyl(0.18, 0.20, 0.56, 12), Vector3(x - 1.35, 1.56, -17.95), steel)
	_add(tent, Kit.cyl(0.20, 0.20, 0.06, 12), Vector3(x - 1.35, 1.86, -17.95), _flat(Color("1c2026")))
	for cup_i in 3:
		_add(tent, Kit.cyl(0.048, 0.036, 0.14, 8), Vector3(x - 0.80 + cup_i * 0.14, 1.35, -17.85), cream)
	# Warm under-canopy bulb glow illuminating the serving counter & tent sign.
	_add(tent, Kit.ball(0.07, -1.0, 8), Vector3(x, 2.52, -18.3), Kit.lit(Color("ffd082"), 4.2))
	Kit.bake_group(tent, true, 0.75)
	if pond.stars > 0.0 or pond.id == Pond.Id.BEMIDJI:
		Kit.lamp(self, Vector3(x, 2.32, -18.1), Color("ffbe68"), 1.65, 5.0).light_specular = 0.06
	_sign(words, Vector3(x, 2.76, -16.97), 0.005)


## An oil drum with charred firewood logs, glowing coals, flames, sparks and warm light.
func _fire_pit(pit: Vector3) -> void:
	var drum := CylinderMesh.new()
	drum.height = 0.52
	drum.top_radius = 0.57
	drum.bottom_radius = 0.36
	drum.radial_segments = 24
	var iron := _flat(Color("1f2633"))
	iron.roughness = 0.72
	iron.metallic = 0.38
	_add(self, drum, pit, iron)
	# Rolled steel rim lip around the top of the drum.
	var rim := CylinderMesh.new()
	rim.height = 0.055
	rim.top_radius = 0.60
	rim.bottom_radius = 0.58
	rim.radial_segments = 24
	_add(self, rim, pit + Vector3.UP * 0.25, iron)
	# Glowing coal bed & crossed charred firewood logs inside the burn barrel.
	var coal_mat := Kit.lit(Color("ff5a14"), 3.6)
	_add(self, Kit.cyl(0.50, 0.46, 0.08, 12), pit + Vector3.UP * 0.20, coal_mat)
	var char_wood := _flat(Color("261c17"))
	for i in 4:
		var ang := i * 0.84 + 0.3
		var log := _add(self, Kit.cyl(0.065, 0.075, 0.78, 7), pit + Vector3(cos(ang) * 0.12, 0.32, sin(ang) * 0.12), char_wood)
		log.rotation = Vector3(0.45, ang, 0.38)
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
	# Rising crackling embers drifting into the cold night/winter air.
	var sparks := CPUParticles3D.new()
	var spark_mesh := SphereMesh.new()
	spark_mesh.radius = 0.022
	spark_mesh.height = 0.044
	spark_mesh.radial_segments = 5
	spark_mesh.rings = 3
	spark_mesh.material = Kit.lit(Color("ffb545"), 7.5)
	sparks.mesh = spark_mesh
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sparks.position = pit + Vector3.UP * 0.35
	sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	sparks.emission_sphere_radius = 0.24
	sparks.amount = 14
	sparks.lifetime = 1.4
	sparks.preprocess = 1.4
	sparks.direction = Vector3(0.15, 1.0, 0.0)
	sparks.spread = 28.0
	sparks.gravity = Vector3(pond.snow_wind.x * 0.55, 0.45, pond.snow_wind.z * 0.4)
	sparks.initial_velocity_min = 0.85
	sparks.initial_velocity_max = 1.75
	sparks.scale_amount_min = 0.5
	sparks.scale_amount_max = 1.1
	add_child(sparks)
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


## Three timber-framed tournament boards on the far bank. The middle one names the pond.
func _banners(words: Array, board := NAVY) -> void:
	var boards := Kit.group(self, "Banners")
	var xs := [-17.0, 0.0, 17.0]
	var timber := _flat(Color("453124"))
	var rail := _flat(Color("c9ced6"))
	rail.roughness = 0.55
	for i in 3:
		var bx: float = xs[i]
		_add(boards, _box_mesh(Vector3(5.2, 0.87, 0.14)), Vector3(bx, 0.85, -12.64), _flat(board))
		# Top & bottom steel/canvas frame trim plus wooden backing posts.
		_add(boards, _box_mesh(Vector3(5.26, 0.055, 0.18)), Vector3(bx, 1.30, -12.64), rail)
		_add(boards, _box_mesh(Vector3(5.26, 0.055, 0.18)), Vector3(bx, 0.40, -12.64), timber)
		for side: float in [-1.0, 1.0]:
			_add(boards, _box_mesh(Vector3(0.09, 1.24, 0.09)), Vector3(bx + side * 2.48, 0.72, -12.74), timber)
		var text: String = words[i]
		# Long names are set a little smaller so they stay on the board.
		_sign(text, Vector3(bx, 0.86, -12.55), 0.007 * minf(1.0, 13.5 / text.length()))
	Kit.bake_group(boards, true, 0.8)


func _box_mesh(size: Vector3) -> BoxMesh:
	return Kit.box(size)


func _flat(color: Color) -> StandardMaterial3D:
	return Kit.flat(color)


func _add(parent: Node3D, mesh: Mesh, at: Vector3, material: Material) -> MeshInstance3D:
	return Kit.add(parent, mesh, at, material)


func _sign(words: String, at: Vector3, pixel: float) -> void:
	Kit.words(self, words, at, pixel)
