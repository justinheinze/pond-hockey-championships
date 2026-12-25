class_name Clubhouse
extends Control
## The menu and match overlays share a 1920 x 1080 virtual canvas.
## Runs while the rink is paused. Supports mouse hover/click, WASD & Arrow keys,
## Q/E or LB/RB tab switching, and Gamepad D-pad + Left Stick navigation.
signal chosen(option: int)
signal adjust(row: int, direction: int)
signal back
signal moved
signal reconnected
signal tab_changed(tab: int)
signal drag_spin(delta_x: float)
## A letter typed on the Team Builder's name row. "\b" is backspace.
signal typed(text: String)
signal mute_requested
## A key or pad button pressed for the row that was listening for one.
signal captured(row: int, event: InputEvent)
signal fullscreen_requested

var roster: LocalRoster
## The online session, for the lobby page to draw who is in it.
var net: NetSession

enum Page {
	NONE, TITLE, PLAY, PRACTICE, CLUBHOUSE, SETTINGS,
	SETUP, PAUSE, RESULTS, DRAW, LOBBY, SKILLS, GUIDE,
	LOCKER, CAREER, TABLE, BUILDER, TROPHIES, ONLINE, NET_LOBBY, BENCH
}

const Style := preload("res://src/ui/pond_style.gd")
const INK := Style.INK
const CARD := Color("162940")
const CARD_HOVER := Color("1f4760")
const CARD_QUIET := Color("0b1626")
const BORDER := Style.BORDER
const BORDER_SOFT := Style.BORDER_SOFT
const ICE := Style.ICE
const GOLD := Style.GOLD
const GOLD_DIM := Color("d6a430")
const BLUE := Style.BLUE
const TEAL := Style.TEAL
const DANGER := Color("df5656")

const PRIMARY_LABELS := [
	"PLAY", "DROP THE PUCK", "DRAW BRACKET", "PLAY THE CUP",
	"START CAREER", "CONTINUE", "START DRILL", "RESUME",
	"REMATCH", "KEEP THIS TEAM", "DONE", "STANDINGS", "NEXT SEASON",
	"HOST A GAME", "HOST LAN GAME", "CONNECT",
]
const QUIET_LABELS := ["BACK", "QUIT", "MAIN MENU", "NEW CAREER", "DELETE TEAM",
	"LEAVE", "LEAVE GAME", "CANCEL", "BACK TO LOBBY", "COPY CODE"]

var page := Page.NONE
var index := 0
var rows: Array = []
var tabs: Array = []
var tab_index := 0
var heading := ""
var subtitle := ""
var breadcrumb := ""
## Two lines about a club or setting, split by "|".
var scout := ""
var home: Team
var away: Team
var cup: Cup
var career: Career
var place := "LAKE NOKOMIS"
var font := Style.body
var _pad_hints := false
const BADGE := preload("res://art/marks/crest.png")
var display := Style.display

# Cached virtual-space hit rects updated each draw for crisp mouse interaction.
var _scale_factor := 1.0
var _offset := Vector2.ZERO
var _panel_rect := Rect2()
var _hit_rows: Array[Rect2] = []
var _hit_left: Array[Rect2] = []
var _hit_right: Array[Rect2] = []
var _hit_slider: Array[Rect2] = []
var _hit_tabs: Array[Rect2] = []
var _hit_back := Rect2()
var _hit_cta := Rect2()
var _hover_arrow := Vector2i(-1, 0)  # (row, -1 left / +1 right)
var _hover_tab := -1
var _hover_back := false
var _dragging := false
var _dragging_slider := -1
## A list longer than its panel shows a window of rows, starting at this one.
var _scroll := 0
## The row waiting for a key or button to be pressed for it, or -1. Set with
## listen(); the press arrives on `captured` and Escape calls it off.
var listening := -1

# Debounced gamepad left-stick navigation.
var _stick := Vector2.ZERO
var _stick_dir := Vector2i.ZERO
var _stick_timer := 0.0
var _stick_held := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	texture_filter = Control.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	hide()


func show_page(next: Page, title: String, items: Array, selected := 0, sub := "",
		crumb := "", page_tabs: Array = [], active_tab := 0) -> void:
	var same_page := page == next
	page = next
	rows = items
	index = clampi(selected, 0, maxi(0, rows.size() - 1))
	heading = title
	subtitle = sub
	breadcrumb = crumb
	tabs = page_tabs
	tab_index = clampi(active_tab, 0, maxi(0, tabs.size() - 1))
	scout = ""
	listening = -1
	if not same_page:
		_scroll = 0
		_hover_arrow = Vector2i(-1, 0)
		_hover_tab = -1
		_hover_back = false
		_dragging = false
		_dragging_slider = -1
	visible = page != Page.NONE
	mouse_filter = MOUSE_FILTER_STOP if visible else MOUSE_FILTER_IGNORE
	queue_redraw()


func close() -> void:
	show_page(Page.NONE, "", [])
	home = null
	away = null
	cup = null
	career = null


static func accept(event: InputEvent) -> bool:
	return event.is_action_pressed("ui_accept") or button(event, JOY_BUTTON_A)


static func button(event: InputEvent, btn: JoyButton) -> bool:
	return event is InputEventJoypadButton and event.button_index == btn and event.pressed


func _process(dt: float) -> void:
	if visible and listening >= 0:
		queue_redraw()
	if not visible or page == Page.LOBBY or (page == Page.PAUSE and roster != null and roster.missing_player() != null):
		_stick_dir = Vector2i.ZERO
		_stick_held = false
		return
	var desired := Vector2i.ZERO
	if absf(_stick.y) >= absf(_stick.x) and absf(_stick.y) > 0.55:
		desired.y = 1 if _stick.y > 0.0 else -1
	elif absf(_stick.x) > 0.55:
		desired.x = 1 if _stick.x > 0.0 else -1
	if desired == Vector2i.ZERO:
		_stick_dir = Vector2i.ZERO
		_stick_held = false
		return
	if desired != _stick_dir:
		_stick_dir = desired
		_stick_held = false
		_stick_timer = 0.32
		_step_direction(desired)
	else:
		_stick_timer -= dt
		if _stick_timer <= 0.0:
			_stick_held = true
			_stick_timer = 0.13
			_step_direction(desired)


func _step_direction(dir: Vector2i) -> void:
	if dir.y != 0 and not rows.is_empty() and page not in [Page.GUIDE, Page.TROPHIES]:
		index = posmod(index + dir.y, rows.size())
		moved.emit()
		queue_redraw()
	elif dir.x != 0:
		if page in [Page.GUIDE, Page.TROPHIES]:
			adjust.emit(0, dir.x)
		elif not rows.is_empty():
			adjust.emit(index, dir.x)


func _to_virtual(pos: Vector2) -> Vector2:
	return (pos - _offset) / maxf(_scale_factor, 0.0001)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	var pad := _pad_hints
	if event is InputEventJoypadButton or (event is InputEventJoypadMotion and event.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y] and absf(event.axis_value) > 0.55):
		pad = true
	elif event is InputEventKey or event is InputEventMouse:
		pad = false
	if pad != _pad_hints:
		_pad_hints = pad
		queue_redraw()
	if listening >= 0:
		_listen_input(event)
		return
	if event is InputEventJoypadMotion:
		if roster != null and roster.local and roster.find_device(event.device) == null:
			return
		if event.axis == JOY_AXIS_LEFT_X:
			_stick.x = event.axis_value
		elif event.axis == JOY_AXIS_LEFT_Y:
			_stick.y = event.axis_value
		return
	if event is InputEventMouseMotion:
		_handle_mouse_motion(event)
		return
	if event is InputEventMouseButton:
		if _handle_mouse_button(event):
			get_viewport().set_input_as_handled()
		return
	if page == Page.LOBBY:
		_lobby_input(event)
		get_viewport().set_input_as_handled()
		return
	if page == Page.PAUSE and roster != null and roster.missing_player() != null:
		_reconnect_input(event)
		get_viewport().set_input_as_handled()
		return
	if roster != null and roster.local and event is InputEventJoypadButton and roster.find_device(event.device) == null:
		return
	if button(event, JOY_BUTTON_B) and page == Page.TITLE:
		return
	if naming() and event is InputEventKey and event.pressed:
		var letter := ""
		if page == Page.ONLINE and event.keycode == KEY_V and event.is_command_or_control_pressed():
			# A code somebody sent, pasted in.
			for pasted in DisplayServer.clipboard_get().strip_edges().left(40):
				typed.emit(pasted)
			get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_BACKSPACE:
			letter = "\b"
		elif event.unicode >= 32 and event.unicode < 127:
			letter = char(event.unicode)
		if letter != "":
			typed.emit(letter)
			get_viewport().set_input_as_handled()
			return
	var mute_key := KEY_V if roster != null and roster.find_device(LocalPlayer.ARROWS) != null else KEY_M
	if event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == mute_key:
		mute_requested.emit()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed(&"toggle_fullscreen"):
		fullscreen_requested.emit()
		get_viewport().set_input_as_handled()
		return
	# Tab switching with Q / E or LB / RB on tabbed pages.
	if not tabs.is_empty():
		var tab_step := 0
		if button(event, JOY_BUTTON_LEFT_SHOULDER) or _key_pressed(event, KEY_Q):
			tab_step = -1
		elif button(event, JOY_BUTTON_RIGHT_SHOULDER) or _key_pressed(event, KEY_E):
			tab_step = 1
		if tab_step != 0:
			tab_changed.emit(posmod(tab_index + tab_step, tabs.size()))
			get_viewport().set_input_as_handled()
			return
	if page in [Page.GUIDE, Page.TROPHIES] and (_is_left(event, false) or _is_right(event, false)):
		adjust.emit(0, 1 if _is_right(event, false) else -1)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") or button(event, JOY_BUTTON_B) or _key_pressed(event, KEY_BACKSPACE) \
			or (page == Page.PAUSE and (event.is_action_pressed("pause_game") or button(event, JOY_BUTTON_START))):
		back.emit()
	elif _is_up(event) or _is_down(event):
		if not rows.is_empty() and page not in [Page.GUIDE, Page.TROPHIES]:
			index = posmod(index + (1 if _is_down(event) else -1), rows.size())
			moved.emit()
			queue_redraw()
	elif _is_left(event, _long()) or _is_right(event, _long()):
		if not rows.is_empty():
			adjust.emit(index, 1 if _is_right(event, true) else -1)
	elif accept(event) or _key_pressed(event, KEY_SPACE):
		chosen.emit(index)
	else:
		return
	get_viewport().set_input_as_handled()


## Wait for the next key or pad button, for the row that is highlighted.
func listen(row: int) -> void:
	listening = row
	_stick = Vector2.ZERO
	queue_redraw()


## While a row is listening, every press is its answer: nothing else on the
## page reacts. Escape, or the mouse, calls it off.
func _listen_input(event: InputEvent) -> void:
	var row := listening
	if event is InputEventKey:
		if event.pressed and not event.echo:
			listening = -1
			if event.physical_keycode != KEY_ESCAPE:
				captured.emit(row, event)
			queue_redraw()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		if event.pressed:
			listening = -1
			queue_redraw()
		get_viewport().set_input_as_handled()
	elif event is InputEventJoypadButton:
		if event.pressed:
			listening = -1
			captured.emit(row, event)
			queue_redraw()
		get_viewport().set_input_as_handled()
	elif event is InputEventJoypadMotion:
		# A trigger pulled most of the way counts as a button.
		if event.axis in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT] and event.axis_value > 0.6:
			listening = -1
			captured.emit(row, event)
			queue_redraw()
		get_viewport().set_input_as_handled()


func _key_pressed(event: InputEvent, code: Key, allow_echo := false) -> bool:
	return event is InputEventKey and event.pressed and (allow_echo or not event.echo) and event.physical_keycode == code


func _is_up(event: InputEvent) -> bool:
	return event.is_action_pressed("ui_up") or _key_pressed(event, KEY_W)


func _is_down(event: InputEvent) -> bool:
	return event.is_action_pressed("ui_down") or _key_pressed(event, KEY_S)


func _is_left(event: InputEvent, allow_echo: bool) -> bool:
	return event.is_action_pressed("ui_left", allow_echo) or _key_pressed(event, KEY_A, allow_echo)


func _is_right(event: InputEvent, allow_echo: bool) -> bool:
	return event.is_action_pressed("ui_right", allow_echo) or _key_pressed(event, KEY_D, allow_echo)


func _handle_mouse_motion(event: InputEventMouseMotion) -> void:
	if _dragging:
		drag_spin.emit(event.relative.x)
		return
	var pt := _to_virtual(event.position)
	if _dragging_slider >= 0 and _dragging_slider < _hit_slider.size() and _hit_slider[_dragging_slider].size.x > 0.0:
		_scrub_slider(_dragging_slider, pt.x)
		return
	var changed := false
	var next_back := _hit_back.has_point(pt)
	if next_back != _hover_back:
		_hover_back = next_back
		changed = true
	var next_tab := -1
	for i in _hit_tabs.size():
		if _hit_tabs[i].has_point(pt):
			next_tab = i
			break
	if next_tab != _hover_tab:
		_hover_tab = next_tab
		changed = true
	var next_arrow := Vector2i(-1, 0)
	for i in _hit_rows.size():
		if i < _hit_left.size() and _hit_left[i].has_point(pt):
			next_arrow = Vector2i(i, -1)
		elif i < _hit_right.size() and _hit_right[i].has_point(pt):
			next_arrow = Vector2i(i, 1)
		if _hit_rows[i].has_point(pt):
			if i != index and page not in [Page.GUIDE, Page.TROPHIES, Page.LOBBY]:
				index = i
				moved.emit()
				changed = true
			break
	if next_arrow != _hover_arrow:
		_hover_arrow = next_arrow
		changed = true
	if changed:
		queue_redraw()


func _handle_mouse_button(event: InputEventMouseButton) -> bool:
	if event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_dragging = false
		_dragging_slider = -1
		return false
	if not event.pressed:
		return false
	if event.button_index == MOUSE_BUTTON_RIGHT:
		if page != Page.TITLE:
			back.emit()
			return true
		return false
	if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		if rows.size() > _rows_shown() and page not in [Page.GUIDE, Page.TROPHIES, Page.LOBBY]:
			index = clampi(index + (1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1), 0, rows.size() - 1)
			moved.emit()
			queue_redraw()
			return true
		return false
	if event.button_index != MOUSE_BUTTON_LEFT:
		return false
	var pt := _to_virtual(event.position)
	if _hit_back.has_point(pt):
		back.emit()
		return true
	for i in _hit_tabs.size():
		if _hit_tabs[i].has_point(pt):
			if i != tab_index:
				tab_changed.emit(i)
			return true
	if page == Page.LOBBY:
		if _hit_cta.has_point(pt) and roster != null and roster.players.size() >= 2:
			chosen.emit(0)
			return true
		return false
	if page in [Page.GUIDE, Page.TROPHIES]:
		if _hit_cta.has_point(pt):
			chosen.emit(0)
			return true
		return false
	for i in _hit_rows.size():
		if i < _hit_left.size() and _hit_left[i].has_point(pt):
			index = i
			adjust.emit(i, -1)
			return true
		if i < _hit_right.size() and _hit_right[i].has_point(pt):
			index = i
			adjust.emit(i, 1)
			return true
		if i < _hit_slider.size() and _hit_slider[i].has_point(pt):
			index = i
			_dragging_slider = i
			_scrub_slider(i, pt.x)
			return true
		if _hit_rows[i].has_point(pt):
			index = i
			chosen.emit(i)
			return true
	if _long() and not _panel_rect.has_point(pt):
		_dragging = true
		return true
	return false


func _slider_notch(label: String, val_text: String) -> Vector2i:
	if label == "RESOLUTION":
		if val_text == "AUTO":
			return Vector2i(0, 6)
		if val_text.ends_with("%") and val_text.trim_suffix("%").is_valid_int():
			return Vector2i(clampi(roundi(float(val_text.trim_suffix("%")) / 10.0) - 4, 1, 6), 6)
		return Vector2i(-1, 0)
	if val_text.ends_with("%") and val_text.trim_suffix("%").is_valid_int():
		return Vector2i(clampi(roundi(float(val_text.trim_suffix("%")) / 10.0), 0, 10), 10)
	return Vector2i(-1, 0)


func _scrub_slider(row_idx: int, virtual_x: float) -> void:
	if row_idx < 0 or row_idx >= rows.size() or row_idx >= _hit_slider.size():
		return
	var bar := _hit_slider[row_idx]
	if bar.size.x <= 0.0:
		return
	var pieces: PackedStringArray = str(rows[row_idx]).split("|")
	if pieces.size() < 2:
		return
	var notch := _slider_notch(pieces[0], pieces[1])
	if notch.y <= 0:
		return
	var frac := clampf((virtual_x - bar.position.x) / maxf(bar.size.x, 1.0), 0.0, 1.0)
	var target_step := roundi(frac * float(notch.y))
	var delta := target_step - notch.x
	if delta != 0:
		adjust.emit(row_idx, delta)


## Pages with a live 3D skater on the left and a tabbed panel on the right.
func _long() -> bool:
	return page in [Page.LOCKER, Page.BUILDER]


## Show pad buttons in the hints before anything has been pressed: a
## handheld is played on the pad it is built around.
func pad_first() -> void:
	_pad_hints = true
	queue_redraw()


## True while the hints name pad buttons, which is while the pad was the last
## thing touched.
func on_pad() -> bool:
	return _pad_hints


## Where the row being typed in sits on the screen, in pixels, so a keyboard
## drawn over the game can stay clear of it.
func field_rect() -> Rect2i:
	if index < 0 or index >= _hit_rows.size():
		return Rect2i()
	var row := _hit_rows[index]
	var on_screen := get_viewport().get_screen_transform() * get_global_transform() \
		* Rect2(row.position * _scale_factor + _offset, row.size * _scale_factor)
	return Rect2i(on_screen)


## True while the keyboard is spelling a club's name in the Team Builder.
func naming() -> bool:
	if page == Page.ONLINE:
		return index < rows.size() and str(rows[index]).begins_with("CODE|")
	return page == Page.BUILDER and index < rows.size() and str(rows[index]).begins_with("NAME|")


func _reconnect_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	var source := LocalPlayer.SOLO
	if button(event, JOY_BUTTON_A):
		source = event.device
	elif event is InputEventKey:
		match event.physical_keycode:
			KEY_1: source = LocalPlayer.WASD
			KEY_2: source = LocalPlayer.ARROWS
			KEY_ENTER, KEY_KP_ENTER: chosen.emit(0)
	if source != LocalPlayer.SOLO and roster.rejoin(source):
		reconnected.emit()


# ------------------------------------------------------------------ drawing --

func _text(value: String, x: float, y: float, px: int, color := ICE, width := 0.0, big := false) -> void:
	var face: Font = display if big else font
	px = Style.fit(face, value, px, width)
	var alignment := HORIZONTAL_ALIGNMENT_CENTER if width > 0 else HORIZONTAL_ALIGNMENT_LEFT
	draw_string(face, Vector2(x, y), value, alignment, width if width > 0 else -1.0, px, color)


func _box(x: float, y: float, w: float, h: float, color: Color) -> void:
	draw_rect(Rect2(x, y, w, h), color)


func _card(rect: Rect2, fill: Color, radius := 10, border := Color(0, 0, 0, 0), border_w := 1, shadow := 0) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	radius = mini(radius, 6)
	style.corner_radius_top_left = radius
	style.corner_radius_top_right = radius
	style.corner_radius_bottom_left = radius
	style.corner_radius_bottom_right = radius
	if border.a > 0.001:
		style.border_color = border
		style.border_width_left = border_w
		style.border_width_right = border_w
		style.border_width_top = border_w
		style.border_width_bottom = border_w
	if shadow > 0:
		style.shadow_color = Color(0.0, 0.03, 0.07, 0.45)
		style.shadow_size = shadow
		style.shadow_offset = Vector2(0, 8)
	draw_style_box(style, rect)


func _is_primary_label(label: String) -> bool:
	return label in PRIMARY_LABELS or label.begins_with("PLAY ")


func _is_quiet_label(label: String) -> bool:
	return label in QUIET_LABELS


func _draw_back_pill(panel_x: float, panel_y: float, panel_w: float) -> void:
	if page == Page.TITLE or (page == Page.PAUSE and roster != null and roster.missing_player() != null):
		_hit_back = Rect2()
		return
	var pill := Rect2(panel_x + panel_w - 176, panel_y + 34, 126, 40)
	_hit_back = pill
	_card(pill, CARD_HOVER if _hover_back else CARD_QUIET, 8, GOLD if _hover_back else BORDER, 1)
	var color := GOLD if _hover_back else BLUE
	_chevron(pill.position + Vector2(25, 20), -1, color, 6)
	_line(Style.label, "BACK", pill.position.x + 44, pill.position.y + 27, 19, color, 72)


func _line(face: Font, value: String, x: float, y: float, px: int, color: Color, limit: float) -> void:
	draw_string(face, Vector2(x, y), value, HORIZONTAL_ALIGNMENT_LEFT, -1, Style.fit(face, value, px, limit), color)


func _chevron(at: Vector2, direction: int, color: Color, radius := 7.0) -> void:
	var dx := radius * 0.55 * direction
	draw_polyline(PackedVector2Array([at + Vector2(-dx, -radius), at + Vector2(dx, 0),
		at + Vector2(-dx, radius)]), color, 2.8, true)


# Small line marks on a common 32-unit grid.
func _menu_mark(label: String, pos: Vector2, color: Color) -> void:
	match label:
		"PLAY":
			draw_colored_polygon(PackedVector2Array([pos + Vector2(-9,-14), pos + Vector2(14,0),
				pos + Vector2(-9,14)]), color)
		"PRACTICE":
			draw_arc(pos, 12, 0, TAU, 40, color, 2.6, true)
			draw_circle(pos, 4, color, true, -1, true)
			for axis in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
				draw_line(pos + axis * 9, pos + axis * 17, color, 2.6, true)
		"CLUBHOUSE":
			var shirt := PackedVector2Array()
			for point in [Vector2(-6,-13), Vector2(-12,-10), Vector2(-17,0), Vector2(-10,4),
					Vector2(-9,1), Vector2(-9,14), Vector2(9,14), Vector2(9,1), Vector2(10,4),
					Vector2(17,0), Vector2(12,-10), Vector2(6,-13), Vector2(0,-7), Vector2(-6,-13)]:
				shirt.append(pos + point)
			draw_polyline(shirt, color, 2.5, true)
			draw_line(pos + Vector2(-9,8), pos + Vector2(9,8), color, 2.4, true)
		"SETTINGS":
			for j in [-1, 0, 1]:
				var level := pos + Vector2(0, j * 11)
				draw_line(level + Vector2(-15,0), level + Vector2(15,0), color, 2.5, true)
				draw_circle(level + Vector2(6 if j == 0 else -6, 0), 4, color, true, -1, true)
		"QUIT":
			draw_arc(pos, 13, -PI * 0.30, PI * 1.30, 35, color, 2.8, true)
			draw_line(pos + Vector2(0,-16), pos, color, 2.8, true)


func _hints(x: float, y: float, actions: Array) -> void:
	for action in actions:
		var key: String = action[1] if _pad_hints else action[0]
		if key.is_empty():
			continue
		var width := maxf(34, Style.label.get_string_size(key, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x + 18)
		_card(Rect2(x, y - 23, width, 32), Color(ICE, 0.06), 5, Color(BLUE, 0.46))
		draw_string(Style.label, Vector2(x, y), key, HORIZONTAL_ALIGNMENT_CENTER, width, 18, ICE)
		x += width + 10
		_text(action[2], x, y, 20, BLUE)
		x += font.get_string_size(action[2], HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x + 32


func _draw_tabs(x: float, y: float, w: float) -> void:
	_hit_tabs.clear()
	if tabs.is_empty():
		return
	var tab_w := w / tabs.size()
	_box(x, y + 42, w, 2, BORDER)
	for i in tabs.size():
		var r := Rect2(x + i * tab_w, y, tab_w, 44)
		_hit_tabs.append(r)
		var active := i == tab_index
		var hover := i == _hover_tab
		if active or hover:
			_box(r.position.x, r.end.y - 4, tab_w, 4, GOLD if active else TEAL)
		var value := str(tabs[i])
		var px := Style.fit(Style.label, value, 23, tab_w - 14)
		draw_string(Style.label, r.position + Vector2(0, 28), value, HORIZONTAL_ALIGNMENT_CENTER,
			tab_w, px, GOLD if active else (ICE if hover else BLUE))


func _draw() -> void:
	_hit_rows.clear()
	_hit_left.clear()
	_hit_right.clear()
	_hit_slider.clear()
	_hit_tabs.clear()
	_hit_back = Rect2()
	_hit_cta = Rect2()
	_panel_rect = Rect2()

	_scale_factor = minf(size.x / 1920.0, size.y / 1080.0)
	_offset = (size - Vector2(1920, 1080) * _scale_factor) / 2.0

	if page == Page.TITLE:
		var left := Color(INK, 0.98)
		var right := Color(INK, 0.02)
		draw_polygon(PackedVector2Array([Vector2.ZERO, Vector2(size.x*0.78,0), Vector2(size.x*0.60,size.y), Vector2(0,size.y)]),
			PackedColorArray([left,right,right,left]))
	elif not _long():
		draw_rect(Rect2(Vector2.ZERO, size), Color(INK, 0.58))
	draw_set_transform(_offset, 0, Vector2.ONE * _scale_factor)

	if _long():
		_draw_locker()
	elif page == Page.TABLE:
		_draw_table()
	elif page == Page.TROPHIES:
		_draw_trophies()
	elif page == Page.GUIDE:
		_draw_guide()
	elif page == Page.LOBBY:
		_draw_lobby()
	elif page == Page.NET_LOBBY:
		_draw_net_lobby()
	elif page == Page.DRAW:
		_draw_bracket()
	elif page == Page.RESULTS:
		_draw_results()
	else:
		_draw_standard_menu()


func _draw_slab(rect: Rect2, colour: Color, cut: float) -> void:
	var p := rect.position
	var q := rect.end
	draw_colored_polygon(PackedVector2Array([p, Vector2(q.x, p.y), Vector2(q.x - cut, q.y), Vector2(p.x, q.y)]), colour)


# Extend the panel to the window edges on taller and ultrawide screens.
func _draw_seam(start: Vector2, end: Vector2, right: bool) -> void:
	var extra := _offset / _scale_factor
	var edge := 1920.0 + extra.x if right else -extra.x
	var slope := (end.x - start.x) / (end.y - start.y)
	var top := start - Vector2(slope, 1) * extra.y
	var bottom := end + Vector2(slope, 1) * extra.y
	draw_colored_polygon(PackedVector2Array([Vector2(edge, top.y), top, bottom, Vector2(edge, bottom.y)]),
		Color(INK, 0.955 if right else 0.90))
	draw_line(top, bottom, Color(ICE, 0.36), 2, true)
	draw_line(top, start.lerp(end, 0.24), GOLD, 8, true)


func _draw_title_header(x: float, y: float) -> void:
	_draw_seam(Vector2(985, -20), Vector2(795, 1100), false)
	draw_texture_rect(BADGE, Rect2(x - 20, y + 22, 174, 174), false)
	_line(display, "WARMING HOUSE", x + 155, y + 100, 82, ICE, 518)
	_line(display, "HOCKEY", x + 156, y + 168, 69, GOLD, 518)
	var pin := Vector2(x + 11, y + 230)
	draw_arc(pin, 10, PI * 0.78, PI * 2.22, 40, BLUE, 2.5, true)
	draw_polyline(PackedVector2Array([pin + Vector2(-8,6), pin + Vector2(0,17), pin + Vector2(8,6)]), BLUE, 2.5, true)
	draw_circle(pin, 3.2, BLUE, true, -1, true)
	_line(Style.label, place + "    /    MINNESOTA", x + 38, y + 241, 21, BLUE, 590)


func _draw_standard_menu() -> void:
	var is_title := page == Page.TITLE
	var w := 748.0 if is_title else 900.0
	var x := 76.0 if is_title else (1920.0 - w) * 0.5
	var h := 902.0 if is_title else 888.0
	var y := (1080.0 - h) * 0.5
	_panel_rect = Rect2(x, y, w, h)

	var content_top := y + 235.0
	if is_title:
		_draw_title_header(x + 48, y)
		content_top = y + 294
	else:
		_card(_panel_rect, Color(INK, 0.97), 6, Color(BORDER, 0.7), 1, 18)
		_draw_slab(Rect2(x + 50, y, 94, 6), GOLD, 3)
		_draw_slab(Rect2(x + 150, y, 24, 6), ICE, 3)
		_line(Style.label, breadcrumb, x + 52, y + 61, 20, TEAL, w - 246)
		_draw_back_pill(x, y, w)
		_line(display, heading, x + 48, y + 149, 72, ICE, w - 96)
		_line(font, subtitle, x + 52, y + 196, 25, BLUE, w - 104)
		if not tabs.is_empty():
			_draw_tabs(x + 48, y + 214, w - 96)
			content_top = y + 276.0

	var shown := _rows_shown()
	var scrolls := rows.size() > shown
	var count := mini(rows.size(), shown)
	var tight := count >= 7
	var compact := count >= 6
	var row_h := 76.0 if is_title else (54.0 if tight else (60.0 if compact else 70.0))
	var row_gap := 8.0
	if count > 8 or (count > 7 and not tabs.is_empty()):
		row_h = 47.0
		row_gap = 6.0
	if count > 9 or (count > 8 and not tabs.is_empty()) or scrolls:
		row_h = 43.0
		row_gap = 5.0
	# Keep the highlighted row inside the window of a long list.
	_scroll = clampi(_scroll, maxi(0, index - shown + 1), mini(index, maxi(0, rows.size() - shown))) if scrolls else 0
	var cursor_y := content_top
	var prev_kind := ""
	for i in rows.size():
		if i < _scroll or i >= _scroll + shown:
			_hit_rows.append(Rect2())
			_hit_left.append(Rect2())
			_hit_right.append(Rect2())
			_hit_slider.append(Rect2())
			continue
		var pieces: PackedStringArray = str(rows[i]).split("|")
		var label := pieces[0]
		var kind := _row_kind(label, pieces.size() > 1)
		if not scrolls and prev_kind != "" and ((prev_kind == "setting" and kind == "primary") or (prev_kind != "quiet" and kind == "quiet")):
			cursor_y += 12 if compact else 18
		_draw_row(i, str(rows[i]), x + 48, cursor_y, w - 96, row_h, i == index, kind)
		cursor_y += row_h + row_gap
		prev_kind = kind
	if scrolls:
		# How far down the list the window is, and that there is more either way.
		var rail := Rect2(x + w - 30, content_top, 4, shown * (row_h + row_gap) - row_gap)
		_box(rail.position.x, rail.position.y, rail.size.x, rail.size.y, Color(ICE, 0.10))
		var thumb_h := rail.size.y * shown / rows.size()
		_box(rail.position.x, rail.position.y + (rail.size.y - thumb_h) * _scroll / maxf(1.0, rows.size() - shown), rail.size.x, thumb_h, TEAL)

	var footer_y := y + h - 43.0
	if is_title:
		_line(font, subtitle, x + 48, footer_y - 76, 23, TEAL, w - 96)
	elif scout != "":
		var lines := scout.split("|")
		_line(Style.label, lines[0], x + 52, footer_y - 89, 22, TEAL, w - 104)
		if lines.size() > 1:
			_line(font, lines[1], x + 52, footer_y - 56, 22, BLUE, w - 104)

	var hints := [["↑ ↓", "D-pad", "Navigate"], ["Enter", "A", "Select"], ["Esc", "B", "Back"]]
	if is_title:
		hints[2] = ["Esc", "", "Quit"]
	elif page in [Page.SETUP, Page.SKILLS, Page.SETTINGS]:
		hints[0] = ["← →", "D-pad", "Change"]
		if not tabs.is_empty():
			hints[1] = ["Q E", "LB RB", "Tab"]
			if listening >= 0:
				hints = [["Esc", "", "Leave it as it was"]]
	elif page == Page.ONLINE and naming():
		var paste := "Cmd V" if OS.has_feature("macos") else "Ctrl V"
		hints = [[paste, paste, "Paste code"], ["Enter", "A", "Connect"], ["Esc", "B", "Back"]]
	elif page == Page.PAUSE:
		hints[2][2] = "Resume"
		if roster != null and roster.missing_player() != null:
			hints = [["Enter", "A", "End game and return to the main menu"]]
			if roster.find_device(LocalPlayer.WASD) == null:
				_text("1     Use WASD instead", x + 52, y + 480, 28, TEAL)
			if roster.find_device(LocalPlayer.ARROWS) == null:
				_text("2     Use arrow keys instead", x + 52, y + 540, 28, TEAL)
	_hints(x + 48, footer_y, hints)


## How many rows the standard panel has room for. A longer list scrolls.
func _rows_shown() -> int:
	if page == Page.TITLE:
		return 99
	return 10 if tabs.is_empty() else 9


func _row_kind(label: String, has_value: bool) -> String:
	if _is_quiet_label(label):
		return "quiet"
	if _is_primary_label(label):
		return "primary"
	if not has_value or page in [Page.PLAY, Page.CLUBHOUSE, Page.BENCH] or (page == Page.ONLINE and label != "CODE"):
		return "action"
	return "setting"


func _draw_row(i: int, value: String, x: float, y: float, w: float, h: float, active: bool, kind := "action") -> void:
	var pieces: PackedStringArray = value.split("|")
	var label := pieces[0]
	var rect := Rect2(x, y, w, h)
	_hit_rows.append(rect)

	var is_armed := label == "DELETE TEAM" and pieces.size() > 1
	var is_locked := pieces.size() > 1 and pieces[1] == "STEAM ONLY"
	var is_badge := pieces.size() > 1 and (
		(page == Page.CAREER and label in ["CONTINUE", "NEW CAREER"])
		or (page == Page.PLAY and label in ["CAREER", "ONLINE PLAY"])
		or (page == Page.CLUBHOUSE and label in ["TEAM BUILDER", "TROPHY CASE"])
		or (page == Page.ONLINE and label != "CODE")
		or page == Page.BENCH
		or is_armed
		or is_locked
	)
	# The join code is typed, not picked.
	var is_field := page == Page.ONLINE and label == "CODE"
	# A control and the key or button it is on: picked by pressing it.
	var is_key := pieces.size() > 2 and pieces[2] == "key"
	var is_setting := pieces.size() > 1 and not is_badge and not is_field and not is_key
	# A game somebody is hosting, in a list of them.
	var is_listing := page == Page.ONLINE and pieces.size() > 1 and label.begins_with("JOIN ")

	var label_color := INK if active else ICE
	if is_locked:
		if active:
			_draw_slab(rect, Color("1d3145"), 14)
		label_color = Color("7b95a8") if active else Color("5c7588")
	elif active:
		_draw_slab(rect, DANGER if is_armed else GOLD, 14)
	elif is_armed:
		label_color = Color("ffb2b2")
	elif kind == "primary":
		label_color = GOLD
	elif kind == "quiet":
		label_color = BLUE
	if not active and i + 1 < rows.size() and i + 1 != index:
		_box(x + 12, y + h + 3, w - 32, 1, Color(ICE, 0.15))

	var mid := y + h * 0.5
	var is_title := page == Page.TITLE
	var label_px := 33 if is_title else (24 if h <= 58 else 27)
	var start := x + 24
	if is_title:
		_menu_mark(label, Vector2(x + 42, mid), label_color if active else BLUE)
		start = x + 84
	if active and not is_setting and not is_badge and not is_field and not is_key:
		_chevron(Vector2(x + w - 45, mid), 1, label_color, 10)
	var label_space := w - (470 if is_listing else (455 if pieces.size() > 1 else 120))
	_line(Style.label, label, start, mid + label_px * 0.35, label_px, label_color, label_space)
	var baseline := mid + 8.0

	var left_r := Rect2()
	var right_r := Rect2()
	var slider_r := Rect2()

	if is_field:
		var shown := pieces[1] + ("_" if active and Time.get_ticks_msec() % 900 < 520 else "")
		_card(Rect2(x + w - 430, y + 7, 416, h - 14), Color(INK, 0.3 if active else 0.6), 6)
		_text(shown if shown != "" else "XXXX-XXXX", x + w - 430, baseline, 30,
			(INK if active else GOLD) if pieces[1] != "" or active else BORDER, 416)
	elif is_key:
		var waiting := i == listening
		var cap_text := "PRESS A KEY OR BUTTON" if waiting else pieces[1]
		var cap_w := clampf(Style.label.get_string_size(cap_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x + 34, 74, 380)
		var cap := Rect2(x + w - cap_w - 18, y + 6, cap_w, h - 12)
		var lit := waiting and Time.get_ticks_msec() % 900 < 560
		_card(cap, Color(INK, 0.34 if active else 0.62), 6, GOLD if lit else Color(INK if active else BLUE, 0.55))
		draw_string(Style.label, Vector2(cap.position.x, baseline), cap_text, HORIZONTAL_ALIGNMENT_CENTER, cap_w, 22,
			GOLD if waiting else (INK if active else TEAL))
	elif is_badge:
		var badge_color := (Color("7b95a8") if active else Color("5c7588")) if is_locked else (INK if active else (Color("ff9999") if is_armed else TEAL))
		if is_listing:
			# Down the right edge and all one size, so a list of games reads as columns.
			draw_string(font, Vector2(x + w - 440, baseline - 1), pieces[1], HORIZONTAL_ALIGNMENT_RIGHT, 420,
				Style.fit(font, pieces[1], 21, 420), badge_color)
		else:
			_text(pieces[1], x + w - 370, baseline, 24, badge_color, 344)
	elif is_setting:
		var val_text := pieces[1]
		var notch := _slider_notch(label, val_text)
		var area_w := 370.0
		var area_x := x + w - area_w - 14.0
		left_r = Rect2(area_x, y + 6, 46, h - 12)
		right_r = Rect2(x + w - 60, y + 6, 46, h - 12)

		var l_hot := _hover_arrow == Vector2i(i, -1)
		var r_hot := _hover_arrow == Vector2i(i, 1)
		if l_hot or r_hot:
			_card(left_r if l_hot else right_r, Color(INK, 0.16) if active else CARD_HOVER, 5)
		var arrow_col := INK if active else BLUE
		_chevron(left_r.get_center(), -1, arrow_col)
		_chevron(right_r.get_center(), 1, arrow_col)

		if notch.y > 0:
			var pct := clampf(float(notch.x) / float(notch.y), 0.0, 1.0)
			var bar_x := area_x + 52.0
			var bar_w := 166.0
			slider_r = Rect2(bar_x, y + 4, bar_w, h - 8)
			var tip := Vector2(bar_x + bar_w * pct, mid)
			var track_color := INK if active else TEAL
			draw_line(Vector2(bar_x, mid), Vector2(bar_x + bar_w, mid), Color(track_color, 0.28), 5)
			draw_line(Vector2(bar_x, mid), tip, track_color, 5)
			draw_circle(tip, 8, track_color, true, -1, true)
			draw_string(Style.figures, Vector2(bar_x + bar_w + 14, baseline), val_text, HORIZONTAL_ALIGNMENT_CENTER, 78, 23, INK if active else TEAL)
		else:
			if pieces.size() > 2 and pieces[2] != "key":
				var sw := Rect2(area_x - 36, y + (h - 26) * 0.5, 26, 26)
				_card(sw, INK, 5)
				_card(Rect2(sw.position + Vector2(3, 3), Vector2(20, 20)), Color(pieces[2]), 3)
			_text(val_text, area_x + 44, baseline, 24 if h <= 58 else 26, INK if active else TEAL, area_w - 92)

	_hit_left.append(left_r)
	_hit_right.append(right_r)
	_hit_slider.append(slider_r)


## Tabbed right-side panel for Locker Room and Team Builder so the skater stays front and center.
func _draw_locker() -> void:
	var x := 1040.0
	var y := 44.0
	var w := 832.0
	var h := 992.0
	_panel_rect = Rect2(x, y, w, h)
	# A sloped seam frames the live character, echoing the title screen.
	_draw_seam(Vector2(1042, -8), Vector2(955, 1090), true)
	draw_texture_rect(BADGE, Rect2(56, 44, 118, 118), false)

	var crumb := ("CLUBHOUSE    /    " + heading) if breadcrumb == "" else breadcrumb
	_line(Style.label, crumb, x + 42, y + 60, 20, TEAL, w - 235)
	_draw_back_pill(x, y, w)
	_text(heading, x + 40, y + 124, 62, ICE, 0, true)
	_line(font, subtitle, x + 42, y + 162, 22, BLUE, w - 84)

	var list_top := y + 188.0
	if not tabs.is_empty():
		_draw_tabs(x + 40, y + 184, w - 80)
		list_top = y + 246.0

	var compact := rows.size() > 8
	var row_h := 50.0 if compact else 56.0
	var row_gap := 9.0 if compact else 11.0
	var cy := list_top
	var prev_is_action := false
	for i in rows.size():
		var pieces: PackedStringArray = str(rows[i]).split("|")
		var label := pieces[0]
		var is_action := label in ["SURPRISE ME", "DONE", "DELETE TEAM", "KEEP THIS TEAM", "ANOTHER IDEA"]
		if is_action and not prev_is_action and i > 0:
			cy += 14.0
		var kind := _row_kind(label, pieces.size() > 1)
		_draw_row(i, str(rows[i]), x + 40, cy, w - 80, row_h, i == index, kind)
		cy += row_h + row_gap
		prev_is_action = is_action

	if page == Page.LOCKER and home != null and not home.skaters.is_empty():
		var number := str(home.skaters[0].number)
		var crest: Texture2D = Team.CRESTS.get(home.name)
		var name_x := 217 if crest != null else 153
		var name_size := 36
		while name_size > 19 and display.get_string_size(home.name, HORIZONTAL_ALIGNMENT_LEFT, -1, name_size).x > 365 - name_x:
			name_size -= 1
		_draw_slab(Rect2(46, 892, 354, 86), Color(INK,0.97), 22)
		_draw_slab(Rect2(46, 892, 94, 86), GOLD, 22)
		_text(number, 43, 954, 54, INK, 79, true)
		if crest != null:
			draw_texture_rect(crest, Rect2(143, 901, 68, 68), false)
		_text(home.name, name_x, 948, name_size, ICE, 0, true)
	_draw_slab(Rect2(46, 980, 310, 49), Color(INK, 0.87), 12)
	_chevron(Vector2(74, 1005), -1, BLUE)
	_chevron(Vector2(315, 1005), 1, BLUE)
	_line(Style.label, "DRAG TO ROTATE", 102, 1012, 21, ICE, 193)

	var hints := [["← →", "D-pad", "Change"], ["Q E", "LB RB", "Tabs"], ["Esc", "B", "Back"]]
	if tabs.is_empty():
		hints = [["← →", "D-pad", "Change"], ["Esc", "B", "Save and leave"]]
	if naming():
		hints = [["← →", "D-pad", "Ideas"], ["Backspace", "Backspace", "Erase"], ["Enter", "A", "Done"]]
	_hints(x + 42, y + h - 30, hints)


func _draw_results() -> void:
	_panel_rect = Rect2(380, 85, 1160, 910)
	_card(_panel_rect, Color(INK, 0.96), 14, BORDER, 1, 22)
	_box(394, 85, 1132, 6, GOLD)
	_text(subtitle, 380, 167, 26, TEAL, 1160)
	_text(heading, 380, 268, 76, GOLD, 1160, true)
	for i in 2:
		var side: Team = [home, away][i]
		var x := 450 + 680 * i
		_box(x, 317, 340, 8, side.color)
		_text(side.name, x, 384, 45, ICE, 340, true)
		_text(str(side.score), x, 490, 90, GOLD, 340, true)
		var values := [side.shots, "%d / %d" % [side.completed, side.passes], side.steals, "%ds" % roundi(side.possession)]
		for j in values.size():
			_text(str(values[j]), x, 560 + 62 * j, 34, ICE, 340)
	for j in 4:
		_text(["SHOTS", "PASSES MADE / TRIED", "STEALS", "POSSESSION"][j], 750, 560 + 62 * j, 24, BLUE, 420)
	for j in rows.size():
		var label: String = str(rows[j]).split("|")[0]
		var kind := "primary" if _is_primary_label(label) else ("quiet" if _is_quiet_label(label) else "action")
		_draw_row(j, str(rows[j]), 600, 795 + j * 80, 720, 66, index == j, kind)
	if scout != "":
		_text(scout, 380, 824 + rows.size() * 80, 24, GOLD, 1160)


func _score_line(game: Dictionary, x: float, y: float, tag := "") -> void:
	_card(Rect2(x, y, 530, 44), CARD, 7)
	if tag != "":
		_text(tag, x + 14, y + 30, 18, TEAL)
	var left := x + (82 if tag != "" else 14)
	var stride := 208 if tag != "" else 236
	var played: bool = game.a >= 0
	for side in 2:
		var id: int = game.home if side == 0 else game.away
		var goals: int = game.a if side == 0 else game.b
		var won: bool = played and goals > (game.b if side == 0 else game.a)
		var at := left + side * stride
		_box(at, y + 9, 7, 26, Team.shade(id))
		_line(Style.label, Team.title(id), at + 16, y + 31, 21, GOLD if won else ICE, stride - 76)
		if played:
			_text(str(goals), at + stride - 54, y + 31, 22, GOLD if won else BLUE, 34)
	if played and game.ot:
		_text("OT", x + 494, y + 30, 17, GOLD)


func _draw_table() -> void:
	_panel_rect = Rect2(96, 72, 1728, 936)
	_card(_panel_rect, Color(INK, 0.96), 14, BORDER, 1, 22)
	_box(110, 72, 1700, 6, GOLD)
	_text("CAREER    /    SEASON %d    /    %s" % [career.season, Team.title(career.club)], 160, 140, 24, TEAL)
	_draw_back_pill(96, 72, 1728)
	_text(heading, 158, 240, 84, ICE, 0, true)
	_text(subtitle, 900, 226, 38, GOLD, 740)
	var columns := ["GP", "W", "L", "OTL", "PTS", "GF", "GA"]
	for i in columns.size():
		_text(columns[i], 590 + i * 84, 304, 20, BLUE, 70)
	var order := career.table()
	for i in order.size():
		var line: Dictionary = order[i]
		var y := 318 + i * 58
		var mine: bool = line.club == career.club
		var going_down := career.league > 0 and i >= order.size() - 2
		_card(Rect2(160, y, 1020, 52), Color("2a5a72") if mine else (Color("3a2630") if going_down else CARD), 7)
		_text(str(i + 1), 160, y + 36, 24, GOLD if i < Career.PLAYOFF_SPOTS else BLUE, 56)
		_box(220, y + 10, 9, 32, Team.shade(line.club))
		_text(Team.title(line.club), 244, y + 36, 26, GOLD if mine else ICE)
		var cells := [line.gp, line.w, line.l, line.otl, line.pts, line.gf, line.ga]
		for j in cells.size():
			_text(str(cells[j]), 590 + j * 84, y + 36, 26 if j == 4 else 24, (GOLD if mine else ICE) if j == 4 else BLUE, 70)
		if i == Career.PLAYOFF_SPOTS - 1:
			_box(160, y + 53, 1020, 3, GOLD)
	_text("Top four play off", 160, 812, 20, GOLD)
	if career.league > 0:
		_text("Bottom two go down", 420, 812, 20, Color("d98a9c"))
	var x := 1230.0
	if career.stage == Career.Stage.SEASON:
		if career.played == 0:
			_text("THE SEASON", x, 304, 22, TEAL)
			var notes := ["Seven games, one against every club", "Two points a win, one for an overtime loss",
				"Top four play off for the title", "Reach the final and you go up a league"]
			for i in notes.size():
				_text(notes[i], x, 352 + i * 40, 23, ICE)
		else:
			_text("WEEK %d" % career.played, x, 304, 22, TEAL)
			var games: Array = career.rounds[career.played - 1]
			for i in games.size():
				_score_line(games[i], x, 318 + i * 52)
	else:
		_text("PLAYOFFS", x, 304, 22, TEAL)
		for i in career.semis.size():
			_score_line(career.semis[i], x, 318 + i * 52, "SEMI")
		if not career.final.is_empty():
			_score_line(career.final, x, 318 + 2 * 52 + 10, "FINAL")
		if career.champion() >= 0:
			_trophy(Vector2(x + 265, 600), career.champion() == career.club)
	if scout != "":
		var lines := scout.split("|")
		_text(lines[0], x, 838, 24, TEAL)
		_text(lines[1], x, 870, 21, BLUE)
	_draw_row(0, str(rows[0]), 160, 892, 770, 68, true, "primary")
	_hints(x, 938, [["Enter", "A", "Continue"], ["Esc", "B", "Career menu"]])


func _draw_trophies() -> void:
	_panel_rect = Rect2(200, 68, 1520, 944)
	_card(_panel_rect, Color(INK, 0.96), 14, BORDER, 1, 22)
	_box(214, 68, 1492, 6, GOLD)
	_text("CLUBHOUSE    /    TROPHY CASE", 264, 134, 22, TEAL)
	_draw_back_pill(200, 68, 1520)
	_text(heading, 260, 216, 70, ICE, 0, true)
	_text(subtitle, 900, 206, 25, GOLD, 560)
	if not tabs.is_empty():
		_draw_tabs(260, 236, 460)
	for i in rows.size():
		var cells: PackedStringArray = str(rows[i]).split("|")
		var won := cells[0] == "1"
		var y := 302 + i * 86
		_card(Rect2(260, y, 1400, 78), CARD if i % 2 == 0 else CARD_QUIET, 9, GOLD_DIM if won else BORDER_SOFT, 1)
		var at := Vector2(310, y + 39)
		draw_circle(at, 26, GOLD if won else Color("2c4c5f"))
		draw_circle(at, 18, Color("c98f1f") if won else Color("1d3a4c"))
		if won:
			draw_polyline(PackedVector2Array([at + Vector2(-10, 0), at + Vector2(-3, 8), at + Vector2(11, -8)]), INK, 5)
		_text(cells[1], 362, y + 36, 28, GOLD if won else ICE)
		_text(cells[2], 362, y + 64, 20, BLUE)
		_text(cells[3], 1160, y + 36, 24, TEAL if won else Color("7f9dab"), 470)
		_text("UNLOCKED" if won else cells[4], 1160, y + 64, 19, GOLD if won else BLUE, 470)
	_hit_cta = Rect2(1380, 932, 280, 48)
	_hints(262, 962, [["← →", "D-pad", "Turn page"], ["Enter", "A", "Next"], ["Esc", "B", "Back"]])


func _draw_bracket() -> void:
	_panel_rect = Rect2(96, 72, 1728, 936)
	_card(_panel_rect, Color(INK, 0.96), 14, BORDER, 1, 22)
	_box(110, 72, 1700, 6, GOLD)
	_line(display, "WARMING HOUSE CUP", 158, 200, 90, ICE, 560)
	_text(heading, 750, 188, 38, GOLD, 860)
	_draw_back_pill(96, 72, 1728)
	for r in 3:
		var x := 160 + 416 * r
		_text(Cup.ROUNDS[r], x, 284, 23, TEAL)
		_text(Pond.title(cup.ponds[r]), x, 310, 19, GOLD if r == cup.stage and cup.champion < 0 else BLUE)
		var stride := 134 * (1 << r)
		for i in (4 >> r):
			var y := 324 + (stride - 134) / 2 + i * stride
			if r < 2:
				var mid := y + 52
				var other := mid + (1 if i % 2 == 0 else -1) * stride / 2
				draw_polyline(PackedVector2Array([Vector2(x + 356, mid), Vector2(x + 386, mid), Vector2(x + 386, other), Vector2(x + 416, other)]), Color("446378"), 3)
			for j in 2:
				var yy := y + j * 53
				_card(Rect2(x, yy, 356, 50), CARD, 7)
				if r >= cup.rounds.size():
					_text("—", x + 22, yy + 34, 24, BLUE)
					continue
				var game: Dictionary = cup.rounds[r][i]
				var id: int = game.home if j == 0 else game.away
				var goals: int = game.a if j == 0 else game.b
				var won: bool = goals > (game.b if j == 0 else game.a)
				_box(x, yy + 6, 8, 38, Team.shade(id))
				_line(Style.label, Team.title(id), x + 21, yy + 35, 26, GOLD if won else ICE, 224)
				if goals >= 0:
					if game.ot and won:
						_text("OT", x + 254, yy + 34, 20, GOLD)
					_text(str(goals), x + 309, yy + 35, 26, GOLD if won else BLUE)
	_trophy(Vector2(1559, 405), cup.champion >= 0)
	var t := cup.totals
	_text("YOUR RUN", 1396, 603, 24, TEAL, 326)
	_text("%d W    %d L" % [t.wins, t.games - t.wins], 1396, 658, 38, ICE, 326)
	_text("%d goals  •  %d shots" % [t.goals, t.shots], 1396, 708, 24, BLUE, 326)
	_text("%d / %d passes" % [t.completed, t.passes], 1396, 745, 24, BLUE, 326)
	_text("%d steals" % t.steals, 1396, 782, 24, BLUE, 326)
	if scout != "":
		var lines := scout.split("|")
		_text(lines[0], 1280, 838, 22, TEAL, 480)
		_text(lines[1], 1280, 868, 20, BLUE, 480)
	_draw_row(0, str(rows[0]), 160, 892, 770, 68, true, "primary")
	_hints(1396, 938, [["Enter", "A", "Continue"]])


func _trophy(at: Vector2, won: bool) -> void:
	var metal := GOLD if won else Color("65849a")
	for side in [-1, 1]:
		draw_arc(at + Vector2(side * 68, 0), 45, 0, TAU, 32, metal, 11, true)
	draw_colored_polygon(PackedVector2Array([at + Vector2(-84, -63), at + Vector2(84, -63), at + Vector2(62, 29), at + Vector2(15, 68), at + Vector2(-15, 68), at + Vector2(-62, 29)]), metal)
	_box(at.x - 12, at.y + 56, 24, 49, metal)
	_box(at.x - 60, at.y + 101, 120, 16, metal)
	_box(at.x - 77, at.y + 120, 154, 24, Color("925635"))
	_box(at.x - 89, at.y - 64, 178, 10, ICE)
	_text("MN", at.x - 72, at.y + 15, 48, INK, 144, true)


func _lobby_input(event: InputEvent) -> void:
	if not event.is_pressed() or event.is_echo():
		return
	var key: Key = event.physical_keycode if event is InputEventKey else KEY_NONE
	if key == KEY_ESCAPE:
		back.emit()
		return
	if button(event, JOY_BUTTON_START) or key in [KEY_ENTER, KEY_KP_ENTER]:
		if event is InputEventJoypadButton and roster.find_device(event.device) == null:
			return
		if roster.players.size() >= 2:
			chosen.emit(0)
			return
		roster.notice = "Join at least two players to start"
	elif button(event, JOY_BUTTON_A):
		roster.join(event.device)
	elif button(event, JOY_BUTTON_B):
		if roster.find_device(event.device) == null:
			if roster.players.is_empty():
				back.emit()
			return
		roster.leave(event.device)
	elif key in [KEY_1, KEY_2]:
		var device := LocalPlayer.WASD if key == KEY_1 else LocalPlayer.ARROWS
		if roster.find_device(device) == null:
			roster.join(device)
		else:
			roster.leave(device)
	elif key in [KEY_W, KEY_S]:
		roster.cycle_role(LocalPlayer.WASD, 1 if key == KEY_S else -1)
	elif key in [KEY_UP, KEY_DOWN]:
		roster.cycle_role(LocalPlayer.ARROWS, 1 if key == KEY_DOWN else -1)
	elif button(event, JOY_BUTTON_DPAD_UP) or button(event, JOY_BUTTON_DPAD_DOWN):
		roster.cycle_role(event.device, 1 if button(event, JOY_BUTTON_DPAD_DOWN) else -1)
	elif key in [KEY_A, KEY_D]:
		roster.side(LocalPlayer.WASD, key == KEY_D)
	elif key in [KEY_LEFT, KEY_RIGHT]:
		roster.side(LocalPlayer.ARROWS, key == KEY_RIGHT)
	elif button(event, JOY_BUTTON_DPAD_LEFT) or button(event, JOY_BUTTON_DPAD_RIGHT):
		roster.side(event.device, button(event, JOY_BUTTON_DPAD_RIGHT))
	else:
		return
	moved.emit()
	queue_redraw()


func _draw_lobby() -> void:
	_panel_rect = Rect2(198, 76, 1524, 928)
	_card(_panel_rect, Color(INK, 0.96), 14, BORDER, 1, 22)
	_box(212, 76, 1496, 6, GOLD)
	_text("PLAY    /    LOCAL PLAY", 268, 134, 22, TEAL)
	_draw_back_pill(198, 76, 1524)
	_text("LOCAL PLAY", 264, 214, 86, ICE, 0, true)
	_text("%d / 4   JOINED" % roster.players.size(), 1180, 198, 32, TEAL, 320)
	_text("Press A on each pad to join     •     1 for WASD     •     2 for arrow keys", 268, 274, 30, ICE)
	for i in 2:
		var x := 266 + i * 718
		var heading_text := "HOME     →" if i == 0 else "←     AWAY"
		_text(heading_text, x, 364, 44, GOLD, 670, true)
		var row := 0
		for player in roster.players:
			if int(player.away) != i:
				continue
			var y := 396 + row * 78
			var color: Color = LocalPlayer.COLORS[player.slot]
			_card(Rect2(x, y, 670, 66), CARD, 9, color, 1)
			_card(Rect2(x, y, 92, 66), color, 9)
			_text(player.badge(), x, y + 45, 33, INK, 92)
			_text(player.device_label(), x + 121, y + 44, 30)
			var controls := "D-pad"
			if player.device == LocalPlayer.WASD:
				controls = "A / D"
			elif player.device == LocalPlayer.ARROWS:
				controls = "← / →"
			_text(SkateSkills.ROLES[player.role], x + 265, y + 43, 24, color, 220)
			_text(controls, x + 495, y + 43, 24, BLUE, 164)
			row += 1
		for j in range(row, roster.capacity):
			_card(Rect2(x, 396 + j * 78, 670, 66), CARD_QUIET, 9, BORDER_SOFT, 1)
			_text("CPU", x + 26, 439 + j * 78, 25, Color("81a1b0"))
	var tip := "← →   Side     •     ↑ ↓   Role     •     Use W / S for WASD     •     Team up on Home for the Cup"
	if not roster.notice.is_empty():
		tip = roster.notice
	_text(tip, 230, 764, 27, TEAL, 1460)
	var ready := roster.players.size() >= 2
	_hit_cta = Rect2(266, 808, 1388, 76)
	_card(_hit_cta, GOLD if ready else Color("214154"), 10, GOLD if ready else BORDER_SOFT, 1)
	_text("START / ENTER / CLICK     •     GAME SETUP" if ready else "WAITING FOR PLAYERS", 266, 858, 30, INK if ready else BLUE, 1388)
	_text("B   Leave pad      •      1 / 2   Toggle keyboard players      •      Esc   Back", 230, 952, 24, BLUE, 1460)


## The online lobby: what this player can change on the left, the code to
## hand out and who has turned up on the right.
func _draw_net_lobby() -> void:
	_panel_rect = Rect2(120, 60, 1680, 960)
	_card(_panel_rect, Color(INK, 0.96), 14, BORDER, 1, 22)
	_box(134, 60, 1652, 6, GOLD)
	_text(breadcrumb, 180, 118, 22, TEAL)
	_draw_back_pill(120, 60, 1680)
	_text(heading, 176, 200, 78, ICE, 0, true)
	_text(subtitle, 180, 246, 24, BLUE)
	var y := 282.0
	var row_h := 48.0 if rows.size() >= 11 else 54.0
	var row_step := 56.0 if rows.size() >= 11 else 62.0
	var prev := ""
	for i in rows.size():
		var label: String = str(rows[i]).split("|")[0]
		var kind := "setting" if "|" in str(rows[i]) else ("quiet" if _is_quiet_label(label) else ("primary" if _is_primary_label(label) else "action"))
		if prev == "setting" and kind != "setting":
			y += 10.0
		_draw_row(i, str(rows[i]), 176, y, 740, row_h, i == index, kind)
		y += row_step
		prev = kind
	_hints(180, 986, [["← →", "D-pad", "Change"], ["Enter", "A", "Select"], ["Esc", "B", "Leave"]])
	if net == null or not net.active():
		return
	var x := 980.0
	var w := 760.0
	var names := [str(net.settings.get("home_name", "HOME")), str(net.settings.get("away_name", "AWAY"))]
	_card(Rect2(x, 282, w, 196), CARD_QUIET, 10, BORDER_SOFT, 1)
	if net.hosting():
		_text("ROOM CODE" if net.reach != "lan" else "LAN CODE", x + 28, 322, 21, TEAL)
		var badge := "STEAM ONLINE" if net.reach == "steam" else ("ON THIS NETWORK" if net.reach == "lan" else "CONNECTING…")
		_text(badge, x + w - 268, 322, 19, TEAL if net.reach == "steam" else BLUE, 240)
		_text(net.code if net.code != "" else net.address, x, 410, 84 if net.code != "" else 52, GOLD, w, true)
		var line := "Opening a Steam lobby…"
		if net.reach == "steam":
			line = "Open to anyone: listed under Find a Game. The code and invites work too" if net.open \
				else "Invite friends via Steam or share this code — no port forwarding"
		elif net.reach == "lan":
			line = "Friends on this Wi-Fi see your game automatically, or enter this code"
		_text(line, x, 454, 21, ICE if net.reach == "steam" else BLUE, w)
	else:
		_text("CONNECTED", x + 28, 322, 21, TEAL)
		var via_tag := "STEAM" if net.via == "steam" else ("DIRECT" if net.via == "direct" else "")
		var right_tag := via_tag
		if net.rtt > 0.0:
			right_tag = ("%s  •  %d ms" % [via_tag, roundi(net.rtt)]) if via_tag != "" else ("%d ms" % roundi(net.rtt))
		if right_tag != "":
			_text(right_tag, x + w - 268, 322, 19, TEAL if net.via != "" else BLUE, 240)
		_text("%s   vs   %s" % names, x, 400, 50, GOLD, w, true)
		var rules: int = net.settings.get("rules", 0)
		var level: int = net.settings.get("level", 1)
		_text("%s     •     %s     •     %s" % [Pond.title(net.settings.get("pond", 0)), ["POND RULES", "ARCADE"][rules],
			["ROOKIE", "PRO", "ALL-STAR"][level]], x, 450, 21, BLUE, w)
	for side in 2:
		var cx := x + side * 392.0
		_text(names[side], cx, 540, 34, GOLD, 368, true)
		var row := 0
		for entry: Dictionary in net.seats:
			if int(entry.away) != side or row >= 4:
				continue
			var cy := 566.0 + row * 72.0
			var color: Color = LocalPlayer.COLORS[entry.slot % LocalPlayer.COLORS.size()]
			_card(Rect2(cx, cy, 368, 62), CARD, 9, color, 2 if entry.slot == net.my_slot else 1)
			_card(Rect2(cx, cy, 74, 62), color, 9)
			_text("P%d" % (entry.slot + 1), cx, cy + 42, 29, INK, 74)
			var pname := str(entry.get("name", ""))
			if pname != "":
				_line(Style.label, pname, cx + 88, cy + 28, 20, ICE, 140)
				_text(SkateSkills.ROLES[entry.role], cx + 88, cy + 50, 16, BLUE)
			else:
				_text(SkateSkills.ROLES[entry.role], cx + 90, cy + 40, 22, ICE)
			var tag := "HOST" if entry.slot == 0 else "%d ms" % entry.ping
			if entry.slot == net.my_slot:
				tag = "YOU" if entry.slot != 0 else "YOU  •  HOST"
			_text(tag, cx + 222, cy + 40, 19, color, 134)
			row += 1
		for j in range(row, 4):
			_card(Rect2(cx, 566.0 + j * 72.0, 368, 62), CARD_QUIET, 9, BORDER_SOFT, 1)
			_text("CPU", cx + 24, 606.0 + j * 72.0, 22, Color("81a1b0"))
	_text("%d / %d   PLAYERS" % [net.seats.size(), NetSession.SEATS], x, 884, 22, TEAL, w)


func _draw_guide() -> void:
	_panel_rect = Rect2(200, 68, 1520, 944)
	_card(_panel_rect, Color(INK, 0.96), 14, BORDER, 1, 22)
	_box(214, 68, 1492, 6, GOLD)
	_text(place + "    /    FIELD GUIDE", 264, 134, 22, TEAL)
	_draw_back_pill(200, 68, 1520)
	_line(display, heading, 260, 214, 68, ICE, 758)
	_text(subtitle, 960, 204, 24, BLUE, 520)
	if not tabs.is_empty():
		_draw_tabs(260, 234, 1400)
	var start_y := 304.0 if not tabs.is_empty() else 284.0
	for i in rows.size():
		var cells: PackedStringArray = str(rows[i]).split("|")
		var y := start_y + i * 74
		_card(Rect2(260, y, 1400, 66), CARD if i % 2 == 0 else CARD_QUIET, 8, BORDER_SOFT, 1)
		_line(Style.label, cells[0], 292, y + 43, 25, GOLD, 342)
		_line(font, cells[1], 656, y + 43, 25, ICE, 970)
	_hints(264, 964, [["← →", "D-pad", "Switch page"], ["Enter", "A", "Next"], ["Esc", "B", "Back"]])
