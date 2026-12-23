class_name Team
extends RefCounted
## One side in a game: its name, colours, which goal it attacks, and its skaters.

const CRESTS := {
	"LOONS": preload("res://art/marks/loons.svg"),
	"WALLEYES": preload("res://art/marks/walleyes.svg"),
	"GALES": preload("res://art/marks/gales.svg"),
	"PINES": preload("res://art/marks/pines.svg"),
	"RAVENS": preload("res://art/marks/ravens.svg"),
	"FOXES": preload("res://art/marks/foxes.svg"),
	"DRIFTERS": preload("res://art/marks/drifters.svg"),
	"IRON": preload("res://art/marks/iron.svg"),
}
const EVENT_PATCH := preload("res://art/marks/crest.png")

## Authentic Minnesota hockey surnames stamped on jersey nameplates by club & slot.
const ROSTER_NAMES := [
	["BROTEN", "LINDSTROM", "ERIKSSON", "CARLSON"],
	["OLSON", "ANDERSON", "LARSON", "NELSON"],
	["GUSTAFSON", "BERG", "SOLBERG", "HOLM"],
	["PETERSON", "NYMAN", "DAHL", "HANSON"],
	["JOHNSON", "SUNDQUIST", "HALVERSON", "EK"],
	["MILLER", "KOIVU", "BORG", "NORMAN"],
	["SORENSEN", "VIK", "KALLIO", "MATTSON"],
	["MAKI", "KOSKI", "NIEMI", "SALO"],
]

var name := ""
## Colour used for this team on the scoreboard.
var color := Color.WHITE
var jersey := Color.WHITE
var trim := Color.WHITE
var sock := Color.WHITE
## Everybody brings their own toque. Skaters take these in turn.
var toques: Array[Color] = []
## +1 attacks the east goal (+X, screen right), -1 attacks the west goal.
var attack_dir := 1.0
var target_goal: Goal
var own_goal: Goal
var score := 0
var skaters: Array[Skater] = []


static func loons() -> Team:
	var team := Team.new()
	team.name = "LOONS"
	team.color = Color(0.80, 0.13, 0.14)
	team.jersey = Color(0.66, 0.07, 0.09)
	team.trim = Color(0.93, 0.90, 0.80)
	team.sock = Color(0.66, 0.07, 0.09)
	team.toques = [Color(0.08, 0.14, 0.36), Color(0.07, 0.07, 0.08), Color(0.85, 0.82, 0.72), Color(0.45, 0.05, 0.06)]
	return team


static func walleyes() -> Team:
	var team := Team.new()
	team.name = "WALLEYES"
	team.color = Color(0.96, 0.74, 0.12)
	team.jersey = Color(0.93, 0.68, 0.08)
	team.trim = Color(0.07, 0.16, 0.13)
	team.sock = Color(0.07, 0.16, 0.13)
	team.toques = [Color(0.07, 0.25, 0.17), Color(0.90, 0.88, 0.80), Color(0.07, 0.07, 0.08), Color(0.55, 0.36, 0.08)]
	return team


## Jersey designs. Each lists the pieces of the jersey that take the stripe
## colour; the rest stay the sweater colour. The pieces are materials on the
## model (art/blender/build_skater.py).
const KITS := ["CLASSIC", "YOKE", "HOOPS", "CLEAN", "THROWBACK", "CAPTAIN"]
const KIT_TRIM := [
	["band", "hem", "armband", "cuff", "collar"],
	["yoke", "hem", "cuff"],
	["band", "armband"],
	["hem", "cuff", "collar"],
	["yoke", "band", "armband", "collar"],
	["yoke", "armband", "cuff", "hem", "collar"],
]
## The designs every club can wear. The rest are won (see Trophies).
const STOCK_KITS := 4
const KIT_PIECES := ["jersey", "yoke", "band", "hem", "armband", "cuff", "collar"]
## Which design each club wears, in the order of CLUBS.
const CLUB_KITS := [0, 1, 2, 0, 1, 3, 1, 2]

# Name, home sweater, contrast stripe, hometown.
const CLUBS := [
	["LOONS", "b5192a", "fff0d9", "Minneapolis"],
	["WALLEYES", "f4b822", "12372e", "Brainerd"],
	["GALES", "40bce9", "10234b", "Duluth"],
	["PINES", "11704b", "f8d887", "Bemidji"],
	["RAVENS", "382663", "d3abff", "Saint Paul"],
	["FOXES", "f66120", "16243d", "Rochester"],
	["DRIFTERS", "f5f7f7", "2140a5", "Moorhead"],
	["IRON", "17243c", "56dec6", "Hibbing"],
]

var shots := 0
var passes := 0
var completed := 0
var steals := 0
var possession := 0.0
## How the club plays when the computer is running it.
var style: TeamStyle
## Position in CLUBS, and the jersey design (KITS).
var club_index := 0
var kit := 0
## Counts of the finer points (saucer passes, one-timers, blocks) for the sim report.
var tally := {}


func count(what: String) -> void:
	tally[what] = int(tally.get(what, 0)) + 1


## Clubs made in the Team Builder. They follow the stock eight, so club 8 is
## the first of these. The game points this at the Locker's list.
static var customs: Array = []


## How many clubs there are to pick from.
static func total() -> int:
	return CLUBS.size() + customs.size()


static func custom(index: int) -> CustomClub:
	return customs[index - CLUBS.size()] if index >= CLUBS.size() and index < total() else null


static func title(index: int) -> String:
	var made := custom(index)
	return made.name if made != null else CLUBS[index][0]


static func town(index: int) -> String:
	var made := custom(index)
	return made.town_name() if made != null else CLUBS[index][3]


## The club's sweater colour, for tables and brackets.
static func shade(index: int) -> Color:
	var made := custom(index)
	return made.colour(made.sweater) if made != null else Color(CLUBS[index][1])


static func kit_of(index: int) -> int:
	var made := custom(index)
	return made.kit if made != null else CLUB_KITS[index]


static func club(index: int) -> Team:
	var made := custom(index)
	if made != null:
		return from_custom(made, index)
	var team := _colours(index)
	team.club_index = index
	team.kit = CLUB_KITS[index]
	team.style = TeamStyle.for_club(index)
	return team


## A side wearing what a Team Builder club wears.
static func from_custom(made: CustomClub, index: int) -> Team:
	var team := Team.new()
	team.name = made.name
	team.color = made.colour(made.sweater)
	team.jersey = team.color
	team.trim = made.colour(made.stripe)
	team.sock = team.jersey
	team.toques = [team.trim, team.color, Color.WHITE, Color("192840")]
	team.club_index = index
	team.kit = made.kit
	team.style = TeamStyle.for_club(made.style)
	team.style.roles = made.roles.duplicate()
	return team


## Colour of each piece of the jersey for a design.
static func kit_colours(design: int, sweater: Color, stripe: Color) -> Dictionary:
	var trimmed: Array = KIT_TRIM[clampi(design, 0, KIT_TRIM.size() - 1)]
	var colours := {}
	for piece: String in KIT_PIECES:
		colours[piece] = stripe if piece in trimmed else sweater
	return colours


## Jersey nameplate surname for one skater on this club.
func nameplate_for(skater: Skater) -> String:
	var slot := skaters.find(skater)
	if slot < 0:
		slot = posmod(skater.number, 4)
	if club_index >= 0 and club_index < ROSTER_NAMES.size():
		return ROSTER_NAMES[club_index][slot % 4]
	var fallback: Array = ROSTER_NAMES[posmod(club_index, ROSTER_NAMES.size())]
	return fallback[slot % 4]


## Captain "C" for the first skater, Alternate "A" for the second.
func captain_letter(skater: Skater) -> String:
	if skaters.is_empty():
		return "C" if skater.number == 7 else ""
	var slot := skaters.find(skater)
	if slot == 0:
		return "C"
	if slot == 1:
		return "A"
	return ""


static func _colours(index: int) -> Team:
	if index == 0:
		return loons()
	if index == 1:
		return walleyes()
	var data: Array = CLUBS[index]
	var team := Team.new()
	team.name = data[0]
	team.color = Color(data[1])
	team.jersey = team.color
	team.trim = Color(data[2])
	team.sock = team.jersey
	team.toques = [team.trim, team.color, Color.WHITE, Color("192840")]
	return team
