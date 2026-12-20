extends RefCounted
## Shared type and colours for the clubhouse and broadcast overlays.
const INK := Color("091625")
const ICE := Color("f5f8fa")
const GOLD := Color("ffc34c")
const BLUE := Color("bfd1df")
const TEAL := Color("91def0")
const BORDER := Color("3a5066")
const BORDER_SOFT := Color("293d51")

static var display := _face(900, 75)
static var label := _face(770, 89)
static var body := _face(570, 97)
static var figures := _face(810, 84, true)


static func _face(weight: int, width: int, tabular := false) -> FontVariation:
	var face := FontVariation.new()
	face.base_font = preload("res://art/fonts/archivo/Archivo.ttf")
	# Godot uses numeric OpenType tags for the weight and width axes.
	face.variation_opentype = {0x77676874: weight, 0x77647468: width}
	if tabular:
		face.opentype_features = {0x746e756d: 1} # tnum
	return face


static func fit(face: Font, value: String, px: int, width: float) -> int:
	if width <= 0:
		return px
	var measured := face.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x
	if measured <= width:
		return px
	px = maxi(12, floori(px * width / measured))
	while px > 12 and face.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, px).x > width:
		px -= 1
	return px
