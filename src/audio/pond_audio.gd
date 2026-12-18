class_name PondAudio
extends Node
## Authentic outdoor pond hockey audio mixer. Keeps round-robin variant pools
## for dry open-air Foley, subtle 3D rink positioning, and continuous ice/wind loops.

const FX := {
	"slap": [
		preload("res://audio/slap_1.wav"),
		preload("res://audio/slap_2.wav"),
		preload("res://audio/slap_3.wav"),
		preload("res://audio/slap_4.wav"),
	],
	"wrist": [
		preload("res://audio/wrist_1.wav"),
		preload("res://audio/wrist_2.wav"),
		preload("res://audio/wrist_3.wav"),
		preload("res://audio/wrist_4.wav"),
	],
	"pass": [
		preload("res://audio/pass_1.wav"),
		preload("res://audio/pass_2.wav"),
		preload("res://audio/pass_3.wav"),
		preload("res://audio/pass_4.wav"),
	],
	"catch": [
		preload("res://audio/catch_1.wav"),
		preload("res://audio/catch_2.wav"),
		preload("res://audio/catch_3.wav"),
		preload("res://audio/catch_4.wav"),
	],
	"saucer": [
		preload("res://audio/saucer_1.wav"),
		preload("res://audio/saucer_2.wav"),
	],
	"bounce": [
		preload("res://audio/bounce_1.wav"),
		preload("res://audio/bounce_2.wav"),
		preload("res://audio/bounce_3.wav"),
	],
	"stick_clack": [
		preload("res://audio/stick_clack_1.wav"),
		preload("res://audio/stick_clack_2.wav"),
		preload("res://audio/stick_clack_3.wav"),
	],
	"wood": [
		preload("res://audio/wood_1.wav"),
		preload("res://audio/wood_2.wav"),
		preload("res://audio/wood_3.wav"),
		preload("res://audio/wood_4.wav"),
	],
	"goal_box": [
		preload("res://audio/goal_box_1.wav"),
		preload("res://audio/goal_box_2.wav"),
	],
	"bank": [
		preload("res://audio/bank_1.wav"),
		preload("res://audio/bank_2.wav"),
		preload("res://audio/bank_3.wav"),
	],
	"block": [
		preload("res://audio/block_1.wav"),
		preload("res://audio/block_2.wav"),
	],
	"bump": [
		preload("res://audio/bump_1.wav"),
		preload("res://audio/bump_2.wav"),
	],
	"boom": [
		preload("res://audio/boom_1.wav"),
		preload("res://audio/boom_2.wav"),
	],
	"stride": [
		preload("res://audio/stride_1.wav"),
		preload("res://audio/stride_2.wav"),
		preload("res://audio/stride_3.wav"),
		preload("res://audio/stride_4.wav"),
	],
	"stop": [
		preload("res://audio/stop_1.wav"),
		preload("res://audio/stop_2.wav"),
		preload("res://audio/stop_3.wav"),
	],
	"crowd": [
		preload("res://audio/crowd_1.wav"),
		preload("res://audio/crowd_2.wav"),
	],
	"ice": [
		preload("res://audio/ice_1.wav"),
		preload("res://audio/ice_2.wav"),
	],
	"ship": [preload("res://audio/ship.wav")],
	"horn": [preload("res://audio/horn.wav")],
	"tick": [preload("res://audio/tick.wav")],
	"power": [preload("res://audio/power.wav")],
	"cannon": [preload("res://audio/cannon.wav")],
}

const ALIASES := {
	"shot": "slap",
	"stick": "catch",
}

const AMBIENT_FX := ["ice", "ship"]

var on_ice := false
var muted := false
var preview_music := false
var observer: Skater
var puck: Puck
## Set for each pond: how loud the wind and the crowd are, and a sound that
## carries across the lake now and then ("ice", "ship" or nothing).
var wind_gain := 0.095
var crowd_gain := 1.0
var distant := ""
## Player-adjustable category volumes (0.0 .. 1.0), saved in Locker.
var sfx_volume := 1.0
var ambience_volume := 1.0
var music_volume := 1.0

var _distant_in := 9.0
var _pool: Array[AudioStreamPlayer] = []
var _spatial: Array[AudioStreamPlayer3D] = []
var _menu: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _edges: AudioStreamPlayer
var _slide: AudioStreamPlayer
var _last_variant := {}
var _last_play_ms := {}
var _scraping := {}
var _rng := RandomNumberGenerator.new()
## Online: the host calls this with (key, gain, pitch, at) for every sound the
## other machines have to be told about.
var relay: Callable


func _ready() -> void:
	# Keep sound sliders audible and smooth while the pause menu is open.
	process_mode = Node.PROCESS_MODE_ALWAYS
	if AudioServer.get_driver_name() == "Dummy" and not OS.has_feature("movie"):
		set_process(false)
		return
	for i in 10:
		var channel := AudioStreamPlayer.new()
		add_child(channel)
		_pool.append(channel)
	for i in 16:
		var channel3d := AudioStreamPlayer3D.new()
		channel3d.unit_size = 28.0
		channel3d.max_db = 2.0
		channel3d.panning_strength = 0.55
		channel3d.attenuation_filter_cutoff_hz = 16000.0
		add_child(channel3d)
		_spatial.append(channel3d)
	_menu = _loop(preload("res://audio/organ.wav"))
	_wind = _loop(preload("res://audio/wind.wav"))
	_edges = _loop(preload("res://audio/edge.wav"))
	_slide = _loop(preload("res://audio/puck_slide.wav"))


func _loop(stream: AudioStreamWAV) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	add_child(player)
	player.stream = stream
	player.volume_db = -70
	player.play()
	return player


func _process(dt: float) -> void:
	var mix := 1.0 - exp(-6.0 * dt)
	var paused := get_tree().paused
	var menu_target := 0.0 if muted or (on_ice and not preview_music) else 0.34 * music_volume
	_menu.volume_linear = lerpf(_menu.volume_linear, menu_target, mix)
	var wind_target := 0.0 if muted else wind_gain * 1.15 * ambience_volume
	_wind.volume_linear = lerpf(_wind.volume_linear, wind_target, mix * 0.35)

	if distant != "" and on_ice and not muted and not paused:
		_distant_in -= dt
		if _distant_in <= 0.0:
			_distant_in = _rng.randf_range(15.0, 36.0)
			hit(distant, _rng.randf_range(0.11, 0.21), _rng.randf_range(0.92, 1.08), Vector3.INF, 0, false)

	# Skate blade glide bed + hard hockey-stop triggers across the ice.
	var edge_gain := 0.0
	var edge_pitch := 0.92
	if not on_ice:
		_scraping.clear()
	if on_ice and not muted and not paused:
		var focus := observer if is_instance_valid(observer) else null
		if focus != null and not focus.frozen:
			var speed := clampf(focus.velocity.length() / 10.5, 0.0, 1.0)
			edge_gain = speed * 0.075 + focus.scrape * 0.17
			edge_pitch = 0.84 + focus.thrust * 0.22 + speed * 0.22
		var best_other := 0.0
		var focus_pos := focus.global_position if focus != null else (puck.global_position if is_instance_valid(puck) else Vector3.ZERO)
		for s in Skater.all:
			if not is_instance_valid(s) or s.frozen:
				continue
			var id := s.get_instance_id()
			var was_scraping: bool = _scraping.get(id, false)
			var is_stopping := s.scrape > 0.68 and s.velocity.length() > 4.5
			if is_stopping and not was_scraping:
				var dist := s.global_position.distance_to(focus_pos)
				if s == focus or s.is_human or dist < 11.0:
					var stop_gain := (0.24 if (s == focus or s.is_human) else 0.11) * clampf(s.velocity.length() / 9.5, 0.5, 1.1)
					hit("stop", stop_gain, _rng.randf_range(0.92, 1.08), s.global_position, 260 if (s == focus or s.is_human) else 380, false)
			_scraping[id] = is_stopping
			if s != focus:
				var d := s.global_position.distance_to(focus_pos)
				if d < 14.0:
					var sp := clampf(s.velocity.length() / 10.5, 0.0, 1.0)
					var g := (sp * 0.04 + s.scrape * 0.10) * clampf(1.0 - d / 16.0, 0.2, 1.0)
					if g > best_other:
						best_other = g
		edge_gain = maxf(edge_gain, best_other) * sfx_volume
	_edges.pitch_scale = lerpf(_edges.pitch_scale, edge_pitch, mix)
	_edges.volume_linear = lerpf(_edges.volume_linear, edge_gain, mix)

	# Free puck sliding on textured frozen lake ice.
	var slide_gain := 0.0
	if on_ice and not muted and not paused and is_instance_valid(puck):
		if puck.state == Puck.State.FREE and puck.global_position.y <= Puck.REST_Y + 0.025:
			var speed := Vector2(puck.velocity.x, puck.velocity.z).length()
			if speed > 1.2:
				var frac := clampf((speed - 1.2) / 22.0, 0.0, 1.0)
				slide_gain = frac * 0.13 * sfx_volume
				_slide.pitch_scale = lerpf(_slide.pitch_scale, 0.85 + frac * 0.32, mix)
	_slide.volume_linear = lerpf(_slide.volume_linear, slide_gain, mix * 1.4)


func _pick(key: String) -> AudioStreamWAV:
	var pool: Array = FX[key]
	if pool.size() == 1:
		return pool[0]
	var prev: int = _last_variant.get(key, -1)
	var idx := _rng.randi_range(0, pool.size() - 1)
	if idx == prev:
		idx = (idx + _rng.randi_range(1, pool.size() - 1)) % pool.size()
	_last_variant[key] = idx
	return pool[idx]


func _rate_ok(key: String, min_ms: int) -> bool:
	if min_ms <= 0:
		return true
	var now := Time.get_ticks_msec()
	var prev: int = _last_play_ms.get(key, -10000)
	if now - prev < min_ms:
		return false
	_last_play_ms[key] = now
	return true


## `far` is false for sounds every machine in an online game makes for itself
## from what it sees: strides, stops and the lake in the distance.
func hit(effect: String, gain := 0.55, pitch := 1.0, at := Vector3.INF, min_ms := 0, far := true) -> void:
	var key: String = ALIASES.get(effect, effect)
	if not FX.has(key):
		return
	if not on_ice and key != "tick":
		return
	if not _rate_ok(key, min_ms):
		return
	if far and relay.is_valid() and key != "tick":
		relay.call(key, gain, pitch, at)
	_play(key, gain, pitch, at)


## Online, on a machine that is drawing the host's game: a sound made there.
func hit_far(key: String, gain: float, pitch: float, at: Vector3) -> void:
	if FX.has(key) and on_ice:
		_play(key, clampf(gain, 0.0, 1.0), clampf(pitch, 0.4, 2.5), at)


func _play(key: String, gain: float, pitch: float, at: Vector3) -> void:
	if _pool.is_empty() or muted:
		return
	var cat_gain := ambience_volume if key in AMBIENT_FX else sfx_volume
	var final_gain := gain * cat_gain
	if final_gain <= 0.001:
		return
	var stream := _pick(key)
	var final_pitch := pitch * _rng.randf_range(0.95, 1.05)
	if at != Vector3.INF and not _spatial.is_empty():
		var p3 := _spatial.pop_front() as AudioStreamPlayer3D
		_spatial.append(p3)
		p3.global_position = at
		p3.stream = stream
		p3.volume_linear = final_gain
		p3.pitch_scale = final_pitch
		p3.play()
		return
	var player := _pool.pop_front() as AudioStreamPlayer
	_pool.append(player)
	player.stream = stream
	player.volume_linear = final_gain
	player.pitch_scale = final_pitch
	player.play()


## Audition a sound while adjusting volume sliders (works even when paused or off-ice).
func audition(category: String) -> void:
	if _pool.is_empty() or muted:
		return
	var key := "wrist"
	var base := 0.42
	var cat_gain := sfx_volume
	if category == "ambience":
		key = "ice" if distant == "ice" else ("ship" if distant == "ship" else "bank")
		base = 0.24 if key in AMBIENT_FX else 0.34
		cat_gain = ambience_volume
	elif category == "music":
		return
	var final_gain := base * cat_gain
	if final_gain <= 0.001:
		return
	var player := _pool.pop_front() as AudioStreamPlayer
	_pool.append(player)
	player.stream = _pick(key)
	player.volume_linear = final_gain
	player.pitch_scale = _rng.randf_range(0.97, 1.03)
	player.play()


func shot(kind: String, speed: float, at := Vector3.INF) -> void:
	match kind:
		"SLAP", "ONE-TIMER":
			hit("slap", clampf(speed / 44.0, 0.44, 0.78), 1.04 if kind == "ONE-TIMER" else 1.0, at)
		"FLIP":
			hit("saucer", clampf(speed / 30.0, 0.30, 0.56), 1.08, at)
		"BACKHAND":
			hit("wrist", clampf(speed / 46.0, 0.34, 0.66), 0.91, at)
		"SNAP":
			hit("wrist", clampf(speed / 44.0, 0.38, 0.72), 1.07, at)
		_:
			hit("wrist", clampf(speed / 46.0, 0.36, 0.70), 1.0, at)


func pass_puck(kind: int, at := Vector3.INF) -> void:
	if kind == Skater.Pass.SAUCER:
		hit("saucer", 0.46, 1.02, at)
	else:
		hit("pass", 0.48, 1.0, at)


func catch_puck(speed: float, was_pass: bool, at := Vector3.INF) -> void:
	var base := 0.40 if was_pass else 0.28
	hit("catch", clampf(base + speed * 0.009, 0.26, 0.56), 1.0, at, 35)


func puck_bounce(speed: float, at := Vector3.INF) -> void:
	hit("bounce", clampf(speed / 13.0, 0.18, 0.50), _rng.randf_range(0.92, 1.12), at, 55)


func stick_clack(strength := 0.46, at := Vector3.INF) -> void:
	hit("stick_clack", clampf(strength, 0.22, 0.66), 1.0, at, 50)


func shot_block(speed: float, at := Vector3.INF) -> void:
	hit("block", clampf(speed / 36.0, 0.36, 0.70), 1.0, at, 70)


func body_bump(impact: float, at := Vector3.INF) -> void:
	hit("bump", clampf(impact / 3.0, 0.30, 0.60), 1.0, at, 90)


func stride(power: float, is_focus: bool, at := Vector3.INF) -> void:
	if not on_ice or muted:
		return
	var focus_pos := observer.global_position if is_instance_valid(observer) else (puck.global_position if is_instance_valid(puck) else Vector3.ZERO)
	if not is_focus and at != Vector3.INF and at.distance_to(focus_pos) > 10.0:
		return
	var gain := (0.18 if is_focus else 0.065) * clampf(power, 0.35, 1.0)
	hit("stride", gain, 0.92 + power * 0.16, at, 115 if is_focus else 220, false)


func bank(speed: float, wood: bool, at := Vector3.INF) -> void:
	hit("wood" if wood else "bank", clampf(speed / 44.0, 0.16, 0.68), 1.0, at, 45)


func goal(at := Vector3.INF) -> void:
	hit("goal_box", 0.68, 1.0, at)
	hit("crowd", 0.42 * crowd_gain)
	hit("horn", 0.28)


func tick() -> void:
	hit("tick", 0.22)


func apply_volumes(sfx: float, ambience: float, music: float) -> void:
	sfx_volume = clampf(sfx, 0.0, 1.0)
	ambience_volume = clampf(ambience, 0.0, 1.0)
	music_volume = clampf(music, 0.0, 1.0)


func toggle_mute() -> void:
	muted = not muted
	if muted:
		for player in _pool:
			player.stop()
		for player3d in _spatial:
			player3d.stop()


func shutdown() -> void:
	muted = true
	set_process(false)
	for player in get_children():
		if player is AudioStreamPlayer or player is AudioStreamPlayer3D:
			player.stop()
			player.stream = null
