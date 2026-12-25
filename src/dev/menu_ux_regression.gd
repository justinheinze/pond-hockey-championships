extends "res://src/dev/local_regression.gd"
## Menu UX regression suite: grouped hubs, WASD, mouse hover/click/sliders/drag-spin,
## gamepad left-stick & bumper tabs, tabbed Locker/Builder/Guide/Trophies, and Settings persistence.
## godot --headless --fixed-fps 60 --path . --script src/dev/menu_ux_regression.gd --quit-after 9000

const SAVE := "user://menu_ux_test.cfg"
const SteamSuite := preload("res://src/dev/steam_regression.gd")


func screen_pos(virtual_pt: Vector2) -> Vector2:
	var m: Clubhouse = game.menu
	var canvas_pt: Vector2 = m._offset + virtual_pt * m._scale_factor
	return root.get_final_transform() * canvas_pt


func mouse_move(virtual_pt: Vector2) -> void:
	var ev := InputEventMouseMotion.new()
	ev.position = screen_pos(virtual_pt)
	ev.global_position = ev.position
	ev.relative = Vector2.ZERO
	Input.parse_input_event(ev)
	await frames(2)


func mouse_click(virtual_pt: Vector2, btn: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var pos := screen_pos(virtual_pt)
	var down := InputEventMouseButton.new()
	down.button_index = btn
	down.pressed = true
	down.position = pos
	down.global_position = pos
	Input.parse_input_event(down)
	await frames(2)
	var up := InputEventMouseButton.new()
	up.button_index = btn
	up.pressed = false
	up.position = pos
	up.global_position = pos
	Input.parse_input_event(up)
	await frames(2)


func mouse_drag(from_pt: Vector2, delta_x: float, steps := 6) -> void:
	var start := screen_pos(from_pt)
	var win_dx := (screen_pos(from_pt + Vector2(delta_x, 0.0)) - start).x
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = start
	down.global_position = start
	Input.parse_input_event(down)
	await frames(2)
	var step_dx := win_dx / float(steps)
	for i in steps:
		var mv := InputEventMouseMotion.new()
		mv.position = start + Vector2(step_dx * (i + 1), 0.0)
		mv.global_position = mv.position
		mv.relative = Vector2(step_dx, 0.0)
		mv.button_mask = MOUSE_BUTTON_MASK_LEFT
		Input.parse_input_event(mv)
		await frames(1)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = start + Vector2(win_dx, 0.0)
	up.global_position = up.position
	Input.parse_input_event(up)
	await frames(2)


func row_center(i: int) -> Vector2:
	return game.menu._hit_rows[i].get_center()


func run() -> void:
	while current_scene == null:
		await process_frame
	game = current_scene
	var menu: Clubhouse = game.menu
	var locker: Locker = game.locker
	seed(42)
	await frames(12)
	# Ensure hitboxes are populated by forcing a redraw frame.
	menu.queue_redraw()
	await frames(3)

	# ------------------------------------------- 1. Grouped 5-item title --
	check(menu.page == Clubhouse.Page.TITLE and menu.rows == ["PLAY", "PRACTICE", "CLUBHOUSE", "SETTINGS", "QUIT"],
		"title menu has five clean grouped entries")
	check(menu.subtitle != "", "title menu shows contextual note for highlighted group")
	var sub0 := menu.subtitle

	# --------------------------------------------- 2. WASD + Space + Back --
	await tap(KEY_S)
	check(menu.index == 1 and menu.rows[menu.index] == "PRACTICE" and menu.subtitle != sub0,
		"S moves down on menus and updates contextual description")
	await tap(KEY_W)
	check(menu.index == 0 and menu.rows[menu.index] == "PLAY", "W moves up on menus")
	await tap(KEY_SPACE)
	check(menu.page == Clubhouse.Page.PLAY and menu.rows.size() == 7 and menu.rows[0] == "4-ON-4 GAME"
		and menu.rows[4] == "LAN PLAY" and menu.rows[5] == "ONLINE PLAY|STEAM ONLY",
		"Space opens the Play hub with LAN Play and grayed-out Steam-only Online Play")
	await mouse_click(row_center(5))
	check(menu.page == Clubhouse.Page.PLAY and "STEAM ONLY" in menu.scout,
		"clicking grayed-out Online Play stays on Play hub and explains Steam requirement")
	await mouse_click(row_center(0))
	check(menu.page == Clubhouse.Page.SETUP and menu.rows[2].begins_with("POND|"),
		"clicking 4-on-4 opens setup with Pond selector")
	var club_before: int = game._club
	await tap(KEY_D)
	check(game._club != club_before, "D increments setting value on setup")
	await tap(KEY_A)
	check(game._club == club_before, "A decrements setting value on setup")
	await tap(KEY_BACKSPACE)
	check(menu.page == Clubhouse.Page.PLAY, "Backspace returns to Play hub")
	await tap(KEY_BACKSPACE)
	check(menu.page == Clubhouse.Page.TITLE and menu.index == 0, "Backspace returns to Title on remembered row")

	# --------------------------------------- 3. Mouse hover, click & back --
	# Right-click on Title does not quit.
	await mouse_click(Vector2(200, 200), MOUSE_BUTTON_RIGHT)
	check(menu.page == Clubhouse.Page.TITLE, "right-click on Title does not quit")

	# Hover SETTINGS (row 3) and click it.
	check(menu._hit_rows.size() == 5, "title menu populates row hitboxes")
	await mouse_move(row_center(3))
	check(menu.index == 3 and menu.rows[3] == "SETTINGS", "mouse hover highlights row under cursor")
	await mouse_click(row_center(3))
	await frames(3)
	check(menu.page == Clubhouse.Page.SETTINGS and menu.tabs == ["GAME", "PICTURE", "SOUND", "CONTROLS"] and menu.tab_index == 0
		and menu.rows.size() == 5 and menu.rows[0].begins_with("POND|") and menu.rows[2].begins_with("GAMEPAD|")
		and menu.rows[3] == "HUD SIZE|NORMAL",
		"clicking Settings opens off-ice Settings on its Game tab with Pond, Camera, Gamepad and HUD Size")
	check(menu._hit_tabs.size() == 4, "the Settings tabs can be clicked")
	# Direct Save test for Settings (Pond, Volumes, Gamepad Pro persistence).
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	locker.path = SAVE

	check(menu.rows[1] == "CAMERA|BROADCAST", "the default camera")
	await mouse_click(menu._hit_right[1].get_center())
	await mouse_click(menu._hit_tabs[1].get_center())
	await frames(2)
	check(menu.tab_index == 1 and menu.rows[0] == "GRAPHICS|BALANCED" and menu.rows[1] == "RESOLUTION|AUTO"
		and menu.rows[2] == "V-SYNC|ON" and menu.rows[3] == "FRAME RATE|AUTO" and menu.rows[4] == "FRAME COUNTER|OFF"
		and menu.rows[5] == "THREADED DRAWING|OFF" and menu.rows[6] == "RUN BENCHMARK" and menu.rows[7] == "BACK",
		"clicking the Picture tab shows the picture settings at their defaults")
	await mouse_click(menu._hit_right[0].get_center())
	check(game.camera.view == BroadcastCamera.View.ALWAYS_UP and locker.graphics == Scenery.Tier.CINEMATIC
		and menu.rows[0] == "GRAPHICS|CINEMATIC", "select Always Up and Cinematic")
	check(BroadcastCamera.ice_direction(Vector2.UP, 1) == Vector2.RIGHT and BroadcastCamera.ice_direction(Vector2.RIGHT, 1) == Vector2.DOWN, "end camera input axes")
	check(BroadcastCamera.ice_direction(Vector2.UP, -1) == Vector2.LEFT and BroadcastCamera.ice_direction(Vector2.RIGHT, -1) == Vector2.UP, "away attacks up and reaches to screen right")
	var picture := Locker.new()
	picture.path = SAVE
	check(picture.load_file() and picture.camera_view == BroadcastCamera.View.ALWAYS_UP and picture.graphics == Scenery.Tier.CINEMATIC, "camera and quality persist together")
	await tap(KEY_Q)
	check(menu.tab_index == 0 and menu.rows[1] == "CAMERA|ALWAYS UP", "Q steps back a tab")
	await mouse_click(menu._hit_right[1].get_center())
	check(menu.rows[1] == "CAMERA|END ICE" and game.camera.orientation() == 1, "fixed end camera remains available")
	await mouse_click(menu._hit_right[1].get_center())
	check(menu.rows[1] == "CAMERA|BROADCAST", "camera choices wrap back to Broadcast")
	await tap(KEY_E)
	check(menu.tab_index == 1 and menu.rows[0] == "GRAPHICS|CINEMATIC", "E steps on a tab")
	await mouse_click(menu._hit_left[0].get_center())
	check(menu.rows[0] == "GRAPHICS|BALANCED", "left steps the preset back down")

	# Lite is two steps below Balanced. It needs the lighter renderer, which the
	# game can only start with, so the note says when it takes effect.
	var word_left := FileAccess.file_exists(Locker.RENDERER_PATH)
	await mouse_click(menu._hit_left[0].get_center())
	check(menu.rows[0] == "GRAPHICS|PERFORMANCE" and menu.scout == "PICTURE QUALITY|Adjust reflections, shadows and anti-aliasing",
		"Performance sits between Balanced and Lite")
	await mouse_click(menu._hit_left[0].get_center())
	check(menu.rows[0] == "GRAPHICS|LITE" and locker.graphics == Scenery.Tier.LITE
		and game.scenery.drawn_quality() == Scenery.Tier.PERFORMANCE,
		"Lite is on the list, and draws Performance until the game is reopened")
	check(menu.scout == "PICTURE QUALITY|Lite starts the next time the game is opened. Until then: Performance",
		"the note says Lite waits for the next start")
	check(menu.rows[6] == "RESTART NOW" and menu.rows[7] == "RUN BENCHMARK", "and a restart is on offer, there and then")
	await mouse_click(row_center(6))
	check(game._restart_asked and menu.page == Clubhouse.Page.SETTINGS, "choosing it asks for the game to be closed and reopened")
	game._restart_asked = false
	var lite_saved := Locker.new()
	lite_saved.path = SAVE
	var lite_file := ConfigFile.new()
	check(lite_saved.load_file() and lite_saved.graphics == Scenery.Tier.LITE and lite_file.load(SAVE) == OK
		and lite_file.get_value("video", "quality", "") == "LITE" and lite_file.get_value("video", "graphics", -1) == 0,
		"Lite is saved by name, with Performance for an older copy of the game")
	check(FileAccess.file_exists(Locker.RENDERER_PATH) == word_left, "a save that is not the real one leaves the renderer alone")
	await mouse_click(menu._hit_left[0].get_center())
	check(menu.rows[0] == "GRAPHICS|CINEMATIC", "the presets wrap around")
	await mouse_click(menu._hit_left[0].get_center())
	check(menu.rows[0] == "GRAPHICS|BALANCED" and locker.graphics == Scenery.Tier.BALANCED
		and menu.scout == "PICTURE QUALITY|Adjust reflections, shadows and anti-aliasing" and "RESTART NOW" not in menu.rows,
		"and Balanced is back as it was, with nothing to restart for")

	# Word for the engine: a small settings file it reads as the game starts.
	var word := "user://menu_ux_renderer.cfg"
	var chooser := Locker.new()
	chooser.graphics = Scenery.Tier.LITE
	var told := ConfigFile.new()
	check(chooser.leave_renderer(word) and told.load(word) == OK
		and told.get_value("rendering", "renderer/rendering_method", "") == Scenery.LITE_RENDERER,
		"choosing Lite leaves word to start with the lighter renderer")
	chooser.graphics = Scenery.Tier.CINEMATIC
	check(chooser.leave_renderer(word) and not FileAccess.file_exists(word) and chooser.leave_renderer(word),
		"any other preset takes that word away, and is content when there is none")
	var old_save := ConfigFile.new()
	old_save.set_value("video", "graphics", 2)
	old_save.save(SAVE)
	var old := Locker.new()
	old.path = SAVE
	var old_cinematic := old.load_file() and old.graphics == Scenery.Tier.CINEMATIC
	old_save.set_value("video", "graphics", 0)
	old_save.save(SAVE)
	check(old_cinematic and old.load_file() and old.graphics == Scenery.Tier.PERFORMANCE,
		"a save from before Lite keeps the preset it named")
	locker.save()

	# The Resolution slider: always visible, Auto at the left end, then 50%..100%.
	var sizing: RenderScale = game.scenery.resolution
	check(menu.rows[1] == "RESOLUTION|AUTO" and is_zero_approx(locker.resolution) and is_zero_approx(sizing.chosen)
		and menu._hit_slider[1].size.x > 50.0,
		"the picture sizes itself until told otherwise and still shows its slider bar")
	await mouse_click(menu._hit_right[1].get_center())
	check(menu.rows[1] == "RESOLUTION|50%" and is_equal_approx(locker.resolution, 0.5) and is_equal_approx(sizing.chosen, 0.5),
		"one step right of Auto draws half the window")
	check(menu.scout.begins_with("PICTURE SIZE|") and " × " in menu.scout, "the note under the slider gives the size in pixels")
	var bar: Rect2 = menu._hit_slider[1]
	await mouse_drag(Vector2(bar.position.x + bar.size.x * 0.2, bar.get_center().y), bar.size.x * 0.78, 5)
	check(menu.rows[1] == "RESOLUTION|100%" and is_equal_approx(sizing.chosen, 1.0), "dragging to the far end of the slider draws every pixel")
	await mouse_click(menu._hit_right[1].get_center())
	check(menu.rows[1] == "RESOLUTION|100%", "and it stops there")
	var sized := Locker.new()
	sized.path = SAVE
	check(sized.load_file() and is_equal_approx(sized.resolution, 1.0) and sized.graphics == Scenery.Tier.BALANCED, "the chosen size is saved with the preset")
	await mouse_click(menu._hit_left[1].get_center())
	check(menu.rows[1] == "RESOLUTION|90%", "left steps down a tenth")
	bar = menu._hit_slider[1]
	await mouse_click(Vector2(bar.position.x + 1.0, bar.get_center().y))
	check(menu.rows[1] == "RESOLUTION|AUTO" and is_zero_approx(locker.resolution) and is_zero_approx(sizing.chosen)
		and "Auto" in menu.scout, "below half hands the size back to the game")
	await mouse_click(menu._hit_left[1].get_center())
	check(menu.rows[1] == "RESOLUTION|AUTO", "and Auto is the end of the line")

	# V-Sync, the frame-rate limit and the frame counter.
	check(sizing.synced and sizing.limit == RenderScale.AUTO and not game.hud.counter.visible, "the pace starts on V-Sync and Auto, with no counter")
	await mouse_click(menu._hit_right[3].get_center())
	check(menu.rows[3] == "FRAME RATE|30" and locker.frame_rate == 30 and sizing.limit == 30
		and menu.scout.begins_with("FRAME RATE|At most 30 frames a second"), "one step right of Auto caps the game at 30")
	await mouse_click(menu._hit_left[3].get_center())
	await mouse_click(menu._hit_left[3].get_center())
	check(menu.rows[3] == "FRAME RATE|SCREEN" and locker.frame_rate == RenderScale.SCREEN,
		"with V-Sync on the list ends at the screen's own rate: there is no Unlimited to pick")
	await mouse_click(menu._hit_right[2].get_center())
	check(menu.rows[2] == "V-SYNC|OFF" and not locker.vsync and not sizing.synced and "tear" in menu.scout, "V-Sync turns off")
	await mouse_click(menu._hit_right[3].get_center())
	check(menu.rows[3] == "FRAME RATE|UNLIMITED" and sizing.limit == RenderScale.UNLIMITED, "which puts Unlimited on the list")
	var paced := Locker.new()
	paced.path = SAVE
	check(paced.load_file() and not paced.vsync and paced.frame_rate == RenderScale.UNLIMITED, "V-Sync and the frame rate are saved")
	await mouse_click(menu._hit_right[2].get_center())
	check(menu.rows[2] == "V-SYNC|ON" and menu.rows[3] == "FRAME RATE|SCREEN",
		"turning V-Sync back on takes Unlimited down to the screen's rate")
	await mouse_click(menu._hit_right[3].get_center())
	check(menu.rows[3] == "FRAME RATE|AUTO" and sizing.limit == RenderScale.AUTO and sizing.synced, "and the list wraps back to Auto")
	await mouse_click(menu._hit_right[4].get_center())
	await frames(40)
	check(menu.rows[4] == "FRAME COUNTER|ON" and game.hud.counter.visible and " FPS" in game.hud.counter.text(),
		"the frame counter shows frames a second in the corner")
	check(FrameCounter.line(59.6, 21.34, Vector2i(2217, 935), "BALANCED") == "60 FPS    21.3 MS    2217 × 935    BALANCED",
		"with the slowest frame, the picture's size and the preset")
	await mouse_click(menu._hit_right[4].get_center())
	check(menu.rows[4] == "FRAME COUNTER|OFF" and not game.hud.counter.visible, "and goes away again")

	# Drawing on its own thread is something the engine starts with, like Lite.
	await mouse_click(menu._hit_right[5].get_center())
	check(menu.rows[5] == "THREADED DRAWING|ON" and locker.render_thread and menu.rows[6] == "RESTART NOW"
		and menu.scout == "EXPERIMENTAL|Starts the next time the game is opened", "threaded drawing waits for a restart")
	var threaded := Locker.new()
	threaded.render_thread = true
	var thread_word := ConfigFile.new()
	check(threaded.leave_renderer(word) and thread_word.load(word) == OK
		and int(thread_word.get_value("rendering", "driver/threads/thread_model", 0)) == 2
		and not thread_word.has_section_key("rendering", "renderer/rendering_method"),
		"and leaves word for the engine without changing the renderer")
	threaded.graphics = Scenery.Tier.LITE
	check(threaded.leave_renderer(word) and thread_word.load(word) == OK
		and thread_word.get_value("rendering", "renderer/rendering_method", "") == Scenery.LITE_RENDERER
		and int(thread_word.get_value("rendering", "driver/threads/thread_model", 0)) == 2, "Lite and the thread can be asked for together")
	threaded.graphics = Scenery.Tier.BALANCED
	threaded.render_thread = false
	check(threaded.leave_renderer(word) and not FileAccess.file_exists(word), "with neither, the word is taken away")
	await mouse_click(menu._hit_right[5].get_center())
	check(menu.rows[5] == "THREADED DRAWING|OFF" and menu.rows[6] == "RUN BENCHMARK", "turning it back off leaves nothing to restart for")

	# The game sizes a new computer up once, and never steps above Balanced.
	check(FirstLook.pick(8.0) == Scenery.Tier.BALANCED and FirstLook.pick(13.0) == Scenery.Tier.BALANCED,
		"a chip that draws Balanced inside sixty frames a second starts on it")
	check(FirstLook.pick(18.0) == Scenery.Tier.PERFORMANCE and FirstLook.pick(23.0) == Scenery.Tier.PERFORMANCE,
		"one that only fits the Performance picture starts on that")
	check(FirstLook.pick(26.0) == Scenery.Tier.LITE and FirstLook.pick(80.0) == Scenery.Tier.LITE, "and a slower one starts on Lite")
	check(FirstLook.pick(0.5) == Scenery.Tier.BALANCED, "however fast the chip, the starting preset is never above Balanced")
	check(is_equal_approx(FirstLook.at_sharp_size(10.0, 1.0, 1.0, sizing), 10.0)
		and FirstLook.at_sharp_size(10.0, 1.0, 0.5, sizing) < 10.0 and FirstLook.at_sharp_size(10.0, 0.5, 1.0, sizing) > 10.0,
		"a reading is worked out for the size the picture is kept above")
	var odd: Array[float] = [9.0, 300.0, 8.0, 10.0, 9.5]
	check(is_equal_approx(FirstLook.median(odd), 9.5), "one hitch does not move the typical frame")
	locker.sized_up = false
	locker.graphics = Scenery.Tier.BALANCED
	game._on_first_look(Scenery.Tier.PERFORMANCE, 18.0)
	var fitted := Locker.new()
	fitted.path = SAVE
	check(locker.graphics == Scenery.Tier.PERFORMANCE and locker.sized_up and menu.rows[0] == "GRAPHICS|PERFORMANCE"
		and fitted.load_file() and fitted.sized_up and fitted.graphics == Scenery.Tier.PERFORMANCE,
		"the first look sets the preset, shows it and saves that it was done")
	game._on_first_look(Scenery.Tier.LITE, 40.0)
	check(locker.graphics == Scenery.Tier.PERFORMANCE, "it only ever speaks once")
	locker.sized_up = false
	await mouse_click(menu._hit_right[0].get_center())
	game._on_first_look(Scenery.Tier.LITE, 40.0)
	check(locker.graphics == Scenery.Tier.BALANCED and locker.sized_up, "and a player who picks a preset first keeps it")
	var before_sizing := ConfigFile.new()
	before_sizing.set_value("video", "quality", "CINEMATIC")
	before_sizing.save(SAVE)
	check(fitted.load_file() and fitted.sized_up and fitted.graphics == Scenery.Tier.CINEMATIC,
		"a save that already names a preset is left alone")
	before_sizing = ConfigFile.new()
	before_sizing.set_value("game", "pond", 0)
	before_sizing.save(SAVE)
	check(fitted.load_file() and not fitted.sized_up, "a save with no preset is still to be sized up")
	game.hud.hide_banner()
	locker.save()

	# The benchmark's sums: a row for every preset, timed or worked out.
	var even: Array[float] = []
	for i in 200:
		even.append(20.0 if i in [7, 60, 150] else 10.0)
	var timed := Benchmark.timed(Scenery.Tier.BALANCED, even)
	check(absf(timed.fps - 1000.0 * 200 / 2030.0) < 0.01 and is_equal_approx(timed.low, 50.0) and timed.measured,
		"a preset's result is its average frame rate and that of its slowest frames")
	var steady: Array[float] = []
	for i in 100:
		steady.append(5.0)
	var result := Benchmark.report([Benchmark.timed(Scenery.Tier.PERFORMANCE, steady), timed,
		Benchmark.timed(Scenery.Tier.CINEMATIC, even)], Vector2i(1920, 1080))
	check(result.rows.size() == 4 and result.rows[0].preset == Scenery.Tier.LITE and not result.rows[0].measured
		and result.rows[0].fps > result.rows[1].fps and result.rows[1].measured and result.best == Scenery.Tier.CINEMATIC,
		"a run on the standard renderer works Lite out from Performance and picks the highest preset that fits")
	var weak: Array[float] = []
	for i in 100:
		weak.append(25.0)
	var slow := Benchmark.report([Benchmark.timed(Scenery.Tier.PERFORMANCE, weak), Benchmark.timed(Scenery.Tier.BALANCED, weak),
		Benchmark.timed(Scenery.Tier.CINEMATIC, weak)], Vector2i(1920, 1080))
	check(slow.best == Scenery.Tier.LITE, "a computer nothing fits on is pointed at Lite")
	var lite_run := Benchmark.report([Benchmark.timed(Scenery.Tier.LITE, steady)], Vector2i(1280, 800))
	check(lite_run.rows.size() == 4 and lite_run.rows[0].measured and not lite_run.rows[3].measured
		and lite_run.rows[3].fps < lite_run.rows[1].fps and lite_run.best == Scenery.Tier.PERFORMANCE,
		"a run on Lite times Lite and works out the rest")
	check(Benchmark.drawable(false) == [Scenery.Tier.PERFORMANCE, Scenery.Tier.BALANCED, Scenery.Tier.CINEMATIC]
		and Benchmark.drawable(true) == [Scenery.Tier.LITE], "each renderer times the presets it can draw")
	check("Best fit: PERFORMANCE" in Benchmark.as_text(lite_run) and "estimated" in Benchmark.as_text(lite_run)
		and "1280 x 800" in Benchmark.as_text(lite_run), "the results can be copied as text")
	game._bench_result = result
	game._benchmark_page()
	await frames(2)
	check(menu.page == Clubhouse.Page.BENCH and menu.rows.size() == 7 and menu.rows[0].begins_with("LITE|ABOUT ")
		and menu.rows[3] == "CINEMATIC|99 FPS  •  BEST FIT" and menu.rows[4] == "USE CINEMATIC" and menu.index == 4,
		"the results page lists every preset and offers the best fit")
	await tap(KEY_ENTER)
	check(locker.graphics == Scenery.Tier.CINEMATIC and "USE CINEMATIC" not in menu.rows and menu.rows.size() == 6,
		"choosing it switches to that preset")
	await tap(KEY_BACKSPACE)
	check(menu.page == Clubhouse.Page.SETTINGS and menu.tab_index == 1 and menu.rows[0] == "GRAPHICS|CINEMATIC",
		"and back returns to the Picture tab")
	await mouse_click(menu._hit_left[0].get_center())
	check(locker.graphics == Scenery.Tier.BALANCED, "Balanced again for the rest of the suite")

	# ------------------------------------------------- the Controls tab --
	var keys: Controls = locker.controls
	check(Controls.live == keys and not keys.changed() and Controls.default_key("shoot") == KEY_SPACE
		and Controls.default_key("brake") == KEY_C and keys.key_name("hustle") == "Shift", "the controls start where the game puts them")
	await mouse_click(menu._hit_tabs[3].get_center())
	await frames(2)
	check(menu.tab_index == 3 and menu.rows.size() == Controls.KEYS.size() + 3 and menu.rows[0] == "SHOWING|KEYBOARD"
		and menu.rows[7] == "SHOOT  •  POKE|SPACE|key" and menu.rows[10] == "FLIP  •  TUCK|F|key"
		and menu.rows[menu.rows.size() - 2] == "RESET TO DEFAULTS", "the Controls tab lists every key that can be moved")
	check(menu._hit_rows[7].size.x > 0.0 and menu._hit_rows[20].size.x == 0.0, "a list longer than the panel shows a window of it")
	for i in 20:
		await tap(KEY_DOWN)
	check(menu.index == 20 and menu._hit_rows[20].size.x > 0.0 and menu._hit_rows[2].size.x == 0.0, "and scrolls to keep the highlighted row in view")
	for i in 13:
		await tap(KEY_UP)
	check(menu.index == 7 and menu.scout.begins_with("CHANGE KEY|") and "Space" in menu.scout, "a key's row says what the game came with")
	await tap(KEY_ENTER)
	check(menu.listening == 7 and menu.scout.begins_with("PRESS IT NOW|"), "choosing a row waits for a key")
	await tap(KEY_ESCAPE)
	check(menu.listening < 0 and menu.page == Clubhouse.Page.SETTINGS and keys.key("shoot") == KEY_SPACE,
		"Escape calls that off without leaving the page")
	await tap(KEY_ENTER)
	await tap(KEY_M)
	check(keys.key("shoot") == KEY_SPACE and "mutes" in menu.scout and not game.sound.muted, "a key the game keeps for itself is refused, and says why")
	await tap(KEY_ENTER)
	await tap(KEY_F)
	check(keys.key("shoot") == KEY_F and keys.key("flip") == KEY_SPACE and menu.rows[7] == "SHOOT  •  POKE|F|key"
		and menu.rows[10] == "FLIP  •  TUCK|SPACE|key" and "make room" in menu.scout, "a key already in use trades places with the one given up")
	var shoot_keys := []
	for event in InputMap.action_get_events("shoot"):
		if event is InputEventKey:
			shoot_keys.append(event.physical_keycode)
	check(shoot_keys == [KEY_F] and InputMap.action_get_events("flip").any(func(e: InputEvent) -> bool: return e is InputEventKey and e.physical_keycode == KEY_SPACE),
		"and the game listens for the new keys at once")
	var moved := Locker.new()
	moved.path = SAVE
	check(moved.load_file() and moved.controls.key("shoot") == KEY_F and moved.controls.key("flip") == KEY_SPACE
		and moved.controls.key("pass") == KEY_E, "moved keys are saved")
	check("SHOOT|X   /   F   /   N" in "\n".join(FieldGuide.pages(false, keys)[3]) and "ONE-HAND TUCK|Y   /   Space   /   Comma" in "\n".join(FieldGuide.pages(false, keys)[1]),
		"the Field Guide shows the keys as they now are")
	# A spare key goes when another control is given it: Up no longer skates.
	await tap(KEY_ENTER)
	await tap(KEY_UP)
	check(keys.key("shoot") == KEY_UP and not InputMap.action_get_events("move_up").any(func(e: InputEvent) -> bool: return e is InputEventKey and e.physical_keycode == KEY_UP)
		and InputMap.action_get_events("move_up").any(func(e: InputEvent) -> bool: return e is InputEventKey and e.physical_keycode == KEY_W),
		"a spare key, like an arrow for skating, is given up to the control that asks for it")
	check(keys.crowds_second_keyboard() and keys.seat_key("shoot") == KEY_SPACE and keys.seat_key("flip") == KEY_F
		and keys.seat_keys("move_up") == [KEY_W] and "arrow-keys player" in game._control_tip(7),
		"a key that belongs to the arrow-keys player leaves Local Play's WASD player on the standard set")

	# The gamepad: two buttons trade places.
	for i in 7:
		await tap(KEY_UP)
	await tap(KEY_RIGHT)
	check(menu.rows[0] == "SHOWING|GAMEPAD" and menu.rows.size() == Controls.BUTTONS.size() + 3 and menu.rows[3] == "SHOOT  •  POKE|X|key"
		and menu.rows[6] == "HUSTLE  •  SAUCER|RB|key", "the gamepad list names what each button does in the layout in use")
	for i in 3:
		await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	await tap(KEY_G)
	check(keys.button("x") == "x" and "Keyboard" in menu.scout, "a key pressed for a button is turned away")
	await tap(KEY_ENTER)
	await hit(0, JOY_BUTTON_DPAD_UP)
	check(keys.button("x") == "x" and "trade places" in menu.scout, "and so is a button that cannot be moved")
	await tap(KEY_ENTER)
	await hit(0, JOY_BUTTON_RIGHT_SHOULDER)
	check(keys.button("x") == "rb" and keys.button("rb") == "x" and menu.rows[3] == "SHOOT  •  POKE|RB|key" and menu.rows[6] == "HUSTLE  •  SAUCER|X|key",
		"pressing another button trades the two")
	var on_pad := func(action: String, index: int) -> bool:
		return InputMap.action_get_events(action).any(func(e: InputEvent) -> bool: return e is InputEventJoypadButton and e.button_index == index)
	check(on_pad.call("shoot", JOY_BUTTON_RIGHT_SHOULDER) and not on_pad.call("shoot", JOY_BUTTON_X) and on_pad.call("pad_rb", JOY_BUTTON_X)
		and on_pad.call("pad_x", JOY_BUTTON_RIGHT_SHOULDER) and on_pad.call("hustle", JOY_BUTTON_X) and on_pad.call("pass", JOY_BUTTON_A),
		"everything the game asked of X is asked of RB, and the other way about")
	await tap(KEY_DOWN)
	await tap(KEY_DOWN)
	await tap(KEY_DOWN)
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	axis(0, JOY_AXIS_TRIGGER_LEFT, 1.0)
	await frames(3)
	axis(0, JOY_AXIS_TRIGGER_LEFT, 0.0)
	await frames(3)
	check(menu.index == 7 and keys.button("lt") == "lt" and menu.listening < 0, "a trigger pulled for its own job changes nothing")
	await tap(KEY_UP)
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	axis(0, JOY_AXIS_TRIGGER_LEFT, 1.0)
	await frames(3)
	axis(0, JOY_AXIS_TRIGGER_LEFT, 0.0)
	await frames(3)
	check(menu.index == 5 and keys.button("lb") == "lt" and keys.button("lt") == "lb"
		and InputMap.action_get_events("modifier").any(func(e: InputEvent) -> bool: return e is InputEventJoypadMotion and e.axis == JOY_AXIS_TRIGGER_LEFT)
		and on_pad.call("brake", JOY_BUTTON_LEFT_SHOULDER), "a trigger and a bumper can trade places too")
	var pad_saved := Locker.new()
	pad_saved.path = SAVE
	check(pad_saved.load_file() and pad_saved.controls.button("x") == "rb" and pad_saved.controls.button("lb") == "lt"
		and pad_saved.controls.button("a") == "a", "moved buttons are saved")
	# A Skill Stick pad's own bindings follow the same trades.
	var seat := LocalPlayer.new(0, 0)
	seat.pro = true
	keys.set_button("l3", "r3")
	keys.apply()
	seat.bind_input()
	check(on_pad.call("seat0_hustle", JOY_BUTTON_RIGHT_STICK) and not on_pad.call("seat0_hustle", JOY_BUTTON_LEFT_STICK)
		and InputMap.action_get_events("seat0_vision").any(func(e: InputEvent) -> bool: return e is InputEventJoypadButton and e.button_index == JOY_BUTTON_LEFT_SHOULDER and e.device == 0),
		"a Skill Stick pad's hustle and vision follow the trades")
	seat.unbind_input()
	var wasd := LocalPlayer.new(1, LocalPlayer.WASD)
	wasd.bind_input()
	var wasd_shoot := []
	for event in InputMap.action_get_events("seat1_shoot"):
		wasd_shoot.append(event.physical_keycode)
	check(wasd_shoot == [KEY_SPACE] and InputMap.action_get_events("seat1_move_up").size() == 1, "the WASD player is bound to the standard keys while the chosen ones crowd the arrows")
	wasd.unbind_input()
	check("PASS|A   /   E" in "\n".join(FieldGuide.pages(false, keys)[2]) and "SHOOT|RB   /   Up" in "\n".join(FieldGuide.pages(false, keys)[3])
		and "MODIFIER|Hold LT" in "\n".join(FieldGuide.pages(false, keys)[1]), "the Field Guide follows the buttons as well")
	# A save that has two controls on one key, or two jobs on one button, starts over.
	var tangled := Controls.new()
	tangled.from_dict({"key_shoot": KEY_E, "pad_x": "rb"})
	check(not tangled.changed(), "a save with a key or a button doing two jobs is put back to the standard set")
	for i in 20:
		await tap(KEY_DOWN)
	check(menu.rows[menu.index] == "BACK", "down wraps to the end of the list")
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	check(not keys.changed() and menu.rows[3] == "SHOOT  •  POKE|X|key" and on_pad.call("shoot", JOY_BUTTON_X)
		and InputMap.action_get_events("move_up").size() == 4 and "back where the game" in menu.scout,
		"Reset to Defaults puts every key and button back")
	var back_home := Locker.new()
	back_home.path = SAVE
	check(back_home.load_file() and not back_home.controls.changed(), "and that is saved too")

	# Click › arrow on POND row (row 0 of the Game tab).
	await mouse_click(menu._hit_tabs[0].get_center())
	await frames(2)
	var pond_before: int = game._pond
	await mouse_click(menu._hit_right[0].get_center())
	await frames(3)
	check(game._pond == posmod(pond_before + 1, Pond.COUNT) and game.scenery.pond.id == game._pond,
		"clicking › arrow on Pond updates scenery live")
	await mouse_click(menu._hit_left[0].get_center())
	await frames(3)
	check(game._pond == pond_before, "clicking ‹ arrow on Pond steps back")

	# Toggle GAMEPAD layout (row 2) via arrow click.
	var pro_before: bool = game.roster.pro
	await mouse_click(menu._hit_right[2].get_center())
	await frames(2)
	check(game.roster.pro != pro_before and locker.pro == game.roster.pro,
		"clicking Gamepad arrow toggles Classic / Skill Stick")

	# Click directly at ~40% on the ON-ICE SFX slider bar (row 0 of the Sound tab).
	await mouse_click(menu._hit_tabs[2].get_center())
	await frames(2)
	check(menu.tab_index == 2 and menu.rows.size() == 5 and menu.rows[3].begins_with("ANNOUNCERS|"), "the Sound tab holds the four volumes")
	var slider_rect: Rect2 = menu._hit_slider[0]
	check(slider_rect.size.x > 50.0, "volume row exposes clickable slider hitbox")
	await mouse_click(Vector2(slider_rect.position.x + slider_rect.size.x * 0.4, slider_rect.get_center().y))
	await frames(2)
	check(is_equal_approx(locker.sfx_volume, 0.4) and menu.rows[0] == "ON-ICE SFX|40%",
		"clicking directly along volume bar jumps to clicked level")
	var reloaded := Locker.new()
	reloaded.path = SAVE
	check(reloaded.load_file() and reloaded.pro == locker.pro and is_equal_approx(reloaded.sfx_volume, 0.4),
		"Settings changes (Gamepad layout & audio) persist in locker.cfg")

	# Reset defaults and remove temp save.
	locker.sfx_volume = 1.0
	locker.pro = false
	game.roster.pro = false
	game.sound.apply_volumes(1.0, 1.0, 1.0)
	locker.path = ""
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))

	# Click top-right ‹ BACK pill to return to Title.
	check(menu._hit_back.size.x > 40.0, "sub-screens expose clickable ‹ BACK pill")
	await mouse_click(menu._hit_back.get_center())
	await frames(3)
	check(menu.page == Clubhouse.Page.TITLE and menu.index == 3, "clicking ‹ BACK pill returns to Title")

	# -------------------------------- 4. Tabbed Locker Room & Drag-to-Spin --
	await mouse_click(row_center(2)) # CLUBHOUSE
	await frames(3)
	check(menu.page == Clubhouse.Page.CLUBHOUSE, "clicking Clubhouse opens Clubhouse hub")
	await mouse_click(row_center(0)) # LOCKER ROOM
	await frames(6)
	check(menu.page == Clubhouse.Page.LOCKER and menu.tabs == ["PLAYER", "LOOK", "GEAR"] and menu.tab_index == 0,
		"Locker Room opens with 3 clickable tabs")

	# Confirm all SkaterLook.FIELDS are reachable across the 3 tabs with no duplicates.
	var seen_fields := {}
	for tab_i in 3:
		await mouse_click(menu._hit_tabs[tab_i].get_center())
		await frames(2)
		check(menu.tab_index == tab_i, "clicking Locker Room tab %d switches tab" % tab_i)
		for r in menu.rows:
			var lbl: String = str(r).split("|")[0]
			var field: String = game._locker_field_for(lbl)
			if field != "":
				seen_fields[field] = true
	check(seen_fields.size() == SkaterLook.FIELDS.size(),
		"all %d SkaterLook fields are covered across the 3 Locker Room tabs" % SkaterLook.FIELDS.size())

	# Test LB / RB gamepad tab switching.
	await hit(0, JOY_BUTTON_LEFT_SHOULDER)
	check(menu.tab_index == 1, "LB switches Locker Room tab left")
	await hit(0, JOY_BUTTON_RIGHT_SHOULDER)
	check(menu.tab_index == 2, "RB switches Locker Room tab right")

	# Drag left half of screen to spin the 3D skater!
	var doll_vis: SkaterVisual = game._model.get_node("Visual") as SkaterVisual
	var spin_start := doll_vis.spin
	await mouse_drag(Vector2(450, 540), 180.0, 6)
	check(absf(angle_difference(doll_vis.spin, spin_start)) > 0.35,
		"dragging on left side of Locker Room spins the 3D skater")

	# Right-click returns from Locker Room to Clubhouse in ATTRACT mode.
	await mouse_click(Vector2(400, 400), MOUSE_BUTTON_RIGHT)
	await frames(6)
	check(menu.page == Clubhouse.Page.CLUBHOUSE and game.mode == game.Mode.ATTRACT and game._model == null,
		"right-click backs out of Locker Room to Clubhouse scrimmage")

	# ------------------------ 5. Tabbed Team Builder & Q/E naming safety --
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	locker.path = SAVE
	await mouse_click(row_center(1)) # TEAM BUILDER
	await frames(6)
	check(menu.page == Clubhouse.Page.BUILDER, "clicking Team Builder opens Team Builder")
	await mouse_click(row_center(1)) # KEEP THIS TEAM
	await frames(3)
	check(menu.tabs == ["CLUB", "LINEUP"] and menu.naming(), "kept club shows CLUB and LINEUP tabs and focuses NAME")
	var club: CustomClub = locker.clubs[0]
	club.name = "ICE"
	game._builder_menu(1)
	await frames(2)
	# Typing Q and E while naming must type letters into club name, NOT switch tabs!
	var ev_q := InputEventKey.new()
	ev_q.keycode = KEY_Q
	ev_q.physical_keycode = KEY_Q
	ev_q.unicode = "q".unicode_at(0)
	ev_q.pressed = true
	Input.parse_input_event(ev_q)
	await frames(2)
	var ev_e := InputEventKey.new()
	ev_e.keycode = KEY_E
	ev_e.physical_keycode = KEY_E
	ev_e.unicode = "e".unicode_at(0)
	ev_e.pressed = true
	Input.parse_input_event(ev_e)
	await frames(2)
	check(menu.tab_index == 0 and club.name == "ICEQE",
		"typing Q and E while naming a club adds letters instead of switching tabs")
	# Clicking LINEUP tab works cleanly even while naming!
	await mouse_click(menu._hit_tabs[1].get_center())
	await frames(2)
	check(menu.tab_index == 1 and menu.rows[0].begins_with("STYLE|"),
		"clicking LINEUP tab switches Team Builder to Lineup")
	# Cleanup test custom team.
	locker.clubs.clear()
	Team.customs = locker.clubs
	locker.path = ""
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	await tap(KEY_ESCAPE)
	await frames(6)
	check(menu.page == Clubhouse.Page.CLUBHOUSE, "Esc leaves Team Builder back to Clubhouse")

	# -------------------------- 6. Clickable tabs on Trophies & Guide --
	await mouse_click(row_center(2)) # TROPHY CASE
	await frames(3)
	check(menu.page == Clubhouse.Page.TROPHIES and menu.tabs == ["PAGE 1", "PAGE 2"] and menu.tab_index == 0,
		"Trophy Case opens with 2 clickable tabs")
	await mouse_click(menu._hit_tabs[1].get_center())
	await frames(2)
	check(menu.tab_index == 1 and "2 OF 2" in menu.subtitle, "clicking Trophy Case tab 2 flips to page 2")
	await tap(KEY_ESCAPE)
	await tap(KEY_ESCAPE) # back to Title
	await frames(3)

	await mouse_click(row_center(1)) # PRACTICE
	await frames(3)
	await mouse_click(row_center(2)) # FIELD GUIDE
	await frames(3)
	check(menu.page == Clubhouse.Page.GUIDE and menu.tabs.size() == 5 and menu.tab_index == 0,
		"Field Guide opens with 5 clickable tabs")
	await mouse_click(menu._hit_tabs[4].get_center())
	await frames(2)
	check(menu.tab_index == 4 and menu.heading == "ARCADE RULES",
		"clicking ARCADE tab in Field Guide jumps straight to Arcade Rules")
	await tap(KEY_ESCAPE)
	await tap(KEY_ESCAPE) # back to Title
	await frames(3)

	# --------------------------- 7. Gamepad Left Stick menu navigation --
	axis(0, JOY_AXIS_LEFT_Y, 0.1)
	await frames(2)
	check(not menu._pad_hints, "stick drift leaves keyboard and mouse hints in place")
	var start_idx := menu.index
	axis(0, JOY_AXIS_LEFT_Y, 0.9)
	await frames(3)
	var after_push := menu.index
	await frames(6)
	var while_holding_short := menu.index
	axis(0, JOY_AXIS_LEFT_Y, 0.0)
	await frames(3)
	check(after_push == posmod(start_idx + 1, menu.rows.size()) and while_holding_short == after_push,
		"gamepad left stick moves menu selection with clean debounce")

	check(menu._pad_hints, "stick navigation displays gamepad prompts")
	await tap(KEY_UP)
	check(not menu._pad_hints, "keyboard navigation restores key hints")
	await hit(0, JOY_BUTTON_DPAD_DOWN)
	check(menu._pad_hints, "D-pad navigation displays gamepad prompts")
	await mouse_move(row_center(start_idx))
	check(not menu._pad_hints, "mouse navigation restores desktop prompts")

	# ------------------------------------------ 7b. On a Steam Deck --
	check(not Handheld.deck(game.steam) and not game._handheld, "a desk is not taken for a Steam Deck")
	check(not game.steam.on_deck() and not game.steam.show_keyboard(Rect2i(0, 0, 10, 10)),
		"with Steam not running, nothing is asked of it about a Deck or its keyboard")
	Handheld.forced = 1
	var rate_before: int = locker.frame_rate
	game._controls_pad = false
	game._greet_handheld(false)
	check(game._handheld and menu.on_pad() and game._controls_pad and locker.frame_rate == rate_before,
		"on a Deck the menus and the Controls tab show the pad first, and a save already played on keeps its frame rate")
	game._greet_handheld(true)
	check(locker.frame_rate == RenderScale.SCREEN and locker.large_hud,
		"a new save on a Deck aims for its screen's own refresh rate and draws the HUD a size up")
	locker.large_hud = false
	game._join_menu(0)
	await frames(3)
	var field: Rect2i = menu.field_rect()
	check(menu.naming() and field.size.x > root.size.x / 4 and field.size.y > 0 and Rect2i(Vector2i.ZERO, root.size).encloses(field),
		"the row a code is typed in says where it sits in the window, for Steam's keyboard to stay clear of")
	check(game._keyboard_up, "Steam's keyboard is asked for while the code row is being typed in")
	await tap(KEY_DOWN)
	await frames(2)
	check(not game._keyboard_up, "and sent away when the row is left")
	Handheld.forced = -1
	game._greet_handheld(false)
	game._controls_pad = false
	locker.frame_rate = rate_before
	check(not game._handheld, "the stand-in for a Deck is put away again")

	# ------------------------------ 7c. Find a Game, on a pretend Steam --
	var pretend: RefCounted = SteamSuite.Stand.new()
	game.steam.stand_in(pretend)
	var listed := {"whh_game": SteamBridge.LOBBY_VALUE_GAME, "whh_v": str(NetSession.VERSION), "whh_open": "1", "whh_state": "lobby"}
	pretend.add(2, 1, 4, listed.merged({"whh_title": "Gordie", "whh_pond": "Mud Lake"}, true))
	var under_way: int = pretend.add(3, 3, 4, listed.merged({"whh_title": "Wayne", "whh_state": "playing"}, true))
	pretend.add(4, 4, 4, listed.merged({"whh_title": "Full house"}, true))
	game._online_lan = false
	game._online_note = ""
	game._online_menu(0)
	await frames(2)
	check(menu.page == Clubhouse.Page.ONLINE and menu.rows == ["HOST A GAME", "FIND A GAME", "JOIN WITH A CODE", "BACK"],
		"with Steam running, Online Play offers to find a game")
	await tap(KEY_DOWN)
	check(menu.scout.begins_with("FIND A GAME|"), "and says what that is")
	pretend.silent = true
	await tap(KEY_ENTER)
	check(menu.heading == "FIND A GAME" and menu.rows == ["REFRESH", "BACK"] and "Looking" in menu.subtitle,
		"Find a Game asks Steam, and says it is looking")
	pretend.silent = false
	await frames(3)
	check(menu.rows == ["JOIN GORDIE|1 / 4  •  IN THE LOBBY  •  MUD LAKE", "JOIN WAYNE|3 / 4  •  PLAYING", "REFRESH", "BACK"]
		and menu.subtitle.begins_with("2 open games") and menu.index == 0,
		"each open game is a row: whose it is, how many are in, whether it is being played, and where (%s)" % [menu.rows])
	pretend.silent = true
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	check(menu.heading == "CONNECTING" and menu.rows == ["CANCEL"] and menu.subtitle == "Joining the game…"
		and game.net.role == NetSession.Role.CLIENT and game.steam._pending_lobby == under_way, "choosing a game being played joins it")
	await tap(KEY_ESCAPE)
	check(menu.heading == "FIND A GAME" and not game.net.active(), "backing out of the wait returns to the list")
	pretend.silent = false
	await frames(3)
	check(menu.rows.size() == 4 and pretend.lobbies[under_way].members == 3, "and takes no place in the game that was backed out of")
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	await frames(3)
	check(menu.heading == "FIND A GAME" and "Steam networking" in menu.subtitle and not game.net.active(),
		"a game that cannot be reached is said so, back on the list (%s)" % menu.subtitle)
	await tap(KEY_ESCAPE)
	check(menu.heading == "ONLINE PLAY" and menu.index == 1, "Esc leaves the list for Online Play")

	# A host on Steam chooses who the lobby is open to.
	game._net_host(true)
	check(menu.page == Clubhouse.Page.NET_LOBBY and not menu.rows.any(func(r: String) -> bool: return r.begins_with("OPEN TO|")),
		"a LAN lobby is not offered to strangers")
	var hosted: int = pretend.add(pretend.me, 1, 4, {})
	game.steam.lobby_id = hosted
	game.steam.is_lobby_host = true
	game.net.reach = "steam"
	game._net_lobby(0)
	var open_row := menu.rows.find("OPEN TO|INVITES & CODE")
	check(open_row >= 0 and menu.rows[open_row + 1] == "DROP THE PUCK", "a Steam lobby starts out for invited friends and the code only")
	game._net_lobby(open_row)
	await tap(KEY_RIGHT)
	var said: Dictionary = pretend.lobbies[hosted].data
	check(game.net.open and menu.rows[open_row] == "OPEN TO|ANYONE" and "Find a Game" in menu.subtitle
		and said.get("whh_open") == "1" and said.get("whh_title") != "" and said.get("whh_pond") == Pond.title(game._pond),
		"opened to anyone, it is listed under its host's name and pond (%s)" % [said])
	await tap(KEY_LEFT)
	check(not game.net.open and menu.rows[open_row] == "OPEN TO|INVITES & CODE" and said.get("whh_open") == "0", "and closed again, it is taken out")
	game._net_leave()
	game.steam.stand_in(null)
	game._online_note = ""
	game._online_menu(0)
	check(not game.steam.active() and menu.heading == "LAN PLAY" and not pretend.lobbies.has(hosted),
		"with the pretend Steam put away, Online Play is LAN Play again")

	# --------------------------- 8. Pause Settings omits Pond cleanly --
	game._start(game.Mode.FREE_SKATE)
	await frames(6)
	await tap(KEY_ESCAPE)
	check(paused and menu.page == Clubhouse.Page.PAUSE, "Esc pauses Free Skate")
	await mouse_click(row_center(3)) # SETTINGS
	await frames(3)
	check(menu.page == Clubhouse.Page.SETTINGS and menu.tab_index == 0 and menu.rows.size() == 4 and menu.rows[0].begins_with("CAMERA|")
		and menu.rows[1].begins_with("GAMEPAD|"), "Pause Settings omits Pond while keeping Camera and Gamepad layout")
	await tap(KEY_DOWN)
	await tap(KEY_DOWN)
	await tap(KEY_RIGHT)
	await frames(2)
	check(menu.rows[2] == "HUD SIZE|LARGE" and locker.large_hud and is_equal_approx(root.content_scale_factor, Hud.LARGE),
		"HUD Size on Large draws everything outside the menus a size up")
	var kept := Locker.new()
	kept.path = SAVE
	kept.large_hud = true
	var back := Locker.new()
	back.path = SAVE
	check(kept.save() and back.load_file() and back.large_hud, "and a save keeps the choice")
	var hud_now: Hud = game.hud
	hud_now.set_help("SHOOT X    PASS A    HUSTLE RT    VISION L3    PAUSE & GUIDE Start    HIDE H")
	if not hud_now._help_box.visible:
		hud_now.toggle_help()
	hud_now.show_chyron("DAVE", "A long line from the booth, the kind that runs most of the way across a small screen before it is done.")
	await frames(4)
	check(hud_now._help_box.visible and hud_now._chyron.visible
		and not hud_now._help_box.get_global_rect().intersects(hud_now._chyron.get_global_rect()),
		"the control hints step up over a caption they would otherwise sit on")
	hud_now.toggle_help()
	await tap(KEY_RIGHT)
	await frames(2)
	check(menu.rows[2] == "HUD SIZE|NORMAL" and is_equal_approx(root.content_scale_factor, 1.0), "and Normal puts it back")
	await tap(KEY_UP)
	await tap(KEY_UP)
	await tap(KEY_E)
	check(menu.tab_index == 1 and menu.rows[1] == "RESOLUTION|AUTO" and "RUN BENCHMARK" not in menu.rows and "RESTART NOW" not in menu.rows
		and menu.rows.size() == 7, "and its Picture tab leaves out the benchmark and the restart, which are not for mid-game")
	await mouse_click(menu._hit_back.get_center())
	await frames(2)
	check(menu.page == Clubhouse.Page.PAUSE, "‹ BACK pill from Pause Settings returns to Pause")

	# Mixed crest and initial badges must leave the clock centred.
	await tap(KEY_ESCAPE)
	game._start(game.Mode.GAME, false)
	await frames(8)
	var hud: Hud = game.hud
	var loons := Team.loons()
	var visitors := Team.walleyes()
	visitors.name = "NORTH STARS"
	visitors.score = 12
	hud.set_scoreboard(loons, visitors)
	hud.set_clock(5.4, false)
	await frames(5)
	check(hud._home_chip.size.x == hud._away_chip.size.x and hud._home_chip.size.x > 40,
		"crest and initial badges take up equal space")
	check(absf(hud._clock.get_global_rect().get_center().x - hud._root.size.x / 2) < 1.5,
		"long club names and two-digit scores keep the clock centred")
	var clutch_width := hud._clock.size.x
	hud.set_clock(70.0, false)
	await frames(4)
	check(is_equal_approx(clutch_width, hud._clock.size.x), "tenths display does not shift the scoreboard")
	check(int(ProjectSettings.get_setting("display/window/size/mode")) == Window.MODE_FULLSCREEN,
		"game is configured to launch in fullscreen by default")

	print("MENU UX REGRESSION failures=", failed)
	quit(int(failed > 0))
