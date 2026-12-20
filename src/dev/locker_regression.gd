extends "res://src/dev/local_regression.gd"
## The skater model, looks and the locker room.
## godot --headless --fixed-fps 60 --path . --script src/dev/locker_regression.gd --quit-after 6000

const SAVE := "user://locker_test.cfg"
const BASE_PARTS := ["torso", "head", "thigh_L", "thigh_R", "shin_L", "shin_R", "skate_L", "skate_R",
	"upper_arm_L", "upper_arm_R", "forearm_L", "forearm_R", "glove_L", "glove_R", "stick"]


func visual(skater: Skater) -> SkaterVisual:
	return skater.get_node("Visual") as SkaterVisual


func same(a: SkaterLook, b: SkaterLook) -> bool:
	return a.to_dict() == b.to_dict()


func grip_fits(skater: Skater, resting := false) -> bool:
	var v := visual(skater)
	var side := skater.stick_side
	var i := 0 if side > 0 else 1
	var top := v._gloves[i].transform
	var lower := v._gloves[1 - i].transform
	var shaft := v._shaft.transform
	var gap := SkaterVisual.GLOVE_V
	gap.x *= side
	# The top palm stays over the handle with a natural wrist angle, and the
	# top elbow hangs comfortably below the shoulder at rest.
	var exit_point := shaft * (Vector3.UP * SkaterVisual.TOP_EXIT)
	var bottom := shaft.inverse() * lower
	var forearm := v._forearms[i]
	var forearm_dir := (forearm.transform * (Vector3.DOWN * SkaterVisual.FOREARM) - forearm.position).normalized()
	var low_elbow := true
	if resting:
		var body := v._lean.transform * v._upper.transform
		var shoulder := body * Vector3(side * SkaterVisual.SHOULDER_HALF_WIDTH, SkaterVisual.SHOULDER_UP, 0)
		low_elbow = forearm.position.y < shoulder.y - 0.15
	return (top * gap).distance_to(exit_point) < 0.001 \
		and top.basis.x.y * side > 0.1 and forearm_dir.dot(top.basis.z) > 0.55 and low_elbow \
		and Vector2(bottom.origin.x, bottom.origin.z).length() < 0.001 \
		and bottom.basis.y.y > 0.999 and bottom.origin.y < SkaterVisual.TOP_EXIT \
		and v._stick_mesh.basis.x.x == side


func run() -> void:
	while current_scene == null:
		await process_frame
	game = current_scene
	seed(8)
	await frames(12)

	# ------------------------------------------------------------ the model --
	var model: Node = load("res://art/models/skater.glb").instantiate()
	var names := {}
	var materials := {}
	for node: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		names[String(node.name)] = true
		for surface in node.mesh.get_surface_count():
			materials[String(node.mesh.surface_get_material(surface).resource_name)] = true
	model.free()
	var missing := []
	for part: String in BASE_PARTS + SkaterLook.HEAD_GEAR + SkaterLook.BODY_GEAR:
		if not names.has(part):
			missing.append(part)
	check(missing.is_empty(), "model has every body part and piece of gear " + str(missing))
	missing.clear()
	for material: String in SkaterVisual.PAINTED:
		if not materials.has(material):
			missing.append(material)
	check(missing.is_empty(), "model has every material the game recolours " + str(missing))

	# ------------------------------------------------------------- the look --
	var tables := {"build": SkaterLook.BUILDS, "eyes": SkaterLook.IRIS, "hat_colour": SkaterLook.HAT_COLOURS, "hair_colour": SkaterLook.HAIR_COLOURS, "skin": SkaterLook.SKIN_TONES,
		"layer": SkaterLook.HOODS, "gloves": SkaterLook.GLOVES, "stick": SkaterLook.STICKS, "tape": SkaterLook.TAPES,
		"skates": SkaterLook.SKATES, "hat": SkaterLook.HAT_PARTS}
	var sized := true
	for field: String in SkaterLook.FIELDS:
		sized = sized and SkaterLook.TITLES.has(field) and (field == "number" or SkaterLook.CHOICES.has(field))
	for field: String in tables:
		sized = sized and tables[field].size() == SkaterLook.count(field)
	check(sized, "every setting has a title, choices and a colour for each choice")

	var look := SkaterLook.new()
	check(look.worn() == ["hat_toque", "hair_short"] and look.number == 7 and look.stick_side() == 1.0, "stock look: toque, short hair, number 7, shoots right")
	look.hat = SkaterLook.Hat.HELMET
	look.hair = SkaterLook.Hair.FLOW
	check(look.worn() == ["hat_helmet", "hair_flow"], "a helmet covers the sides but the flow comes out the back")
	look.hat = SkaterLook.Hat.NONE
	check("hair_top" in look.worn() and "hair_short" in look.worn() and "hat_helmet" not in look.worn(), "bare head shows the hair on top")
	look.hair = SkaterLook.Hair.SHAVED
	look.face = SkaterLook.Face.BEARD
	look.eyewear = 1
	look.layer = 2
	check(look.worn() == ["beard", "shades", "hood"], "shaved head with a beard, shades and a hoodie")

	var red := Color("b5192a")
	var cream := Color("fff0d9")
	var navy := Color("14285c")
	look = SkaterLook.new()
	var paint := look.colours(red, cream, navy)
	check(paint.toque == navy and paint.hat_trim == cream, "team hat takes the club's hat and stripe colours")
	look.hat_colour = 4
	look.gloves = 4
	look.stick = 2
	look.tape = 2
	paint = look.colours(red, cream, navy)
	check(paint.toque == Color(SkaterLook.HAT_COLOURS[4]) and paint.glove == red and paint.glove_trim == cream
		and paint.shaft_accent == red and paint.tape == cream, "own hat colour, and team gloves, stick and tape")
	var covered := true
	for material: String in paint:
		covered = covered and material in SkaterVisual.PAINTED
	check(covered, "a look only paints materials the model has")

	look.number = 42
	look.shoots = 1
	check(same(SkaterLook.from_dict(look.to_dict()), look) and look.copy() != look, "a look survives being saved and copied")
	var odd := SkaterLook.from_dict({"hat": 99, "number": -4, "stick": "wood", "gloves": 3.0, "extra": 1})
	check(odd.hat == 0 and odd.number == 7 and odd.stick == 0 and odd.gloves == 3, "bad saved values fall back to the stock look")
	var hats := {}
	for i in 40:
		hats[SkaterLook.random(i).hat] = true
	check(same(SkaterLook.random(31), SkaterLook.random(31)) and hats.size() >= 5, "computer looks repeat by seed and vary between seeds")
	look.step("number", -43)
	look.step("hat", -1)
	check(look.number == 99 and look.hat == SkaterLook.Hat.NONE and look.label("hat") == "NO HAT", "settings wrap around")

	# ------------------------------------------------------------ the clubs --
	var kits := Team.CLUB_KITS.size() == Team.CLUBS.size() and Team.KITS.size() == Team.KIT_TRIM.size()
	for i in Team.CLUBS.size():
		kits = kits and Team.club(i).kit < Team.KITS.size() and Team.club(i).club_index == i
	var yoke := Team.kit_colours(1, red, cream)
	check(kits and yoke.yoke == cream and yoke.jersey == red and yoke.band == red and yoke.size() == 7, "each club has a jersey design")

	# ------------------------------------------------------------ the saves --
	var locker: Locker = game.locker
	check(locker.path == "" and same(locker.look(0), SkaterLook.new()), "tests never read the player's saved looks")
	check(not locker.save() and not locker.load_file(), "no path, no file")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	locker.path = SAVE
	check(not locker.load_file() and same(locker.look(0), SkaterLook.new()), "no save yet leaves the stock looks")
	check(locker.look(1).number == 12 and locker.look(3).number == 9 and not same(locker.look(1), locker.look(2)), "four lockers start out different")

	# ------------------------------------------------------ the locker room --
	await tap(KEY_DOWN)
	await tap(KEY_DOWN)
	check(game.menu.rows[game.menu.index] == "CLUBHOUSE", "clubhouse is on the main menu")
	await tap(KEY_ENTER)
	check(game.menu.page == Clubhouse.Page.CLUBHOUSE and game.menu.rows[game.menu.index] == "LOCKER ROOM", "locker room is inside the clubhouse")
	await tap(KEY_ENTER)
	await frames(6)
	var doll: Skater = game._model
	check(game.mode == game.Mode.LOCKER and game.menu.page == Clubhouse.Page.LOCKER and doll != null, "clubhouse opens the locker room")
	check(doll.frozen and game.camera.showcase == doll and Skater.all.size() == 1 and game._brains.is_empty(), "one skater stands for the camera")
	check(grip_fits(doll, true), "right shot seats the knob under the left palm")
	var parts := visual(doll).pose_nodes()
	check(visual(doll)._shaft in parts and visual(doll)._gloves[0] in parts and visual(doll)._gloves[1] in parts,
		"replays record the rigid stick and both gloves")
	var tabbed_fields := 0
	for grp: Array in game.LOCKER_GROUPS:
		tabbed_fields += grp.size()
	check(game.menu.tabs.size() == 3 and tabbed_fields == SkaterLook.FIELDS.size() and game.menu.rows[2] == "NUMBER|7",
		"three tabs cover every setting cleanly")
	var spin_before := visual(doll).spin
	await frames(150)
	check(absf(angle_difference(visual(doll).spin, spin_before)) > 0.3, "skater turns to show all sides")
	var model_rig := visual(doll).rig
	var fits := true
	var saved_look := doll.look.copy()
	check(visual(doll)._exhale_keys.size() == 3 and visual(doll)._blink_key >= 0,
		"the face and facial hair have matching exhale shapes alongside the blink")
	check(visual(doll)._cheer_keys.size() == 3 and visual(doll)._grimace_keys.size() == 3
		and visual(doll)._strain_keys.size() == 3 and visual(doll)._smirk_keys.size() == 3,
		"face, beard and mustache share cheer, grimace, strain and smirk expressions")
	var all_crests := true
	for i in Team.CLUBS.size():
		all_crests = all_crests and Team.CRESTS.get(Team.CLUBS[i][0]) != null
	check(all_crests and visual(doll)._shoulder_patches.size() == 2 and not visual(doll)._nameplate.text.is_empty(),
		"all eight clubs have custom crests, shoulder patches and stitched back nameplates")
	var skin_mat := visual(doll)._paint["skin"] as ShaderMaterial
	var jersey_mat := visual(doll)._paint["jersey"] as ShaderMaterial
	var head_uvs = visual(doll)._face_mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	check(skin_mat != null and skin_mat.get_shader_parameter(&"detail_map") != null
		and skin_mat.get_shader_parameter(&"normal_map") != null
		and head_uvs != null and head_uvs.size() > 1000
		and skin_mat.get_shader_parameter(&"hair_color") == visual(doll).paint_colour("hair")
		and jersey_mat != null and jersey_mat.get_shader_parameter(&"weave_tex") != null,
		"facial PBR textures, skin UVs, hair-synced follicles and dynamic cloth materials are bound")
	# Equipment PBR textures, half-visor, buffalo-plaid flannel and casual denim/snow pants.
	var gear_vis := visual(doll)
	doll.look.hat = SkaterLook.Hat.HELMET
	doll.look.eyewear = 2
	doll.look.layer = 5
	doll.look.bottoms = 1
	doll.look.stick = 0
	doll.restyle()
	var glove_mat := gear_vis._paint["glove"] as ShaderMaterial
	var shaft_mat := gear_vis._paint["shaft"] as ShaderMaterial
	var pants_mat := gear_vis._paint["pants"] as ShaderMaterial
	var wood_ok: bool = shaft_mat != null and shaft_mat.get_shader_parameter(&"gear_tex") == SkaterVisual.GEAR_WOOD
	var visor_flannel_ok: bool = "visor" in gear_vis.gear_showing() and "flannel" in gear_vis.gear_showing() \
		and pants_mat != null and pants_mat.get_shader_parameter(&"weave_tex") == SkaterVisual.DENIM_WEAVE
	doll.look.eyewear = 3
	doll.look.stick = 1
	doll.look.bottoms = 0
	doll.restyle()
	var carbon_ok: bool = shaft_mat.get_shader_parameter(&"gear_tex") == SkaterVisual.GEAR_CARBON \
		and pants_mat.get_shader_parameter(&"weave_tex") == SkaterVisual.JERSEY_WEAVE \
		and gear_vis.paint_colour("visor").a > 0.4
	check(glove_mat != null and glove_mat.shader == SkaterVisual.GEAR_SHADER and wood_ok and visor_flannel_ok and carbon_ok,
		"equipment PBR maps, clear/tinted visors, flannels and casual pond-hockey jeans swap cleanly")
	doll.look = saved_look.copy()
	doll.restyle()
	for shape in SkaterLook.count("profile"):
		doll.look.profile = shape
		doll.look.build = shape % SkaterLook.BUILDS.size()
		doll.look.eyes = shape % SkaterLook.IRIS.size()
		doll.restyle()
		await frames(5)
		var face := visual(doll)._face_mesh
		for j in SkaterLook.count("profile") - 1:
			fits = fits and face.mesh.get_blend_shape_name(j).to_upper() == SkaterLook.CHOICES.profile[j + 1]
			fits = fits and is_equal_approx(face.get_blend_shape_value(j), float(j + 1 == shape))
		fits = fits and visual(doll).paint_colour("iris") == Color(SkaterLook.IRIS[doll.look.eyes])
		fits = fits and grip_fits(doll) and model_rig.get_bone_global_pose(SkaterRig.HEAD).is_finite()
	check(fits, "face shapes, builds and eyes update on a live rig without breaking the grip")
	doll.look = saved_look
	doll.restyle()
	await snap("locker")

	await tap(KEY_E)
	check(game.menu.tab_index == 1 and game.menu.rows[0].begins_with("HEADWEAR|"), "E switches to the Look tab")
	await tap(KEY_RIGHT)
	check(game.menu.rows[0] == "HEADWEAR|BEANIE" and locker.look(0).hat == 1, "right changes the highlighted setting")
	check("hat_beanie" in visual(doll).gear_showing() and "hat_toque" not in visual(doll).gear_showing(), "the skater puts on what was picked")
	spin_before = visual(doll).spin
	await frames(40)
	check(absf(angle_difference(visual(doll).spin, 0.42)) < 0.1, "skater turns to face the camera after a change")
	await tap(KEY_DOWN)
	await tap(KEY_RIGHT)
	await tap(KEY_RIGHT)
	check(visual(doll).paint_colour("toque") == Color(SkaterLook.HAT_COLOURS[2]), "hat colour repaints the hat")
	check(game.camera._portrait_mix > 0.95, "Look tab moves in for a portrait")
	await tap(KEY_Q)
	check(game.menu.tab_index == 0 and game.menu.rows[0].begins_with("PLAYER|"), "Q switches back to the Player tab")
	for i in 3:
		await tap(KEY_DOWN)
	await tap(KEY_LEFT)
	check(doll.stick_side == -1.0 and doll.look.shoots == 1, "shoots left moves the stick across")
	check(grip_fits(doll, true), "left shot mirrors the blade and seats the knob under the right palm")
	await tap(KEY_UP)
	await tap(KEY_LEFT)
	await frames(30)
	check(doll.number == 6 and visual(doll)._numeral.text == "6" and absf(angle_difference(visual(doll).spin, PI - 0.35)) < 0.2,
		"number changes on the back, and the skater turns to show it")
	await snap("locker_number")

	await tap(KEY_UP)
	await tap(KEY_RIGHT)
	await frames(6)
	doll = game._model
	check(game._club == 1 and game.menu.index == 1 and game.menu.rows[1] == "JERSEY|WALLEYES" and doll.jersey_color == game.home.jersey,
		"jersey row tries the gear on with another club")
	check(visual(doll).paint_colour("yoke") == game.home.trim and visual(doll).paint_colour("band") == game.home.jersey
		and visual(doll)._crest.text == "W", "club's jersey design and crest")
	check(doll.number == 6 and "hat_beanie" in visual(doll).gear_showing(), "look carries over to the new jersey")

	await tap(KEY_UP)
	await tap(KEY_RIGHT)
	check(game._locker_slot == 1 and game.menu.rows[0].begins_with("PLAYER|P2") and same(doll.look, locker.look(1)) and doll.number == 12,
		"player row switches to the next player's locker")
	await tap(KEY_UP)
	await tap(KEY_UP)
	check(game.menu.rows[game.menu.index] == "SURPRISE ME", "surprise me is second from the bottom")
	var before := locker.look(1).to_dict()
	await tap(KEY_ENTER)
	check(locker.look(1).to_dict() != before and locker.look(1).number == 12 and same(doll.look, locker.look(1)), "surprise me deals a new look and keeps the number")
	await snap("locker_surprise")

	var saved := Locker.new()
	saved.path = SAVE
	check(saved.load_file() and same(saved.look(0), locker.look(0)) and same(saved.look(1), locker.look(1)) and saved.look(0).hat_colour == 2,
		"every change is saved")
	await tap(KEY_ESCAPE)
	await frames(6)
	check(game.mode == game.Mode.ATTRACT and game.menu.page == Clubhouse.Page.CLUBHOUSE and game.menu.rows[game.menu.index] == "LOCKER ROOM"
		and game.camera.showcase == null and Skater.all.size() == 8, "back returns to the clubhouse menu")

	# ------------------------------------------------------------ in a game --
	game._club = 0
	game._rival = 1
	game._start(game.Mode.GAME)
	await frames(6)
	var me: Skater = game.human
	check(me == game.home.skaters[0] and same(me.look, locker.look(0)) and me.number == 6 and me.stick_side == -1.0, "solo player skates in their own look")
	var numbers := {}
	var stock := true
	for team: Team in [game.home, game.away]:
		numbers.clear()
		for i in team.skaters.size():
			var s: Skater = team.skaters[i]
			numbers[s.number] = true
			if s != me:
				var expected := SkaterLook.random(team.club_index * 16 + i)
				expected.shoots = s.look.shoots
				stock = stock and same(s.look, expected) and s.look.stick_side() == s.stick_side
		stock = stock and numbers.size() == team.skaters.size()
	check(stock, "computer skaters get their club's looks and nobody shares a number")
	var mate: Skater = game.home.skaters[1]
	check(visual(me).paint_colour("toque") == Color(SkaterLook.HAT_COLOURS[2]) and visual(mate)._paint["toque"] != visual(me)._paint["toque"]
		and visual(game.away.skaters[0]).paint_colour("jersey") == game.away.jersey, "each skater has their own paint")
	var matched := true
	for s: Skater in Skater.all:
		var showing := visual(s).gear_showing()
		var wearing := s.look.worn()
		showing.sort()
		wearing.sort()
		matched = matched and showing == wearing
	check(matched, "gear on the ice matches every skater's look")
	await snap("locker_game")

	game._title()
	await frames(6)
	game.roster.local = true
	game.roster.join(LocalPlayer.WASD)
	game.roster.join(LocalPlayer.ARROWS)
	game._start(game.Mode.GAME)
	await frames(6)
	var first: Skater = game.roster.players[0].skater
	var second: Skater = game.roster.players[1].skater
	check(first == game.home.skaters[0] and second == game.away.skaters[0] and same(first.look, locker.look(0))
		and same(second.look, locker.look(1)) and second.number == 12, "local players each bring their own locker")
	game._title()
	await frames(6)

	game._start(game.Mode.FREE_SKATE)
	await frames(6)
	check(same(game.human.look, locker.look(0)) and game.human.number == 6, "free skate uses the look too")
	me = game.human
	me.get_node("Controller").set_physics_process(false)
	for shoots in 2:
		me.look.shoots = shoots
		me.stick_side = me.look.stick_side()
		me.restyle()
		me.teleport(Vector3.ZERO, 0)
		game.puck.place(me.get_blade_position())
		game.puck.attach(me)
		await frames(12)
		var held := true
		var widest := 0.0
		var narrowest := INF
		var v := visual(me)
		for frame in 100:
			if frame == 0:
				me.stick_input = -me.stick_side
			elif frame == 24:
				me.stick_input = me.stick_side
			elif frame == 43:
				me.stick_input = 0.0
				me.begin_charge()
			elif frame == 79:
				me.release_shot()
			await process_frame
			held = held and grip_fits(me)
			var spacing := v._gloves[0].position.distance_to(v._gloves[1].position)
			widest = maxf(widest, spacing)
			narrowest = minf(narrowest, spacing)
		check(held and me.puck == null, "both grips stay on the stick through a deke and shot, side %d" % shoots)
		check(widest - narrowest > 0.1, "the lower hand slides to change leverage, side %d" % shoots)
	game._title()
	await frames(6)

	# A save someone has edited by hand.
	var file := ConfigFile.new()
	file.set_value("player1", "hat", 3)
	file.set_value("player1", "stick", 400)
	file.set_value("player3", "number", 88)
	file.save(SAVE)
	var reread := Locker.new()
	reread.path = SAVE
	check(reread.load_file() and reread.look(0).hat == 3 and reread.look(0).stick == 0 and reread.look(2).number == 88
		and same(reread.look(1), Locker.default_look(1)), "a partial or damaged save still loads")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	locker.path = ""

	print("LOCKER REGRESSION failures=", failed)
	quit(int(failed > 0))
