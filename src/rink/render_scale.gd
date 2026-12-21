class_name RenderScale
extends RefCounted
## Decides how many pixels the pond is drawn with, and how often.
##
## A Retina screen has four times the pixels of the same screen at 1x, and
## every reflection, shadow and fog pass is paid for per pixel. Drawing all of
## them is more than a laptop graphics chip can do sixty times a second. So
## the 3D picture is drawn smaller than the window and enlarged to fit, while
## the scoreboard and the menus keep the screen's full sharpness.
##
## How much smaller is measured, not guessed. The graphics chip reports how
## long each frame took. When that runs past the time a frame has, the picture
## shrinks a step; when there is time to spare, it grows back. A fast Mac ends
## up at the screen's own resolution and a slow one stays smooth.
##
## A screen can only show a new frame on one of its refreshes, so the steady
## frame rates are its refresh rate divided by 1, 2, 3 and so on. Missing one
## now and then is what makes a game stutter. If the full rate would need a
## picture too soft to enjoy, the next rate down is used, at a sharper picture.
##
## The Resolution slider in Settings overrides the size: a player with a fast
## graphics card, or one who would rather have every pixel than every frame,
## picks a share of the window and it is held there. The frame rate still
## settles on the fastest steady one that size allows.

## There is no point trading pixels for more frames a second than this.
const TOP_RATE := 75.0
const LOWEST_RATE := 24.0
## Before the picture gets smaller than this, drop to the next frame rate.
const SHARP_ROWS := 900.0
const SHARP := 0.42
## The smallest the picture may get at the lowest frame rate.
const FEWEST_ROWS := 720.0
const SMALLEST := 0.33
## Where to begin before anything is measured: about a 1080p picture's worth.
const OPENING_PIXELS := 1920.0 * 1080.0
## Shrink when a frame takes more than this share of its time, and grow only
## into this much.
const TOO_SLOW := 0.90
const COMFORTABLE := 0.78
## The chip's figure leaves out the scoreboard and the copy to the screen, so
## frames that arrive a refresh late are counted too. This share of them, while
## the chip is at least this busy, also means the picture is too big.
const LATE_SHARE := 0.1
const BUSY := 0.7
## Half the window each way is one drawn pixel for every four on a Retina
## screen, which enlarges cleanly. Step up to it into less spare time than any
## other size needs, and hold it unless a frame is nearly late.
const HALF := 0.5
const NEAR_HALF := 0.045
const HALF_FITS := 0.88
const HALF_TOO_SLOW := 0.97
## Seconds over the line before shrinking, and under it before growing.
const SHRINK_AFTER := 0.35
const GROW_AFTER := 1.5
const LONGEST_WAIT := 60.0

## The share of the window's width and height being drawn, 0..1.
var scale := 1.0
## The size picked on the Resolution slider, or 0 to fit it to the frame time.
## Set it with choose().
var chosen := 0.0
## Set by `--render-scale=`, a capture or a test: hold one scale and leave the
## frame rate alone. This wins over the slider.
var pinned := false
## Enlarge with the sharpening filter. Off for the Performance picture, where
## the two milliseconds it takes on a 5K window are better spent on frames.
var sharpen := true:
	set(value):
		sharpen = value
		if _viewport != null:
			_apply()

var _viewport: Viewport
var _upscaler := Viewport.SCALING_3D_MODE_BILINEAR
var _refresh := 60.0
var _steps: Array[int] = [1]   ## refreshes a frame may be shown for, fastest first
var _step := 0
var _cap := 0                  ## the frame rate cap set here, 0 for none
var _size := Vector2i(1920, 1080)
var _screen := -1
var _measuring := false
var _load := 0.0               ## smoothed milliseconds of graphics work a frame
var _late := 0.0               ## share of recent frames that missed their refresh
var _ticked := 0               ## the clock at the last frame, in microseconds
var _over := 0.0
var _under := 0.0
var _settle := 0               ## frames to ignore after a change
var _patience := GROW_AFTER
var _since_grow := INF
var _since_faster := INF


func setup(viewport: Viewport) -> void:
	_viewport = viewport
	var device := RenderingServer.get_rendering_device()
	if device != null and device.has_feature(RenderingDevice.SUPPORTS_METALFX_SPATIAL):
		_upscaler = Viewport.SCALING_3D_MODE_METALFX_SPATIAL
	elif device != null:
		_upscaler = Viewport.SCALING_3D_MODE_FSR
	# A movie capture or a test wants every run to draw the same picture.
	if device == null or OS.has_feature("movie") or "--script" in OS.get_cmdline_args():
		hold(1.0)
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--render-scale="):
			hold(float(arg.trim_prefix("--render-scale=")))
	if pinned:
		return
	_screen = DisplayServer.window_get_current_screen()
	begin(_window_size(), DisplayServer.screen_get_refresh_rate())
	RenderingServer.viewport_set_measure_render_time(_viewport.get_viewport_rid(), true)
	_measuring = true
	if not _viewport.size_changed.is_connected(_on_resized):
		_viewport.size_changed.connect(_on_resized)
	_apply()


## Stop adapting, and draw this share of the window from here on.
func hold(fixed: float) -> void:
	pinned = true
	scale = clampf(fixed, 0.1, 1.0)
	if _viewport != null:
		if _viewport.size_changed.is_connected(_on_resized):
			_viewport.size_changed.disconnect(_on_resized)
		if _measuring:
			_measuring = false
			RenderingServer.viewport_set_measure_render_time(_viewport.get_viewport_rid(), false)
		_apply()


## Draw this share of the window each way because the player asked for it, or
## pass 0 to go back to fitting the picture to the frame time.
func choose(share: float) -> void:
	share = 0.0 if share <= 0.0 else clampf(share, 0.25, 1.0)
	if is_equal_approx(share, chosen):
		return
	chosen = share
	if pinned:
		return
	if chosen > 0.0:
		# Keep the frame rate in use as the first guess for the new size.
		scale = chosen
		_patience = GROW_AFTER
		_changed()
	else:
		var refresh := DisplayServer.screen_get_refresh_rate() if _viewport != null else _refresh
		begin(_window_size() if _viewport != null else _size, refresh)
	if _viewport != null:
		_apply()


## Re-measure from scratch after the graphics preset or pond changes so a
## lighter scene recovers right away instead of waiting out an old backoff.
func reassess() -> void:
	if pinned:
		return
	_patience = GROW_AFTER
	_since_grow = INF
	_since_faster = INF
	if _viewport != null:
		_sync_display()
	_changed()
	if _viewport != null:
		_apply()


## Start over for a window of `size` real pixels on a screen that refreshes
## `refresh` times a second.
func begin(size: Vector2i, refresh: float) -> void:
	_step = 0
	_measure_screen(size, refresh)
	scale = _snap(clampf(sqrt(OPENING_PIXELS / maxf(1.0, _pixels())), _floor(), _ceiling()))
	_patience = GROW_AFTER
	_changed()


## Call once a frame.
func tick() -> void:
	if pinned or _viewport == null:
		return
	var cur_screen := DisplayServer.window_get_current_screen()
	if cur_screen != _screen:
		_screen = cur_screen
		if _sync_display():
			_changed()
			_apply()
			return
	# The real clock, not the game's: a late frame has to show up as late.
	var now := Time.get_ticks_usec()
	var dt := (now - _ticked) / 1000000.0 if _ticked > 0 else 1.0
	_ticked = now
	if advance(dt, RenderingServer.viewport_get_measured_render_time_gpu(_viewport.get_viewport_rid())):
		_apply()


## One frame took `took` milliseconds of graphics work. Returns true if the
## scale or the frame rate changed. Kept apart from the engine so the test
## suite can drive it with a pretend graphics chip.
func advance(dt: float, took: float) -> bool:
	if _settle > 0 or dt > 0.1 or took <= 0.0:
		# A loading hitch, a pause or the frame after a change says nothing
		# about the scene and must not run down the backoff timers either.
		_settle = maxi(0, _settle - 1)
		return false
	_since_grow += dt
	_since_faster += dt
	_load = took if _load <= 0.0 else lerpf(_load, took, 1.0 - exp(-dt / 0.25))
	var allowed := frame_time()
	var missed := 1.0 if dt * 1000.0 > allowed + 500.0 / _refresh else 0.0
	_late = lerpf(_late, missed, 1.0 - exp(-dt / 0.5))
	var slow := HALF_TOO_SLOW if is_equal_approx(scale, HALF) else TOO_SLOW
	if _load > allowed * slow or (_late > LATE_SHARE and _load > allowed * BUSY):
		_under = 0.0
		_over += dt
		if _over < SHRINK_AFTER:
			return false
		if scale > _floor() + 0.001:
			# Growing was a mistake if it had to be undone at once: wait longer next time.
			if _since_grow < 6.0:
				_patience = minf(_patience * 2.0, LONGEST_WAIT)
			return _resize(clampf(allowed * COMFORTABLE / _load, 0.5, 0.9))
		if _step < _steps.size() - 1 and _over >= SHRINK_AFTER * 3.0:
			# As small as it should go and still late: show each frame for longer.
			if _since_faster < 20.0:
				_patience = minf(_patience * 2.0, LONGEST_WAIT)
			_step += 1
			return _changed()
	elif _load < allowed * COMFORTABLE * 0.88:
		_over = 0.0
		_under += dt
		if _under < _patience:
			return false
		if _step > 0 and _fits_faster():
			_step -= 1
			_since_faster = 0.0
			scale = clampf(scale * sqrt(_pixels_for(frame_time() * COMFORTABLE / _load)), _floor(), _ceiling())
			return _changed()
		if scale < _ceiling() - 0.001:
			_since_grow = 0.0
			return _resize(clampf(allowed * COMFORTABLE / _load, 1.0, 1.6))
	elif chosen <= 0.0 and scale < HALF and _load * _cost_of(HALF * HALF / (scale * scale)) < allowed * HALF_FITS:
		_over = 0.0
		_under += dt
		if _under >= _patience:
			_since_grow = 0.0
			scale = HALF
			return _changed()
	else:
		_over = 0.0
		_under = 0.0
		if _since_grow > 90.0 and _since_faster > 90.0:
			_patience = GROW_AFTER
	return false


## Milliseconds a frame has at the frame rate in use.
func frame_time() -> float:
	return 1000.0 * _steps[_step] / _refresh


## Frames a second being aimed for.
func frame_rate() -> float:
	return _refresh / _steps[_step]


## The size the pond is being drawn at, in pixels.
func drawn() -> Vector2i:
	var window := _window_size() if _viewport != null else _size
	return Vector2i((Vector2(window) * scale).round())


## Work out the steady frame rates of a screen, and the smallest picture for
## a window this size.
func _measure_screen(size: Vector2i, refresh: float) -> void:
	_size = size
	_refresh = refresh if refresh > 1.0 else 60.0
	_steps.clear()
	var held := 1
	while _refresh / held >= LOWEST_RATE or _steps.is_empty():
		if _refresh / held <= TOP_RATE + 0.5:
			_steps.append(held)
		held += 1
	_step = clampi(_step, 0, _steps.size() - 1)


## Would the next frame rate up hold at a picture worth having, or at the
## size the player picked?
func _fits_faster() -> bool:
	var faster := 1000.0 * _steps[_step - 1] / _refresh
	var share := _pixels_for(faster * COMFORTABLE / _load)
	var least := chosen if chosen > 0.0 else minf(1.0, _sharp_floor() * 1.08)
	return share > 0.0 and scale * sqrt(share) >= least


## Only part of a frame's work depends on how many pixels are drawn; the
## shadows and the copy to the screen cost the same at any size. Reckoning on
## half: what a frame costs with `pixels` times as many of them...
func _cost_of(pixels: float) -> float:
	return 0.5 + 0.5 * pixels


## ...and how many times the pixels a frame can have for `cost` times the work.
func _pixels_for(cost: float) -> float:
	return 2.0 * cost - 1.0


## Change the number of pixels drawn by `ratio`. Only part of a frame's work
## depends on the pixel count, so this always moves a little less far than
## asked, and settles from the safe side.
func _resize(ratio: float) -> bool:
	var next := scale * sqrt(ratio)
	if is_equal_approx(scale, HALF):
		# Leaving the half mark: go far enough not to be pulled straight back.
		next = minf(next, HALF - NEAR_HALF) if ratio < 1.0 else maxf(next, HALF + NEAR_HALF)
	next = clampf(next, _floor(), _ceiling())
	if not is_equal_approx(scale, HALF):
		next = _snap(next)
	_over = 0.0
	_under = 0.0
	if is_equal_approx(next, scale):
		return false
	scale = next
	return _changed()


func _changed() -> bool:
	_load = 0.0
	_late = 0.0
	_over = 0.0
	_under = 0.0
	_settle = 3
	return true


func _snap(value: float) -> float:
	return HALF if chosen <= 0.0 and absf(value - HALF) < NEAR_HALF and _floor() <= HALF else value


func _apply() -> void:
	_viewport.scaling_3d_mode = _upscaler if sharpen and scale < 0.999 else Viewport.SCALING_3D_MODE_BILINEAR
	_viewport.scaling_3d_scale = scale
	# Detail levels are chosen for the window's pixels. Fewer are being drawn,
	# so a coarser level is still exact.
	_viewport.mesh_lod_threshold = clampf(1.0 / scale, 1.0, 3.0)
	# Hold the frame rate chosen, or frames arrive early on some refreshes
	# and late on others. Any held > 1 cadence (including 60 FPS on a 120 Hz
	# ProMotion screen) must stay capped even at 100% scale.
	# The cap sits a shade above the rate so the screen's refresh sets the pace.
	var held := _steps[_step]
	var cap := ceili(_refresh / held * 1.03) if held > 1 and not pinned else 0
	if cap != _cap:
		# Only ever undo a cap set here: a test may have set one of its own.
		_cap = cap
		Engine.max_fps = cap


func _sync_display() -> bool:
	var refresh := DisplayServer.screen_get_refresh_rate()
	var valid := refresh if refresh > 1.0 else 60.0
	if is_equal_approx(valid, _refresh):
		return false
	_measure_screen(_window_size(), valid)
	return true


func _on_resized() -> void:
	if pinned:
		return
	# Keep drawing about as many pixels as before in the new window.
	var before := _pixels()
	_screen = DisplayServer.window_get_current_screen()
	_measure_screen(_window_size(), DisplayServer.screen_get_refresh_rate())
	scale = _snap(clampf(scale * sqrt(before / maxf(1.0, _pixels())), _floor(), _ceiling()))
	_changed()
	_apply()


## The window's size in real pixels, which on a Retina screen is twice its
## size in points each way.
func _window_size() -> Vector2i:
	var window := _viewport as Window
	return window.size if window != null else Vector2i(_viewport.get_visible_rect().size)


func _pixels() -> float:
	return float(_size.x) * float(_size.y)


func _sharp_floor() -> float:
	return clampf(SHARP_ROWS / maxf(1.0, float(_size.y)), SHARP, 1.0)


## The largest scale: every pixel, unless the player picked a size.
func _ceiling() -> float:
	return chosen if chosen > 0.0 else 1.0


## The smallest scale at this frame rate. Only the lowest rate goes all the way down.
func _floor() -> float:
	if chosen > 0.0:
		return chosen
	if _step < _steps.size() - 1:
		return _sharp_floor()
	return clampf(FEWEST_ROWS / maxf(1.0, float(_size.y)), SMALLEST, 1.0)
