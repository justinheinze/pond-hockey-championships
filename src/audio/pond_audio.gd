class_name PondAudio
extends Node
## Keep a small pool of overlapping hits. Loops fade with play and skating.
const FX := {
	"shot": preload("res://audio/slap.wav"),
	"stick": preload("res://audio/catch.wav"),
	"wood": preload("res://audio/post.wav"),
	"bank": preload("res://audio/snow.wav"),
	"crowd": preload("res://audio/crowd.wav"),
	"horn": preload("res://audio/horn.wav"),
	"tick": preload("res://audio/tick.wav"),
	"ice": preload("res://audio/ice.wav"),
	"ship": preload("res://audio/ship.wav"),
	"boom": preload("res://audio/boom.wav"),
	"power": preload("res://audio/power.wav"),
	"cannon": preload("res://audio/cannon.wav"),
}
var on_ice := false
var muted := false
var observer: Skater
## Set for each pond: how loud the wind and the crowd are, and a sound that
## carries across the lake now and then ("ice", "ship" or nothing).
var wind_gain := 0.095
var crowd_gain := 1.0
var distant := ""
var _distant_in := 9.0
var _pool: Array[AudioStreamPlayer] = []
var _menu: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _edges: AudioStreamPlayer
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	if AudioServer.get_driver_name() == "Dummy" and not OS.has_feature("movie"):
		set_process(false)
		return
	for i in 12:
		var channel := AudioStreamPlayer.new()
		add_child(channel)
		_pool.append(channel)
	_menu = _loop(preload("res://audio/organ.wav"))
	_wind = _loop(preload("res://audio/wind.wav"))
	_edges = _loop(preload("res://audio/edge.wav"))


func _loop(stream: AudioStreamWAV) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	add_child(player)
	player.stream = stream
	player.volume_db = -70
	player.play()
	return player


func _process(dt: float) -> void:
	var mix := 1.0 - exp(-6.0 * dt)
	_menu.volume_linear = lerpf(_menu.volume_linear, 0.0 if on_ice or muted else 0.34, mix)
	_wind.volume_linear = lerpf(_wind.volume_linear, 0.0 if muted else wind_gain, mix * 0.3)
	if distant != "" and on_ice and not muted:
		_distant_in -= dt
		if _distant_in <= 0.0:
			_distant_in = _rng.randf_range(15.0, 36.0)
			hit(distant, _rng.randf_range(0.1, 0.2), _rng.randf_range(0.84, 1.12))
	var gain := 0.0
	if not muted and is_instance_valid(observer) and not observer.frozen:
		var speed := clampf(observer.velocity.length() / 10.0, 0.0, 1.0)
		gain = speed * 0.13 + observer.scrape * 0.36
		_edges.pitch_scale = 0.78 + observer.thrust * 0.32 + speed * 0.26
	_edges.volume_linear = lerpf(_edges.volume_linear, gain, mix)


func hit(effect: String, gain := 0.55, pitch := 1.0) -> void:
	if _pool.is_empty() or muted or (not on_ice and effect != "tick"):
		return
	var player := _pool.pop_front() as AudioStreamPlayer
	_pool.append(player)
	player.stream = FX[effect]
	player.volume_linear = gain
	player.pitch_scale = pitch * _rng.randf_range(0.96, 1.04)
	player.play()


func bank(speed: float, wood: bool) -> void:
	hit("wood" if wood else "bank", clampf(speed / 50.0, 0.12, 0.65))


func goal() -> void:
	hit("crowd", 0.43 * crowd_gain)
	hit("horn", 0.34)


func tick() -> void:
	hit("tick", 0.22)


func toggle_mute() -> void:
	muted = not muted
	if muted:
		for player in _pool:
			player.stop()


func shutdown() -> void:
	muted = true
	set_process(false)
	for player in get_children():
		player.stop()
		player.stream = null
