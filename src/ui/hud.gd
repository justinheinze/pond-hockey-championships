class_name Hud
extends CanvasLayer
## Everything drawn over the game: the scoreboard and clock, the start menu,
## the big banner for goals, speed readouts and the controls list.
## Built in code; the match calls the methods below.

const MPH_PER_MPS := 2.23694
const ICE := Color(0.93, 0.97, 1.0)
const GOLD := Color(1.0, 0.82, 0.3)
const INK := Color(0.04, 0.08, 0.14)

var _font: Font
var _root: Control
var _board: PanelContainer
var _home_name: Label
var _home_score: Label
var _home_chip: ColorRect
var _away_name: Label
var _away_score: Label
var _away_chip: ColorRect
var _clock: Label
var _toast: Label
var _readout: VBoxContainer
var _speed: Label
var _shot: Label
var _help: Label
var _banner: Label
var _banner_sub: Label
var _banner_box: Control
var menu := Clubhouse.new()
var _banner_tween: Tween
var _toast_tween: Tween
var _help_wanted := true
# Arcade rules: a heat meter under each side of the scoreboard.
var _heat_row: HBoxContainer
var _heat_bars: Array[ProgressBar] = []
var _heat_notes: Array[Label] = []


func _ready() -> void:
	# Heavy slanted type for an arcade scoreboard feel. Falls back to the engine font.
	var system := SystemFont.new()
	system.font_names = PackedStringArray(["Impact", "Arial Black", "Helvetica Neue"])
	system.font_weight = 800
	var slanted := FontVariation.new()
	slanted.base_font = system
	slanted.variation_transform = Transform2D(Vector2(1.0, 0.0), Vector2(-0.16, 1.0), Vector2.ZERO)
	_font = slanted

	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_build_scoreboard()

	_readout = _column(Control.PRESET_BOTTOM_LEFT)
	_shot = _label("", 24, GOLD)
	_speed = _label("0 MPH", 40, ICE)
	_readout.add_child(_shot)
	_readout.add_child(_speed)

	var help := _column(Control.PRESET_BOTTOM_RIGHT)
	_help = _label("", 18, ICE)
	_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	help.add_child(_help)

	_build_banner()
	add_child(menu)


# ------------------------------------------------------------------ scoreboard --

## Show both teams' names and scores.
func set_scoreboard(home: Team, away: Team) -> void:
	_board.visible = true
	_clock.visible = true
	_away_name.get_parent().visible = true
	_home_name.text = home.name
	_home_score.text = str(home.score)
	_home_chip.color = home.color
	_away_name.text = away.name
	_away_score.text = str(away.score)
	_away_chip.color = away.color


## Arcade rules: show or hide the two heat meters.
func show_heat(shown: bool) -> void:
	_heat_row.visible = shown


## One side's meter (0 home, 1 away), 0..1, and a line under it when it is full.
func set_heat(side: int, amount: float, color: Color, note := "") -> void:
	var bar := _heat_bars[side]
	bar.value = amount
	var fill := bar.get_theme_stylebox(&"fill") as StyleBoxFlat
	var shade := color.lightened(0.25)
	if amount >= 1.0:
		# Full: it throbs until somebody uses it.
		shade = shade.lerp(Color.WHITE, 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012))
	fill.bg_color = shade
	_heat_notes[side].text = note


func heat_shown() -> bool:
	return _heat_row.visible


## Free Skate has no opponent or clock: just a count of goals.
func set_free_skate(goals: int) -> void:
	_board.visible = true
	_clock.visible = false
	_away_name.get_parent().visible = false
	_home_name.text = "FREE SKATE    GOALS"
	_home_score.text = str(goals)
	_home_chip.color = GOLD


func set_station(station: String, result: String) -> void:
	set_free_skate(0)
	_home_name.text = station
	_home_score.text = result


func set_clock(seconds: float, overtime: bool) -> void:
	if overtime:
		_clock.text = "OT"
		return
	var whole := ceili(seconds)
	_clock.text = "%d:%02d" % [whole / 60, whole % 60]


func set_speed(mps: float) -> void:
	_speed.text = "%d MPH" % roundi(mps * MPH_PER_MPS)


func set_last_shot(mps: float, skills: SkateSkills) -> void:
	_shot.text = shot_text(mps, skills)


## Online: the line about a shot, as the host worded it.
func set_shot_text(text: String) -> void:
	_shot.text = text


func shot_text(mps: float, skills: SkateSkills) -> String:
	return "%s   %d MPH   •   %s\n%d%% BALANCE" % [skills.shot, roundi(mps * MPH_PER_MPS), skills.aim_result, roundi(skills.accuracy * 100)]


func local_shot(player: LocalPlayer, speed: float) -> void:
	_readout.visible = true
	_speed.visible = false
	_shot.label_settings.font_color = LocalPlayer.COLORS[player.slot]
	_shot.text = "%s   %s   •   %d MPH   •   %s" % [player.badge(), player.skater.skills.shot, roundi(speed * MPH_PER_MPS), player.skater.skills.aim_result]


func show_readout(shown: bool) -> void:
	_readout.visible = shown
	_speed.visible = shown
	_shot.label_settings.font_color = GOLD
	_shot.text = ""


func set_help(text: String) -> void:
	_help.text = text
	_help.visible = _help_wanted and text != ""


func toggle_help() -> void:
	_help_wanted = not _help_wanted
	_help.visible = _help_wanted and _help.text != ""


# --------------------------------------------------------------------- messages --

## Flash a big message in the middle of the screen. seconds < 0 leaves it up
## until hide_banner() or the next banner.
func show_banner(text: String, sub: String = "", seconds: float = 2.0, color: Color = GOLD) -> void:
	_banner.text = text
	_banner.label_settings.font_color = color
	_banner_sub.text = sub
	if _banner_tween != null:
		_banner_tween.kill()
	_banner_box.modulate.a = 0.0
	_banner_tween = create_tween()
	_banner_tween.tween_property(_banner_box, "modulate:a", 1.0, 0.12)
	if seconds >= 0.0:
		_banner_tween.tween_interval(seconds)
		_banner_tween.tween_property(_banner_box, "modulate:a", 0.0, 0.4)


func hide_banner() -> void:
	if _banner_tween != null:
		_banner_tween.kill()
	_banner_box.modulate.a = 0.0


## A small line under the scoreboard for things that don't stop play.
func show_toast(text: String) -> void:
	_toast.text = text
	if _toast_tween != null:
		_toast_tween.kill()
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.8)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, 0.4)


# ------------------------------------------------------------------------- menu --

func clear_messages() -> void:
	hide_banner()
	if _toast_tween != null:
		_toast_tween.kill()
	_toast.modulate.a = 0.0


func show_play(playing: bool) -> void:
	_root.visible = playing


func replay_hint() -> void:
	clear_messages()
	_toast.text = "REPLAY    •    A / ENTER TO SKIP"
	_toast.modulate.a = 1.0
	_readout.visible = false
	_help.visible = false


func _build_scoreboard() -> void:
	var top := VBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.alignment = BoxContainer.ALIGNMENT_BEGIN
	top.add_theme_constant_override(&"separation", 6)
	_root.add_child(top)
	top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 24)
	top.grow_horizontal = Control.GROW_DIRECTION_BOTH

	_board = PanelContainer.new()
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color(INK, 0.82)
	plate.set_corner_radius_all(10)
	plate.content_margin_left = 18.0
	plate.content_margin_right = 18.0
	plate.content_margin_top = 4.0
	plate.content_margin_bottom = 6.0
	_board.add_theme_stylebox_override(&"panel", plate)
	_board.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	top.add_child(_board)

	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 16)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	_board.add_child(row)

	var home_side := HBoxContainer.new()
	home_side.add_theme_constant_override(&"separation", 12)
	_home_chip = _chip()
	_home_name = _label("", 30, ICE, false)
	_home_score = _label("0", 44, GOLD, false)
	home_side.add_child(_home_chip)
	home_side.add_child(_home_name)
	home_side.add_child(_home_score)
	row.add_child(home_side)

	_clock = _label("0:00", 30, ICE, false)
	_clock.custom_minimum_size.x = 96.0
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(_clock)

	var away_side := HBoxContainer.new()
	away_side.add_theme_constant_override(&"separation", 12)
	_away_score = _label("0", 44, GOLD, false)
	_away_name = _label("", 30, ICE, false)
	_away_chip = _chip()
	away_side.add_child(_away_score)
	away_side.add_child(_away_name)
	away_side.add_child(_away_chip)
	row.add_child(away_side)

	_build_heat(top)

	_toast = _label("", 24, ICE)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.modulate.a = 0.0
	top.add_child(_toast)


func _build_heat(top: VBoxContainer) -> void:
	_heat_row = HBoxContainer.new()
	_heat_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_heat_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_heat_row.add_theme_constant_override(&"separation", 36)
	_heat_row.visible = false
	top.add_child(_heat_row)
	for side in 2:
		var column := VBoxContainer.new()
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_theme_constant_override(&"separation", 0)
		var bar := ProgressBar.new()
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.custom_minimum_size = Vector2(240.0, 20.0)
		bar.max_value = 1.0
		bar.step = 0.001
		bar.show_percentage = false
		bar.fill_mode = ProgressBar.FILL_END_TO_BEGIN if side == 1 else ProgressBar.FILL_BEGIN_TO_END
		var back := StyleBoxFlat.new()
		back.bg_color = Color(INK, 0.82)
		back.set_corner_radius_all(8)
		back.set_border_width_all(2)
		back.border_color = Color(ICE, 0.45)
		var fill := StyleBoxFlat.new()
		fill.bg_color = GOLD
		fill.set_corner_radius_all(8)
		fill.set_border_width_all(2)
		fill.border_color = Color(ICE, 0.0)
		bar.add_theme_stylebox_override(&"background", back)
		bar.add_theme_stylebox_override(&"fill", fill)
		var note := _label("", 18, GOLD)
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if side == 1 else HORIZONTAL_ALIGNMENT_LEFT
		column.add_child(bar)
		column.add_child(note)
		_heat_row.add_child(column)
		_heat_bars.append(bar)
		_heat_notes.append(note)


func _build_banner() -> void:
	_banner_box = Control.new()
	_banner_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	_banner_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_box.modulate.a = 0.0
	_root.add_child(_banner_box)
	var stack := _centred_stack(_banner_box)
	_banner = _label("", 150, GOLD)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub = _label("", 34, ICE)
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(_banner)
	stack.add_child(_banner_sub)


func _centred_stack(parent: Control) -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	parent.add_child(stack)
	stack.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	stack.grow_horizontal = Control.GROW_DIRECTION_BOTH
	stack.grow_vertical = Control.GROW_DIRECTION_BOTH
	return stack


func _column(corner: Control.LayoutPreset) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override(&"separation", 0)
	_root.add_child(box)
	box.set_anchors_and_offsets_preset(corner, Control.PRESET_MODE_MINSIZE, 36)
	# Grow away from the corner it is pinned to as its text changes.
	var right := corner == Control.PRESET_TOP_RIGHT or corner == Control.PRESET_BOTTOM_RIGHT
	var bottom := corner == Control.PRESET_BOTTOM_LEFT or corner == Control.PRESET_BOTTOM_RIGHT
	box.grow_horizontal = Control.GROW_DIRECTION_BEGIN if right else Control.GROW_DIRECTION_END
	box.grow_vertical = Control.GROW_DIRECTION_BEGIN if bottom else Control.GROW_DIRECTION_END
	return box


func _chip() -> ColorRect:
	var chip := ColorRect.new()
	chip.custom_minimum_size = Vector2(12.0, 34.0)
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return chip


func _label(text: String, size: int, color: Color, outlined: bool = true) -> Label:
	var settings := LabelSettings.new()
	settings.font = _font
	settings.font_size = size
	settings.font_color = color
	if outlined:
		settings.outline_size = maxi(4, size / 6)
		settings.outline_color = INK
		settings.shadow_size = 0
		settings.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
		settings.shadow_offset = Vector2(0.0, maxf(2.0, size / 14.0))
	var label := Label.new()
	label.text = text
	label.label_settings = settings
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
