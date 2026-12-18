extends "res://src/dev/local_regression.gd"
## The career, the Team Builder and the trophies: seasons and standings,
## playoffs, going up and down, clubs of the player's own in every team list,
## gear that has to be won, and that all of it saves and loads.
## godot --headless --fixed-fps 60 --path . --script src/dev/career_regression.gd --quit-after 9000

const SAVE := "user://career_test.cfg"

var locker: Locker


func page() -> Clubhouse.Page:
	return game.menu.page


func row() -> String:
	return str(game.menu.rows[game.menu.index])


## Press the keys that spell some text, the way a keyboard sends them.
func type(text: String) -> void:
	for letter in text:
		for pressed in [true, false]:
			var event := InputEventKey.new()
			event.keycode = KEY_BACKSPACE if letter == "\b" else (letter.to_upper().unicode_at(0) as Key)
			event.physical_keycode = event.keycode
			event.unicode = 0 if letter == "\b" else letter.unicode_at(0)
			event.pressed = pressed
			Input.parse_input_event(event)
			await frames(2)


## End the game on the ice with this score.
func finish(us: int, them: int) -> void:
	while game.phase != game.Phase.PLAY:
		await process_frame
	game.home.score = us
	game.away.score = them
	game.clock = 0.001
	await frames(8)


## Give the career's next game a result without playing it.
func quick(career: Career, us: int, them: int, ot := false) -> void:
	var home := Team.club(career.club)
	var away := Team.club(career.opponent())
	home.score = us
	away.score = them
	career.record(home, away, ot)


func paint(skater: Skater, material: String) -> Color:
	return (skater.get_node("Visual") as SkaterVisual).paint_colour(material)


func run() -> void:
	while current_scene == null:
		await process_frame
	game = current_scene
	seed(11)
	await frames(15)
	locker = game.locker
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))

	# ------------------------------------------------------------ the clubs --
	check(Team.total() == 8 and Team.customs.is_empty() and locker.clubs.is_empty() and locker.career == null
		and locker.records.is_empty(), "tests start with the stock eight, no career and nothing won")
	check(Team.title(3) == "PINES" and Team.town(3) == "Bemidji" and Team.shade(3) == Color("11704b")
		and Team.kit_of(3) == Team.CLUB_KITS[3] and Team.custom(3) == null and Team.custom(8) == null, "stock clubs answer by number")
	check(CustomClub.clean("  ice  dogs!? ") == "ICE DOGS " and CustomClub.clean("abcdefghijklmnop") == "ABCDEFGHIJ"
		and CustomClub.clean("o'brien & co") == "O'BRIEN & ", "a typed name is tidied to fit the scoreboard")
	var made := CustomClub.new()
	made.name = "ICE DOGS"
	made.town = 3
	made.sweater = 9
	made.stripe = 3
	made.kit = 2
	made.style = 2
	made.roles = [R.GRINDER, R.GRINDER, R.DANGLER, R.SNIPER]
	var copy := CustomClub.from_dict(made.to_dict())
	check(copy.to_dict() == made.to_dict(), "a club survives the trip to a save and back")
	var bad := CustomClub.from_dict({"name": "", "town": 99, "sweater": 4, "stripe": 4, "kit": -1, "style": "x", "roles": [1, 2]})
	check(bad.name == "OTTERS" and bad.town == 0 and bad.sweater == 4 and bad.stripe == 5 and bad.kit == 0
		and bad.roles.size() == 4, "a bad saved club falls back to something playable")
	locker.clubs.append(made)
	var side := Team.club(8)
	var style := TeamStyle.for_club(8)
	check(Team.total() == 9 and side.name == "ICE DOGS" and side.jersey == Color("2140a5") and side.trim == Color("f4b822")
		and side.kit == 2 and side.club_index == 8 and Team.town(8) == "Mankato", "a made club is club nine")
	check(style.name == "THE RUSH" and style.roles == made.roles and side.style.roles == made.roles
		and TeamStyle.for_club(2).roles != made.roles, "it borrows a style and brings its own lineup")
	var cup := Championship.new(8)
	var drawn := {}
	for tie: Dictionary in cup.rounds[0]:
		drawn[tie.home] = true
		drawn[tie.away] = true
	check(cup.rounds[0].size() == 4 and drawn.size() == 8 and cup.rounds[0][0].home == 8, "a made club takes a place in the cup draw")

	# ----------------------------------------------------------- a season --
	var career := Career.begin(0, 0)
	var meetings := {}
	var fair := career.rounds.size() == 7
	for games: Array in career.rounds:
		var busy := {}
		for tie: Dictionary in games:
			busy[tie.home] = true
			busy[tie.away] = true
			if tie.home == 0:
				meetings[tie.away] = int(meetings.get(tie.away, 0)) + 1
		fair = fair and games.size() == 4 and busy.size() == 8 and games[0].home == 0
	check(fair and meetings.size() == 7 and meetings.values().max() == 1, "seven weeks, everybody plays every week, each club met once")
	var stops := {}
	for week in 7:
		stops[career.pond()] = true
		check_quiet(career.stage_title() == "GAME %d OF 7" % (week + 1))
		quick(career, 3, 1)
	check(stops.size() == Pond.COUNT, "the season tours all six ponds")
	var order := career.table()
	var points := 0
	var everyone := true
	for line: Dictionary in order:
		points += line.pts
		everyone = everyone and line.gp == 7 and line.w + line.l + line.otl == 7
	check(order[0].club == 0 and order[0].pts == 14 and order[0].gf == 21 and order[0].ga == 7 and everyone
		and points >= 56 and career.place(0) == 1, "the table adds up and seven wins tops it")
	check(career.stage == Career.Stage.SEMIFINAL and career.seeds[0] == 0 and career.semis[0].home == 0
		and career.semis[0].away == career.seeds[3] and career.semis[1].home == career.seeds[1]
		and career.opponent() == career.seeds[3], "top four play off, first against fourth")
	quick(career, 2, 1, true)
	check(career.stage == Career.Stage.FINAL and career.semis[1].a >= 0 and career.final.home == 0
		and career.final.away == Career.winner(career.semis[1]) and career.pond() == Pond.Id.NOKOMIS and not career.promoted(),
		"winning the semifinal makes the final on lake nokomis")
	var runner_up := Career.from_dict(career.to_dict())
	quick(runner_up, 1, 4)
	check(runner_up.stage == Career.Stage.DONE and runner_up.promoted() and runner_up.champion() != 0 and runner_up.titles == 0
		and runner_up.verdict().begins_with("RUNNERS-UP|Promoted to the City League"), "reaching the final is enough to go up")
	quick(career, 5, 0)
	check(career.stage == Career.Stage.DONE and career.champion() == 0 and career.titles == 1 and career.promoted()
		and career.verdict() == "PARK LEAGUE CHAMPIONS|Promoted to the City League" and career.next_game().is_empty(),
		"winning it makes them champions")
	career.next_season()
	check(career.league == 1 and career.season == 2 and career.played == 0 and career.stage == Career.Stage.SEASON
		and career.table()[0].gp == 0 and career.clubs[0] == 0 and career.semis.is_empty(), "next season starts clean, a league up")
	for week in 7:
		quick(career, 0, 2)
	check(career.stage == Career.Stage.DONE and career.place(0) == 8 and career.relegated() and not career.promoted()
		and career.final.a >= 0 and career.verdict() == "RELEGATED|Down to the Park League", "bottom two go down, and the playoffs go on without them")
	career.next_season()
	check(career.league == 0 and career.season == 3, "relegation drops a league")
	for week in 7:
		quick(career, 0, 2)
	check(career.stage == Career.Stage.DONE and not career.relegated() and career.verdict().begins_with("MISSED THE PLAYOFFS|"),
		"nobody goes down from the park league")
	var lost_semi := Career.begin(0, 1)
	for week in 7:
		quick(lost_semi, 4, 1)
	quick(lost_semi, 1, 2)
	check(lost_semi.stage == Career.Stage.DONE and not lost_semi.promoted() and lost_semi.final.a >= 0
		and 0 not in [lost_semi.final.home, lost_semi.final.away] and lost_semi.verdict().begins_with("OUT IN THE SEMIFINAL|"),
		"losing the semifinal ends the season where it started")
	var overtime := Career.begin(0, 0)
	quick(overtime, 2, 3, true)
	check(overtime.table().filter(func(line: Dictionary) -> bool: return line.club == 0)[0].pts == 1, "an overtime loss is worth a point")
	var mine := Career.begin(8, 1)
	check(mine.clubs.size() == 8 and mine.clubs[0] == 8 and mine.clubs.slice(1).max() < 8 and mine.rules == 1,
		"a made club takes a place in the league")
	var halfway := Career.begin(8, 1)
	for week in 3:
		quick(halfway, 3, 2)
	var again := Career.from_dict(halfway.to_dict())
	check(again != null and again.to_dict() == halfway.to_dict() and again.opponent() == halfway.opponent()
		and again.table()[0].pts == halfway.table()[0].pts, "a season survives the trip to a save and back")
	var broken := halfway.to_dict()
	broken.clubs = [8, 1, 1, 2, 3, 4, 5, 6]
	var short := halfway.to_dict()
	short.scores = [1, 2, 0]
	var gone := halfway.to_dict()
	locker.clubs.clear()
	check(Career.from_dict(broken) == null and Career.from_dict(short) == null and Career.from_dict(gone) == null
		and Career.from_dict({}) == null, "a save that makes no sense, or names a club that is gone, starts no career")

	# -------------------------------------------------------- the trophies --
	var rewards := {}
	var sound_list := true
	for entry: Dictionary in Trophies.LIST:
		var size: int = Team.KITS.size() if entry.field == "kit" else SkaterLook.count(entry.field)
		var stock: int = Team.STOCK_KITS if entry.field == "kit" else SkaterLook.STOCK[entry.field]
		sound_list = sound_list and entry.item >= stock and entry.item < size and not rewards.has([entry.field, entry.item])
		rewards[[entry.field, entry.item]] = true
	var all_won := true
	for field: String in SkaterLook.STOCK:
		for item in range(SkaterLook.STOCK[field], SkaterLook.count(field)):
			all_won = all_won and rewards.has([field, item])
	check(sound_list and all_won and Trophies.LIST.size() == 14 and rewards.has(["kit", 4]) and rewards.has(["kit", 5]),
		"fourteen trophies, each with a prize of its own, and every extra is one of them")
	check(Trophies.won({}).is_empty() and Trophies.shut({}).stick == [6, 7, 8] and Trophies.shut({}).kit == [4, 5]
		and SkaterLook.shut == Trophies.shut({}), "nothing is won to start with")
	check(Trophies.progress(1, {"wins": 4}) == 4 and Trophies.won({"wins": 4}) == [0] and Trophies.won({"wins": 12}) == [0, 1]
		and Trophies.progress(5, {"ponds": 0b101101}) == 4 and not Trophies.earned(5, {"ponds": 0b101101})
		and Trophies.earned(5, {"ponds": 0b111111}), "trophies count up to what they need")
	var look := SkaterLook.new()
	look.stick = 5
	look.step("stick", 1)
	var wrapped := look.stick
	look.step("stick", -1)
	check(wrapped == 0 and look.stick == 5, "the locker room steps past gear that is not won")
	SkaterLook.shut = Trophies.shut({"wins": 1})
	look.step("stick", 1)
	var candy := look.stick
	look.step("stick", 1)
	check(candy == 6 and look.stick == 0 and look.label("stick") == "WOOD", "and stops on it once it is")
	look.stick = 8
	SkaterLook.shut = Trophies.shut({})
	look.settle()
	check(look.stick == 0, "gear a save should not have goes back in the bag")
	var plain := true
	for i in 400:
		var dealt := SkaterLook.random(i)
		for field: String in SkaterLook.STOCK:
			plain = plain and int(dealt.get(field)) < SkaterLook.STOCK[field]
	check(plain, "the computer's skaters never wear the prizes")

	# --------------------------------------------------------- the save file --
	var keeper := Locker.new()
	keeper.path = SAVE
	keeper.clubs.append(made)
	keeper.records = {"wins": 3, "ponds": 5}
	Team.customs = keeper.clubs
	keeper.career = Career.begin(8, 1)
	quick(keeper.career, 2, 1)
	check(keeper.save(), "the locker saves")
	Team.customs = locker.clubs
	var loaded := Locker.new()
	loaded.path = SAVE
	check(loaded.load_file() and loaded.clubs.size() == 1 and loaded.clubs[0].to_dict() == made.to_dict()
		and loaded.records == {"wins": 3, "ponds": 5} and loaded.career != null and loaded.career.to_dict() == keeper.career.to_dict()
		and Team.customs == locker.clubs, "clubs, records and the career all come back")
	check(not loaded.remove_club(0) and loaded.clubs.size() == 1, "a club with a career cannot be deleted")
	loaded.clubs.append(CustomClub.new())
	loaded.career.club = 9
	loaded.career.clubs[0] = 9
	check(loaded.remove_club(0) and loaded.clubs.size() == 1 and loaded.career.club == 8 and loaded.career.clubs[0] == 8,
		"deleting another club keeps the career with its own")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))

	# ---------------------------------------------------- the career menu --
	check(page() == Clubhouse.Page.TITLE and game.menu.rows.size() == 5 and game.menu.rows[0] == "PLAY", "title menu has five grouped entries")
	await tap(KEY_ENTER)
	check(page() == Clubhouse.Page.PLAY and game.menu.rows[2] == "CAREER", "career is inside the play hub")
	await tap(KEY_DOWN)
	await tap(KEY_DOWN)
	check(row() == "CAREER" and "leagues" in game.menu.scout, "its row says what is inside")
	await snap("career_title")
	await tap(KEY_ENTER)
	check(page() == Clubhouse.Page.CAREER and game.menu.rows == ["YOUR TEAM|LOONS", "RULES|POND RULES", "START CAREER", "BACK"]
		and game.menu.scout.begins_with("LOONS  •  ALL-ROUND|"), "with no career it offers to start one")
	await tap(KEY_RIGHT)
	check(game._club == 1 and row() == "YOUR TEAM|WALLEYES" and game.menu.scout.begins_with("WALLEYES  •  THE CYCLE|"), "right picks the club")
	await tap(KEY_DOWN)
	check(game.menu.scout.begins_with("POND RULES|"), "each row explains itself")
	await tap(KEY_DOWN)
	await snap("career_new")
	locker.path = SAVE
	await tap(KEY_ENTER)
	career = locker.career
	check(page() == Clubhouse.Page.TABLE and career != null and career.club == 1 and career.league == 0 and game.menu.career == career
		and game.menu.heading == "PARK LEAGUE" and game.menu.subtitle == "GAME 1 OF 7" and row() == "PLAY GAME 1 OF 7"
		and game.menu.scout.begins_with("NEXT  •  " + Team.title(career.opponent())), "starting one shows the standings")
	await snap("career_table_new")
	var first_pond := career.pond()
	var first_foe := career.opponent()
	await tap(KEY_ENTER)
	check(game.mode == game.Mode.GAME and game._career == career and game.home.name == "WALLEYES" and game.away.club_index == first_foe
		and game.scenery.pond.id == first_pond and is_equal_approx(game.ai_skill, 0.18) and game.human != null and game.arcade == null,
		"the first game is against rookies, where the schedule says")
	await finish(3, 1)
	check(page() == Clubhouse.Page.RESULTS and game.menu.rows == ["STANDINGS"] and "PARK LEAGUE    /    GAME 1 OF 7" in game.menu.subtitle
		and game.menu.scout == "UNLOCKED    •    CANDY CANE STICK", "the result goes to the standings and says what it unlocked")
	await snap("career_result")
	check(locker.records.games == 1 and locker.records.wins == 1 and locker.records.goals == 3 and locker.records.ponds == 1 << first_pond
		and SkaterLook.shut.stick == [7, 8], "the win is on the record and the prize is in the locker room")
	await tap(KEY_ENTER)
	check(page() == Clubhouse.Page.TABLE and career.played == 1 and career.table()[0].pts == 2 and career.place(1) <= 4
		and game.menu.subtitle == "GAME 2 OF 7", "the table has the result and the other three games")
	await snap("career_table_week1")
	loaded = Locker.new()
	loaded.path = SAVE
	check(loaded.load_file() and loaded.career != null and loaded.career.played == 1 and loaded.career.to_dict() == career.to_dict()
		and loaded.records.wins == 1, "the career is saved after every game")
	await tap(KEY_ESCAPE)
	await frames(6)
	check(page() == Clubhouse.Page.CAREER and game.mode == game.Mode.ATTRACT and game._career == null
		and game.menu.rows == ["CONTINUE|GAME 2 OF 7", "NEW CAREER", "BACK"] and row().begins_with("CONTINUE")
		and "WALLEYES    /    PARK LEAGUE" in game.menu.subtitle, "back from the standings is the career menu, ready to carry on")
	await snap("career_menu")
	for week in 6:
		quick(career, 4, 2)
	await tap(KEY_ENTER)
	check(page() == Clubhouse.Page.TABLE and career.stage == Career.Stage.SEMIFINAL and row() == "PLAY SEMIFINAL", "seven wins make the playoffs")
	await snap("career_table_playoffs")
	await tap(KEY_ENTER)
	check(game.mode == game.Mode.GAME and game.away.club_index == career.seeds[3], "the semifinal is against the fourth seed")
	await finish(2, 1)
	await tap(KEY_ENTER)
	check(page() == Clubhouse.Page.TABLE and career.stage == Career.Stage.FINAL and row() == "PLAY FINAL", "then the final")
	await tap(KEY_ENTER)
	check(game.mode == game.Mode.GAME and game.scenery.pond.id == Pond.Id.NOKOMIS and game.away.club_index == career.final.away, "on lake nokomis")
	await tap(KEY_ESCAPE)
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	check(game.mode == game.Mode.GAME and game._career == career and career.stage == Career.Stage.FINAL, "a restart replays the same game")
	await finish(4, 0)
	check(page() == Clubhouse.Page.RESULTS and "PARK LEAGUE    /    FINAL" in game.menu.subtitle and locker.records.league0 == 1
		and locker.records.shutouts == 1 and "FOREST HOODIE" in game.menu.scout and "ICE BLUE SKATES" in game.menu.scout,
		"winning the final is a trophy")
	await tap(KEY_ENTER)
	check(page() == Clubhouse.Page.TABLE and career.stage == Career.Stage.DONE and row() == "NEXT SEASON"
		and game.menu.subtitle == "PARK LEAGUE CHAMPIONS" and "Promoted to the City League" in game.menu.scout, "the standings say how the season went")
	await snap("career_table_champions")
	await tap(KEY_ENTER)
	check(page() == Clubhouse.Page.TABLE and career.league == 1 and career.season == 2 and game.menu.heading == "CITY LEAGUE"
		and row() == "PLAY GAME 1 OF 7", "next season is in the city league")
	await snap("career_table_city")
	await tap(KEY_ENTER)
	check(game.mode == game.Mode.GAME and is_equal_approx(game.ai_skill, game._default_skill), "against pros")
	await tap(KEY_ESCAPE)
	for i in 4:
		await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	await frames(6)
	check(page() == Clubhouse.Page.TITLE and game._career == null and locker.career == career and career.played == 0,
		"walking out of a game keeps the career where it was")

	# A career by arcade rules plays arcade whatever the setup page says.
	career.rules = 1
	game._rules = 0
	game._career_menu()
	await tap(KEY_ENTER)
	await tap(KEY_ENTER)
	check(game.mode == game.Mode.GAME and game.arcade != null, "an arcade career plays arcade")
	while game.phase != game.Phase.PLAY:
		await process_frame
	for i in 3:
		game.arcade.big_hit.emit(game.away.skaters[0], game.home.skaters[1])
	game.arcade.big_hit.emit(game.home.skaters[0], game.away.skaters[1])
	game.arcade.special_used.emit(game.home.skaters[0], "CANNON")
	game.home.count("doubles")
	await finish(1, 3)
	check(locker.records.hits == 3 and locker.records.specials == 1 and locker.records.doubles == 1 and locker.records.wins == 3
		and locker.records.games == 4, "arcade hits, specials and doubles go on the record, win or lose")
	await tap(KEY_ENTER)
	await tap(KEY_ESCAPE)
	await frames(6)

	# Starting over asks twice.
	await tap(KEY_DOWN)
	check(row() == "NEW CAREER" and game.menu.scout.begins_with("START OVER|"), "new career is on the menu")
	await tap(KEY_ENTER)
	check(row() == "NEW CAREER|AGAIN TO ERASE" and locker.career != null, "it asks first")
	await tap(KEY_UP)
	await tap(KEY_DOWN)
	check(row() == "NEW CAREER", "moving away calls it off")
	await tap(KEY_ENTER)
	await tap(KEY_ENTER)
	check(locker.career == null and game.menu.rows.size() == 4 and row() == "YOUR TEAM|WALLEYES" and locker.records.wins == 3,
		"the second press erases the career and keeps the trophies")

	# -------------------------------------------------------- the trophy case --
	await tap(KEY_ESCAPE)
	await tap(KEY_ESCAPE)
	await tap(KEY_DOWN)
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	await tap(KEY_DOWN)
	await tap(KEY_DOWN)
	check(row().begins_with("TROPHY CASE") and game.menu.scout.begins_with("%d OF 14 WON|" % Trophies.won(locker.records).size()), "the trophy case is on the clubhouse menu")
	await tap(KEY_ENTER)
	check(page() == Clubhouse.Page.TROPHIES and game.menu.rows.size() == 7 and game.menu.rows[0] == "1|FIRST WIN|Win a game|CANDY CANE STICK|1 / 1"
		and game.menu.rows[1] == "0|REGULAR|Win 10 games|GOLD GLOVES|3 / 10" and "1 OF 2" in game.menu.subtitle, "it lists what is won and how far along the rest are")
	await snap("trophies_1")
	await tap(KEY_RIGHT)
	check(game.menu.rows.size() == 7 and game.menu.rows[4].begins_with("1|PARK CHAMPS|") and game.menu.rows[6].begins_with("0|STATE CHAMPS|")
		and "2 OF 2" in game.menu.subtitle, "the second page has the rest")
	await snap("trophies_2")
	await tap(KEY_ENTER)
	check("1 OF 2" in game.menu.subtitle, "enter turns the page too")
	await tap(KEY_ESCAPE)
	check(page() == Clubhouse.Page.CLUBHOUSE and row().begins_with("TROPHY CASE"), "back to the clubhouse menu")

	# ------------------------------------------------------- the team builder --
	await tap(KEY_UP)
	check(row().begins_with("TEAM BUILDER") and game.menu.scout.begins_with("0 OF 4 CLUBS MADE|"), "the team builder is on the clubhouse menu")
	await tap(KEY_ENTER)
	await frames(6)
	var doll: Skater = game._model
	var idea: CustomClub = game._draft
	check(game.mode == game.Mode.LOCKER and page() == Clubhouse.Page.BUILDER and doll != null and game.camera.showcase == doll
		and game.menu.rows == ["TEAM|NEW    •    1 OF 1", "KEEP THIS TEAM", "ANOTHER IDEA", "DONE"] and idea != null
		and doll.jersey_color == idea.colour(idea.sweater) and paint(doll, "jersey") == idea.colour(idea.sweater),
		"the builder opens on a new club, with a skater wearing it")
	await snap("builder_new")
	await tap(KEY_DOWN)
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	check(game._draft != idea and game._draft != null and doll.jersey_color == game._draft.colour(game._draft.sweater), "another idea deals a different club")
	idea = game._draft
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	var club: CustomClub = locker.clubs[0] if locker.clubs.size() == 1 else null
	check(club == idea and Team.total() == 9 and game.menu.tabs == ["CLUB", "LINEUP"] and game.menu.rows.size() == 8 and row() == "NAME|" + club.name and game.menu.naming()
		and game.menu.rows[0] == "TEAM|1 OF 2", "keeping it makes it a club and goes to its name")
	await type("\b\b\b\b\b\b\b\b\b\b\b\b")
	check(club.name == "" and row() == "NAME|", "backspace rubs the name out")
	await type("ice dogs")
	check(club.name == "ICE DOGS" and row() == "NAME|ICE DOGS" and page() == Clubhouse.Page.BUILDER and not game.sound.muted,
		"typing spells a name, and the keys do nothing else")
	await type("zzzzzz")
	check(club.name == "ICE DOGSZZ", "ten letters is the limit")
	await type("\b\b ")
	await tap(KEY_DOWN)
	check(club.name == "ICE DOGS" and row().begins_with("TOWN|") and game.menu.rows[1] == "NAME|ICE DOGS", "leaving the row tidies the name")
	await tap(KEY_UP)
	await type("\b\b\b\b\b\b\b\bsled team ")
	await tap(KEY_ENTER)
	check(club.name == "SLED TEAM" and row().begins_with("TOWN|"), "enter finishes a name and moves on")
	await tap(KEY_UP)
	await type("\b\b\b\b\b\b\b\b\bice dogs")
	await type("\b\b\b\b\b\b\b\bloons")
	await tap(KEY_DOWN)
	check(club.name != "LOONS" and club.name in CustomClub.NAMES and "already a club called LOONS" in game.menu.subtitle,
		"two clubs cannot share a name")
	await tap(KEY_UP)
	check("already" not in game.menu.subtitle, "the reminder goes once the cursor moves")
	var before_name := club.name
	await tap(KEY_RIGHT)
	check(club.name != before_name and club.name in CustomClub.NAMES, "left and right offer ideas for a name")
	await type("\b\b\b\b\b\b\b\b\b\b\b\bice dogs")
	await tap(KEY_DOWN)
	await tap(KEY_RIGHT)
	if club.town_name() == "Mankato":
		await tap(KEY_RIGHT)
	check(row() == "TOWN|" + club.town_name(), "the town changes")
	club.sweater = 0
	club.stripe = 1
	await tap(KEY_DOWN)
	await tap(KEY_RIGHT)
	check(club.sweater == 2 and row() == "SWEATER|ORANGE|f66120" and doll.jersey_color == Color("f66120")
		and paint(doll, "jersey") == Color("f66120") and doll.team.name == "ICE DOGS", "the sweater skips the stripe's colour and the skater changes")
	await tap(KEY_DOWN)
	await tap(KEY_RIGHT)
	check(club.stripe == 3 and doll.trim_color == Color("f4b822") and paint(doll, "hem") in [Color("f66120"), Color("f4b822")],
		"the stripe skips the sweater's colour")
	club.kit = 3
	await tap(KEY_DOWN)
	check("designs" in game.menu.subtitle, "the design row says there are more to win")
	await tap(KEY_RIGHT)
	check(club.kit == 0 and row() == "DESIGN|CLASSIC", "designs that are not won are passed over")
	locker.records["cups"] = 1
	game._refresh_unlocks()
	await tap(KEY_LEFT)
	check(club.kit == 4 and row() == "DESIGN|THROWBACK" and doll.kit == 4 and paint(doll, "yoke") == Color("f4b822")
		and paint(doll, "hem") == Color("f66120"), "a design that is won can be worn")
	await snap("builder_edit")
	await tap(KEY_E)
	check(game.menu.tab_index == 1 and row().begins_with("STYLE|"), "E switches to the Lineup tab")
	club.style = 0
	await tap(KEY_RIGHT)
	check(club.style == 1 and row() == "STYLE|THE CYCLE" and "Patient" in game.menu.subtitle, "the style says how they play")
	club.roles = [R.TWO_WAY, R.SNIPER, R.PLAYMAKER, R.GRINDER]
	await tap(KEY_DOWN)
	await tap(KEY_DOWN)
	await tap(KEY_LEFT)
	check(club.roles == [R.TWO_WAY, R.TWO_WAY, R.PLAYMAKER, R.GRINDER] and row() == "SKATER 2|TWO-WAY", "each skater in the lineup has a role")
	for i in 3:
		await tap(KEY_DOWN)
	var was := club.to_dict()
	await tap(KEY_ENTER)
	check(row() == "SURPRISE ME" and club.name == "ICE DOGS" and club.town == was.town and club.to_dict() != was
		and doll.jersey_color == club.colour(club.sweater), "surprise me redresses the club and keeps its name")
	loaded = Locker.new()
	loaded.path = SAVE
	check(loaded.load_file() and loaded.clubs.size() == 1 and loaded.clubs[0].to_dict() == club.to_dict(), "every change is saved")
	club.sweater = 2
	club.stripe = 3
	club.kit = 4
	club.style = 1
	club.roles = [R.TWO_WAY, R.GRINDER, R.DANGLER, R.SNIPER]
	await tap(KEY_Q)
	check(row() == "TEAM|1 OF 2", "Q returns to the Club tab with team at the top")
	await tap(KEY_RIGHT)
	await frames(6)
	check(game.menu.rows[0] == "TEAM|NEW    •    2 OF 2" and game.menu.rows.size() == 4 and game._model != doll, "right goes on to the next new club")
	await tap(KEY_LEFT)
	await frames(6)
	doll = game._model
	check(game.menu.rows[0] == "TEAM|1 OF 2" and doll.jersey_color == Color("f66120") and doll.kit == 4, "and left comes back")
	await tap(KEY_ESCAPE)
	await frames(6)
	check(page() == Clubhouse.Page.CLUBHOUSE and row().begins_with("TEAM BUILDER") and game.mode == game.Mode.ATTRACT and game._model == null
		and game.menu.scout.begins_with("1 OF 4 CLUBS MADE|"), "back to the clubhouse menu")

	# The club is in every team list.
	await tap(KEY_ESCAPE)
	await tap(KEY_UP)
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	await tap(KEY_ENTER)
	await tap(KEY_LEFT)
	await tap(KEY_LEFT)
	check(row() == "YOUR TEAM|ICE DOGS" and game._club == 8 and game.menu.scout.begins_with("ICE DOGS  •  THE CYCLE|"), "the club can start a career")
	await tap(KEY_ESCAPE)
	game._menu_index = 0
	game._play_index = 0
	game._rival = 0
	locker.records["wins"] = 9
	game._title()
	await tap(KEY_ENTER)
	await tap(KEY_ENTER)
	check(page() == Clubhouse.Page.SETUP and row() == "YOUR TEAM|ICE DOGS" and "Mankato" not in game.menu.subtitle
		and club.town_name() in game.menu.subtitle, "and is on the game setup page")
	await tap(KEY_DOWN)
	await tap(KEY_LEFT)
	check(game._rival == 7 and row() == "OPPONENT|IRON", "the opponent list wraps past it")
	await tap(KEY_UP)
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	var mates: Array = game.home.skaters
	check(game.mode == game.Mode.GAME and game.home.name == "ICE DOGS" and mates.size() == 4 and mates[2].jersey_color == Color("f66120")
		and paint(mates[2], "yoke") == Color("f4b822") and mates[1].skills.role == R.GRINDER and mates[2].skills.role == R.DANGLER
		and mates[3].skills.role == R.SNIPER and game.home.style.name == "THE CYCLE", "they take the ice in their jersey, lineup and style")
	await snap("builder_game")
	await finish(2, 1)
	check(page() == Clubhouse.Page.RESULTS and game.menu.heading == "ICE DOGS WIN" and game.menu.rows == ["REMATCH", "MAIN MENU"]
		and locker.records.wins == 10 and "GOLD GLOVES" in game.menu.scout, "a tenth win, in any game, is a trophy")
	await snap("career_tenth_win")
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	await frames(6)
	await tap(KEY_ENTER)
	await tap(KEY_DOWN)
	await tap(KEY_ENTER)
	await tap(KEY_UP)
	await tap(KEY_ENTER)
	check(page() == Clubhouse.Page.DRAW and game._cup.rounds[0][0].home == 8 and game.menu.heading.begins_with("ROUND 1"), "and they can enter the cup")
	await snap("builder_cup")
	await tap(KEY_ESCAPE)
	await frames(6)

	# Games between people do not count towards trophies.
	game.roster.local = true
	game.roster.join(LocalPlayer.WASD)
	game.roster.join(LocalPlayer.ARROWS)
	game.roster.side(LocalPlayer.ARROWS, true)
	game._start(game.Mode.GAME)
	await finish(6, 0)
	check(page() == Clubhouse.Page.RESULTS and locker.records.wins == 10 and locker.records.games == 5 and game.menu.scout == "",
		"a game between two people wins no trophies")
	game._title()
	await frames(6)

	# Deleting a club.
	locker.career = Career.begin(8, 0)
	game._clubhouse_menu(1)
	await tap(KEY_ENTER)
	await frames(6)
	await tap(KEY_E)
	await tap(KEY_UP)
	await tap(KEY_UP)
	check(row() == "DELETE TEAM", "delete is near the bottom of the lineup tab")
	await tap(KEY_ENTER)
	check(row() == "DELETE TEAM|AGAIN TO DELETE" and locker.clubs.size() == 1, "it asks first")
	await tap(KEY_ENTER)
	check(locker.clubs.size() == 1 and "career" in game.menu.subtitle, "a club in a career stays")
	locker.career = null
	await tap(KEY_ENTER)
	await tap(KEY_ENTER)
	await frames(6)
	check(locker.clubs.is_empty() and Team.total() == 8 and game._club == 0 and game._rival != 0
		and game.menu.rows[0] == "TEAM|NEW    •    1 OF 1" and page() == Clubhouse.Page.BUILDER, "the second press deletes it")
	for i in 4:
		await tap(KEY_DOWN)
		await tap(KEY_ENTER)
		await tap(KEY_UP)
		await tap(KEY_RIGHT)
		await frames(4)
	var names := {}
	for each: CustomClub in locker.clubs:
		names[each.name] = true
	check(locker.clubs.size() == 4 and names.size() == 4 and game.menu.rows[0] == "TEAM|1 OF 4" and Team.total() == 12,
		"four clubs is the limit, each with its own name")
	await tap(KEY_ESCAPE)
	await frames(6)
	await tap(KEY_ESCAPE)

	locker.path = ""
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	print("CAREER REGRESSION failures=", failed)
	quit(int(failed > 0))


const R := SkateSkills.Role


## A check that only speaks up when it fails, for use inside loops.
func check_quiet(ok: bool) -> void:
	if not ok:
		check(false, "the season counts its games")
