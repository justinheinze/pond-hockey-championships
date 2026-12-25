extends "res://src/dev/regression.gd"
## The six ponds: their scenery, the menu row, the travelling cup, the opening
## shot and the saved choice.
## godot --headless --fixed-fps 60 --path . --script src/dev/pond_regression.gd --quit-after 9000

const SAVE := "user://pond_test.cfg"


func frames(n: int = 3) -> void:
	for i in n:
		await process_frame


## Game time, at the fixed sixty frames a second the suites run at.
func seconds(time: float) -> void:
	for i in roundi(time * 60.0):
		await process_frame


func named(parent: Node, wanted: String) -> Node:
	return parent.find_child(wanted, true, false)


## The row the title menu has highlighted, without its "POND|" value.
func row() -> String:
	return String(game.menu.rows[game.menu.index]).get_slice("|", 0)


func run() -> void:
	while current_scene == null:
		await process_frame
	game = current_scene
	seed(612)
	await frames(12)
	var scenery: Scenery = game.scenery
	var rink: Rink = game.rink
	var locker: Locker = game.locker

	# ------------------------------------------------------------- the ponds --
	var chips := named(rink, "ShovelChips")
	var chip_patches := chips.find_children("*", "MultiMeshInstance3D", true, false) if chips != null else []
	var chip_count := 0
	var chip_meshes := {}
	for patch: MultiMeshInstance3D in chip_patches:
		chip_count += patch.multimesh.instance_count
		chip_meshes[patch.multimesh.mesh] = true
	check(chip_patches.size() > 4 and chip_count > 500 and chip_meshes.size() == 1,
		"snow chips are one instanced mesh, drawn in patches around the banks")
	var names := {}
	var complete := true
	for which in Pond.COUNT:
		var pond := Pond.named(which)
		names[pond.name] = true
		complete = complete and pond.id == which and pond.name != "" and pond.town != "" and pond.blurb != "" \
			and Pond.title(which) == pond.name
	check(complete and names.size() == Pond.COUNT and Pond.COUNT == 6, "six ponds, each with a name, a town and a line")
	check(Pond.named(Pond.Id.NOKOMIS).name == "LAKE NOKOMIS" and Pond.named(Pond.COUNT).id == Pond.Id.NOKOMIS \
		and Pond.named(-1).id == Pond.Id.GUNFLINT, "nokomis is the first pond and the list wraps")
	check(scenery.pond.id == Pond.Id.NOKOMIS and game.menu.place == "LAKE NOKOMIS" and locker.path == "",
		"tests open on lake nokomis whatever is saved")

	# Every pond puts up its own scenery around the same sheet of ice.
	var goal_xs := [rink.goals[0].global_position.x, rink.goals[1].global_position.x]
	var ice_material: ShaderMaterial = rink._ice
	var built := true
	var lit := true
	var same_rink := true
	var tinted := true
	var heard := true
	var sizes := []
	for which in Pond.COUNT:
		game._show_pond(which)
		await frames(2)
		var pond := scenery.pond
		var sun := named(scenery, "Sun") as DirectionalLight3D
		var world := scenery.find_children("*", "WorldEnvironment", true, false).front() as WorldEnvironment
		sizes.append(scenery.find_children("*", "", true, false).size())
		built = built and pond.id == which and sizes[-1] > 40 and game.menu.place == pond.name
		lit = lit and sun != null and is_equal_approx(sun.light_energy, pond.sun_energy) \
			and world != null and world.environment != null
		same_rink = same_rink and rink.goals.size() == 2 and rink.goals[0].global_position.x == goal_xs[0] \
			and rink.goals[1].global_position.x == goal_xs[1] and rink._ice == ice_material
		tinted = tinted and ice_material.get_shader_parameter("deep_color") == pond.ice_deep \
			and ice_material.get_shader_parameter("milky_color") == pond.ice_milky
		heard = heard and game.sound.distant == pond.distant and game.sound.wind_gain == pond.wind \
			and game.sound.crowd_gain == pond.crowd
		await snap("pond_%d" % which)
	check(built, "every pond builds its scenery and names itself on the menus")
	check(lit, "every pond has a sun or moon and its own sky")
	var sky_world := scenery.find_children("*", "WorldEnvironment", true, false).front() as WorldEnvironment
	var sky_env := sky_world.environment
	scenery.set_quality(Scenery.Tier.PERFORMANCE)
	var perf_vfog := sky_env.volumetric_fog_enabled
	var perf_ssil := sky_env.ssil_enabled
	scenery.set_quality(Scenery.Tier.BALANCED)
	var bal_vfog := sky_env.volumetric_fog_enabled
	var bal_ssil := sky_env.ssil_enabled
	scenery.set_quality(Scenery.Tier.CINEMATIC)
	var cine_vfog := sky_env.volumetric_fog_enabled
	var cine_ssil := sky_env.ssil_enabled
	var cine_drawn := scenery.drawn_quality()
	# Lite is the renderer the game started with, whatever preset is asked for.
	Scenery.renderer_for_test = Scenery.LITE_RENDERER
	scenery.set_quality(Scenery.Tier.CINEMATIC)
	var lite_plain := scenery.drawn_quality() == Scenery.Tier.LITE and not sky_env.volumetric_fog_enabled \
		and not sky_env.ssil_enabled and not sky_env.ssao_enabled and not sky_env.ssr_enabled and not sky_env.glow_enabled
	Scenery.renderer_for_test = "forward_plus"
	scenery.set_quality(Scenery.Tier.LITE)
	var lite_waits := scenery.drawn_quality() == Scenery.Tier.PERFORMANCE and not sky_env.volumetric_fog_enabled \
		and not sky_env.ssr_enabled
	scenery.set_quality(Scenery.Tier.BALANCED)
	var back := scenery.drawn_quality() == Scenery.Tier.BALANCED and sky_env.ssr_enabled and sky_env.volumetric_fog_enabled
	Scenery.renderer_for_test = ""
	scenery.set_quality(Scenery.Tier.BALANCED)
	check(cine_drawn == Scenery.Tier.CINEMATIC and lite_plain, "the lighter renderer draws the Lite picture and asks for no effect it lacks")
	check(lite_waits and back, "Lite chosen on the full renderer draws Performance until the game is reopened")
	check(sky_env.sky.sky_material is ShaderMaterial and sky_env.tonemap_mode == Environment.TONE_MAPPER_AGX
		and not perf_vfog and not perf_ssil and bal_vfog and not bal_ssil and cine_vfog and cine_ssil,
		"atmospheric winter sky shader, AgX tonemapping and volumetric/SSIL presets scale cleanly")
	check(same_rink, "the rink and its goals never change")
	check(tinted, "the ice takes each pond's colour")
	check(heard, "each pond sets its wind, crowd and distant sounds")

	# What makes each one itself.
	game._show_pond(Pond.Id.ISLES)
	var floods := scenery.find_children("*", "SpotLight3D", true, false)
	var glare_free := true
	for flood: SpotLight3D in floods:
		glare_free = glare_free and (flood.shadow_enabled or flood.light_specular == 0.0)
	check(floods.size() == 4 and glare_free and named(scenery, "Skyline") != null,
		"lake of the isles is floodlit under the skyline")
	game._show_pond(Pond.Id.GULL)
	check(named(scenery, "Flurries") == null and scenery.pond.snowfall == 0 and named(scenery, "FishHouse") != null,
		"gull lake is a clear day among the fish houses")
	game._show_pond(Pond.Id.BEMIDJI)
	var storm := named(scenery, "Flurries") as CPUParticles3D
	check(storm != null and storm.amount == scenery.pond.snowfall and storm.amount > 1000
		and named(scenery, "PaulBunyan") != null and named(scenery, "BabeTheBlueOx") != null, "bemidji has heavy snow, paul and babe")
	game._show_pond(Pond.Id.DULUTH)
	check(named(scenery, "AerialLiftBridge") != null and named(scenery, "Lighthouse") != null and named(scenery, "Laker") != null,
		"duluth has the lift bridge, the lighthouse and a laker")
	game._show_pond(Pond.Id.GUNFLINT)
	check(named(scenery, "Aurora") != null and scenery.pond.stars > 0.5 and named(scenery, "Canoe") != null,
		"gunflint has the northern lights over a cabin")
	var before := scenery.get_child(0)
	game._show_pond(Pond.Id.GUNFLINT)
	check(scenery.get_child(0) == before, "showing the pond that is up rebuilds nothing")
	game._show_pond(Pond.Id.NOKOMIS)
	await frames(3)
	check(named(scenery, "WarmingHouse") != null and sizes[0] == scenery.find_children("*", "", true, false).size(),
		"going back to nokomis rebuilds it the same")
	check(named(scenery, "TallPines") != null and named(scenery, "ShoreRidge") != null and named(scenery, "Icicles") != null,
		"forested ponds include multi-species pine silhouettes, snow ridges and cabin eaves detail")

	# --------------------------------------------------------- the pond row --
	check(game.menu.page == Clubhouse.Page.TITLE and game.menu.rows.size() == 5 and game.menu.rows[3] == "SETTINGS",
		"the title menu has five grouped entries with settings")
	await tap(KEY_UP)
	check(row() == "QUIT", "quit stays the last row")
	await tap(KEY_UP)
	check(row() == "SETTINGS", "settings sits above quit")
	await tap(KEY_ENTER)
	check(game.menu.page == Clubhouse.Page.SETTINGS and row() == "POND" and "Minneapolis" in game.menu.scout and scenery.pond.blurb in game.menu.scout,
		"the pond row in settings says where and what it is like")
	await snap("pond_row")
	await tap(KEY_RIGHT)
	check(game._pond == Pond.Id.ISLES and scenery.pond.id == Pond.Id.ISLES and game.menu.rows[0] == "POND|LAKE OF THE ISLES"
		and game.menu.place == "LAKE OF THE ISLES" and row() == "POND" and game.mode == game.Mode.ATTRACT,
		"right changes the pond behind the menu")
	await tap(KEY_LEFT)
	await tap(KEY_LEFT)
	check(game._pond == Pond.Id.GUNFLINT and scenery.pond.id == Pond.Id.GUNFLINT and "Gunflint Trail" in game.menu.scout,
		"left wraps to the last pond")
	await tap(KEY_ENTER)
	check(game._pond == Pond.Id.NOKOMIS and game.menu.page == Clubhouse.Page.SETTINGS and row() == "POND",
		"enter steps to the next pond and stays on the menu")
	await tap(KEY_DOWN)
	check(row() == "ON-ICE SFX" and scenery.pond.blurb not in game.menu.scout, "the pond's line changes when the row is left")
	await tap(KEY_UP)

	# The choice is kept with the looks.
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	locker.path = SAVE
	await tap(KEY_RIGHT)
	await tap(KEY_RIGHT)
	var kept := Locker.new()
	kept.path = SAVE
	check(game._pond == Pond.Id.GULL and kept.load_file() and kept.pond == Pond.Id.GULL, "the pond is saved when it changes")
	var file := ConfigFile.new()
	file.load(SAVE)
	file.set_value("game", "pond", 99)
	file.save(SAVE)
	check(kept.load_file() and kept.pond == 99 % Pond.COUNT, "a bad saved pond is brought into range")
	file.erase_section("game")
	file.save(SAVE)
	check(kept.load_file() and kept.pond == Pond.Id.NOKOMIS, "an older save without a pond means nokomis")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	locker.path = ""

	# ------------------------------------------- games on the chosen pond --
	await tap(KEY_ESCAPE)
	await tap(KEY_UP)
	await tap(KEY_UP)
	check(row() == "PRACTICE", "practice hub is reached from title")
	await tap(KEY_ENTER)
	check(row() == "FREE SKATE", "free skate is the first practice option")
	await tap(KEY_ENTER)
	check(game.mode == game.Mode.FREE_SKATE and scenery.pond.id == Pond.Id.GULL and not game.camera.establishing(),
		"free skate is on the chosen pond with no opening shot")
	await tap(KEY_ESCAPE)
	for i in 4:
		await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	check(game.mode == game.Mode.ATTRACT and scenery.pond.id == Pond.Id.GULL and game.menu.page == Clubhouse.Page.TITLE,
		"the menu comes back to the chosen pond")

	# The opening shot holds the face-off, and a button skips it.
	game.opening_seconds = 3.4
	game._menu_index = 0
	game._play_index = 0
	game._title()
	await tap(KEY_ENTER)
	await tap(KEY_ENTER)
	check(game.menu.page == Clubhouse.Page.SETUP and game.menu.rows[2] == "POND|GULL LAKE", "game setup also shows and changes the pond")
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	check(game.mode == game.Mode.GAME and scenery.pond.id == Pond.Id.GULL and game.camera.establishing()
		and game.phase == game.Phase.DROP and game._phase_time > 3.4, "a game opens with a look around the pond")
	await snap("pond_opening")
	var wide: float = game.camera.fov
	await seconds(1.0)
	check(game.phase == game.Phase.DROP and game.camera.establishing() and game.hud._banner.text == "GULL LAKE"
		and "BRAINERD" in game.hud._banner_sub.text, "the puck waits while the pond is introduced")
	await tap(KEY_ENTER)
	check(game._phase_time <= 1.0 and game.camera._opening_left <= 0.5, "a button cuts the opening short")
	await seconds(1.2)
	check(game.phase == game.Phase.PLAY and not game.camera.establishing() and game.camera.fov < wide - 5.0,
		"the puck drops once the camera is home")
	await tap(KEY_ESCAPE)
	for i in 4:
		await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	check(game.menu.page == Clubhouse.Page.TITLE and not game.camera.establishing(), "back to the menu")

	# Left alone, the opening shot ends by itself and the puck drops.
	await tap(KEY_ENTER)
	await tap(KEY_ENTER)
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	var waited := 0
	while game.phase == game.Phase.DROP and waited < 600:
		await process_frame
		waited += 1
	check(waited > 3.4 * 60 and waited < 6.5 * 60 and not game.camera.establishing(), "the opening shot ends by itself")
	await tap(KEY_ESCAPE)
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	check(game.mode == game.Mode.GAME and not game.camera.establishing() and game.phase == game.Phase.DROP
		and game._phase_time < 3.0, "a restart goes straight to the face-off")
	await tap(KEY_ESCAPE)
	for i in 4:
		await tap(KEY_DOWN)
	await tap(KEY_ENTER)

	# ---------------------------------------------------- the travelling cup --
	var road := [Pond.Id.ISLES, Pond.Id.GULL, Pond.Id.BEMIDJI, Pond.Id.DULUTH, Pond.Id.GUNFLINT]
	var tours := {}
	var sound_draws := true
	for club in Team.CLUBS.size():
		for draw in 40:
			seed(1000 + draw)
			var cup := Cup.new(club)
			seed(1000 + draw)
			var again := Cup.new(club)
			sound_draws = sound_draws and cup.ponds.size() == 3 and cup.ponds[2] == Pond.Id.NOKOMIS \
				and cup.ponds[0] in road and cup.ponds[1] in road and cup.ponds[0] != cup.ponds[1] \
				and cup.ponds == again.ponds and cup.pond() == cup.ponds[0]
			tours[cup.ponds[0]] = true
			tours[cup.ponds[1]] = true
	check(sound_draws, "the cup plays two different road ponds and the final at nokomis")
	check(tours.size() == road.size(), "every road pond turns up in some draw")

	seed(612)
	await tap(KEY_ENTER)
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	check(game.menu.page == Clubhouse.Page.DRAW and scenery.pond.id == Pond.Id.GULL, "the draw is read at the chosen pond")
	await snap("pond_draw")
	var tour: Array = game._cup.ponds.duplicate()
	var travelled := true
	var introduced := true
	for r in 3:
		await tap(KEY_ENTER)
		travelled = travelled and game.mode == game.Mode.GAME and game._cup.stage == r and scenery.pond.id == tour[r] \
			and game.menu.place == Pond.title(tour[r])
		introduced = introduced and game.camera.establishing() and game.hud._banner.text == Pond.title(tour[r]) \
			and Cup.ROUNDS[r] in game.hud._banner_sub.text
		await snap("pond_cup_%d" % r)
		game.home.score = 2
		game.away.score = 1
		game.clock = 0.001
		game._drop_puck()
		await frames(4)
		await tap(KEY_ENTER)
	check(travelled, "each cup round is played on its pond")
	check(introduced, "each cup round opens by naming the pond and the round")
	check(tour[2] == Pond.Id.NOKOMIS and game._cup.champion == game._club, "the cup is won at lake nokomis")
	await tap(KEY_ENTER)
	check(game.mode == game.Mode.ATTRACT and game.menu.page == Clubhouse.Page.TITLE and scenery.pond.id == Pond.Id.GULL
		and game._pond == Pond.Id.GULL, "after the cup the menu is back at the chosen pond")

	# ------------------------------------ Pass 3 living pond & winter realism --
	game._show_pond(Pond.Id.NOKOMIS)
	await frames(4)
	check(scenery._crowds.size() == 3 and scenery._crowds[2].get_parent().name == &"NearBank"
		and scenery._crowds.all(func(row: Node) -> bool: return row.multimesh.use_custom_data),
		"both banks use per-instance GPU custom data for swaying and goal cheers")
	var faces_match := true
	for row in scenery._crowds:
		var faces := row.get_node_or_null("Faces") as MultiMeshInstance3D
		faces_match = faces_match and faces != null and faces.material_override == row._mat \
			and faces.multimesh.instance_count == row.clusters.size() * row.per_cluster
	check(faces_match, "each spectator has one head animated with the coat")
	scenery.cheer_goal(1.0, 1.0)
	await frames(8)
	check(scenery._crowds.all(func(row: Node) -> bool: return float(row._mat.get_shader_parameter(&"cheer")) > 0.35),
		"scoring a goal drives all crowd GPU cheer animations")
	check(scenery._fire_lights.size() >= 2, "bonfire pits register animated firelights")
	var f_light: OmniLight3D = scenery._fire_lights[0].light
	var e0 := f_light.light_energy
	await frames(10)
	var e1 := f_light.light_energy
	check(absf(e1 - e0) > 0.005, "bonfire lights flicker organically across frames")
	var goal_wood := rink.goals[0]._wood
	check(goal_wood.albedo_texture != null and goal_wood.normal_enabled,
		"wooden pond goals render procedural grain and normal detail")
	var sample_vis := Skater.all[0].get_node("Visual") as SkaterVisual
	sample_vis._breath_cd = 0.0
	await frames(4)
	var saw_breath := false
	for puff: Dictionary in sample_vis._breath_puffs:
		saw_breath = saw_breath or (puff.node as MeshInstance3D).visible
	check(saw_breath, "skaters emit cold-air winter breath vapor puffs")
	sample_vis.set_replay(true)
	var hidden_in_replay := true
	for puff: Dictionary in sample_vis._breath_puffs:
		hidden_in_replay = hidden_in_replay and not (puff.node as MeshInstance3D).visible
	sample_vis.set_replay(false)
	check(hidden_in_replay, "breath vapor puffs hide cleanly during instant replays")
	var bench_sitters := scenery.get_node_or_null("BenchSitters")
	var has_crowd_breath := scenery._crowds.all(func(row: Node) -> bool: return row.get_node_or_null("CrowdBreath") != null)
	var has_weather := true
	for pid in Pond.COUNT:
		has_weather = has_weather and not Pond.named(pid).weather_line.is_empty()
	check(bench_sitters != null and bench_sitters.get_child_count() >= 4 and has_crowd_breath and has_weather,
		"seated hay-bale fans, cold-air crowd breath mist and outdoor weather telemetry exist for all ponds")

	print("POND REGRESSION failures=", failed)
	quit(1 if failed else 0)
