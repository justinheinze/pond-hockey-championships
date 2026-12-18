class_name TeamStyle
extends RefCounted
## How one club likes to play. TeamBrain reads these numbers when it hands out
## jobs and when a computer skater decides what to do with the puck, so every
## club in the cup is a different problem to solve.
##
## All of the dials run 0..1 and 0.5 is "ordinary".

var name := "BALANCED"
## One line for the team picker.
var blurb := "Does a bit of everything"
## How hard they chase the puck in the other team's end. High sends two.
var forecheck := 0.5
## How readily the puck carrier moves it rather than carrying it.
var passing := 0.5
## How readily they shoot. Low waits for a better look.
var shooting := 0.5
## How much of the game is played at a sprint.
var tempo := 0.5
## How often they lean on people and lift sticks rather than poke.
var physical := 0.5
## How often the puck carrier tries to beat a defender with their hands.
var flair := 0.5
## How much they give up going forward to stay safe at the back. High keeps
## a second skater in front of the goal and the last one at home.
var caution := 0.5
## Who is in the lineup, in the order skaters take the ice.
var roles: Array = [SkateSkills.Role.TWO_WAY, SkateSkills.Role.SNIPER,
	SkateSkills.Role.PLAYMAKER, SkateSkills.Role.GRINDER]


static func _make(style_name: String, text: String, dials: Array, lineup: Array) -> TeamStyle:
	var style := TeamStyle.new()
	style.name = style_name
	style.blurb = text
	style.forecheck = dials[0]
	style.passing = dials[1]
	style.shooting = dials[2]
	style.tempo = dials[3]
	style.physical = dials[4]
	style.flair = dials[5]
	style.caution = dials[6]
	style.roles = lineup
	return style


## The style for a club, by its index in Team.CLUBS.
static func for_club(index: int) -> TeamStyle:
	var r := SkateSkills.Role
	var made := Team.custom(index)
	if made != null:
		# A Team Builder club borrows a stock style and brings its own lineup.
		var borrowed := for_club(made.style)
		borrowed.roles = made.roles.duplicate()
		return borrowed
	match index:
		0:  # Loons
			return _make("ALL-ROUND", "No weakness to pick on",
				[0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5],
				[r.TWO_WAY, r.SNIPER, r.PLAYMAKER, r.GRINDER])
		1:  # Walleyes
			return _make("THE CYCLE", "Patient. They keep the puck until the look is right",
				[0.45, 0.8, 0.35, 0.45, 0.45, 0.4, 0.55],
				[r.PLAYMAKER, r.TWO_WAY, r.SNIPER, r.GRINDER])
		2:  # Frost
			return _make("THE RUSH", "Fast up the ice and quick to shoot",
				[0.55, 0.55, 0.7, 0.95, 0.4, 0.5, 0.4],
				[r.SPEEDSTER, r.SPEEDSTER, r.SNIPER, r.TWO_WAY])
		3:  # Pines
			return _make("THE TRAP", "Everybody back, then hit you on the counter",
				[0.1, 0.5, 0.5, 0.45, 0.6, 0.3, 0.95],
				[r.TWO_WAY, r.GRINDER, r.SNIPER, r.SPEEDSTER])
		4:  # Ravens
			return _make("FORECHECK", "Two skaters on the puck, all over the ice",
				[0.95, 0.45, 0.55, 0.8, 0.6, 0.4, 0.25],
				[r.SPEEDSTER, r.GRINDER, r.TWO_WAY, r.SNIPER])
		5:  # Foxes
			return _make("DANGLERS", "Slick hands. They would rather go through you",
				[0.5, 0.35, 0.5, 0.55, 0.4, 0.95, 0.45],
				[r.DANGLER, r.DANGLER, r.SNIPER, r.TWO_WAY])
		6:  # Drifters
			return _make("TIC-TAC-TOE", "Pass, pass, one-timer",
				[0.45, 0.85, 0.6, 0.5, 0.4, 0.45, 0.5],
				[r.PLAYMAKER, r.PLAYMAKER, r.SNIPER, r.TWO_WAY])
		7:  # Iron
			return _make("HEAVY", "Big bodies, blocked shots and hard ones from distance",
				[0.6, 0.4, 0.8, 0.5, 0.95, 0.15, 0.6],
				[r.GRINDER, r.GRINDER, r.SNIPER, r.TWO_WAY])
	return TeamStyle.new()
