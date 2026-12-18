class_name CustomClub
extends RefCounted
## A club made in the Team Builder: what it is called, what it wears and how it
## plays. Every setting but the name is an index into one of the lists below,
## so a club saves as a few small numbers (see Locker).

## The most clubs a player can keep.
const MAX := 4
const NAME_LENGTH := 10
## The settings, in the order the Team Builder shows them.
const FIELDS := ["name", "town", "sweater", "stripe", "kit", "style"]

const COLOURS := [
	["RED", "b5192a"], ["MAROON", "6e1423"], ["ORANGE", "f66120"], ["GOLD", "f4b822"],
	["YELLOW", "ffe14d"], ["FOREST", "11704b"], ["KELLY", "1faa59"], ["TEAL", "149c94"],
	["SKY", "40bce9"], ["ROYAL", "2140a5"], ["NAVY", "17243c"], ["PURPLE", "4b2c86"],
	["PINK", "ee6fa8"], ["BROWN", "6b4420"], ["BLACK", "141416"], ["GREY", "7c848c"],
	["CREAM", "fff0d9"], ["WHITE", "f5f7f7"],
]
## Ideas for a name. A player can also type their own.
const NAMES := ["OTTERS", "MUSKIES", "MOOSE", "HERONS", "SNOW OWLS", "VOYAGEURS", "BLIZZARD",
	"HOTDISH", "MALLARDS", "MUSKRATS", "AUGERS", "SHANTIES", "PORCUPINES", "LOGGERS", "MINERS",
	"STURGEON", "NORTHERNS", "SNOWSHOES", "TATER TOTS", "SLED DOGS", "ICE HOUSES", "CRANES",
	"SAUNAS", "PUCKHEADS"]
const TOWNS := ["Ely", "Grand Marais", "Stillwater", "Mankato", "Saint Cloud", "Winona",
	"Red Wing", "Warroad", "Roseau", "International Falls", "Alexandria", "Fergus Falls",
	"Two Harbors", "Thief River Falls", "Northfield", "Grand Rapids", "Crosby", "Lutsen"]

var name := "OTTERS"
var town := 0
var sweater := 5
var stripe := 16
var kit := 0
## Which stock club's way of playing they borrow (TeamStyle.for_club).
var style := 0
## Who is in the lineup, in the order skaters take the ice.
var roles: Array = [SkateSkills.Role.TWO_WAY, SkateSkills.Role.SNIPER,
	SkateSkills.Role.PLAYMAKER, SkateSkills.Role.GRINDER]


## Tidy what somebody typed: capitals, the characters the scoreboard can show,
## and short enough to fit on it.
static func clean(text: String) -> String:
	var out := ""
	for letter in text.to_upper():
		if letter in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 -'&":
			out += letter
	while "  " in out:
		out = out.replace("  ", " ")
	return out.strip_edges(true, false).left(NAME_LENGTH)


func town_name() -> String:
	return TOWNS[town]


func colour(which: int) -> Color:
	return Color(COLOURS[which][1])


func to_dict() -> Dictionary:
	return {"name": name, "town": town, "sweater": sweater, "stripe": stripe, "kit": kit,
		"style": style, "roles": roles.duplicate()}


## Anything missing or out of range keeps its default, so a hand-edited save
## still loads.
static func from_dict(data: Dictionary) -> CustomClub:
	var club := CustomClub.new()
	var text := clean(str(data.get("name", "")))
	if text.strip_edges() != "":
		club.name = text.strip_edges()
	var limits := {"town": TOWNS.size(), "sweater": COLOURS.size(), "stripe": COLOURS.size(),
		"kit": Team.KITS.size(), "style": Team.CLUBS.size()}
	for field: String in limits:
		var value: Variant = data.get(field)
		if (value is int or value is float) and int(value) >= 0 and int(value) < limits[field]:
			club.set(field, int(value))
	if club.stripe == club.sweater:
		club.stripe = (club.sweater + 1) % COLOURS.size()
	var lineup: Variant = data.get("roles")
	if lineup is Array and lineup.size() == 4:
		var ok := true
		for role: Variant in lineup:
			ok = ok and (role is int or role is float) and int(role) >= 0 and int(role) < SkateSkills.ROLES.size()
		if ok:
			club.roles = [int(lineup[0]), int(lineup[1]), int(lineup[2]), int(lineup[3])]
	return club


## A club nobody has seen before. The name is the first idea not in `taken`.
static func random(taken: Array) -> CustomClub:
	var club := CustomClub.new()
	var ideas := NAMES.duplicate()
	ideas.shuffle()
	for idea: String in ideas:
		if idea not in taken:
			club.name = idea
			break
	club.town = randi() % TOWNS.size()
	club.sweater = randi() % COLOURS.size()
	club.stripe = (club.sweater + 1 + randi() % (COLOURS.size() - 1)) % COLOURS.size()
	# Two colours of the same weight make a jersey nobody can read.
	for attempt in 8:
		if absf(club.colour(club.sweater).get_luminance() - club.colour(club.stripe).get_luminance()) > 0.25:
			break
		club.stripe = (club.sweater + 1 + randi() % (COLOURS.size() - 1)) % COLOURS.size()
	club.kit = randi() % 4
	club.style = randi() % Team.CLUBS.size()
	club.roles = TeamStyle.for_club(club.style).roles.duplicate()
	return club
