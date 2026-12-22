extends "res://src/dev/regression.gd"
## Dynamic two-booth Broadcast Announcer system: manifest validation, Voice bus,
## mode/stage/pond/club pregame stitching, situational mid-game calls, between-game
## bracket & career standings commentary, stat-reactive post-game recaps,
## HUD broadcast chyron, audio ducking, 0% silence, and global RNG isolation.
## godot --headless --fixed-fps 60 --path . --script src/dev/announcer_regression.gd --quit-after 6000


func frames(n: int = 3) -> void:
	for i in n:
		await process_frame


func run() -> void:
	while current_scene == null:
		await process_frame
	game = current_scene
	seed(612)
	await frames(8)

	var ann: BroadcastAnnouncer = game.announcer
	var hud: Hud = game.hud
	var sound: PondAudio = game.sound

	# ------------------------------------------- 1. Manifest & Voice bus --
	check(ann.line_count() >= 100, "manifest loads complete modular broadcast line bank (%d lines)" % ann.line_count())
	check(ann.rendered_count() == ann.line_count(),
		"all %d ElevenLabs voice clips are rendered and present (%d found)" % [ann.line_count(), ann.rendered_count()])
	var all_streams_ok := true
	for id: String in ann._lines.keys():
		var st := ann._load_stream(id)
		if st == null or st.get_length() < 0.5 or (st is AudioStreamMP3 and (st as AudioStreamMP3).loop):
			all_streams_ok = false
			break
	check(all_streams_ok, "every rendered broadcast clip imports cleanly as non-looping AudioStreamMP3 (> 0.5s)")
	var voice_bus := AudioServer.get_bus_index(BroadcastAnnouncer.VOICE_BUS)
	check(voice_bus > 0 and AudioServer.get_bus_send(voice_bus) == &"Master",
		"Voice bus routes straight to Master (bypassing Ice pause/replay filter)")

	# ------------------------------------------- 2. Global RNG isolation --
	seed(424242)
	var expected_r := randi()
	seed(424242)
	ann.call_pregame({"pond_id": Pond.Id.NOKOMIS, "home_club": 0})
	ann.call_goal({"one_timer": true, "home_score": 1, "away_score": 0, "points": 1, "scorer_home": true})
	ann.call_midgame(2, 2)
	ann.call_recap({"home_score": 4, "away_score": 2, "home_shots": 14})
	check(randi() == expected_r, "announcer uses private RNG and never perturbs global randi()")

	# ------------------------------------- 3. Dynamic pregame stitchers --
	ann.call_pregame({"pond_id": Pond.Id.BEMIDJI, "home_club": 0})
	var seq := ann.last_sequence()
	check(seq.size() == 3 and seq[0].begins_with("intro_solo_pond") and seq[2] == "color_intro_snow",
		"solo pond game on Lake Bemidji stitches pond opener + snow color line")

	ann.call_pregame({"arcade": true, "pond_id": Pond.Id.GULL, "home_club": 1})
	seq = ann.last_sequence()
	check(seq[0].begins_with("intro_solo_arcade") and seq[2] == "color_intro_arcade",
		"solo arcade game stitches arcade opener + arcade color line")

	ann.call_pregame({"local_coop": true, "pond_id": Pond.Id.NOKOMIS, "home_club": 0})
	seq = ann.last_sequence()
	check(seq[0].begins_with("intro_coop_same") and seq[2] == "color_intro_coop",
		"local co-op same-side stitches co-op opener + co-op color line")

	ann.call_pregame({"local_vs": true, "pond_id": Pond.Id.NOKOMIS, "home_club": 0})
	seq = ann.last_sequence()
	check(seq[0].begins_with("intro_coop_vs") and seq[2] == "color_intro_vs",
		"local head-to-head stitches rivalry opener + couch vs color line")

	ann.call_pregame({"online": true, "online_players": 4, "pond_id": Pond.Id.ISLES, "home_club": 2})
	seq = ann.last_sequence()
	check(seq[0] == "intro_online_full" and seq[2] == "color_intro_online",
		"4-player online lobby stitches packed online intro + online color line")

	ann.call_pregame({"cup_stage": 0, "pond_id": Pond.Id.DULUTH, "home_club": 0})
	seq = ann.last_sequence()
	check(seq[0].begins_with("intro_cup_qf") and seq[2] == "color_intro_cup",
		"Warming House Cup Quarterfinal stitches QF opener + tournament color")

	ann.call_pregame({"cup_stage": 1, "pond_id": Pond.Id.GULL, "home_club": 0})
	seq = ann.last_sequence()
	check(seq[0].begins_with("intro_cup_sf") and seq[2] == "color_intro_cup",
		"Warming House Cup Semifinal stitches SF opener + tournament color")

	ann.call_pregame({"cup_stage": 2, "pond_id": Pond.Id.NOKOMIS, "home_club": 0})
	seq = ann.last_sequence()
	check(seq[0].begins_with("intro_cup_final") and seq[2] == "color_intro_final",
		"Warming House Cup Final stitches Cup Final opener + high-stakes color")

	ann.call_pregame({"career_league": 2, "career_stage": Career.Stage.SEASON, "pond_id": Pond.Id.GUNFLINT, "home_club": 8})
	seq = ann.last_sequence()
	check(seq[0] == "intro_career_state" and seq[1] == "club_custom" and seq[2] == "color_intro_career",
		"Career State League with custom club spotlights custom club + league stakes")

	ann.call_pregame({"career_league": 1, "career_stage": Career.Stage.FINAL, "pond_id": Pond.Id.NOKOMIS, "home_club": 0})
	seq = ann.last_sequence()
	check(seq[0] == "intro_career_final" and seq[2] == "color_intro_final",
		"Career League Final stitches championship opener + final color")

	# --------------------------------------- 4. Goal & midgame stitchers --
	ann._last_cat_ms.clear()
	ann.call_goal({"long_double": true, "home_score": 2, "away_score": 0, "points": 2, "scorer_home": true})
	check(ann.last_sequence()[0] == "goal_long_double", "long-shot double calls goal_long_double")

	# Cooldown blocks immediate goal spam.
	check(not ann.call_goal({"cannon": true, "home_score": 3, "away_score": 0, "points": 1, "scorer_home": true}),
		"goal cooldown prevents back-to-back voice spam")

	ann._last_cat_ms.clear()
	ann.call_goal({"cannon": true, "home_score": 3, "away_score": 0, "points": 1, "scorer_home": true})
	check(ann.last_sequence()[0] == "goal_cannon", "cannon shot calls goal_cannon")

	ann._last_cat_ms.clear()
	ann.call_goal({"home_score": 2, "away_score": 2, "points": 1, "scorer_home": false})
	check(ann.last_sequence()[0] == "goal_tie", "equalizing goal calls goal_tie")

	ann.stop()
	ann.call_midgame(2, 2)
	check(ann.last_sequence().size() == 2 and ann.last_sequence()[0] == "mid_tied",
		"halfway check-in calls tied match state + Gordy color")

	ann.stop()
	ann.call_final_minute(3, 2)
	check(ann.last_sequence()[0] == "clock_one_min_close", "one-goal final minute calls nail-biter warning")

	ann.call_overtime()
	check(ann.last_sequence() == ["ot_start", "color_ot"], "overtime stitches Dave + Gordy sudden-death call")

	# ------------------------------------- 5. Between-game & recap calls --
	var cup := Cup.new(0)
	ann.call_between_cup(cup)
	check(ann.last_sequence()[0] == "between_cup_qf", "Cup QF bracket triggers between_cup_qf")
	cup.stage = 2
	ann.call_between_cup(cup)
	check(ann.last_sequence()[0] == "between_cup_final", "Cup Final bracket triggers between_cup_final")
	cup.champion = 0
	cup.eliminated = false
	ann.call_between_cup(cup)
	check(ann.last_sequence() == ["between_cup_champ"], "Winning the Warming House Cup triggers champion celebration")

	var career := Career.begin(0, 0)
	ann.call_between_career(career)
	check(ann.last_sequence()[0] == "between_career_open", "Fresh career standings triggers season opener line")
	career.stage = Career.Stage.SEMIFINAL
	ann.call_between_career(career)
	check(ann.last_sequence()[0] == "between_career_sf", "Career playoff semifinal triggers SF bracket call")

	ann.call_recap({"home_score": 3, "away_score": 0, "home_passes": 10, "home_completed": 8})
	check(ann.last_sequence() == ["recap_shutout", "recap_color_passing"],
		"shutout with high pass accuracy stitches shutout + tape-to-tape color recap")

	ann.call_recap({"home_score": 5, "away_score": 4, "overtime": true, "online": true})
	check(ann.last_sequence() == ["recap_ot_win", "recap_color_online"],
		"online OT thriller stitches OT recap + online rematch sign-off")

	ann.call_recap({"home_score": 6, "away_score": 2, "arcade": true, "hits": 5})
	check(ann.last_sequence() == ["recap_shootout", "recap_color_physical"],
		"high-scoring physical Arcade match stitches barnburner + physical sign-off")

	# -------------------------- 6. Live match, chyron, ducking & 0% mute --
	ann.stop()
	ann._last_cat_ms.clear()
	game._start(game.Mode.GAME)
	await frames(8)
	check(ann.is_speaking() and hud.chyron_visible() and hud.chyron_text() != "",
		"starting a live match triggers pregame broadcast and displays HUD chyron")
	check(sound.voice_ducking, "active announcer engages PondAudio voice ducking")

	# Halfway & final-minute triggers inside _game_tick.
	game._drop_puck()
	ann.stop()
	game.clock = 89.5
	await frames(4)
	check(game._called_halfway and ann.last_sequence()[0].begins_with("mid_"),
		"crossing halfway mark in regulation triggers halfway check-in")

	ann.stop()
	game.clock = 59.5
	await frames(4)
	check(game._called_one_min and ann.last_sequence()[0].begins_with("clock_one_min"),
		"crossing 60 seconds left triggers final-minute commentary")

	# Post-game finish triggers dynamic recap on Results screen.
	game.home.score = 4
	game.away.score = 1
	game.home.shots = 15
	game._finish()
	await frames(4)
	check(game.menu.page == Clubhouse.Page.RESULTS and ann.is_speaking()
		and ann.last_sequence()[0] == "recap_dominant" and hud.chyron_visible(),
		"finishing a match triggers dynamic post-game recap with visible chyron on Results")

	# Turning announcers to 0% silences booth, hides chyron, and suppresses future calls.
	ann.apply_volume(0.0)
	await frames(4)
	check(not ann.is_speaking() and not hud.chyron_visible() and not sound.voice_ducking,
		"setting announcers to 0% stops speech, hides chyron, and releases audio ducking")
	check(not ann.call_overtime() and not hud.chyron_visible(),
		"announcer volume at 0% suppresses new calls and captions")
	ann.apply_volume(1.0)

	print("ANNOUNCER REGRESSION failures=", failed)
	quit(1 if failed else 0)
