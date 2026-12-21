extends SceneTree
## The picture-size governor (src/rink/render_scale.gd), driven by pretend
## graphics chips: each costs a fixed number of milliseconds a frame plus so
## many for every million pixels drawn. Checks that it settles on a steady
## frame rate the screen can show, never below the smallest picture allowed,
## and that it does not hunt back and forth.
## godot --headless --path . --script src/dev/render_scale_regression.gd

const RETINA_ULTRAWIDE := Vector2i(5120, 2160)
const RETINA_LAPTOP := Vector2i(2880, 1800)
const HD := Vector2i(1920, 1080)

var failed := 0


func check(ok: bool, what: String) -> void:
	if not ok:
		failed += 1
	print("PASS  " if ok else "FAIL  ", what)


## Play `seconds` on a chip. `busy` is a spell, in seconds from and to, when
## everything costs half as much again. `chosen` is the Resolution slider, 0
## for Auto. Returns where the governor ended up.
func play(size: Vector2i, refresh: float, fixed: float, per_million: float, seconds := 60.0, busy := Vector2(-1, -1), chosen := 0.0) -> Dictionary:
	var governor := RenderScale.new()
	governor.begin(size, refresh)
	governor.choose(chosen)
	var rng := RandomNumberGenerator.new()
	rng.seed = 612
	var millions := size.x * size.y / 1000000.0
	var tick := 1000.0 / refresh
	var out := {"changes": 0, "late": 0, "last_change": 0.0, "smallest": 1.0, "largest": 0.0, "before_busy": 1.0}
	var clock := 0.0
	while clock < seconds:
		var heavy := 1.5 if clock >= busy.x and clock < busy.y else 1.0
		var took := (fixed + per_million * millions * governor.scale * governor.scale) * heavy * rng.randf_range(0.96, 1.04)
		# The scoreboard and the copy to the screen, which the chip's figure leaves out.
		var whole := took + 0.16 * millions * rng.randf_range(0.8, 1.2)
		var shown := maxf(governor.frame_time(), ceilf(whole / tick) * tick)
		if whole > governor.frame_time() and clock > seconds - 20.0:
			out.late += 1
		if clock < busy.x:
			out.before_busy = governor.scale
		if governor.advance(shown / 1000.0, took):
			out.changes += 1
			out.last_change = clock
		out.smallest = minf(out.smallest, governor.scale)
		out.largest = maxf(out.largest, governor.scale)
		clock += shown / 1000.0
	out.scale = governor.scale
	out.rate = governor.frame_rate()
	out.rows = size.y * governor.scale
	return out


func _init() -> void:
	# A chip with time to spare draws every pixel at the screen's full rate.
	var fast := play(RETINA_LAPTOP, 60, 2.0, 1.2)
	check(is_equal_approx(fast.scale, 1.0) and is_equal_approx(fast.rate, 60.0) and fast.late == 0,
		"a fast chip settles at full size and 60 (scale %.2f at %.0f)" % [fast.scale, fast.rate])
	check(fast.last_change < 15.0, "and gets there within 15 seconds (%.1f)" % fast.last_change)

	# A 120 Hz screen is held to 60 rather than giving up sharpness for 120.
	var pro := play(Vector2i(3456, 2234), 120, 2.0, 1.25)
	check(is_equal_approx(pro.rate, 60.0) and pro.scale > 0.95, "a 120 Hz screen is run at 60, sharp (scale %.2f at %.0f)" % [pro.scale, pro.rate])

	# The Mac mini this was tuned on: a 75 Hz Retina ultrawide.
	var balanced := play(RETINA_ULTRAWIDE, 75, 8.5, 5.0)
	check(is_equal_approx(balanced.rate, 37.5) and balanced.late == 0,
		"the Balanced picture on a 75 Hz Retina ultrawide locks to 37.5 (%.1f, %d late)" % [balanced.rate, balanced.late])
	check(balanced.rows >= RenderScale.SHARP_ROWS, "and keeps at least %d rows (%.0f)" % [RenderScale.SHARP_ROWS, balanced.rows])
	var performance := play(RETINA_ULTRAWIDE, 75, 4.9, 2.0)
	check(is_equal_approx(performance.rate, 75.0) and performance.late == 0 and performance.rows >= RenderScale.SHARP_ROWS,
		"the Performance picture there holds 75 (%.1f at %.0f rows)" % [performance.rate, performance.rows])

	# A plain 1080p screen has no pixels to spare: it is never drawn soft.
	var hd := play(HD, 60, 6.8, 5.0)
	check(hd.smallest >= 0.83 and hd.late == 0, "a 1080p screen never drops below 900 rows (smallest scale %.2f)" % hd.smallest)

	# An older laptop gives up frame rate before the picture turns to mush.
	var old := play(RETINA_LAPTOP, 60, 15.0, 9.8)
	check(is_equal_approx(old.rate, 30.0) and old.rows >= RenderScale.SHARP_ROWS and old.late == 0,
		"an older laptop settles at 30 with a sharp picture (%.0f at %.0f rows)" % [old.rate, old.rows])

	# A chip that cannot keep up at all bottoms out instead of shrinking forever.
	var hopeless := play(Vector2i(2560, 1600), 60, 30.0, 12.0)
	check(is_equal_approx(hopeless.rate, 30.0) and hopeless.rows >= RenderScale.FEWEST_ROWS - 1.0 and hopeless.changes <= 6,
		"a hopeless chip stops at the smallest picture (%.0f rows at %.0f, %d changes)" % [hopeless.rows, hopeless.rate, hopeless.changes])

	# Nothing here should still be hunting once it has settled.
	for chip: Array in [[RETINA_ULTRAWIDE, 75, 8.5, 5.0], [RETINA_ULTRAWIDE, 75, 5.6, 2.2], [RETINA_ULTRAWIDE, 75, 9.6, 5.6],
			[RETINA_LAPTOP, 60, 7.6, 5.0], [RETINA_LAPTOP, 60, 11.0, 7.2], [Vector2i(3840, 2160), 60, 4.0, 2.5]]:
		var long := play(chip[0], chip[1], chip[2], chip[3], 600.0)
		check(long.changes <= 12 and long.late <= 2,
			"%dx%d at %d Hz, %.1f + %.1f ms: %d changes and %d late frames in ten minutes" % [chip[0].x, chip[0].y, chip[1], chip[2], chip[3], long.changes, long.late])

	# A heavy half minute shrinks the picture, and it comes back afterwards.
	var spell := play(Vector2i(3840, 2160), 60, 4.0, 2.5, 240.0, Vector2(60, 90))
	check(spell.smallest < spell.before_busy - 0.02, "a heavy spell shrinks the picture (%.2f to %.2f)" % [spell.before_busy, spell.smallest])
	check(spell.scale >= spell.before_busy - 0.03 and is_equal_approx(spell.rate, 60.0) and spell.late == 0,
		"and it grows back once the spell passes (%.2f at %.0f)" % [spell.scale, spell.rate])

	# The first guess, before anything is measured, is about a 1080p picture.
	var opening := RenderScale.new()
	opening.begin(RETINA_ULTRAWIDE, 75)
	var drawn := RETINA_ULTRAWIDE.x * RETINA_ULTRAWIDE.y * opening.scale * opening.scale
	check(drawn > 1.8e6 and drawn < 2.4e6, "opens at about a 1080p picture's worth of pixels (%.1f million)" % (drawn / 1e6))
	opening.begin(HD, 60)
	check(is_equal_approx(opening.scale, 1.0), "and at full size in a 1080p window")

	# The Resolution slider holds the size the player picked and leaves only
	# the frame rate to settle.
	var every_pixel := play(RETINA_ULTRAWIDE, 75, 8.5, 5.0, 60.0, Vector2(-1, -1), 1.0)
	check(is_equal_approx(every_pixel.smallest, 1.0) and is_equal_approx(every_pixel.rate, 25.0) and every_pixel.changes <= 3,
		"100%% on a chip that cannot keep up stays at every pixel and drops to the lowest steady rate (%.2f at %.0f)" % [every_pixel.smallest, every_pixel.rate])
	var strong := play(Vector2i(3840, 2160), 60, 1.6, 0.9, 60.0, Vector2(-1, -1), 1.0)
	check(is_equal_approx(strong.smallest, 1.0) and is_equal_approx(strong.rate, 60.0) and strong.late == 0 and strong.changes == 0,
		"100%% on a strong card is every pixel at the full 60 with nothing to settle (%d changes)" % strong.changes)
	var eighty := play(Vector2i(3840, 2160), 60, 4.0, 2.5, 120.0, Vector2(-1, -1), 0.8)
	check(is_equal_approx(eighty.smallest, 0.8) and is_equal_approx(eighty.largest, 0.8) and is_equal_approx(eighty.rate, 30.0) and eighty.late == 0,
		"80%% where only 64%% fits at 60 is held, at a steady 30 (%.2f to %.2f at %.0f)" % [eighty.smallest, eighty.largest, eighty.rate])
	var half := play(RETINA_ULTRAWIDE, 75, 4.9, 2.0, 60.0, Vector2(-1, -1), 0.5)
	check(is_equal_approx(half.smallest, 0.5) and is_equal_approx(half.largest, 0.5) and is_equal_approx(half.rate, 75.0),
		"50%% on a chip with time for it runs at the full 75 (%.0f)" % half.rate)
	# A heavy spell at a chosen size costs frame rate, never pixels, and the rate comes back.
	var held := play(Vector2i(3840, 2160), 60, 3.0, 1.2, 240.0, Vector2(60, 90), 1.0)
	check(is_equal_approx(held.smallest, 1.0) and is_equal_approx(held.rate, 60.0) and held.late == 0,
		"a heavy spell at 100%% never shrinks the picture, and 60 returns after it (%.2f at %.0f)" % [held.smallest, held.rate])
	# Back to Auto starts the measuring over, and a capture ignores the slider.
	var back := RenderScale.new()
	back.begin(RETINA_ULTRAWIDE, 75)
	var auto_start := back.scale
	back.choose(1.0)
	check(is_equal_approx(back.scale, 1.0) and back.drawn() == RETINA_ULTRAWIDE, "choosing 100% takes effect at once")
	back.choose(0.0)
	check(is_equal_approx(back.scale, auto_start) and is_zero_approx(back.chosen), "Auto goes back to the opening size and measures again")
	var capture := RenderScale.new()
	capture.hold(1.0)
	capture.choose(0.5)
	check(is_equal_approx(capture.scale, 1.0), "a capture or a test keeps its own size whatever the slider says")

	# A loading hitch or pause says nothing about the scene and must not shrink
	# anything or wear down the anti-hunting backoff timers.
	var hitch := RenderScale.new()
	hitch.begin(HD, 60)
	var moved := false
	for i in 400:
		moved = hitch.advance(0.5 if i % 40 == 0 else 1.0 / 60.0, 6.0) or moved
	check(not moved and is_equal_approx(hitch.scale, 1.0), "half-second hitches on a fast chip change nothing")

	var paused := RenderScale.new()
	paused.begin(RETINA_ULTRAWIDE, 75)
	paused._patience = 30.0
	paused._since_grow = 1.0
	paused.advance(120.0, 2.0)
	check(is_equal_approx(paused._since_grow, 1.0) and is_equal_approx(paused._patience, 30.0),
		"a long pause does not wear down backoff or anti-hunting timers")

	# reassess() clears backoff after a preset change so a lighter scene recovers right away.
	paused.reassess()
	check(is_equal_approx(paused._patience, RenderScale.GROW_AFTER),
		"reassess resets backoff so switching to a lighter preset recovers promptly")

	# On a 120 Hz screen, held == 2 at _step == 0 even at 100% scale, so the cap stays active.
	var promo := RenderScale.new()
	promo.begin(Vector2i(3456, 2234), 120)
	promo.choose(1.0)
	check(promo._steps[promo._step] == 2 and is_equal_approx(promo.frame_rate(), 60.0),
		"a 120 Hz screen keeps its 60 FPS cadence step even at 100% resolution")

	print("RENDER SCALE REGRESSION failures=", failed)
	quit(1 if failed > 0 else 0)
