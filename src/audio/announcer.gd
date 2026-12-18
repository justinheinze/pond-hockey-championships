class_name BroadcastAnnouncer
extends Node
## Two-person Minnesota pond hockey broadcast booth (Dave Play-by-Play +
## Gordy Color Analyst). Dynamically stitches pre-rendered modular ElevenLabs
## .ogg clips (generated via tools/generate_announcer.py) for pregame intros,
## situational mid-game calls, between-game brackets/standings, and post-game
## stat-reactive recaps. Falls back cleanly to timed subtitle playback when
## .ogg files have not been synthesized yet or under headless audio drivers.

signal line_started(speaker: String, text: String, color: Color)
signal line_finished

const VOICE_BUS := &"Voice"
const MANIFEST_PATH := "res://audio/announcer/manifest.json"
const AUDIO_DIR := "res://audio/announcer/"

const POND_KEYS := ["nokomis", "isles", "gull", "bemidji", "duluth", "gunflint"]
const CLUB_KEYS := [
	"club_loons", "club_walleyes", "club_frost", "club_pines",
	"club_ravens", "club_foxes", "club_drifters", "club_iron",
]

var volume := 1.0
var muted := false
var enabled := true

var _voice_bus := -1
var _player: AudioStreamPlayer
var _speakers := {}
var _lines := {}
var _stream_cache := {}
var _queue: Array[Dictionary] = []
var _current: Dictionary = {}
var _current_priority := -1
var _remaining := 0.0
var _gap := 0.0
var _rng := RandomNumberGenerator.new()
var _last_pick := {}
var _last_cat_ms := {}
var _has_audio_output := false
var _last_sequence: Array[String] = []


func _ready() -> void:
	# Announcers stay audible across Pause, Settings audition, Bracket, Standings and Results.
	process_mode = Node.PROCESS_MODE_ALWAYS
	if "--script" in OS.get_cmdline_args():
		_rng.seed = 202607
	else:
		_rng.seed = Time.get_ticks_usec() ^ 0x5A3C19
	_setup_bus()
	_load_manifest()
	_has_audio_output = AudioServer.get_driver_name() != "Dummy" or OS.has_feature("movie")
	if _has_audio_output:
		_player = AudioStreamPlayer.new()
		_player.bus = VOICE_BUS
		add_child(_player)
		_player.finished.connect(_on_stream_finished)


func _setup_bus() -> void:
	_voice_bus = AudioServer.get_bus_index(VOICE_BUS)
	if _voice_bus < 0:
		_voice_bus = AudioServer.bus_count
		AudioServer.add_bus(_voice_bus)
		AudioServer.set_bus_name(_voice_bus, VOICE_BUS)
		AudioServer.set_bus_send(_voice_bus, &"Master")


func _load_manifest() -> void:
	_speakers.clear()
	_lines.clear()
	if not FileAccess.file_exists(MANIFEST_PATH):
		return
	var raw := FileAccess.get_file_as_string(MANIFEST_PATH)
	var parsed: Variant = JSON.parse_string(raw)
	if not (parsed is Dictionary):
		return
	var data := parsed as Dictionary
	var spk: Variant = data.get("speakers")
	if spk is Dictionary:
		for key: String in (spk as Dictionary).keys():
			var entry: Variant = (spk as Dictionary)[key]
			if entry is Dictionary:
				var d := entry as Dictionary
				_speakers[key] = {
					"name": str(d.get("name", key.to_upper())),
					"role": str(d.get("role", "")),
					"color": Color(str(d.get("color", "#7fd4ff"))),
				}
	var list: Variant = data.get("lines")
	if list is Array:
		for item: Variant in (list as Array):
			if not (item is Dictionary):
				continue
			var d := item as Dictionary
			var id := str(d.get("id", ""))
			if id == "":
				continue
			_lines[id] = {
				"id": id,
				"speaker": str(d.get("speaker", "dave")),
				"category": str(d.get("category", "")),
				"text": str(d.get("text", "")),
			}


func _process(dt: float) -> void:
	var step := minf(dt, 0.1)
	if not _current.is_empty():
		if _remaining > 0.0:
			_remaining -= step
			if _remaining <= 0.0:
				_finish_current()
		return
	if _gap > 0.0:
		_gap -= step
		if _gap > 0.0:
			return
	if not _queue.is_empty():
		_start_next()


func _on_stream_finished() -> void:
	if not _current.is_empty():
		_finish_current()


func _finish_current() -> void:
	if _player != null and _player.playing:
		_player.stop()
	_current.clear()
	_remaining = 0.0
	if _queue.is_empty():
		_current_priority = -1
		line_finished.emit()
	else:
		_gap = 0.06


func _start_next() -> void:
	if _queue.is_empty():
		return
	if volume <= 0.01:
		stop()
		return
	var entry: Dictionary = _queue.pop_front()
	_current = entry
	var spk_key: String = str(entry.get("speaker", "dave"))
	var spk: Dictionary = _speakers.get(spk_key, {"name": spk_key.to_upper(), "color": Color("7fd4ff")})
	var text: String = str(entry.get("text", ""))
	var stream := _load_stream(str(entry.get("id", "")))
	var words := maxi(1, text.split(" ", false).size())
	var est := clampf(float(words) / 2.95 + 0.45, 1.45, 4.2)
	if _player != null and stream != null:
		_player.stream = stream
		_player.volume_linear = 0.0 if muted else clampf(volume * 0.94, 0.0, 1.0)
		_player.play()
		var length := stream.get_length()
		_remaining = (length + 0.35) if length > 0.05 else est
	else:
		_remaining = est
	line_started.emit(str(spk.get("name", "DAVE")), text, spk.get("color", Color("7fd4ff")) as Color)


func _load_stream(id: String) -> AudioStream:
	if _stream_cache.has(id):
		return _stream_cache[id] as AudioStream
	var stream: AudioStream = null
	var mp3 := AUDIO_DIR + id + ".mp3"
	var ogg := AUDIO_DIR + id + ".ogg"
	var wav := AUDIO_DIR + id + ".wav"
	if ResourceLoader.exists(mp3):
		stream = load(mp3) as AudioStream
	elif FileAccess.file_exists(mp3):
		stream = AudioStreamMP3.load_from_file(mp3)
	elif ResourceLoader.exists(ogg):
		stream = load(ogg) as AudioStream
	elif FileAccess.file_exists(ogg):
		stream = AudioStreamOggVorbis.load_from_file(ogg)
	elif ResourceLoader.exists(wav):
		stream = load(wav) as AudioStream
	_stream_cache[id] = stream
	return stream


# ------------------------------------------------------------------ public API --

func line_count() -> int:
	return _lines.size()


func rendered_count() -> int:
	var count := 0
	for id: String in _lines.keys():
		var mp3 := AUDIO_DIR + id + ".mp3"
		var ogg := AUDIO_DIR + id + ".ogg"
		if ResourceLoader.exists(mp3) or FileAccess.file_exists(mp3) \
				or ResourceLoader.exists(ogg) or FileAccess.file_exists(ogg):
			count += 1
	return count


func is_speaking() -> bool:
	return not _current.is_empty() and not muted and volume > 0.01


func has_active_line() -> bool:
	return not _current.is_empty()


func current_line() -> Dictionary:
	return _current


func last_sequence() -> Array[String]:
	return _last_sequence.duplicate()


func apply_volume(v: float) -> void:
	volume = clampf(v, 0.0, 1.0)
	if volume <= 0.01:
		stop()
	elif _player != null and _player.playing:
		_player.volume_linear = 0.0 if muted else clampf(volume * 0.94, 0.0, 1.0)


func set_muted(is_muted: bool) -> void:
	muted = is_muted
	if _player != null and _player.playing:
		_player.volume_linear = 0.0 if muted else clampf(volume * 0.94, 0.0, 1.0)


func stop(clear_queue := true) -> void:
	var had := not _current.is_empty()
	if clear_queue:
		_queue.clear()
	_current.clear()
	_current_priority = -1
	_remaining = 0.0
	_gap = 0.0
	if _player != null and _player.playing:
		_player.stop()
	if had:
		line_finished.emit()


func shutdown() -> void:
	enabled = false
	muted = true
	stop(true)
	set_process(false)
	if _player != null:
		_player.stop()
		_player.stream = null


func queue_sequence(ids: Array[String], priority := 1, clear_first := false) -> bool:
	if not enabled or volume <= 0.01 or ids.is_empty():
		return false
	var resolved: Array[Dictionary] = []
	for id in ids:
		if _lines.has(id):
			resolved.append((_lines[id] as Dictionary).duplicate())
	if resolved.is_empty():
		return false
	var busy := not _current.is_empty() or not _queue.is_empty()
	if priority <= 0 and busy:
		return false
	if busy and priority < _current_priority and not clear_first:
		return false
	if clear_first or (busy and priority > _current_priority):
		stop(true)
	_current_priority = maxi(_current_priority, priority)
	_last_sequence.clear()
	for entry in resolved:
		_last_sequence.append(str(entry["id"]))
		_queue.append(entry)
	if _current.is_empty() and _gap <= 0.0:
		_start_next()
	return true


func audition() -> bool:
	var prev_enabled := enabled
	enabled = true
	var ok := queue_sequence(["intro_solo_pond_1"], 2, true)
	enabled = prev_enabled
	return ok


# --------------------------------------------------------------- pick helpers --

func _pick(options: Array[String], key: String) -> String:
	if options.is_empty():
		return ""
	if options.size() == 1:
		return options[0]
	var prev: String = str(_last_pick.get(key, ""))
	var idx := _rng.randi_range(0, options.size() - 1)
	if options[idx] == prev:
		idx = (idx + _rng.randi_range(1, options.size() - 1)) % options.size()
	_last_pick[key] = options[idx]
	return options[idx]


func _cooldown_ok(category: String, min_ms: int) -> bool:
	var now := Time.get_ticks_msec()
	var prev := int(_last_cat_ms.get(category, -100000))
	if now - prev < min_ms:
		return false
	_last_cat_ms[category] = now
	return true


func _pond_line(pond_id: int) -> String:
	var key: String = POND_KEYS[posmod(pond_id, POND_KEYS.size())]
	return _pick(["pond_%s_1" % key, "pond_%s_2" % key], "pond_" + key)


func _club_line(club_index: int) -> String:
	if club_index >= 0 and club_index < CLUB_KEYS.size():
		return CLUB_KEYS[club_index]
	return "club_custom"


# ---------------------------------------------------------- dynamic stitchers --

## Dynamic 3-clip pregame broadcast intro tailored to mode, stakes, pond, and club.
func call_pregame(ctx: Dictionary) -> bool:
	var cup_stage: int = int(ctx.get("cup_stage", -1))
	var career_league: int = int(ctx.get("career_league", -1))
	var career_stage: int = int(ctx.get("career_stage", 0))
	var online: bool = bool(ctx.get("online", false))
	var online_players: int = int(ctx.get("online_players", 2))
	var local_coop: bool = bool(ctx.get("local_coop", false))
	var local_vs: bool = bool(ctx.get("local_vs", false))
	var arcade: bool = bool(ctx.get("arcade", false))
	var pond_id: int = int(ctx.get("pond_id", 0))
	var home_club: int = int(ctx.get("home_club", 0))

	# 1. Play-by-Play Mode / Tournament / Career stakes opener (Dave)
	var opener := ""
	if cup_stage == 2:
		opener = _pick(["intro_cup_final_1", "intro_cup_final_2"], "cup_final")
	elif cup_stage == 1:
		opener = _pick(["intro_cup_sf_1", "intro_cup_sf_2"], "cup_sf")
	elif cup_stage == 0:
		opener = _pick(["intro_cup_qf_1", "intro_cup_qf_2"], "cup_qf")
	elif career_league >= 0:
		if career_stage == Career.Stage.FINAL:
			opener = "intro_career_final"
		elif career_stage == Career.Stage.SEMIFINAL:
			opener = "intro_career_sf"
		else:
			var league_ids: Array[String] = ["intro_career_park", "intro_career_city", "intro_career_state"]
			opener = league_ids[clampi(career_league, 0, league_ids.size() - 1)]
	elif online:
		opener = "intro_online_full" if online_players >= 4 else _pick(["intro_online_1", "intro_online_2"], "online")
	elif local_vs:
		opener = _pick(["intro_coop_vs_1", "intro_coop_vs_2"], "coop_vs")
	elif local_coop:
		opener = _pick(["intro_coop_same_1", "intro_coop_same_2"], "coop_same")
	elif arcade:
		opener = _pick(["intro_solo_arcade_1", "intro_solo_arcade_2"], "solo_arcade")
	else:
		opener = _pick(["intro_solo_pond_1", "intro_solo_pond_2"], "solo_pond")

	# 2. Pond atmosphere OR Club spotlight (Dave)
	var use_club := home_club >= CLUB_KEYS.size() or _rng.randf() < 0.35
	var middle := _club_line(home_club) if use_club else _pond_line(pond_id)

	# 3. Color Analyst banter (Gordy)
	var color_line := ""
	if cup_stage == 2 or (career_league >= 0 and career_stage == Career.Stage.FINAL):
		color_line = "color_intro_final"
	elif cup_stage >= 0:
		color_line = "color_intro_cup"
	elif career_league >= 0:
		color_line = "color_intro_career"
	elif online:
		color_line = "color_intro_online"
	elif local_vs:
		color_line = "color_intro_vs"
	elif local_coop:
		color_line = "color_intro_coop"
	elif arcade:
		color_line = "color_intro_arcade"
	elif pond_id == Pond.Id.BEMIDJI:
		color_line = "color_intro_snow"
	elif pond_id == Pond.Id.ISLES or pond_id == Pond.Id.GUNFLINT:
		color_line = "color_intro_night"
	else:
		color_line = _pick(["color_intro_pond_1", "color_intro_pond_2", "color_intro_pond_3"], "color_intro_pond")

	var seq: Array[String] = [opener, middle, color_line]
	return queue_sequence(seq, 1, true)


## Situational goal call (Dave) + occasional Gordy highlight reaction.
func call_goal(ctx: Dictionary) -> bool:
	if not _cooldown_ok("goal", 5200):
		return false
	var long_double: bool = bool(ctx.get("long_double", false))
	var cannon: bool = bool(ctx.get("cannon", false))
	var one_timer: bool = bool(ctx.get("one_timer", false))
	var walkin: bool = bool(ctx.get("walkin", false))
	var home_score: int = int(ctx.get("home_score", 0))
	var away_score: int = int(ctx.get("away_score", 0))
	var points: int = maxi(1, int(ctx.get("points", 1)))
	var scorer_home: bool = bool(ctx.get("scorer_home", true))

	var prev_home := home_score - (points if scorer_home else 0)
	var prev_away := away_score - (0 if scorer_home else points)
	var took_lead := (scorer_home and prev_home <= prev_away and home_score > away_score) \
		or (not scorer_home and prev_away <= prev_home and away_score > home_score)

	var call := ""
	if long_double:
		call = "goal_long_double"
	elif cannon:
		call = "goal_cannon"
	elif one_timer:
		call = _pick(["goal_onetimer_1", "goal_onetimer_2"], "goal_ot")
	elif walkin:
		call = "goal_walkin_1"
	elif home_score + away_score == points:
		call = "goal_opening"
	elif home_score == away_score:
		call = "goal_tie"
	elif took_lead and (prev_home + prev_away) >= 2:
		call = "goal_lead"
	else:
		call = _pick(["goal_snipe_1", "goal_snipe_2"], "goal_snipe")

	var seq: Array[String] = [call]
	if _rng.randf() < 0.65:
		seq.append(_pick(["color_goal_1", "color_goal_2", "color_goal_3", "color_goal_4"], "color_goal"))
	return queue_sequence(seq, 2, true)


## Rare crowd-gasping shot off the cedar goal frame.
func call_post_clang() -> bool:
	if not _cooldown_ok("post_clang", 22000):
		return false
	var seq: Array[String] = [_pick(["post_clang_1", "post_clang_2"], "post_clang")]
	return queue_sequence(seq, 0, false)


## Rare Arcade big hit or special unleash reaction.
func call_arcade_event(kind: String) -> bool:
	if not _cooldown_ok("arcade_event", 18000):
		return false
	var id := "arcade_bighit" if kind == "bighit" else ("arcade_special" if kind == "special" else "")
	if id == "":
		return false
	var seq: Array[String] = [id]
	return queue_sequence(seq, 0, false)


## Halfway-mark check-in (~90s left in regulation) + Gordy color note.
func call_midgame(home_score: int, away_score: int) -> bool:
	var diff := absi(home_score - away_score)
	var call := "mid_tied" if diff == 0 else ("mid_close" if diff == 1 else "mid_control")
	var color_line := _pick(["color_mid_1", "color_mid_2"], "color_mid")
	var seq: Array[String] = [call, color_line]
	return queue_sequence(seq, 0, false)


## Final-minute regulation tension call.
func call_final_minute(home_score: int, away_score: int) -> bool:
	var diff := absi(home_score - away_score)
	var call := "clock_one_min_close" if diff <= 1 else "clock_one_min_lead"
	var seq: Array[String] = [call]
	return queue_sequence(seq, 1, false)


## Sudden-death overtime kickoff (Dave + Gordy).
func call_overtime() -> bool:
	var seq: Array[String] = ["ot_start", "color_ot"]
	return queue_sequence(seq, 2, true)


## Between-game Nokomis Cup bracket commentary.
func call_between_cup(cup: Championship) -> bool:
	if cup == null:
		return false
	if cup.champion >= 0:
		var end_id := "between_cup_champ" if not cup.eliminated else "between_cup_out"
		var end_seq: Array[String] = [end_id]
		return queue_sequence(end_seq, 1, true)
	var stages: Array[String] = ["between_cup_qf", "between_cup_sf", "between_cup_final"]
	var call := stages[clampi(cup.stage, 0, stages.size() - 1)]
	var color_line := _pick(["color_between_1", "color_between_2"], "color_between")
	var seq: Array[String] = [call, color_line]
	return queue_sequence(seq, 1, true)


## Between-game Career league standings & playoff commentary.
func call_between_career(career: Career) -> bool:
	if career == null:
		return false
	if career.stage == Career.Stage.DONE:
		var done_id := "between_career_done_stay"
		if career.champion() == career.club and career.league == Career.LEAGUES.size() - 1:
			done_id = "between_career_done_champ"
		elif career.promoted():
			done_id = "between_career_done_up"
		var done_seq: Array[String] = [done_id]
		return queue_sequence(done_seq, 1, true)
	var call := ""
	if career.stage == Career.Stage.FINAL:
		call = "between_career_final"
	elif career.stage == Career.Stage.SEMIFINAL:
		call = "between_career_sf"
	elif career.played == 0:
		call = "between_career_open"
	elif career.played >= Career.GAMES - 2:
		call = "between_career_stretch"
	elif career.place(career.club) <= Career.PLAYOFF_SPOTS:
		call = "between_career_top"
	else:
		call = "between_career_chase"
	var color_line := _pick(["color_between_1", "color_between_2"], "color_between")
	var seq: Array[String] = [call, color_line]
	return queue_sequence(seq, 1, true)


## Dynamic post-game recap (Dave verdict + Gordy stat-reactive analysis).
func call_recap(ctx: Dictionary) -> bool:
	var home_score: int = int(ctx.get("home_score", 0))
	var away_score: int = int(ctx.get("away_score", 0))
	var ot: bool = bool(ctx.get("overtime", false))
	var cup_champ: bool = bool(ctx.get("cup_champ", false))
	var online: bool = bool(ctx.get("online", false))
	var arcade: bool = bool(ctx.get("arcade", false))
	var hits: int = int(ctx.get("hits", 0))
	var home_won := home_score >= away_score
	var win_shots: int = int(ctx.get("home_shots" if home_won else "away_shots", 0))
	var win_passes: int = int(ctx.get("home_passes" if home_won else "away_passes", 0))
	var win_completed: int = int(ctx.get("home_completed" if home_won else "away_completed", 0))
	var win_steals: int = int(ctx.get("home_steals" if home_won else "away_steals", 0))
	var loser_score := away_score if home_won else home_score
	var diff := absi(home_score - away_score)

	var lead := ""
	if cup_champ:
		lead = "recap_cup_champ"
	elif ot:
		lead = "recap_ot_win"
	elif home_score == 0 or away_score == 0:
		lead = "recap_shutout"
	elif diff == 1:
		lead = "recap_thriller"
	elif home_score + away_score >= 8:
		lead = "recap_shootout"
	elif diff >= 3:
		lead = "recap_dominant"
	else:
		lead = _pick(["recap_solid_1", "recap_solid_2"], "recap_solid")

	var color_line := "recap_color_classic"
	if online:
		color_line = "recap_color_online"
	elif arcade and hits >= 4:
		color_line = "recap_color_physical"
	elif win_passes >= 6 and float(win_completed) / float(win_passes) >= 0.65:
		color_line = "recap_color_passing"
	elif win_shots >= 12:
		color_line = "recap_color_shots"
	elif win_steals >= 5 or loser_score <= 1:
		color_line = "recap_color_defense"

	var seq: Array[String] = [lead, color_line]
	return queue_sequence(seq, 2, true)
