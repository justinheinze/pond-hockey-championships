extends "res://src/dev/online_regression.gd"
## Films an online game from both ends at once, to look at: this process
## hosts in a window and starts a second window that joins it over a
## connection with a typical delay. Both skaters are steered through the
## ordinary controls by a simple pilot, and each window saves what it showed.
##
##   godot --headless --path . --script src/dev/online_film.gd -- --film=/existing/folder
##
## Films the guest's window: that is the one drawing a game it isn't running.
## Leaves guest.avi and a few stills of its menus. The host here needs no
## window. A movie is written a frame at a time however long each takes, so
## the guest is held to the clock on the wall: two machines that didn't keep
## the same time couldn't play each other.

const RATE := 30
const HELD := ["move_left", "move_right", "move_up", "move_down", "hustle", "shoot"]

var folder := ""
var frame := 0
var began := 0
var late := 0
var drop_frame := -1
var shoot_until := 0
var next_shot := 0


func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--film="):
			folder = arg.trim_prefix("--film=")
	super._initialize()
	began = Time.get_ticks_msec()
	if OS.has_feature("movie"):
		process_frame.connect(pace)


## Thirty frames a second by the clock on the wall, not as fast as they come.
## (Writing a movie at sixty takes longer than a sixtieth of a second a frame.)
func pace() -> void:
	frame += 1
	var due := began + frame * 1000 / RATE
	var now := Time.get_ticks_msec()
	if now < due:
		OS.delay_msec(due - now)
	elif now - due > 50:
		late += 1
		began += now - due


func run() -> void:
	while current_scene == null:
		await process_frame
	game = current_scene
	await seconds(0.5)
	if role == "host":
		await film_host()
	else:
		await film_guest()
	for action: String in HELD:
		Input.action_release(action)
	print("FILM %s frames=%d drop_frame=%d late=%d" % [role, frame, drop_frame, late])
	var note := FileAccess.open(folder.path_join(role + ".txt"), FileAccess.WRITE)
	note.store_string("%d %d %d" % [frame, drop_frame, late])
	note.close()
	quit(0)


func still(label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(folder.path_join("%s_%s.png" % [role, label]))


## Play, steering this window's skater, until time is up.
func film(time: float, stop := Callable()) -> void:
	var end := Time.get_ticks_msec() + int(time * 1000.0)
	drop_frame = frame
	while Time.get_ticks_msec() < end and not (stop.is_valid() and stop.call()):
		pilot()
		await process_frame


## Chase the puck, carry it at the net, shoot from the slot.
func pilot() -> void:
	var me: Skater = game.human
	if me == null or game.menu.visible or game.phase != game.Phase.PLAY:
		for action: String in HELD:
			Input.action_release(action)
		return
	var carrying := me.puck != null
	var net_at: Vector3 = me.team.target_goal.global_position
	var target: Vector3 = net_at if carrying else game.puck.global_position
	var to := target - me.global_position
	var way := Vector2(to.x, to.z).normalized()
	for pair: Array in [["move_right", way.x], ["move_left", -way.x], ["move_down", way.y], ["move_up", -way.y]]:
		if pair[1] > 0.12:
			Input.action_press(pair[0], minf(1.0, pair[1] * 1.3))
		else:
			Input.action_release(pair[0])
	if to.length() > 5.0:
		Input.action_press("hustle")
	else:
		Input.action_release("hustle")
	var now := Time.get_ticks_msec()
	if carrying and to.length() < 12.0 and now > next_shot and shoot_until == 0:
		Input.action_press("shoot")
		shoot_until = now + 320
	if shoot_until > 0 and now > shoot_until:
		Input.action_release("shoot")
		shoot_until = 0
		next_shot = now + 900


func film_host() -> void:
	var net: NetSession = game.net
	game._net_host()
	port = net.port
	var args := ["--audio-driver", "Dummy", "--path", ProjectSettings.globalize_path("res://"), "--resolution", "1280x720", "--position", "40,60",
		"--fixed-fps", str(RATE), "--write-movie", folder.path_join("guest.avi"),
		"--script", "src/dev/online_film.gd", "--", "--online-role=guest", "--port=%d" % port, "--film=" + folder,
		"--net-lag=30", "--net-jitter=8", "--net-loss=0.01"]
	OS.create_process(OS.get_executable_path(), args)
	await until(func() -> bool: return net.seats.size() == 2, 30.0)
	while game._rules != 1:
		game._net_adjust("RULES", 1)
	await seconds(1.2)
	await still("lobby")
	game.match_seconds = 45.0
	game._choose(game.menu.rows.find("DROP THE PUCK"))
	await film(40.0, func() -> bool: return game.menu.page == Clubhouse.Page.RESULTS)
	game.clock = minf(game.clock, 0.2)
	await until(func() -> bool: return game.menu.page == Clubhouse.Page.RESULTS, 12.0)
	await seconds(0.8)
	await still("results")
	await seconds(1.5)
	game._net_leave()


func film_guest() -> void:
	var net: NetSession = game.net
	await tap(KEY_ENTER)
	for i in 4:
		await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	await still("online")
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	for letter in "127.0.0.1:%d" % port:
		game.menu.typed.emit(letter)
	await seconds(0.3)
	await still("join")
	await tap(KEY_ENTER)
	await until(func() -> bool: return game.menu.page == Clubhouse.Page.NET_LOBBY, 12.0)
	await seconds(0.8)
	await still("lobby")
	await until(func() -> bool: return net.in_game, 30.0)
	await film(60.0, func() -> bool: return game.menu.page == Clubhouse.Page.RESULTS or not net.active())
	await seconds(0.8)
	await still("results")
	await until(func() -> bool: return not net.active(), 10.0)
