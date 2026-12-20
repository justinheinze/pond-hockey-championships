class_name SkaterLook
extends RefCounted
## What one skater looks like and wears: the face under the hat, the hat, and
## the gear they brought to the pond. The jersey belongs to the club (see Team).
##
## Every setting is an index into one of the lists below, so a look is a
## handful of small numbers that save to a file and step left and right in the
## locker room. To add a choice, add it to the list (and to its colours); to
## add a new piece of gear, model it in art/blender/build_skater.py, list it
## in GEAR and say when it is worn in worn().

## The settings, in the order the locker room shows them.
const FIELDS := ["number", "shoots", "hat", "hat_colour", "hair", "hair_colour", "face", "skin",
	"eyewear", "layer", "bottoms", "gloves", "stick", "tape", "skates", "build", "profile", "eyes"]
const TITLES := {
	"build": "BUILD", "profile": "FACE SHAPE", "eyes": "EYES",
	"number": "NUMBER", "shoots": "SHOOTS", "hat": "HEADWEAR", "hat_colour": "HAT COLOUR",
	"hair": "HAIR", "hair_colour": "HAIR COLOUR", "face": "FACIAL HAIR", "skin": "SKIN",
	"eyewear": "EYEWEAR", "layer": "UNDER THE JERSEY", "bottoms": "PANTS", "gloves": "GLOVES",
	"stick": "STICK", "tape": "TAPE", "skates": "SKATES",
}
# Height, shoulder span and limb girth only affect the visible rig.
const BUILDS := [Vector3.ONE, Vector3(1.01, 0.92, 0.91), Vector3(0.955, 1.10, 1.12), Vector3(1.065, 0.97, 0.95), Vector3(1.035, 1.11, 1.08)]
const IRIS := ["4f3825", "456475", "526346", "8b633c", "29201c"]
const CHOICES := {
	"build": ["CLASSIC", "LEAN", "COMPACT", "TALL", "BROAD"],
	"profile": ["CLASSIC", "SQUARE", "ANGULAR", "ROUND", "LONG", "TAPERED"],
	"eyes": ["BROWN", "BLUE", "GREEN", "HAZEL", "DARK BROWN"],
	"shoots": ["RIGHT", "LEFT"],
	"hat": ["TOQUE", "BEANIE", "HELMET", "BALL CAP", "TRAPPER", "EAR BAND", "NO HAT"],
	"hat_colour": ["TEAM", "NAVY", "BLACK", "CREAM", "RED", "FOREST", "GOLD", "PURPLE", "ORANGE", "SKY", "GREY", "PINK", "TEAL"],
	"hair": ["SHORT", "FLOW", "SHAVED"],
	"hair_colour": ["BROWN", "BLACK", "BLOND", "RED", "GREY", "WHITE"],
	"face": ["CLEAN", "MUSTACHE", "BEARD"],
	"skin": ["TONE 1", "TONE 2", "TONE 3", "TONE 4", "TONE 5", "TONE 6"],
	"eyewear": ["NONE", "SHADES", "CLEAR VISOR", "TINTED VISOR"],
	"layer": ["NOTHING", "GREY HOODIE", "BLACK HOODIE", "NAVY HOODIE", "CREAM HOODIE",
		"RED FLANNEL", "BLUE FLANNEL", "GOLD FLANNEL", "RED HOODIE", "FOREST HOODIE"],
	"bottoms": ["BREEZERS", "BLUE JEANS", "BLACK JEANS", "SNOW PANTS", "VINTAGE DENIM"],
	"gloves": ["BROWN LEATHER", "BLACK", "NAVY", "WHITE", "TEAM", "RED", "GOLD", "PURPLE"],
	"stick": ["WOOD", "CARBON", "TEAM", "WHITE", "GOLD", "RETRO BLUE", "CANDY CANE", "RED HOT", "NEON"],
	"tape": ["BLACK", "WHITE", "TEAM", "PINK", "GOLD", "NEON"],
	"skates": ["BLACK", "WHITE", "VINTAGE", "BLACKOUT", "ICE BLUE", "GOLD"],
}
## How many of each list everybody starts with. The choices after these are
## won (see Trophies), and the computer's skaters never wear them.
const STOCK := {"hat_colour": 12, "layer": 8, "gloves": 6, "stick": 6, "tape": 4, "skates": 4}
## The choices a player has not won yet: field -> the items to skip. Set by
## the game from the Locker's records; empty means everything is open.
static var shut := {}

enum Hat { TOQUE, BEANIE, HELMET, CAP, TRAPPER, BAND, NONE }
enum Hair { SHORT, FLOW, SHAVED }
enum Face { CLEAN, MUSTACHE, BEARD }

## Optional parts of the model, by the object's name in Blender.
const HAT_PARTS := ["hat_toque", "hat_beanie", "hat_helmet", "hat_cap", "hat_trapper", "hat_band", ""]
const HEAD_GEAR := ["hat_toque", "hat_beanie", "hat_helmet", "hat_cap", "hat_trapper", "hat_band",
	"hair_top", "hair_short", "hair_flow", "beard", "mustache", "shades", "visor"]
const BODY_GEAR := ["hood", "flannel"]

const HAT_COLOURS := ["", "14285c", "121214", "e6dfc8", "b01c26", "12583c", "e8ac1c", "4b2c86", "ee6a1e", "48b4e4", "7c848c", "ee6fa8", "149c94"]
const HAIR_COLOURS := ["2a1a0f", "0e0c0b", "c9a253", "9a4a1c", "8c8c8a", "dededa"]
const SKIN_TONES := ["cc8561", "db9e7a", "9e6645", "6b422b", "e6ad8c", "b87a54"]
const HOODS := ["", "6b7078", "17171a", "152a5e", "e6dfc8", "b52028", "205396", "d8a124", "b01c26", "12583c"]
const BOTTOMS_COLOURS := ["", "234066", "181b22", "141c2a", "4c6c94"]
## Glove, then its cuff roll and padding. Empty means the team's colours.
const GLOVES := [["6b4420", "3a2210"], ["141416", "2c2c30"], ["152a5e", "e6dfc8"], ["e8e8e2", "1a1a1e"], ["", ""], ["b01c26", "e6dfc8"],
	["e8ac1c", "16161a"], ["4b2c86", "e8ac1c"]]
## Shaft, the graphics on it, and the blade. Empty means the team's sweater colour.
const STICKS := [["a8763a", "b01c26", "a8763a"], ["16161a", "e8e8e2", "16161a"], ["16161a", "", "16161a"],
	["e8e8e2", "16161a", "e8e8e2"], ["16161a", "e8ac1c", "16161a"], ["2a6fd6", "e8e8e2", "a8763a"],
	["e8e8e2", "b01c26", "b01c26"], ["b01c26", "f4b822", "16161a"], ["16161a", "7dff3c", "7dff3c"]]
## Blade tape, then the grip at the top. Empty means the team's stripe colour.
const TAPES := [["08080a", "e6e6e0"], ["e6e6e0", "08080a"], ["", "e6e6e0"], ["ee6fa8", "e6e6e0"],
	["e8ac1c", "08080a"], ["7dff3c", "08080a"]]
## Boot, blade holder, laces.
const SKATES := [["050506", "d9d9d9", "e0e0d6"], ["e6e6e0", "d9d9d9", "e6e6e0"], ["5a371c", "18181a", "e6dfc8"], ["050506", "18181a", "2a2a2e"],
	["bfe6f2", "d9d9d9", "f5f7f7"], ["e8ac1c", "18181a", "16161a"]]
const FUR := Color("d9cdb0")

var build := 0
var profile := 0
var eyes := 0
var number := 7
var shoots := 0
var hat := 0
var hat_colour := 0
var hair := 0
var hair_colour := 0
var face := 0
var skin := 0
var eyewear := 0
var layer := 0
var bottoms := 0
var gloves := 0
var stick := 0
var tape := 0
var skates := 0


## How many choices a setting has.
static func count(field: String) -> int:
	return 100 if field == "number" else CHOICES[field].size()


## The current choice for a setting, as the locker room shows it.
func label(field: String) -> String:
	if field == "number":
		return str(number)
	return CHOICES[field][get(field)]


## Move a setting along its list, passing over anything not won yet.
func step(field: String, direction: int) -> void:
	var size := count(field)
	var value := int(get(field))
	var locked: Array = shut.get(field, [])
	for i in size:
		value = posmod(value + direction, size)
		if value not in locked:
			break
	set(field, value)


## Put anything this look has on that is not won yet back to the first choice.
func settle() -> void:
	for field: String in shut:
		if field in FIELDS and int(get(field)) in shut[field]:
			set(field, 0)


## +1 holds the stick on the right, -1 on the left (Skater.stick_side).
func stick_side() -> float:
	return -1.0 if shoots == 1 else 1.0


func copy() -> SkaterLook:
	return SkaterLook.from_dict(to_dict())


func to_dict() -> Dictionary:
	var data := {}
	for field: String in FIELDS:
		data[field] = get(field)
	return data


## Anything missing or out of range falls back to the default, so an old or
## hand-edited save file still loads.
static func from_dict(data: Dictionary) -> SkaterLook:
	var look := SkaterLook.new()
	for field: String in FIELDS:
		var value: Variant = data.get(field)
		if (value is int or value is float) and int(value) >= 0 and int(value) < count(field):
			look.set(field, int(value))
	return look


## A look for a computer skater. The same seed always gives the same skater.
static func random(seed_value: int) -> SkaterLook:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(seed_value)
	var look := SkaterLook.new()
	look.hat = _pick(rng, [35, 20, 20, 8, 5, 5, 7])
	look.hat_colour = 0 if rng.randf() < 0.62 else rng.randi_range(1, STOCK["hat_colour"] - 1)
	look.hair = _pick(rng, [55, 30, 15])
	look.hair_colour = _pick(rng, [34, 24, 18, 10, 9, 5])
	look.face = _pick(rng, [55, 20, 25])
	look.skin = rng.randi_range(0, count("skin") - 1)
	look.eyewear = _pick(rng, [76, 8, 11, 5]) if look.hat == Hat.HELMET else _pick(rng, [88, 12, 0, 0])
	look.layer = _pick(rng, [52, 11, 8, 5, 5, 8, 6, 5])
	look.bottoms = _pick(rng, [74, 11, 5, 5, 5])
	look.gloves = _pick(rng, [30, 25, 10, 10, 20, 5])
	look.stick = _pick(rng, [34, 26, 20, 8, 6, 6])
	look.tape = _pick(rng, [55, 38, 5, 2])
	look.skates = _pick(rng, [74, 5, 11, 10])
	look.shoots = int(rng.randf() < 0.35)
	look.build = rng.randi_range(0, BUILDS.size() - 1)
	look.profile = rng.randi_range(0, count("profile") - 1)
	look.eyes = rng.randi_range(0, IRIS.size() - 1)
	return look


static func _pick(rng: RandomNumberGenerator, weights: Array) -> int:
	var total := 0.0
	for weight: float in weights:
		total += weight
	var roll := rng.randf() * total
	for i in weights.size():
		roll -= weights[i]
		if roll < 0.0:
			return i
	return weights.size() - 1


## The optional model parts this skater has on.
func worn() -> Array[String]:
	var parts: Array[String] = []
	if HAT_PARTS[hat] != "":
		parts.append(HAT_PARTS[hat])
	# The helmet and the trapper's flaps cover the sides of the head.
	var covered := hat == Hat.HELMET or hat == Hat.TRAPPER
	if hair != Hair.SHAVED:
		if not covered:
			parts.append("hair_short")
		if hat == Hat.NONE or hat == Hat.BAND:
			parts.append("hair_top")
		if hair == Hair.FLOW:
			parts.append("hair_flow")
	if face == Face.BEARD:
		parts.append("beard")
	elif face == Face.MUSTACHE:
		parts.append("mustache")
	if eyewear == 1:
		parts.append("shades")
	elif eyewear in [2, 3]:
		parts.append("visor")
	if layer in [5, 6, 7]:
		parts.append("flannel")
	elif layer > 0:
		parts.append("hood")
	return parts


## Colour for each of this skater's own materials, by the material's name in
## Blender. The team's colours fill in wherever a choice says "team".
func colours(jersey: Color, trim: Color, team_hat: Color) -> Dictionary:
	var shell := team_hat if hat_colour == 0 else Color(HAT_COLOURS[hat_colour])
	var accent := Color("e6dfc8") if shell.get_luminance() < 0.42 else Color("14213d")
	if hat_colour == 0:
		accent = trim if _apart(trim, shell) else jersey
	if hat == Hat.HELMET:
		accent = shell.darkened(0.3)
	elif hat == Hat.TRAPPER:
		accent = FUR
	var glove: Array = GLOVES[gloves]
	var shaft: Array = STICKS[stick]
	var wrap: Array = TAPES[tape]
	var boot: Array = SKATES[skates]
	return {
		"skin": Color(SKIN_TONES[skin]),
		"iris": Color(IRIS[eyes]),
		"hair": Color(HAIR_COLOURS[hair_colour]),
		"toque": shell,
		"hat_trim": accent,
		"hood": Color(HOODS[layer]) if layer > 0 else Color.GRAY,
		"flannel": Color(HOODS[layer]) if layer in [5, 6, 7] else Color("b52028"),
		"visor": Color(0.06, 0.09, 0.15, 0.50) if eyewear == 3 else Color(0.86, 0.94, 1.0, 0.13),
		"glove": _or(glove[0], jersey),
		"glove_trim": _or(glove[1], trim),
		"shaft": Color(shaft[0]),
		"shaft_accent": _or(shaft[1], jersey),
		"blade": Color(shaft[2]),
		"tape": _or(wrap[0], trim),
		"grip": Color(wrap[1]),
		"skate": Color(boot[0]),
		"holder": Color(boot[1]),
		"lace": Color(boot[2]),
	}


static func _or(hex: String, fallback: Color) -> Color:
	return fallback if hex == "" else Color(hex)


static func _apart(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > 0.45
