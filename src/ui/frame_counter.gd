class_name FrameCounter
extends PanelContainer
## The frame counter from Settings, in the top corner of the screen: frames a
## second, how long the slowest frame of the last half second took, and the
## size and preset the pond is being drawn with.
##
## It times the frames itself, by the real clock, so it reads the same while
## the game is paused and says what the screen is getting rather than what the
## engine was aiming for.

const Style := preload("res://src/ui/pond_style.gd")
const EVERY_MS := 500.0

## Where the picture's size comes from.
var sizing: RenderScale
## The name of the preset on screen.
var preset := ""

var _label: Label
var _last := 0
var _frames := 0
var _span := 0.0
var _worst := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color(Style.INK, 0.72)
	plate.set_corner_radius_all(5)
	plate.content_margin_left = 10.0
	plate.content_margin_right = 10.0
	plate.content_margin_top = 4.0
	plate.content_margin_bottom = 4.0
	add_theme_stylebox_override(&"panel", plate)
	var settings := LabelSettings.new()
	settings.font = Style.figures
	settings.font_size = 17
	settings.font_color = Style.ICE
	_label = Label.new()
	_label.label_settings = settings
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_label)
	set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 12)
	grow_horizontal = Control.GROW_DIRECTION_BEGIN


func show_counter(shown: bool) -> void:
	visible = shown
	_last = 0
	_frames = 0
	_span = 0.0
	_worst = 0.0
	if shown and _label != null and _label.text == "":
		_label.text = "-- FPS"


func _process(_dt: float) -> void:
	if not visible:
		return
	var now := Time.get_ticks_usec()
	if _last > 0:
		var took := (now - _last) / 1000.0
		_frames += 1
		_span += took
		_worst = maxf(_worst, took)
	_last = now
	if _span < EVERY_MS:
		return
	_label.text = line(1000.0 * _frames / _span, _worst, sizing.drawn() if sizing != null else Vector2i.ZERO, preset)
	_frames = 0
	_span = 0.0
	_worst = 0.0


## What the counter reads for `fps` frames a second, the slowest of them
## taking `worst` milliseconds, at this picture size and preset.
static func line(fps: float, worst: float, drawn: Vector2i, preset_name := "") -> String:
	var text := "%d FPS    %.1f MS" % [roundi(fps), worst]
	if drawn.x > 0:
		text += "    %d × %d" % [drawn.x, drawn.y]
	if preset_name != "":
		text += "    " + preset_name
	return text


func text() -> String:
	return _label.text if _label != null else ""
