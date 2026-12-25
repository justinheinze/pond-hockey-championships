class_name Hud
extends CanvasLayer
## Broadcast TV overlay: Clubhouse-styled scorebug with score-pop and clutch
## clock urgency, goal lower-third card, compact translucent corner telemetry
## and controls pills, punchy banners, and letterbox instant-replay chrome.

const Style := preload("res://src/ui/pond_style.gd")
const MPH_PER_MPS := 2.23694
## How much bigger everything here is drawn with HUD Size on Large.
const LARGE := 1.25
const ICE := Style.ICE
const GOLD := Style.GOLD
const INK := Style.INK
const CARD := Color("101e31")
const BORDER := Style.BORDER
const BORDER_SOFT := Style.BORDER_SOFT
const BLUE := Style.BLUE
const DANGER := Color("ff5c5c")

var _font: Font
var _ui_font: Font
var _root: Control
var _board: PanelContainer
var _home_name: Label
var _home_score: Label
var _home_chip: PanelContainer
var _away_name: Label
var _away_score: Label
var _away_chip: PanelContainer
var _clock_box: PanelContainer
var _clock: Label
var _toast_box: PanelContainer
var _toast: Label
var _readout_box: PanelContainer
var _readout: VBoxContainer
var _speed: Label
var _shot: Label
var _help_box: PanelContainer
var _help: Label
var _banner: Label
var _banner_sub: Label
var _banner_box: Control
var _banner_stack: VBoxContainer
var menu := Clubhouse.new()
## The frame counter from Settings. It sits over everything, the menus too.
var counter := FrameCounter.new()
var _banner_tween: Tween
var _toast_tween: Tween
var _goal_card_tween: Tween
var _replay_tween: Tween
var _score_tweens: Array[Tween] = [null, null]
var _last_scores := [-1, -1]
var _help_wanted := false
## How far the hints have stepped up to clear the captions.
var _help_lift := 0.0
var _readout_wanted := false
var _replay_active := false

# Lower-third TV goal card.
var _goal_card: PanelContainer
var _goal_stripe: ColorRect
var _goal_badge: PanelContainer
var _goal_crest: TextureRect
var _goal_initial: Label
var _goal_kicker: Label
var _goal_line: Label

# Pre-game Outdoor Classic matchup & weather strip under the venue banner.
var _matchup_bar: PanelContainer
var _matchup_home_badge: PanelContainer
var _matchup_home_name: Label
var _matchup_away_badge: PanelContainer
var _matchup_away_name: Label
var _matchup_weather: Label

# Cinematic instant replay letterbox & corner bug.
var _letter_top: ColorRect
var _letter_bot: ColorRect
var _replay_bug: PanelContainer
var _replay_dot: Panel
var _replay_angle: Label
var _replay_skip: PanelContainer
var _curtain: ColorRect
var _curtain_tween: Tween

# Broadcast booth subtitle chyron (visible on ice, replay letterbox, and Clubhouse screens).
var _chyron: PanelContainer
var _chyron_badge: PanelContainer
var _chyron_speaker: Label
var _chyron_dot: Panel
var _chyron_text: Label
var _chyron_tween: Tween
var _chyron_active := false

# Arcade rules: a heat meter under each side of the scoreboard.
var _heat_row: HBoxContainer
var _heat_bars: Array[ProgressBar] = []
var _heat_notes: Array[Label] = []


func _ready() -> void:
	_font = Style.display
	_ui_font = Style.body

	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_build_replay_chrome()
	_build_scoreboard()
	_build_corners()
	_build_goal_card()
	_build_banner()
	add_child(menu)
	_build_chyron()
	add_child(counter)
	# Every frame, paused or not: a caption can arrive under the pause menu.
	get_tree().process_frame.connect(_seat_help)

	_curtain = ColorRect.new()
	_curtain.color = INK
	_curtain.set_anchors_preset(Control.PRESET_FULL_RECT)
	_curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_curtain.process_mode = Node.PROCESS_MODE_ALWAYS
	_curtain.visible = false
	_curtain.modulate.a = 0.0
	add_child(_curtain)


func _process(_dt: float) -> void:
	if _replay_active and _replay_dot != null:
		var pulse := 0.58 + 0.42 * sin(Time.get_ticks_msec() * 0.010)
		_replay_dot.modulate.a = pulse
	if _chyron_active and _chyron_dot != null:
		var mic_pulse := 0.62 + 0.38 * sin(Time.get_ticks_msec() * 0.009)
		_chyron_dot.modulate.a = mic_pulse


## The control hints sit in the bottom corner, and step up over the captions
## when the two would meet: a long line, a narrow window or a large HUD.
func _seat_help() -> void:
	var lift := 0.0
	if _help_box.visible and _chyron.visible:
		var caption := _chyron.get_global_rect()
		var hints := _help_box.get_global_rect()
		var resting := hints.end.y + _help_lift
		if hints.position.x < caption.end.x + 14.0 and resting > caption.position.y - 6.0:
			lift = resting - caption.position.y + 10.0
	if absf(lift - _help_lift) > 0.5:
		_help_box.position.y += _help_lift - lift
		_help_lift = lift


# ------------------------------------------------------------------ scoreboard --

func reset_scores() -> void:
	_last_scores = [-1, -1]


## Show both teams' names and scores.
func set_scoreboard(home: Team, away: Team) -> void:
	_board.visible = true
	_clock_box.visible = true
	_away_name.get_parent().visible = true
	var prev_home: int = _last_scores[0]
	var prev_away: int = _last_scores[1]
	(_board.get_theme_stylebox(&"panel") as StyleBoxFlat).content_margin_right = 0
	# Keep the clock over centre ice for asymmetric club names and scores.
	var team_width := 0.0
	for team: String in [home.name, away.name]:
		team_width = maxf(team_width, Style.label.get_string_size(team, HORIZONTAL_ALIGNMENT_LEFT, -1, 25).x)
	for label: Label in [_home_name, _away_name]:
		label.custom_minimum_size.x = team_width
	var score_width := 52 if maxi(home.score, away.score) >= 10 else 32
	_home_score.custom_minimum_size.x = score_width
	_away_score.custom_minimum_size.x = score_width
	_home_name.text = home.name
	_home_score.text = str(home.score)
	_set_chip_color(_home_chip, home.color, home.name)
	_away_name.text = away.name
	_away_score.text = str(away.score)
	_set_chip_color(_away_chip, away.color, away.name)
	if prev_home >= 0 and home.score > prev_home:
		_pop_score(0, _home_score)
	if prev_away >= 0 and away.score > prev_away:
		_pop_score(1, _away_score)
	_last_scores = [home.score, away.score]


func _pop_score(side: int, label: Label) -> void:
	if _score_tweens[side] != null:
		_score_tweens[side].kill()
	label.pivot_offset = label.size * 0.5
	label.scale = Vector2(1.42, 1.42)
	label.label_settings.font_color = GOLD
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(label, "scale", Vector2.ONE, 0.34).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tw.tween_property(label.label_settings, "font_color", ICE, 0.34)
	_score_tweens[side] = tw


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
	_clock_box.visible = false
	_away_name.get_parent().visible = false
	var prev: int = _last_scores[0]
	(_board.get_theme_stylebox(&"panel") as StyleBoxFlat).content_margin_right = 14
	_home_name.custom_minimum_size.x = 0
	_home_score.custom_minimum_size.x = 32
	_home_name.text = "FREE SKATE    GOALS"
	_home_score.text = str(goals)
	_set_chip_color(_home_chip, GOLD)
	if prev >= 0 and goals > prev:
		_pop_score(0, _home_score)
	_last_scores = [goals, -1]


func set_station(station: String, result: String) -> void:
	set_free_skate(0)
	_last_scores = [-1, -1]
	_home_name.text = station
	_home_score.text = result


func set_clock(seconds: float, overtime: bool) -> void:
	var box_style := _clock_box.get_theme_stylebox(&"panel") as StyleBoxFlat
	if overtime:
		_clock.text = "OT"
		var beat := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.008)
		_clock.label_settings.font_color = GOLD.lerp(Color.WHITE, beat * 0.45)
		box_style.border_color = GOLD.lerp(BORDER, 0.35)
		return
	var clutch := seconds > 0.0 and seconds <= 10.0
	if clutch:
		_clock.text = "0:%04.1f" % maxf(0.0, seconds)
		var beat := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.016)
		_clock.label_settings.font_color = DANGER.lerp(GOLD, beat * 0.45)
		box_style.border_color = DANGER.lerp(BORDER, 0.25)
	else:
		var whole := ceili(seconds)
		_clock.text = "%d:%02d" % [whole / 60, whole % 60]
		_clock.label_settings.font_color = ICE
		box_style.border_color = BORDER_SOFT


func set_speed(mps: float) -> void:
	_speed.text = "%d MPH" % roundi(mps * MPH_PER_MPS)


func set_last_shot(mps: float, skills: SkateSkills) -> void:
	_shot.text = shot_text(mps, skills)
	_shot.visible = _shot.text != ""


## Online: the line about a shot, as the host worded it.
func set_shot_text(text: String) -> void:
	_shot.text = text
	_shot.visible = text != ""


func shot_text(mps: float, skills: SkateSkills) -> String:
	return "%s   %d MPH   •   %s\n%d%% BALANCE" % [skills.shot, roundi(mps * MPH_PER_MPS), skills.aim_result, roundi(skills.accuracy * 100)]


func local_shot(player: LocalPlayer, speed: float) -> void:
	_readout_wanted = true
	_readout_box.visible = not _replay_active and not _goal_card.visible
	_speed.visible = false
	_shot.visible = true
	_shot.label_settings.font_color = LocalPlayer.COLORS[player.slot]
	_shot.text = "%s   %s   •   %d MPH   •   %s" % [player.badge(), player.skater.skills.shot, roundi(speed * MPH_PER_MPS), player.skater.skills.aim_result]


func show_readout(shown: bool) -> void:
	_readout_wanted = shown
	_readout_box.visible = shown and not _replay_active and not _goal_card.visible
	_speed.visible = shown
	_shot.label_settings.font_color = GOLD
	_shot.text = ""
	_shot.visible = false


func set_help(text: String) -> void:
	_help.text = text
	_help_box.visible = _help_wanted and text != "" and not _replay_active


func toggle_help() -> void:
	_help_wanted = not _help_wanted
	_help_box.visible = _help_wanted and _help.text != "" and not _replay_active


# --------------------------------------------------------------------- messages --

## Flash a big message in the middle of the screen. seconds < 0 leaves it up
## until hide_banner() or the next banner.
func show_banner(text: String, sub: String = "", seconds: float = 2.0, color: Color = GOLD) -> void:
	var venue := false
	for id in Pond.COUNT:
		if text == Pond.title(id):
			venue = true
			break
	_banner_stack.anchor_top = 0.76 if venue else 0.5
	_banner_stack.anchor_bottom = _banner_stack.anchor_top
	var available := _root.size.x - 100
	_banner.label_settings.font_size = Style.fit(_font, text, 68 if venue else 102, available)
	_banner_sub.label_settings.font_size = Style.fit(_ui_font, sub, 23, available)
	_banner.text = text
	_banner.label_settings.font_color = color.lightened(0.38) if color.get_luminance() < 0.25 else color
	_banner_sub.text = sub
	_banner_sub.get_parent().visible = sub != ""
	if _matchup_bar != null:
		_matchup_bar.visible = false
	if _banner_tween != null:
		_banner_tween.kill()
	_banner_box.modulate.a = 0.0
	_banner_stack.pivot_offset = _banner_stack.size * 0.5
	_banner_stack.scale = Vector2(0.86, 0.86)
	_banner_tween = create_tween()
	_banner_tween.set_parallel(true)
	_banner_tween.tween_property(_banner_box, "modulate:a", 1.0, 0.14)
	_banner_tween.tween_property(_banner_stack, "scale", Vector2.ONE, 0.22).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	if seconds >= 0.0:
		_banner_tween.set_parallel(false)
		_banner_tween.tween_interval(seconds)
		_banner_tween.tween_property(_banner_box, "modulate:a", 0.0, 0.36)


func hide_banner() -> void:
	if _banner_tween != null:
		_banner_tween.kill()
	_banner_box.modulate.a = 0.0
	_banner_stack.scale = Vector2.ONE
	if _matchup_bar != null:
		_matchup_bar.visible = false


## Outdoor Classic pre-game broadcast matchup strip (team crests + winter conditions).
func show_matchup(home: Team, away: Team, weather: String) -> void:
	if _matchup_bar == null or home == null or away == null:
		return
	_set_mini_badge(_matchup_home_badge, home.color, home.name)
	_matchup_home_name.text = home.name
	_set_mini_badge(_matchup_away_badge, away.color, away.name)
	_matchup_away_name.text = away.name
	_matchup_weather.text = weather
	_matchup_weather.visible = weather != ""
	_matchup_bar.visible = true


## Broadcast TV lower-third card shown after a goal and through its replay.
func show_goal_card(kicker: String, detail: String, color: Color = GOLD, team_name := "") -> void:
	_goal_kicker.text = kicker
	_goal_kicker.label_settings.font_color = color.lerp(Color.WHITE, 0.48)
	_goal_line.text = detail
	_goal_stripe.color = color
	if _goal_badge != null:
		if team_name != "":
			_goal_badge.visible = true
			(_goal_badge.get_theme_stylebox(&"panel") as StyleBoxFlat).bg_color = color.darkened(0.22)
			_goal_crest.texture = Team.CRESTS.get(team_name)
			_goal_crest.visible = _goal_crest.texture != null
			_goal_initial.visible = _goal_crest.texture == null
			_goal_initial.text = team_name.left(1)
			_goal_initial.label_settings.font_color = INK if color.get_luminance() > 0.45 else ICE
		else:
			_goal_badge.visible = false
	if _goal_card_tween != null:
		_goal_card_tween.kill()
	_readout_box.visible = false
	_goal_card.visible = true
	_goal_card.modulate.a = 0.0
	_goal_card.offset_left = -18.0
	_goal_card_tween = create_tween()
	_goal_card_tween.set_parallel(true)
	_goal_card_tween.tween_property(_goal_card, "modulate:a", 1.0, 0.22).set_ease(Tween.EASE_OUT)
	_goal_card_tween.tween_property(_goal_card, "offset_left", 26.0, 0.28).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)


func hide_goal_card() -> void:
	if _goal_card_tween != null:
		_goal_card_tween.kill()
	_goal_card.visible = false
	_goal_card.modulate.a = 0.0
	_readout_box.visible = _readout_wanted and not _replay_active


## A small broadcast pill under the scoreboard for things that don't stop play.
func show_toast(text: String) -> void:
	_toast.text = text
	if _toast_tween != null:
		_toast_tween.kill()
	_toast_box.visible = text != ""
	_toast_box.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.8)
	_toast_tween.tween_property(_toast_box, "modulate:a", 0.0, 0.36)
	_toast_tween.tween_callback(func() -> void: _toast_box.visible = false)


## Broadcast booth lower-third subtitle ticker for Dave & Gordy commentary.
func show_chyron(speaker: String, text: String, color: Color = GOLD) -> void:
	if _chyron == null or text == "":
		return
	_chyron_active = true
	_chyron_speaker.text = speaker
	_chyron_speaker.label_settings.font_color = INK
	var badge_style := _chyron_badge.get_theme_stylebox(&"panel") as StyleBoxFlat
	badge_style.bg_color = color
	var dot_style := _chyron_dot.get_theme_stylebox(&"panel") as StyleBoxFlat
	dot_style.bg_color = color
	var plate_style := _chyron.get_theme_stylebox(&"panel") as StyleBoxFlat
	plate_style.border_color = color.lerp(BORDER, 0.48)
	_chyron_text.text = text
	# Keep live on-ice captions compact enough to never crowd corner telemetry pills.
	var max_w := 1240.0 if menu.visible else 860.0
	var approx_w := float(text.length()) * 9.2
	if approx_w > max_w:
		_chyron_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_chyron_text.custom_minimum_size.x = max_w
	else:
		_chyron_text.autowrap_mode = TextServer.AUTOWRAP_OFF
		_chyron_text.custom_minimum_size.x = 0.0
	if _chyron_tween != null:
		_chyron_tween.kill()
	_chyron.visible = true
	_chyron.modulate.a = 0.0
	_chyron_tween = create_tween()
	_chyron_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_chyron_tween.tween_property(_chyron, "modulate:a", 1.0, 0.18).set_ease(Tween.EASE_OUT)


func hide_chyron() -> void:
	_chyron_active = false
	if _chyron == null:
		return
	if _chyron_tween != null:
		_chyron_tween.kill()
	if not _chyron.visible:
		return
	_chyron_tween = create_tween()
	_chyron_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_chyron_tween.tween_property(_chyron, "modulate:a", 0.0, 0.22)
	_chyron_tween.tween_callback(func() -> void:
		if not _chyron_active:
			_chyron.visible = false
	)


func chyron_visible() -> bool:
	return _chyron_active and _chyron != null and _chyron.visible


func chyron_text() -> String:
	return _chyron_text.text if _chyron_text != null else ""


# ------------------------------------------------------------------------- menu --

func clear_messages() -> void:
	hide_banner()
	hide_goal_card()
	set_replay_chrome(false)
	if _toast_tween != null:
		_toast_tween.kill()
	_toast_box.modulate.a = 0.0
	_toast_box.visible = false


func show_play(playing: bool) -> void:
	_root.visible = playing
	if not playing:
		set_replay_chrome(false)


## Smooth navy broadcast dissolve curtain when switching between menus, locker and ice.
func transition_dissolve(duration := 0.28, start_alpha := 0.82) -> void:
	if _curtain == null:
		return
	if _curtain_tween != null:
		_curtain_tween.kill()
	_curtain.visible = true
	_curtain.modulate.a = clampf(start_alpha, 0.0, 1.0)
	_curtain_tween = create_tween()
	_curtain_tween.set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_curtain_tween.tween_property(_curtain, "modulate:a", 0.0, maxf(duration, 0.05)).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_curtain_tween.tween_callback(func() -> void: _curtain.visible = false)


func replay_hint() -> void:
	hide_banner()
	if _toast_tween != null:
		_toast_tween.kill()
	_toast_box.visible = false
	_toast_box.modulate.a = 0.0
	set_replay_chrome(true)


func set_replay_angle(label: String) -> void:
	if _replay_angle != null and _replay_angle.text != label:
		_replay_angle.text = label


func set_replay_chrome(active: bool) -> void:
	_replay_active = active
	if _replay_tween != null:
		_replay_tween.kill()
	if active:
		_readout_box.visible = false
		_help_box.visible = false
		_letter_top.visible = true
		_letter_bot.visible = true
		_replay_bug.visible = true
		_replay_skip.visible = true
		_letter_top.modulate.a = 0.0
		_letter_bot.modulate.a = 0.0
		_replay_bug.modulate.a = 0.0
		_replay_skip.modulate.a = 0.0
		_replay_tween = create_tween()
		_replay_tween.set_parallel(true)
		_replay_tween.tween_property(_letter_top, "modulate:a", 1.0, 0.22)
		_replay_tween.tween_property(_letter_bot, "modulate:a", 1.0, 0.22)
		_replay_tween.tween_property(_replay_bug, "modulate:a", 1.0, 0.22)
		_replay_tween.tween_property(_replay_skip, "modulate:a", 1.0, 0.22)
	else:
		_letter_top.visible = false
		_letter_bot.visible = false
		_replay_bug.visible = false
		_replay_skip.visible = false
		_readout_box.visible = _readout_wanted and not _goal_card.visible
		_help_box.visible = _help_wanted and _help.text != ""


# -------------------------------------------------------------------- builders --

func _build_replay_chrome() -> void:
	# Subtle 5.5% cinematic letterbox bars at top and bottom of screen.
	_letter_top = ColorRect.new()
	_letter_top.color = Color("040c14", 0.94)
	_letter_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_letter_top.anchor_left = 0.0
	_letter_top.anchor_right = 1.0
	_letter_top.anchor_top = 0.0
	_letter_top.anchor_bottom = 0.055
	_letter_top.visible = false
	_root.add_child(_letter_top)

	_letter_bot = ColorRect.new()
	_letter_bot.color = Color("040c14", 0.94)
	_letter_bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_letter_bot.anchor_left = 0.0
	_letter_bot.anchor_right = 1.0
	_letter_bot.anchor_top = 0.945
	_letter_bot.anchor_bottom = 1.0
	_letter_bot.visible = false
	_root.add_child(_letter_bot)

	# Top-left broadcast corner bug: ● INSTANT REPLAY | SLO-MO
	_replay_bug = _pill_panel(Color(INK, 0.90), BORDER, 8, Vector2(14.0, 7.0))
	_replay_bug.anchor_left = 0.0
	_replay_bug.anchor_right = 0.0
	_replay_bug.anchor_top = 0.068
	_replay_bug.anchor_bottom = 0.068
	_replay_bug.offset_left = 26.0
	_replay_bug.offset_top = 8.0
	_replay_bug.grow_horizontal = Control.GROW_DIRECTION_END
	_replay_bug.grow_vertical = Control.GROW_DIRECTION_END
	_replay_bug.visible = false
	_root.add_child(_replay_bug)

	var bug_row := HBoxContainer.new()
	bug_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bug_row.add_theme_constant_override(&"separation", 10)
	bug_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_replay_bug.add_child(bug_row)

	_replay_dot = Panel.new()
	_replay_dot.custom_minimum_size = Vector2(12.0, 12.0)
	_replay_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var dot_style := StyleBoxFlat.new()
	dot_style.bg_color = DANGER
	dot_style.set_corner_radius_all(6)
	_replay_dot.add_theme_stylebox_override(&"panel", dot_style)
	bug_row.add_child(_replay_dot)

	bug_row.add_child(_label("INSTANT REPLAY", 22, ICE, false))
	_replay_angle = _ui_label("•  ANGLE 1  •  ICE-LEVEL", 14, GOLD)
	bug_row.add_child(_replay_angle)

	# Bottom-right minimal skip badge
	_replay_skip = _pill_panel(Color(INK, 0.80), BORDER_SOFT, 8, Vector2(14.0, 6.0))
	_replay_skip.anchor_left = 1.0
	_replay_skip.anchor_right = 1.0
	_replay_skip.anchor_top = 0.932
	_replay_skip.anchor_bottom = 0.932
	_replay_skip.offset_right = -26.0
	_replay_skip.offset_bottom = -8.0
	_replay_skip.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_replay_skip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_replay_skip.visible = false
	_root.add_child(_replay_skip)
	_replay_skip.add_child(_ui_label("A / ENTER   SKIP REPLAY", 15, BLUE))


func _build_scoreboard() -> void:
	var top := VBoxContainer.new()
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.alignment = BoxContainer.ALIGNMENT_BEGIN
	top.add_theme_constant_override(&"separation", 6)
	_root.add_child(top)
	top.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 18)
	top.grow_horizontal = Control.GROW_DIRECTION_BOTH

	_board = PanelContainer.new()
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var plate := StyleBoxFlat.new()
	plate.bg_color = INK
	plate.set_border_width_all(0)
	plate.set_corner_radius_all(5)
	plate.shadow_size = 10
	plate.shadow_color = Color(0.0, 0.0, 0.0, 0.38)
	plate.shadow_offset = Vector2(0.0, 3.0)
	plate.content_margin_left = 0.0
	plate.content_margin_right = 0.0
	plate.content_margin_top = 0.0
	plate.content_margin_bottom = 0.0
	_board.add_theme_stylebox_override(&"panel", plate)
	_board.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	top.add_child(_board)

	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	_board.add_child(row)

	var home_side := HBoxContainer.new()
	home_side.add_theme_constant_override(&"separation", 12)
	_home_chip = _chip()
	_home_name = _label("", 25, ICE, false)
	_home_score = _label("0", 39, ICE, false)
	home_side.add_child(_home_chip)
	home_side.add_child(_home_name)
	home_side.add_child(_home_score)
	row.add_child(home_side)

	_clock_box = _pill_panel(Color("1d3349"), Color.TRANSPARENT, 4, Vector2(8, 4))
	_clock_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_clock = _label("0:00", 30, ICE, false)
	_clock.label_settings.font = Style.figures
	_clock.custom_minimum_size.x = ceilf(Style.figures.get_string_size("0:00.0", HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_clock_box.add_child(_clock)
	row.add_child(_clock_box)

	var away_side := HBoxContainer.new()
	away_side.add_theme_constant_override(&"separation", 12)
	_away_score = _label("0", 39, ICE, false)
	_away_name = _label("", 25, ICE, false)
	_away_chip = _chip()
	away_side.add_child(_away_score)
	away_side.add_child(_away_name)
	away_side.add_child(_away_chip)
	row.add_child(away_side)

	for score: Label in [_home_score, _away_score]:
		score.label_settings.font = Style.figures
		score.custom_minimum_size.x = 32
		score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		score.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	for team: Label in [_home_name, _away_name]:
		team.label_settings.font = Style.label
		team.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_away_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_build_heat(top)

	_toast_box = _pill_panel(Color(INK, 0.84), BORDER, 8, Vector2(16.0, 5.0))
	_toast_box.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_toast_box.visible = false
	_toast_box.modulate.a = 0.0
	_toast = _label("", 20, ICE, false)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_box.add_child(_toast)
	top.add_child(_toast_box)


func _build_corners() -> void:
	_readout_box = _pill_panel(Color(INK, 0.74), BORDER_SOFT, 10, Vector2(14.0, 8.0))
	_root.add_child(_readout_box)
	_readout_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT, Control.PRESET_MODE_MINSIZE, 26)
	_readout_box.grow_horizontal = Control.GROW_DIRECTION_END
	_readout_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_readout = VBoxContainer.new()
	_readout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_readout.add_theme_constant_override(&"separation", 2)
	_readout_box.add_child(_readout)
	_shot = _label("", 19, GOLD, false)
	_shot.visible = false
	_speed = _label("0 MPH", 30, ICE, false)
	_readout.add_child(_shot)
	_readout.add_child(_speed)

	_help_box = _pill_panel(Color(INK, 0.78), Color(BORDER_SOFT, 0.75), 9, Vector2(13.0, 7.0))
	_root.add_child(_help_box)
	_help_box.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 26)
	_help_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_help_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_help = _ui_label("", 16, ICE)
	_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_help_box.add_child(_help)


func _build_goal_card() -> void:
	_goal_card = _pill_panel(Color(INK, 0.92), BORDER, 10, Vector2(0.0, 0.0))
	_root.add_child(_goal_card)
	_goal_card.anchor_left = 0.0
	_goal_card.anchor_right = 0.0
	_goal_card.anchor_top = 0.932
	_goal_card.anchor_bottom = 0.932
	_goal_card.offset_left = 26.0
	_goal_card.offset_bottom = -8.0
	_goal_card.grow_horizontal = Control.GROW_DIRECTION_END
	_goal_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_goal_card.visible = false

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", 0)
	_goal_card.add_child(row)

	_goal_stripe = ColorRect.new()
	_goal_stripe.custom_minimum_size = Vector2(8.0, 68.0)
	_goal_stripe.color = GOLD
	row.add_child(_goal_stripe)

	_goal_badge = _pill_panel(Color("16263a"), Color.TRANSPARENT, 0, Vector2(8.0, 6.0))
	_goal_badge.visible = false
	_goal_crest = TextureRect.new()
	_goal_crest.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_goal_crest.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_goal_crest.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_goal_crest.custom_minimum_size = Vector2(52.0, 52.0)
	_goal_badge.add_child(_goal_crest)
	_goal_initial = _label("", 32, ICE, false)
	_goal_initial.custom_minimum_size = Vector2(52.0, 52.0)
	_goal_initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_goal_initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_goal_initial.visible = false
	_goal_badge.add_child(_goal_initial)
	row.add_child(_goal_badge)

	var pad := MarginContainer.new()
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_theme_constant_override(&"margin_left", 14)
	pad.add_theme_constant_override(&"margin_right", 18)
	pad.add_theme_constant_override(&"margin_top", 8)
	pad.add_theme_constant_override(&"margin_bottom", 8)
	row.add_child(pad)

	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override(&"separation", 1)
	pad.add_child(col)

	_goal_kicker = _ui_label("GOAL  •  LOONS", 16, GOLD)
	_goal_line = _label("#7   •   ONE-TIMER   •   68 MPH", 24, ICE, false)
	col.add_child(_goal_kicker)
	col.add_child(_goal_line)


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
		column.add_theme_constant_override(&"separation", 2)
		var bar := ProgressBar.new()
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.custom_minimum_size = Vector2(230.0, 16.0)
		bar.max_value = 1.0
		bar.step = 0.001
		bar.show_percentage = false
		bar.fill_mode = ProgressBar.FILL_END_TO_BEGIN if side == 1 else ProgressBar.FILL_BEGIN_TO_END
		var back := StyleBoxFlat.new()
		back.bg_color = Color(INK, 0.88)
		back.set_corner_radius_all(7)
		back.set_border_width_all(2)
		back.border_color = Color(BORDER, 0.85)
		var fill := StyleBoxFlat.new()
		fill.bg_color = GOLD
		fill.set_corner_radius_all(6)
		fill.set_border_width_all(1)
		fill.border_color = Color(ICE, 0.0)
		bar.add_theme_stylebox_override(&"background", back)
		bar.add_theme_stylebox_override(&"fill", fill)
		var note := _label("", 17, GOLD)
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
	_banner_stack = _centred_stack(_banner_box)
	_banner = _label("", 116, GOLD, false)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub = _ui_label("", 23, ICE)
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_stack.add_theme_constant_override(&"separation", 0)
	var title := _pill_panel(Color(INK, 0.95), Color.TRANSPARENT, 0, Vector2(35,0))
	var detail := _pill_panel(Color(CARD,0.94), Color.TRANSPARENT, 0, Vector2(22,6))
	(title.get_theme_stylebox(&"panel") as StyleBoxFlat).border_width_left = 7
	(title.get_theme_stylebox(&"panel") as StyleBoxFlat).border_color = GOLD
	_banner_stack.add_child(title)
	title.add_child(_banner)
	_banner_stack.add_child(detail)
	detail.add_child(_banner_sub)

	_matchup_bar = _pill_panel(Color("081322", 0.94), Color.TRANSPARENT, 0, Vector2(20.0, 8.0))
	var mstyle := _matchup_bar.get_theme_stylebox(&"panel") as StyleBoxFlat
	mstyle.border_width_top = 2
	mstyle.border_color = GOLD
	_matchup_bar.visible = false
	_banner_stack.add_child(_matchup_bar)

	var mrow := HBoxContainer.new()
	mrow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mrow.alignment = BoxContainer.ALIGNMENT_CENTER
	mrow.add_theme_constant_override(&"separation", 12)
	_matchup_bar.add_child(mrow)

	_matchup_home_badge = _mini_badge()
	_matchup_home_name = _label("", 20, ICE, false)
	_matchup_away_name = _label("", 20, ICE, false)
	_matchup_away_badge = _mini_badge()
	_matchup_weather = _ui_label("", 15, BLUE)
	mrow.add_child(_matchup_home_badge)
	mrow.add_child(_matchup_home_name)
	mrow.add_child(_ui_label("VS", 14, GOLD))
	mrow.add_child(_matchup_away_name)
	mrow.add_child(_matchup_away_badge)
	var sep := ColorRect.new()
	sep.color = Color(BORDER, 0.65)
	sep.custom_minimum_size = Vector2(2.0, 22.0)
	sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mrow.add_child(sep)
	mrow.add_child(_matchup_weather)


func _build_chyron() -> void:
	_chyron = _pill_panel(Color(INK, 0.92), BORDER, 10, Vector2(14.0, 7.0))
	_chyron.process_mode = Node.PROCESS_MODE_ALWAYS
	_chyron.anchor_left = 0.5
	_chyron.anchor_right = 0.5
	_chyron.anchor_top = 1.0
	_chyron.anchor_bottom = 1.0
	_chyron.offset_bottom = -12.0
	_chyron.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_chyron.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var style := _chyron.get_theme_stylebox(&"panel") as StyleBoxFlat
	style.set_border_width_all(2)
	style.shadow_size = 8
	style.shadow_color = Color(0.0, 0.0, 0.0, 0.42)
	style.shadow_offset = Vector2(0.0, 2.0)
	_chyron.visible = false
	_chyron.modulate.a = 0.0
	add_child(_chyron)

	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override(&"separation", 10)
	_chyron.add_child(row)

	_chyron_dot = Panel.new()
	_chyron_dot.custom_minimum_size = Vector2(9.0, 9.0)
	_chyron_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var dot_style := StyleBoxFlat.new()
	dot_style.bg_color = GOLD
	dot_style.set_corner_radius_all(5)
	_chyron_dot.add_theme_stylebox_override(&"panel", dot_style)
	row.add_child(_chyron_dot)

	_chyron_badge = _pill_panel(GOLD, Color(0, 0, 0, 0), 6, Vector2(9.0, 2.0))
	_chyron_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_chyron_speaker = _label("DAVE", 16, INK, false)
	_chyron_badge.add_child(_chyron_speaker)
	row.add_child(_chyron_badge)

	_chyron_text = _ui_label("", 17, ICE)
	_chyron_text.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_chyron_text)


func _centred_stack(parent: Control) -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	parent.add_child(stack)
	stack.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_MINSIZE)
	stack.grow_horizontal = Control.GROW_DIRECTION_BOTH
	stack.grow_vertical = Control.GROW_DIRECTION_BOTH
	return stack


func _pill_panel(bg: Color, border: Color, radius: int, pad: Vector2) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(mini(radius, 6))
	style.content_margin_left = pad.x
	style.content_margin_right = pad.x
	style.content_margin_top = pad.y
	style.content_margin_bottom = pad.y
	panel.add_theme_stylebox_override(&"panel", style)
	return panel


func _mini_badge() -> PanelContainer:
	var badge := _pill_panel(GOLD, Color.TRANSPARENT, 4, Vector2(4.0, 3.0))
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var mark := TextureRect.new()
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mark.custom_minimum_size = Vector2(30.0, 30.0)
	badge.add_child(mark)
	var initial := _label("", 20, ICE, false)
	initial.custom_minimum_size = mark.custom_minimum_size
	initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	badge.add_child(initial)
	return badge


func _set_mini_badge(badge: PanelContainer, color: Color, team := "") -> void:
	(badge.get_theme_stylebox(&"panel") as StyleBoxFlat).bg_color = color
	var mark := badge.get_child(0) as TextureRect
	mark.texture = Team.CRESTS.get(team)
	mark.visible = mark.texture != null
	var initial := badge.get_child(1) as Label
	initial.visible = mark.texture == null and not team.is_empty()
	initial.text = team.left(1)
	initial.label_settings.font_color = INK if color.get_luminance() > 0.45 else ICE


func _chip() -> PanelContainer:
	var chip := _pill_panel(GOLD, Color.TRANSPARENT, 0, Vector2(4,0))
	var mark := TextureRect.new()
	mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mark.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mark.custom_minimum_size = Vector2(51, 50)
	chip.add_child(mark)
	var initial := _label("", 37, ICE, false)
	initial.custom_minimum_size = mark.custom_minimum_size
	initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	chip.add_child(initial)
	return chip


func _set_chip_color(chip: PanelContainer, color: Color, team := "") -> void:
	(chip.get_theme_stylebox(&"panel") as StyleBoxFlat).bg_color = color
	var mark := chip.get_child(0) as TextureRect
	mark.texture = Team.CRESTS.get(team)
	mark.visible = mark.texture != null
	var initial := chip.get_child(1) as Label
	initial.visible = mark.texture == null and not team.is_empty()
	initial.text = team.left(1)
	initial.label_settings.font_color = INK if color.get_luminance() > 0.45 else ICE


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


func _ui_label(text: String, size: int, color: Color) -> Label:
	var settings := LabelSettings.new()
	settings.font = _ui_font
	settings.font_size = size
	settings.font_color = color
	var label := Label.new()
	label.text = text
	label.label_settings = settings
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
