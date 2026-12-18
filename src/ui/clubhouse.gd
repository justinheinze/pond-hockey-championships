class_name Clubhouse
extends Control
## The menu and match overlays share a 1920 x 1080 drawing surface.
## Runs while the rink is paused. Navigation is handled here to consume
## menu events before the player controller can act on them.
signal chosen(option: int)
signal adjust(row: int, direction: int)
signal back
signal moved
signal reconnected

var roster: LocalRoster

enum Page { NONE, TITLE, SETUP, PAUSE, RESULTS, DRAW, LOBBY, SKILLS, GUIDE, LOCKER }
const INK := Color("0a2033")
const ICE := Color("f2f7f6")
const GOLD := Color("ffcd50")
const BLUE := Color("aed2df")
const TEAL := Color("53e7ce")
var page := Page.NONE
var index := 0
var rows: Array = []
var heading := ""
var subtitle := ""
## Two lines about a club or a setting, split by "|". Shown on the setup and bracket pages.
var scout := ""
var home: Team
var away: Team
var cup: Championship
## The pond the game is on, for the line at the top of each page.
var place := "LAKE NOKOMIS"
var font := SystemFont.new()
var display := SystemFont.new()


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	font.font_names = PackedStringArray(["Helvetica Neue", "Arial"])
	font.font_weight = 700
	display.font_names = PackedStringArray(["Impact", "Arial Black", "Helvetica Neue"])
	display.font_weight = 900
	hide()


func show_page(next: Page, title: String, items: Array, selected := 0, sub := "") -> void:
	page = next
	index = selected
	rows = items
	heading = title
	subtitle = sub
	scout = ""
	visible = page != Page.NONE
	queue_redraw()


func close() -> void:
	show_page(Page.NONE, "", [])
	home = null
	away = null
	cup = null


static func accept(event: InputEvent) -> bool:
	return event.is_action_pressed("ui_accept") or button(event, JOY_BUTTON_A)


static func button(event: InputEvent, button: JoyButton) -> bool:
	return event is InputEventJoypadButton and event.button_index == button and event.pressed


func _input(event: InputEvent) -> void:
	if not visible or event is InputEventJoypadMotion:
		return
	if page == Page.LOBBY:
		_lobby_input(event)
		get_viewport().set_input_as_handled()
		return
	if page == Page.PAUSE and roster.missing_player() != null:
		_reconnect_input(event)
		get_viewport().set_input_as_handled()
		return
	if roster.local and event is InputEventJoypadButton and roster.find_device(event.device) == null:
		return
	if button(event, JOY_BUTTON_B) and page == Page.TITLE:
		return
	if page == Page.GUIDE and (event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right")):
		adjust.emit(0, 1 if event.is_action_pressed("ui_right") else -1)
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("ui_cancel") or button(event, JOY_BUTTON_B) or (page == Page.PAUSE and (event.is_action_pressed("pause_game") or button(event, JOY_BUTTON_START))):
		back.emit()
	elif event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down"):
		index = posmod(index + (1 if event.is_action_pressed("ui_down") else -1), rows.size())
		moved.emit()
		queue_redraw()
	elif event.is_action_pressed("ui_left", page == Page.LOCKER) or event.is_action_pressed("ui_right", page == Page.LOCKER):
		# Holding the key runs through the locker room's longer lists.
		adjust.emit(index, 1 if event.is_action_pressed("ui_right", true) else -1)
	elif accept(event):
		chosen.emit(index)
	else:
		return
	get_viewport().set_input_as_handled()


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


func _text(value: String, x: float, y: float, px: int, color := ICE, width := 0.0, big := false) -> void:
	var face: Font = display if big else font
	var alignment := HORIZONTAL_ALIGNMENT_CENTER if width > 0 else HORIZONTAL_ALIGNMENT_LEFT
	draw_string(face, Vector2(x, y), value, alignment, width if width > 0 else -1.0, px, color)


func _box(x: float, y: float, w: float, h: float, color: Color) -> void:
	draw_rect(Rect2(x, y, w, h), color)


func _draw() -> void:
	var scale_factor := minf(size.x / 1920.0, size.y / 1080.0)
	# The locker room leaves the rink clear so the skater can be seen.
	if page != Page.LOCKER:
		draw_rect(Rect2(Vector2.ZERO, size), Color(INK, 0.38 if page == Page.TITLE else 0.66))
	draw_set_transform((size - Vector2(1920, 1080) * scale_factor) / 2.0, 0, Vector2.ONE * scale_factor)
	if page == Page.LOCKER:
		_draw_locker()
	elif page == Page.GUIDE:
		_draw_guide()
	elif page == Page.LOBBY:
		_draw_lobby()
	elif page == Page.DRAW:
		_draw_bracket()
	elif page == Page.RESULTS:
		_draw_results()
	else:
		var x := 135.0 if page == Page.TITLE else 505.0
		var w := 820.0 if page == Page.TITLE else 910.0
		_box(x, 128, w, 820, Color(INK, 0.95))
		_box(x, 128, w, 8, GOLD)
		_text("MINNESOTA    /    " + place, x + 60, 208, 25, TEAL)
		if page == Page.TITLE:
			_text("POND HOCKEY", x + 55, 345, 126, ICE, 0, true)
			_text("CHAMPIONSHIPS", x + 57, 438, 93, GOLD, 0, true)
		else:
			_text(heading, x + 55, 328, 84, ICE, 0, true)
			_text(subtitle, x + 60, 388, 28, BLUE)
		var top := 462 if page == Page.TITLE else 426
		var pitch := 54 if page == Page.TITLE else (64 if _compact() else 77)
		for i in rows.size():
			_option(rows[i], x + 56, top + i * pitch, w - 112, i == index)
		if page == Page.SETUP and scout != "":
			var lines := scout.split("|")
			_text(lines[0], x + 60, 824, 22, TEAL)
			_text(lines[1], x + 60, 853, 22, BLUE)
		var guide := "↑ ↓   Choose       Enter / A   Select       Esc   Quit"
		if page == Page.TITLE and subtitle != "":
			guide = subtitle
		if page in [Page.SETUP, Page.SKILLS]:
			guide = "← →   Change       Enter / A   Select       Esc / B   Back"
		elif page == Page.PAUSE:
			guide = "↑ ↓   Choose       Enter / A   Select       Esc / B   Resume"
			if roster.missing_player() != null:
				guide = "Enter   End game and return to the main menu"
				if roster.find_device(LocalPlayer.WASD) == null:
					_text("1     Use WASD instead", x + 60, 613, 28, TEAL)
				if roster.find_device(LocalPlayer.ARROWS) == null:
					_text("2     Use arrow keys instead", x + 60, 673, 28, TEAL)
		_text(guide, x + 60, 916 if page == Page.TITLE else 895, 22 if page == Page.TITLE and subtitle != "" else 24, BLUE)


## A setup page with six rows needs them a little shorter to fit.
func _compact() -> bool:
	return page == Page.SETUP and rows.size() > 5


func _option(value: String, x: float, y: float, w: float, active: bool) -> void:
	var pieces := value.split("|")
	if _compact():
		_box(x, y, w, 56, GOLD if active else Color("19384b"))
		_text(pieces[0], x + 28, y + 40, 30, INK if active else ICE)
		if pieces.size() > 1:
			_text("‹   " + pieces[1] + "   ›", x + w - 390, y + 40, 28, INK if active else TEAL, 380)
		return
	_box(x, y, w, 48 if page == Page.TITLE else 68, GOLD if active else Color("19384b"))
	_text(pieces[0], x + 28, y + (35 if page == Page.TITLE else 46), 30 if page == Page.TITLE else 32, INK if active else ICE)
	if pieces.size() > 1:
		if page == Page.TITLE:
			_text("‹   " + pieces[1] + "   ›", x + w - 400, y + 34, 26, INK if active else TEAL, 390)
		else:
			_text("‹   " + pieces[1] + "   ›", x + w - 390, y + 46, 30, INK if active else TEAL, 380)


## A tall panel down the right side, with a compact row for every setting.
func _draw_locker() -> void:
	var x := 1090.0
	var w := 770.0
	_box(x, 40, w, 1000, Color(INK, 0.94))
	_box(x, 40, w, 8, GOLD)
	_text(heading, x + 40, 128, 66, ICE, 0, true)
	_text(subtitle, x + 42, 166, 22, TEAL)
	for i in rows.size():
		var y := 188 + i * 44
		var active := i == index
		var pieces: PackedStringArray = rows[i].split("|")
		_box(x + 36, y, w - 72, 39, GOLD if active else Color("19384b"))
		_text(pieces[0], x + 54, y + 28, 23, INK if active else ICE)
		if pieces.size() > 1:
			_text("‹   " + pieces[1] + "   ›", x + w - 376, y + 28, 23, INK if active else TEAL, 330)
	_text("↑ ↓   Choose       ← →   Change       Esc / B   Save and leave", x + 42, 1012, 21, BLUE)


func _draw_results() -> void:
	_box(380, 85, 1160, 910, INK)
	_box(380, 85, 1160, 8, GOLD)
	_text(subtitle, 380, 167, 26, TEAL, 1160)
	_text(heading, 380, 268, 76, GOLD, 1160, true)
	for i in 2:
		var side: Team = [home, away][i]
		var x := 450 + 680 * i
		_box(x, 317, 340, 9, side.color)
		_text(side.name, x, 384, 45, ICE, 340, true)
		_text(str(side.score), x, 490, 90, GOLD, 340, true)
		var values := [side.shots, "%d / %d" % [side.completed, side.passes], side.steals, "%ds" % roundi(side.possession)]
		for j in values.size():
			_text(str(values[j]), x, 560 + 62 * j, 34, ICE, 340)
	for j in 4:
		_text(["SHOTS", "PASSES MADE / TRIED", "STEALS", "POSSESSION"][j], 750, 560 + 62 * j, 24, BLUE, 420)
	for j in rows.size():
		_option(rows[j], 600, 795 + j * 80, 720, index == j)


func _draw_bracket() -> void:
	_box(96, 72, 1728, 936, INK)
	_box(96, 72, 1728, 8, GOLD)
	_text("NOKOMIS CUP", 158, 206, 94, ICE, 0, true)
	_text(heading, 770, 191, 40, GOLD, 960)
	for r in 3:
		var x := 160 + 416 * r
		_text(Championship.ROUNDS[r], x, 284, 23, TEAL)
		# Where the player's game in this round is played.
		_text(Pond.title(cup.ponds[r]), x, 310, 19, GOLD if r == cup.stage and cup.champion < 0 else BLUE)
		var stride := 134 * (1 << r)
		for i in (4 >> r):
			var y := 324 + (stride - 134) / 2 + i * stride
			if r < 2:
				var mid := y + 52
				var other := mid + (1 if i % 2 == 0 else -1) * stride / 2
				draw_polyline(PackedVector2Array([Vector2(x+356, mid), Vector2(x+386, mid), Vector2(x+386, other), Vector2(x+416, other)]), Color("446378"), 3)
			for j in 2:
				var yy := y + j * 53
				_box(x, yy, 356, 50, Color("19384b"))
				if r >= cup.rounds.size():
					_text("—", x + 22, yy + 34, 24, BLUE)
					continue
				var game: Dictionary = cup.rounds[r][i]
				var id: int = game.home if j == 0 else game.away
				var goals: int = game.a if j == 0 else game.b
				var won: bool = goals > (game.b if j == 0 else game.a)
				_box(x, yy, 9, 50, Color(Team.CLUBS[id][1]))
				_text(Team.CLUBS[id][0], x + 21, yy + 35, 26, GOLD if won else ICE)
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
	_option(rows[0], 160, 894, 770, true)
	_text("Enter / A   Continue", 1320, 940, 25, BLUE, 400)


func _trophy(at: Vector2, won: bool) -> void:
	var metal := GOLD if won else Color("65849a")
	for side in [-1, 1]:
		draw_arc(at + Vector2(side * 68, 0), 45, 0, TAU, 32, metal, 11, true)
	draw_colored_polygon(PackedVector2Array([at + Vector2(-84,-63), at + Vector2(84,-63), at + Vector2(62,29), at + Vector2(15,68), at + Vector2(-15,68), at + Vector2(-62,29)]), metal)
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
	_box(198, 82, 1524, 916, Color(INK, 0.97))
	_box(198, 82, 1524, 8, GOLD)
	_text("LOCAL PLAY", 264, 213, 91, ICE, 0, true)
	_text("%d / 4   JOINED" % roster.players.size(), 1310, 190, 33, TEAL, 348)
	_text("Press A on each pad to join     •     1 for WASD     •     2 for arrow keys", 268, 277, 32, ICE)
	for i in 2:
		var x := 266 + i * 718
		var heading_text := "HOME     →" if i == 0 else "←     AWAY"
		_text(heading_text, x, 367, 46, GOLD, 670, true)
		var row := 0
		for player in roster.players:
			if int(player.away) != i:
				continue
			var y := 400 + row * 78
			var color: Color = LocalPlayer.COLORS[player.slot]
			_box(x, y, 670, 66, Color("19384b"))
			_box(x, y, 92, 66, color)
			_text(player.badge(), x, y + 46, 34, INK, 92)
			_text(player.device_label(), x + 121, y + 45, 32)
			var controls := "D-pad"
			if player.device == LocalPlayer.WASD:
				controls = "A / D"
			elif player.device == LocalPlayer.ARROWS:
				controls = "← / →"
			_text(SkateSkills.ROLES[player.role], x + 265, y + 43, 24, color, 220)
			_text(controls, x + 495, y + 43, 24, BLUE, 164)
			row += 1
		for j in range(row, roster.capacity):
			_box(x, 400 + j * 78, 670, 66, Color("112e41"))
			_text("CPU", x + 26, 443 + j * 78, 26, Color("81a1b0"))
	var tip := "← →   Side     •     ↑ ↓   Role     •     Use W / S for WASD     •     Team up on Home for the Cup"
	if not roster.notice.is_empty():
		tip = roster.notice
	_text(tip, 230, 769, 29, TEAL, 1460)
	var ready := roster.players.size() >= 2
	_box(266, 811, 1388, 78, GOLD if ready else Color("25485b"))
	_text("START / ENTER     •     GAME SETUP" if ready else "WAITING FOR PLAYERS", 266, 862, 32, INK if ready else BLUE, 1388)
	_text("B   Leave pad      •      1 / 2   Toggle keyboard players      •      Esc   Main menu", 230, 953, 25, BLUE, 1460)


func _draw_guide() -> void:
	_box(220, 76, 1480, 928, INK)
	_box(220, 76, 1480, 8, GOLD)
	_text(place + "    /    FIELD GUIDE", 280, 158, 26, TEAL)
	_text(subtitle, 1040, 158, 26, BLUE, 580)
	_text(heading, 278, 261, 76, ICE, 0, true)
	for i in rows.size():
		var y := 300 + i * 76
		var cells: PackedStringArray = rows[i].split("|")
		_box(280, y, 1360, 68, Color("19384b") if i % 2 == 0 else Color("102e43"))
		_text(cells[0], 305, y + 45, 30, GOLD)
		_text(cells[1], 705, y + 45, 28, ICE)
	_text("← →   Turn page         Enter / A   Next         Esc / B   Back", 282, 945, 27, BLUE)
