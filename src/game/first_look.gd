class_name FirstLook
extends Node
## Picks the preset a computer starts on, the first time the game runs on it.
##
## The game opens on Balanced. This watches the first few seconds behind the
## title screen, asks the graphics chip how long each frame took, and steps
## down to Performance or Lite if Balanced cannot hold sixty frames a second
## at a picture worth looking at. It never steps up: Cinematic is the player's
## to choose, and the benchmark in Settings says whether it fits.
##
## The picture being drawn while it watches is whatever size the governor has
## it at, so each reading is first worked out for the size that matters: the
## smallest the governor keeps at full frame rate (see RenderScale.sharp_share).

signal decided(preset: int, balanced_ms: float)

## Seconds to let the first frames go by: loading and shaders being built say
## nothing about the pond.
const WARM_UP := 2.5
const WATCH := 3.0
## Too few readings to go on, and the game tries again next time it opens.
const FEWEST := 40
## Sixty frames a second, with room for a busy moment.
const BUDGET_MS := 1000.0 / 60.0 * 0.8
## What a frame costs on each lighter preset next to Balanced: the mean over
## the six ponds, timed with src/dev/bench.gd (see docs/DEVELOPMENT.md).
const PERFORMANCE_COST := 0.57
const LITE_COST := 0.34

var sizing: RenderScale
var _age := 0.0
var _readings: Array[float] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _process(dt: float) -> void:
	# A hitch is not time spent looking at the pond.
	_age += minf(dt, 0.1)
	if sizing == null or sizing.pinned:
		queue_free()
		return
	if _age < WARM_UP:
		return
	var took := sizing.chip_ms()
	if took > 0.0:
		_readings.append(at_sharp_size(took, sizing.scale, sizing.sharp_share(), sizing))
	if _age < WARM_UP + WATCH:
		return
	if _readings.size() >= FEWEST:
		var typical := median(_readings)
		decided.emit(pick(typical), typical)
	queue_free()


## A frame that took `took` milliseconds drawn at `scale` of the window: what
## it would take at `sharp` of it.
static func at_sharp_size(took: float, scale: float, sharp: float, model: RenderScale) -> float:
	return took * model.cost_of(sharp * sharp / maxf(0.0001, scale * scale))


## The preset for a computer whose Balanced frame, at the sharp size, takes
## `balanced_ms` of graphics work.
static func pick(balanced_ms: float) -> int:
	if balanced_ms <= BUDGET_MS:
		return Scenery.Tier.BALANCED
	if balanced_ms * PERFORMANCE_COST <= BUDGET_MS:
		return Scenery.Tier.PERFORMANCE
	return Scenery.Tier.LITE


static func median(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[sorted.size() / 2]
