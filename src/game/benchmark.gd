class_name Benchmark
extends Node
## The benchmark from Settings: times each preset this renderer can draw, on
## the pond behind the menus, and says which one fits this computer.
##
## Every preset gets the same few seconds of computer against computer, with
## V-Sync off and no frame cap, at a fixed picture size: the size picked on
## the Resolution slider, or on Auto the smallest the game keeps at full frame
## rate. The frames are timed by the real clock. A preset "fits" when its
## average leaves room for a busy moment over sixty frames a second.
##
## Lite is drawn by another renderer, which the engine picks as it starts. So
## a run on the standard renderer times the other three and works Lite out
## from Performance; a run on Lite times Lite and works out the rest. Worked
## out figures are marked as such wherever they are shown.

signal progressed(preset: int, step: int, steps: int)
signal finished(report: Dictionary)

const WARM_UP := 1.5
const WATCH := 5.0
## Sixty frames a second with room to spare.
const FITS_FPS := 75.0
## What a frame costs on each preset next to Performance, on the same ponds
## and at the same size (see FirstLook and docs/DEVELOPMENT.md).
const COST := [0.60, 1.0, 1.75, 2.96]

var scenery: Scenery
## Called with a preset to put it on screen, and at the end with the one to restore.
var apply: Callable
var share := 1.0

var _presets: Array[int] = []
var _at := -1
var _age := 0.0
var _last := 0
var _times: Array[float] = []
var _rows: Array = []
var _running := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## The presets this renderer can put on screen.
static func drawable(lite: bool) -> Array[int]:
	if lite:
		return [Scenery.Tier.LITE]
	return [Scenery.Tier.PERFORMANCE, Scenery.Tier.BALANCED, Scenery.Tier.CINEMATIC]


func start() -> void:
	_presets = drawable(Scenery.lite_renderer())
	_rows.clear()
	scenery.resolution.hold(share)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	_running = true
	_next()


func running() -> bool:
	return _running


## Stop early and put everything back. Nothing is reported.
func cancel() -> void:
	if _running:
		_restore()
		queue_free()


func _next() -> void:
	_at += 1
	_age = 0.0
	_last = 0
	_times.clear()
	if _at >= _presets.size():
		var drawn := scenery.resolution.drawn()
		_restore()
		finished.emit(report(_rows, drawn))
		queue_free()
		return
	apply.call(_presets[_at])
	progressed.emit(_presets[_at], _at + 1, _presets.size())


func _restore() -> void:
	_running = false
	var sizing := scenery.resolution
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if sizing.synced else DisplayServer.VSYNC_DISABLED)
	sizing.release()


func _process(_dt: float) -> void:
	if not _running:
		return
	var now := Time.get_ticks_usec()
	var took := (now - _last) / 1000.0 if _last > 0 else 0.0
	_last = now
	_age += took / 1000.0
	if _age < WARM_UP or took <= 0.0:
		return
	_times.append(took)
	if _age >= WARM_UP + WATCH:
		_rows.append(timed(_presets[_at], _times))
		_next()


## One preset's result from its frame times in milliseconds: the average
## frame rate, and the rate of the slowest hundredth of the frames.
static func timed(preset: int, times: Array[float]) -> Dictionary:
	var sorted := times.duplicate()
	sorted.sort()
	var total := 0.0
	for t: float in sorted:
		total += t
	var slow: float = sorted[mini(sorted.size() - 1, int(sorted.size() * 0.99))] if not sorted.is_empty() else 0.0
	return {
		"preset": preset,
		"fps": 1000.0 * sorted.size() / total if total > 0.0 else 0.0,
		"low": 1000.0 / slow if slow > 0.0 else 0.0,
		"measured": true,
	}


## The whole report: a row for every preset, timed or worked out from one
## that was, and the highest preset that fits.
static func report(rows: Array, drawn: Vector2i) -> Dictionary:
	var by_preset := {}
	for row: Dictionary in rows:
		by_preset[row.preset] = row
	if not rows.is_empty():
		var known: Dictionary = rows[0]
		for preset in Scenery.QUALITY.size():
			if not by_preset.has(preset):
				var ratio: float = COST[known.preset] / COST[preset]
				by_preset[preset] = {"preset": preset, "fps": known.fps * ratio, "low": known.low * ratio, "measured": false}
	var out := []
	var best := Scenery.Tier.LITE
	for preset in Scenery.QUALITY.size():
		if by_preset.has(preset):
			out.append(by_preset[preset])
			if by_preset[preset].fps >= FITS_FPS:
				best = preset
	return {"rows": out, "best": best, "drawn": drawn}


## The report as plain text, for pasting somewhere.
static func as_text(result: Dictionary, about := "") -> String:
	var lines := ["Warming House Hockey benchmark"]
	if about != "":
		lines.append(about)
	lines.append("Timed at %d x %d" % [result.drawn.x, result.drawn.y])
	for row: Dictionary in result.rows:
		lines.append("%-12s %4d fps  (1%% low %d)%s" % [Scenery.QUALITY[row.preset], roundi(row.fps), roundi(row.low),
			"" if row.measured else "  estimated"])
	lines.append("Best fit: " + Scenery.QUALITY[result.best])
	return "\n".join(lines)
