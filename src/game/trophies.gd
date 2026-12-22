class_name Trophies
extends RefCounted
## Things to do on the pond, and what each one unlocks: a piece of gear for
## the Locker Room or a jersey design for the Team Builder. Whether one is
## earned is worked out from the counts the Locker keeps (Locker.records), so
## nothing here is saved.
##
## "count" names the record a trophy watches and "need" how high it must get.
## A record marked "mask" has one bit per pond; it counts the bits.
## "field" is a SkaterLook setting, or "kit" for a jersey design (Team.KITS),
## and "item" the choice it unlocks.

const LIST := [
	{"title": "FIRST WIN", "how": "Win a game", "count": "wins", "need": 1,
		"field": "stick", "item": 6, "prize": "CANDY CANE STICK"},
	{"title": "REGULAR", "how": "Win 10 games", "count": "wins", "need": 10,
		"field": "gloves", "item": 6, "prize": "GOLD GLOVES"},
	{"title": "FIFTY GOALS", "how": "Score 50 goals", "count": "goals", "need": 50,
		"field": "stick", "item": 7, "prize": "RED HOT STICK"},
	{"title": "SHUTOUT", "how": "Win without letting one in", "count": "shutouts", "need": 1,
		"field": "skates", "item": 4, "prize": "ICE BLUE SKATES"},
	{"title": "SUDDEN DEATH", "how": "Win a game in overtime", "count": "ot_wins", "need": 1,
		"field": "tape", "item": 4, "prize": "GOLD TAPE"},
	{"title": "POND HOPPER", "how": "Win on all six ponds", "count": "ponds", "need": 6, "mask": true,
		"field": "hat_colour", "item": 12, "prize": "TEAL HAT"},
	{"title": "CUP WINNER", "how": "Win the Warming House Cup", "count": "cups", "need": 1,
		"field": "kit", "item": 4, "prize": "THROWBACK JERSEY"},
	{"title": "GIANT KILLER", "how": "Beat an All-Star team", "count": "star_wins", "need": 1,
		"field": "layer", "item": 8, "prize": "RED HOODIE"},
	{"title": "BRUISER", "how": "Land 25 big hits in Arcade", "count": "hits", "need": 25,
		"field": "gloves", "item": 7, "prize": "PURPLE GLOVES"},
	{"title": "LONG RANGE", "how": "Score 5 long-shot doubles in Arcade", "count": "doubles", "need": 5,
		"field": "stick", "item": 8, "prize": "NEON STICK"},
	{"title": "SHOWTIME", "how": "Use 10 specials in Arcade", "count": "specials", "need": 10,
		"field": "tape", "item": 5, "prize": "NEON TAPE"},
	{"title": "PARK CHAMPS", "how": "Win the Park League final", "count": "league0", "need": 1,
		"field": "layer", "item": 9, "prize": "FOREST HOODIE"},
	{"title": "CITY CHAMPS", "how": "Win the City League final", "count": "league1", "need": 1,
		"field": "kit", "item": 5, "prize": "CAPTAIN JERSEY"},
	{"title": "STATE CHAMPS", "how": "Win the State League final", "count": "league2", "need": 1,
		"field": "skates", "item": 5, "prize": "GOLD SKATES"},
]


## How far along a trophy is, from zero to its "need".
static func progress(index: int, records: Dictionary) -> int:
	var entry: Dictionary = LIST[index]
	var value := int(records.get(entry.count, 0))
	if entry.get("mask", false):
		var bits := 0
		while value > 0:
			bits += value & 1
			value >>= 1
		value = bits
	return clampi(value, 0, entry.need)


static func earned(index: int, records: Dictionary) -> bool:
	return progress(index, records) >= int(LIST[index].need)


## Which trophies are earned, as their positions in LIST.
static func won(records: Dictionary) -> Array[int]:
	var found: Array[int] = []
	for i in LIST.size():
		if earned(i, records):
			found.append(i)
	return found


## The choices still to be won: for each field, the items a player cannot
## pick yet. SkaterLook.shut takes this as it is.
static func shut(records: Dictionary) -> Dictionary:
	var locked := {}
	for i in LIST.size():
		if not earned(i, records):
			var entry: Dictionary = LIST[i]
			if not locked.has(entry.field):
				locked[entry.field] = []
			locked[entry.field].append(entry.item)
	return locked
