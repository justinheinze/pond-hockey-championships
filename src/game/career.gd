class_name Career
extends RefCounted
## One club's climb through three leagues, a season at a time.
##
## A season is seven games, one against each of the other clubs in the league,
## on a tour of the ponds. A win is two points and an overtime loss one. The
## top four play off: a semifinal, then the final on Lake Nokomis. Reaching
## the final moves the club up a league; finishing in the bottom two sends it
## down. Games the player is not in get a quick result.
##
## A game is {home, away, a, b, ot}: two club numbers, their goals (-1 until
## it is played) and whether it went to overtime.

const LEAGUES := ["PARK LEAGUE", "CITY LEAGUE", "STATE LEAGUE"]
const GAMES := 7
const PLAYOFF_SPOTS := 4
enum Stage { SEASON, SEMIFINAL, FINAL, DONE }
## The order the season visits the ponds. Each season starts one stop later.
const TOUR := [Pond.Id.ISLES, Pond.Id.GULL, Pond.Id.BEMIDJI, Pond.Id.DULUTH, Pond.Id.GUNFLINT, Pond.Id.NOKOMIS]

## The player's club, and the rules they chose when the career began.
var club := 0
var rules := 0
## 0 park, 1 city, 2 state. It is also how good the computer's skaters are.
var league := 0
var season := 1
## The eight clubs in the league this season. The player's is first.
var clubs: Array = []
## Seven rounds of four games. The player's game is first in each round.
var rounds: Array = []
## How many rounds have been played.
var played := 0
var stage := Stage.SEASON
## The four clubs that made the playoffs, best first.
var seeds: Array = []
var semis: Array = []
var final := {}
## League finals won over the whole career.
var titles := 0


static func begin(player: int, with_rules: int) -> Career:
	var career := Career.new()
	career.club = player
	career.rules = with_rules
	career._new_season()
	return career


func _new_season() -> void:
	var others := range(Team.CLUBS.size())
	others.erase(club)
	others.shuffle()
	# A Team Builder club takes the place of one of the eight.
	others.resize(Team.CLUBS.size() - 1)
	clubs = [club] + others
	played = 0
	stage = Stage.SEASON
	seeds = []
	semis = []
	final = {}
	_schedule()


static func _game(home: int, away: int) -> Dictionary:
	return {"home": home, "away": away, "a": -1, "b": -1, "ot": false}


## Everybody plays everybody once: the player's club stays put and the other
## seven move round one seat each week.
func _schedule() -> void:
	rounds = []
	for week in GAMES:
		var seats := [0]
		for i in GAMES:
			seats.append(1 + (i + week) % GAMES)
		var games := []
		for i in 4:
			games.append(_game(clubs[seats[i]], clubs[seats[7 - i]]))
		rounds.append(games)


## The game the player plays next. Empty once the season is over.
func next_game() -> Dictionary:
	match stage:
		Stage.SEASON:
			return rounds[played][0]
		Stage.SEMIFINAL:
			return semis[0] if _in(semis[0]) else semis[1]
		Stage.FINAL:
			return final
	return {}


func _in(game: Dictionary) -> bool:
	return game.get("home", -1) == club or game.get("away", -1) == club


func opponent() -> int:
	var game := next_game()
	if game.is_empty():
		return clubs[1]
	return game.away if game.home == club else game.home


## Where the player's next game is.
func pond() -> int:
	if stage == Stage.SEASON:
		return TOUR[(played + season - 1) % TOUR.size()]
	if stage == Stage.SEMIFINAL:
		return TOUR[(GAMES + season - 1) % TOUR.size()]
	return Pond.Id.NOKOMIS


func stage_title() -> String:
	match stage:
		Stage.SEASON:
			return "GAME %d OF %d" % [played + 1, GAMES]
		Stage.SEMIFINAL:
			return "SEMIFINAL"
		Stage.FINAL:
			return "FINAL"
	return "SEASON OVER"


## The standings, best first. Each row is {club, gp, w, l, otl, pts, gf, ga}.
func table() -> Array:
	var lines := {}
	for id: int in clubs:
		lines[id] = {"club": id, "gp": 0, "w": 0, "l": 0, "otl": 0, "pts": 0, "gf": 0, "ga": 0}
	for games: Array in rounds:
		for game: Dictionary in games:
			if game.a < 0:
				continue
			for side in 2:
				var line: Dictionary = lines[game.home if side == 0 else game.away]
				var scored: int = game.a if side == 0 else game.b
				var let_in: int = game.b if side == 0 else game.a
				line.gp += 1
				line.gf += scored
				line.ga += let_in
				if scored > let_in:
					line.w += 1
					line.pts += 2
				elif game.ot:
					line.otl += 1
					line.pts += 1
				else:
					line.l += 1
	var order := lines.values()
	order.sort_custom(_ahead)
	return order


func _ahead(one: Dictionary, two: Dictionary) -> bool:
	if one.pts != two.pts:
		return one.pts > two.pts
	if one.w != two.w:
		return one.w > two.w
	if one.gf - one.ga != two.gf - two.ga:
		return one.gf - one.ga > two.gf - two.ga
	if one.gf != two.gf:
		return one.gf > two.gf
	return clubs.find(one.club) < clubs.find(two.club)


## Where a club stands, counting from 1.
func place(id: int) -> int:
	var order := table()
	for i in order.size():
		if order[i].club == id:
			return i + 1
	return order.size()


func record(home: Team, away: Team, ot: bool) -> void:
	var game := next_game()
	if game.is_empty():
		return
	# On the ice the player is always the home side; in a playoff the better
	# seed is listed first.
	var listed_first: bool = game.home == club
	game.a = home.score if listed_first else away.score
	game.b = away.score if listed_first else home.score
	game.ot = ot
	var won := home.score > away.score
	match stage:
		Stage.SEASON:
			for other: Dictionary in rounds[played]:
				_quick(other)
			played += 1
			if played == GAMES:
				_seed_playoffs()
		Stage.SEMIFINAL:
			for other: Dictionary in semis:
				_quick(other)
			final = _game(winner(semis[0]), winner(semis[1]))
			stage = Stage.FINAL
			if not won:
				_quick(final)
				stage = Stage.DONE
		Stage.FINAL:
			stage = Stage.DONE
			titles += int(won)


func _seed_playoffs() -> void:
	var order := table()
	seeds = []
	for i in PLAYOFF_SPOTS:
		seeds.append(order[i].club)
	semis = [_game(seeds[0], seeds[3]), _game(seeds[1], seeds[2])]
	stage = Stage.SEMIFINAL
	if club not in seeds:
		for game: Dictionary in semis:
			_quick(game)
		final = _game(winner(semis[0]), winner(semis[1]))
		_quick(final)
		stage = Stage.DONE


## A quick result for a game on another pond.
static func _quick(game: Dictionary) -> void:
	if game.a >= 0:
		return
	game.a = randi_range(0, 5)
	game.b = randi_range(0, 5)
	if game.a == game.b:
		game.ot = true
		if randf() < 0.5:
			game.a += 1
		else:
			game.b += 1


static func winner(game: Dictionary) -> int:
	if game.is_empty() or game.a < 0:
		return -1
	return game.home if game.a > game.b else game.away


func champion() -> int:
	return winner(final)


## True once the final has been reached, which is what earns promotion.
func finalist() -> bool:
	return not final.is_empty() and _in(final)


func promoted() -> bool:
	return stage == Stage.DONE and league < LEAGUES.size() - 1 and finalist()


func relegated() -> bool:
	return stage == Stage.DONE and league > 0 and place(club) > clubs.size() - 2


## How the season went, as a headline and a line under it split by "|".
func verdict() -> String:
	if stage != Stage.DONE:
		return ""
	var headline := "MISSED THE PLAYOFFS"
	if champion() == club:
		headline = "%s CHAMPIONS" % LEAGUES[league]
	elif finalist():
		headline = "RUNNERS-UP"
	elif club in seeds:
		headline = "OUT IN THE SEMIFINAL"
	var detail := "Next season: %s again" % LEAGUES[league].capitalize()
	if promoted():
		detail = "Promoted to the %s" % LEAGUES[league + 1].capitalize()
	elif relegated():
		headline = "RELEGATED"
		detail = "Down to the %s" % LEAGUES[league - 1].capitalize()
	elif champion() == club:
		detail = "Top of the state. Come back and defend it"
	return headline + "|" + detail


## Move up or down as the last season earned, and draw up a new schedule.
func next_season() -> void:
	if stage != Stage.DONE:
		return
	if promoted():
		league += 1
	elif relegated():
		league -= 1
	season += 1
	_new_season()


# ------------------------------------------------------------------- saving --

static func _flat(games: Array) -> Array:
	var out := []
	for game: Dictionary in games:
		out.append_array([game.home, game.away, game.a, game.b, int(game.ot)])
	return out


static func _unflat(numbers: Array) -> Array:
	var games := []
	for i in range(0, numbers.size() - 4, 5):
		var game := _game(int(numbers[i]), int(numbers[i + 1]))
		game.a = int(numbers[i + 2])
		game.b = int(numbers[i + 3])
		game.ot = int(numbers[i + 4]) != 0
		games.append(game)
	return games


func to_dict() -> Dictionary:
	var scores := []
	for games: Array in rounds:
		for game: Dictionary in games:
			scores.append_array([game.a, game.b, int(game.ot)])
	return {"club": club, "rules": rules, "league": league, "season": season, "clubs": clubs.duplicate(),
		"played": played, "stage": stage, "scores": scores, "seeds": seeds.duplicate(),
		"semis": _flat(semis), "final": _flat([] if final.is_empty() else [final]), "titles": titles}


## Null if the save does not describe a season that can be carried on, which
## is also what happens when its club has been deleted.
static func from_dict(data: Dictionary) -> Career:
	var career := Career.new()
	for key: String in ["club", "rules", "league", "season", "played", "stage", "titles"]:
		var value: Variant = data.get(key)
		if not (value is int or value is float):
			return null
		career.set(key, int(value))
	var listed: Variant = data.get("clubs")
	var scores: Variant = data.get("scores")
	if not (listed is Array and scores is Array) or listed.size() != Team.CLUBS.size() or scores.size() != GAMES * 4 * 3:
		return null
	career.clubs = []
	for id: Variant in listed:
		if not (id is int or id is float) or int(id) < 0 or int(id) >= Team.total() or int(id) in career.clubs:
			return null
		career.clubs.append(int(id))
	if career.clubs[0] != career.club or career.league < 0 or career.league >= LEAGUES.size() \
			or career.rules < 0 or career.rules > 1 or career.played < 0 or career.played > GAMES \
			or career.stage < 0 or career.stage > Stage.DONE or career.season < 1:
		return null
	career._schedule()
	var at := 0
	for games: Array in career.rounds:
		for game: Dictionary in games:
			game.a = int(scores[at])
			game.b = int(scores[at + 1])
			game.ot = int(scores[at + 2]) != 0
			at += 3
	var top: Variant = data.get("seeds", [])
	var last_four: Variant = data.get("semis", [])
	var last_two: Variant = data.get("final", [])
	if not (top is Array and last_four is Array and last_two is Array):
		return null
	for id: Variant in top:
		career.seeds.append(int(id))
	career.semis = _unflat(last_four)
	var decider := _unflat(last_two)
	career.final = {} if decider.is_empty() else decider[0]
	# The stage has to agree with what has been played.
	var need_semis := career.stage != Stage.SEASON
	var need_final := career.stage in [Stage.FINAL, Stage.DONE]
	if need_semis != (career.semis.size() == 2 and career.seeds.size() == PLAYOFF_SPOTS) \
			or need_final != (not career.final.is_empty()) or (career.stage == Stage.SEASON) != (career.played < GAMES):
		return null
	if career.stage == Stage.SEMIFINAL and career.club not in career.seeds:
		return null
	if career.stage == Stage.FINAL and not career._in(career.final):
		return null
	return career
