class_name Championship
extends RefCounted
## Single elimination. The player always occupies the top slot of the draw.
const ROUNDS := ["QUARTERFINALS", "SEMIFINALS", "FINAL"]
var rounds: Array = []
var stage := 0
var champion := -1
var eliminated := false
## The pond each round is played on. The cup goes on the road for two rounds
## and comes home to Lake Nokomis for the final.
var ponds: Array[int] = []
var totals := {"games": 0, "wins": 0, "goals": 0, "against": 0, "shots": 0, "passes": 0, "completed": 0, "steals": 0}


func _init(player: int) -> void:
	var others := range(Team.CLUBS.size())
	others.erase(player)
	others.shuffle()
	if others.size() == Team.CLUBS.size():
		# A Team Builder club takes the place of one of the eight.
		others.pop_back()
	others.push_front(player)
	_seed_round(others)
	# Which lakes the road games go to follows from the draw, so a bracket
	# always tours the same way and no extra dice are rolled.
	var road := [Pond.Id.ISLES, Pond.Id.GULL, Pond.Id.BEMIDJI, Pond.Id.DULUTH, Pond.Id.GUNFLINT]
	var first: int = others[1] % road.size()
	var second: int = (first + 1 + others[2] % (road.size() - 1)) % road.size()
	ponds = [road[first], road[second], Pond.Id.NOKOMIS]


func _seed_round(ids: Array) -> void:
	var games := []
	for i in range(0, ids.size(), 2):
		games.append({"home": ids[i], "away": ids[i + 1], "a": -1, "b": -1, "ot": false})
	rounds.append(games)


func opponent() -> int:
	return rounds[stage][0].away


## Where the player's next game is.
func pond() -> int:
	return ponds[mini(stage, ponds.size() - 1)]


func record(home: Team, away: Team, ot: bool) -> void:
	if champion >= 0:
		return
	var game: Dictionary = rounds[stage][0]
	game.a = home.score
	game.b = away.score
	game.ot = ot
	eliminated = home.score < away.score
	totals.games += 1
	totals.wins += int(not eliminated)
	totals.goals += home.score
	totals.against += away.score
	for key in ["shots", "passes", "completed", "steals"]:
		totals[key] += home.get(key)
	_advance()
	while eliminated and champion < 0:
		_advance()


func _advance() -> void:
	var winners := []
	for game in rounds[stage]:
		if game.a < 0:
			# Quick results for matches on the other ponds.
			game.a = randi_range(0, 5)
			game.b = randi_range(0, 5)
			if game.a == game.b:
				game.ot = true
				if randf() < 0.5:
					game.a += 1
				else:
					game.b += 1
		winners.append(game.home if game.a > game.b else game.away)
	if winners.size() == 1:
		champion = winners[0]
	else:
		stage += 1
		_seed_round(winners)
