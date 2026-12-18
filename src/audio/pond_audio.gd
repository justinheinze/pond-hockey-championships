class_name PondAudio
extends Node
## Authentic outdoor pond hockey audio mixer. Keeps round-robin variant pools
## for dry open-air Foley, subtle 3D rink positioning, continuous ice/wind
## loops, reactive crowd swells & organ stings, pause/slow-mo filtering, and
## master true-peak headroom limiting (< -0.5 dBTP).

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
	"gasp": [
		preload("res://audio/gasp_1.wav"),
		preload("res://audio/gasp_2.wav"),
	],
	"organ_sting": [
		preload("res://audio/organ_sting_1.wav"),
		preload("res://audio/organ_sting_2.wav"),
	],
	"ice": [
		preload("res://audio/ice_1.wav"),
		preload("res://audio/ice_2.wav"),
	],
	"ship": [preload("res://audio/ship.wav")],
	"horn": [preload("res://audio/horn.wav")],
	"buzzer": [preload("res://audio/buzzer.wav")],
	"countdown": [preload("res://audio/countdown.wav")],
	"chime": [preload("res://audio/chime.wav")],
	"tick": [preload("res://audio/tick.wav")],
	"power": [preload("res://audio/power.wav")],
	"cannon": [preload("res://audio/cannon.wav")],
}

const ALIASES := {
	"shot": "slap",
	"stick": "catch",
}

const AMBIENT_FX := ["ice", "ship"]
const MUSIC_FX := ["organ_sting"]
const MASTER_FX := ["tick", "organ_sting", "countdown", "buzzer", "chime"]
## Played at the pitch asked for, with none of the usual small variation.
const TUNED_FX := ["chime"]
const ICE_BUS := &"Ice"
const FILTER_OPEN_HZ := 20500.0
const FILTER_PAUSE_HZ := 950.0
const MASTER_CEILING_DB := -0.8

var on_ice := false
var muted := false
var preview_music := false
var observer: Skater
var puck: Puck
## Set by the match during slow-mo instant replays (1.0 in live play).
var replay_speed := 1.0
## True while the broadcast booth announcers are speaking (ducks music & ice loops).
var voice_ducking := false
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
var _sting_in := -1.0
var _duck := 1.0
var _ice_bus := -1
var _ice_filter: AudioEffectLowPassFilter
var _ice_filter_idx := -1
var _filter_hz := FILTER_OPEN_HZ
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
	# Keep sound sliders, bus filtering, and preview audible while paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_buses()
	if AudioServer.get_driver_name() == "Dummy" and not OS.has_feature("movie"):
		return
	for i in 12:
		var channel := AudioStreamPlayer.new()
		channel.bus = ICE_BUS
		add_child(channel)
		_pool.append(channel)
	for i in 16:
		var channel3d := AudioStreamPlayer3D.new()
		channel3d.bus = ICE_BUS
		channel3d.unit_size = 28.0
		channel3d.max_db = 2.0
		channel3d.panning_strength = 0.55
		channel3d.attenuation_filter_cutoff_hz = 16000.0
		add_child(channel3d)
		_spatial.append(channel3d)
	_menu = _loop(preload("res://audio/organ.wav"), &"Master")
	_wind = _loop(preload("res://audio/wind.wav"), ICE_BUS)
	_edges = _loop(preload("res://audio/edge.wav"), ICE_BUS)
	_slide = _loop(preload("res://audio/puck_slide.wav"), ICE_BUS)


func _setup_buses() -> void:
	# Master bus limiter ensures zero digital clipping (< -0.5 dBTP) even during peak moments.
	var has_limiter := false
	for i in AudioServer.get_bus_effect_count(0):
		if AudioServer.get_bus_effect(0, i) is AudioEffectHardLimiter:
			has_limiter = true
			break
	if not has_limiter:
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = MASTER_CEILING_DB
		limiter.pre_gain_db = 0.0
		limiter.release = 0.12
		AudioServer.add_bus_effect(0, limiter)

	# Dedicated "Ice" sub-bus for smooth pause & slow-mo replay low-pass filtering.
	_ice_bus = AudioServer.get_bus_index(ICE_BUS)
	if _ice_bus < 0:
		_ice_bus = AudioServer.bus_count
		AudioServer.add_bus(_ice_bus)
		AudioServer.set_bus_name(_ice_bus, ICE_BUS)
		AudioServer.set_bus_send(_ice_bus, &"Master")
	_ice_filter = null
	_ice_filter_idx = -1
	for i in AudioServer.get_bus_effect_count(_ice_bus):
		var fx := AudioServer.get_bus_effect(_ice_bus, i)
		if fx is AudioEffectLowPassFilter:
			_ice_filter = fx
			_ice_filter_idx = i
			break
	if _ice_filter == null:
		_ice_filter = AudioEffectLowPassFilter.new()
		_ice_filter.cutoff_hz = FILTER_OPEN_HZ
		_ice_filter.resonance = 0.5
		_ice_filter_idx = AudioServer.get_bus_effect_count(_ice_bus)
		AudioServer.add_bus_effect(_ice_bus, _ice_filter)
	AudioServer.set_bus_effect_enabled(_ice_bus, _ice_filter_idx, false)


func _loop(stream: AudioStreamWAV, bus_name: StringName) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = bus_name
	add_child(player)
	player.stream = stream
	player.volume_db = -70
	player.play()
	return player


func _update_filter(dt: float, paused: bool) -> void:
	if _ice_bus < 0 or _ice_filter == null:
		return
	var target_hz := FILTER_OPEN_HZ
	if paused and on_ice:
		target_hz = FILTER_PAUSE_HZ
	elif replay_speed < 0.99 and on_ice:
		target_hz = lerpf(1850.0, 7800.0, clampf(replay_speed, 0.2, 1.0))
	var step := 1.0 - exp(-9.0 * minf(dt, 0.05))
	_filter_hz = exp(lerpf(log(maxf(_filter_hz, 200.0)), log(target_hz), step))
	var active := _filter_hz < 19200.0
	_ice_filter.cutoff_hz = _filter_hz
	if AudioServer.is_bus_effect_enabled(_ice_bus, _ice_filter_idx) != active:
		AudioServer.set_bus_effect_enabled(_ice_bus, _ice_filter_idx, active)


func _process(dt: float) -> void:
	var paused := get_tree().paused
	_update_filter(dt, paused)

	# Delayed celebratory arena organ sting after a goal horn.
	if _sting_in >= 0.0:
		if not on_ice or muted:
			_sting_in = -1.0
		elif not paused:
			_sting_in -= dt
			if _sting_in <= 0.0:
				_sting_in = -1.0
				if music_volume > 0.01:
					hit("organ_sting", 0.34, 1.0)

	if _menu == null:
		return

	var mix := 1.0 - exp(-6.0 * dt)
	var duck_target := 0.0 if not voice_ducking else 1.0
	_duck = lerpf(_duck, 1.0 - duck_target, 1.0 - exp(-9.0 * minf(dt, 0.05)))
	var menu_duck := lerpf(0.48, 1.0, _duck)
	var ice_duck := lerpf(0.72, 1.0, _duck)
	var menu_target := 0.0 if muted or (on_ice and not preview_music) else 0.34 * music_volume * menu_duck
	_menu.volume_linear = lerpf(_menu.volume_linear, menu_target, mix)
	var wind_duck := (0.58 if (paused and on_ice) else 1.0) * lerpf(0.64, 1.0, _duck)
	var wind_target := 0.0 if muted else wind_gain * 1.15 * ambience_volume * wind_duck
	_wind.volume_linear = lerpf(_wind.volume_linear, wind_target, mix * 0.35)
	var wind_pitch := lerpf(0.76, 1.0, clampf(replay_speed, 0.25, 1.0)) if (replay_speed < 0.99 and on_ice) else 1.0
	_wind.pitch_scale = lerpf(_wind.pitch_scale, wind_pitch, mix)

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
		edge_gain = maxf(edge_gain, best_other) * sfx_volume * ice_duck
	_edges.pitch_scale = lerpf(_edges.pitch_scale, edge_pitch, mix)
	_edges.volume_linear = lerpf(_edges.volume_linear, edge_gain, mix)

	# Free puck sliding on textured frozen lake ice.
	var slide_gain := 0.0
	if on_ice and not muted and not paused and is_instance_valid(puck):
		if puck.state == Puck.State.FREE and puck.global_position.y <= Puck.REST_Y + 0.025:
			var speed := Vector2(puck.velocity.x, puck.velocity.z).length()
			if speed > 1.2:
				var frac := clampf((speed - 1.2) / 22.0, 0.0, 1.0)
				slide_gain = frac * 0.13 * sfx_volume * ice_duck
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
	var cat_gain := sfx_volume
	if key in AMBIENT_FX:
		cat_gain = ambience_volume
	elif key in MUSIC_FX:
		cat_gain = music_volume
	var final_gain := gain * cat_gain
	if final_gain <= 0.001:
		return
	var stream := _pick(key)
	var final_pitch := pitch if key in TUNED_FX else pitch * _rng.randf_range(0.95, 1.05)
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
	player.bus = &"Master" if key in MASTER_FX else ICE_BUS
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
	player.bus = &"Master"
	player.stream = _pick(key)
	player.volume_linear = final_gain
	player.pitch_scale = _rng.randf_range(0.97, 1.03)
	player.play()


func shot(kind: String, speed: float, at := Vector3.INF) -> void:
	match kind:
		"ONE-TIMER":
			hit("slap", clampf(speed / 38.0, 0.54, 0.84), 1.06, at)
		"SLAP":
			hit("slap", clampf(speed / 44.0, 0.44, 0.78), 1.0, at)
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


## The puck landing on the dot at a face-off.
func puck_drop(at := Vector3.INF) -> void:
	hit("bounce", 0.44, 0.86, at)


## Skills & Drills: through a gate.
func drill_gate(_number := 0) -> void:
	hit("tick", 0.2, 1.3)


## Skills & Drills: a rep that counted, a tone higher for a lap record.
func drill_rep(won: bool, record := false) -> void:
	if won:
		hit("chime", 0.3, 1.122 if record else 1.0)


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


## Reactive crowd gasp when a hard shot rings off the wooden goal box.
func near_miss(speed: float, at := Vector3.INF) -> void:
	if crowd_gain <= 0.05:
		return
	hit("gasp", clampf(speed / 34.0, 0.24, 0.44) * crowd_gain, 1.0, at, 1500)


func goal(at := Vector3.INF) -> void:
	hit("goal_box", 0.68, 1.0, at)
	hit("crowd", 0.46 * crowd_gain)
	hit("horn", 0.28)
	_sting_in = 0.36


## Crisp broadcast countdown pip during the final 10 seconds of regulation.
func countdown_tick(seconds_left: int) -> void:
	var pitch := 1.0 + maxf(0.0, float(4 - seconds_left)) * 0.09
	var gain := 0.26 if seconds_left <= 3 else 0.17
	hit("countdown", gain, pitch, Vector3.INF, 400)


## End-of-regulation / sudden-death buzzer horn.
func final_buzzer(overtime := false) -> void:
	hit("buzzer", 0.42, 1.08 if overtime else 0.96, Vector3.INF, 500)


func tick() -> void:
	hit("tick", 0.22)


func apply_volumes(sfx: float, ambience: float, music: float) -> void:
	sfx_volume = clampf(sfx, 0.0, 1.0)
	ambience_volume = clampf(ambience, 0.0, 1.0)
	music_volume = clampf(music, 0.0, 1.0)


func toggle_mute() -> void:
	muted = not muted
	if muted:
		_sting_in = -1.0
		for player in _pool:
			player.stop()
		for player3d in _spatial:
			player3d.stop()


func shutdown() -> void:
	muted = true
	_sting_in = -1.0
	set_process(false)
	for player in get_children():
		if player is AudioStreamPlayer or player is AudioStreamPlayer3D:
			player.stop()
			player.stream = null
