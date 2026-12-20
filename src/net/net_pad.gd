class_name NetPad
extends RefCounted
## One player's controls, a tick at a time. The machine the player sits at
## reads its own keyboard or pad into a frame every physics tick (sample) and
## sends it; the host plays the frames back in order, one a tick (advance), and
## PlayerController reads held / hit / released from here instead of Input.

## The buttons in a frame, in bit order.
const BUTTONS := ["shoot", "pass", "flip", "hustle", "brake", "vision", "guard", "modifier",
	"sauce", "special", "pad_rt", "pad_rb", "pad_a", "pad_y", "pad_x", "pad_lt"]
## The most frames ever held back to ride out a wobbly connection.
const DEEPEST := 6

var now := 0
var before := 0
var move := Vector2.ZERO
var stick := Vector2.ZERO
var orientation := 0
## Frames received and not yet played: [seq, buttons, move, stick].
var queue: Array = []
## Number of the newest frame received, and of the last one played.
var newest := -1
var ack := -1
## Ticks played with nothing new to play.
var starved := 0
## Frames held back so that the next one is nearly always there when its tick
## comes. It grows each time the queue runs dry and shrinks again when the
## connection has been steady for a while: a player on a good connection is
## a tick behind, one on a bad one a few, and neither is played in fits.
var cushion := 1
var _filling := false
var _filled := 0
var _calm := 0


static func bit(action: String) -> int:
	var at := BUTTONS.find(action)
	return 0 if at < 0 else 1 << at


func held(action: String) -> bool:
	return now & bit(action) != 0


func hit(action: String) -> bool:
	return (now & ~before) & bit(action) != 0


func released(action: String) -> bool:
	return (before & ~now) & bit(action) != 0


## Read this machine's controls into a frame: [buttons, move, stick]. A tap
## shorter than a tick still counts as pressed for one frame.
static func sample(prefix: String) -> Array:
	var buttons := 0
	for i in BUTTONS.size():
		var action: String = prefix + BUTTONS[i]
		if Input.is_action_pressed(action) or Input.is_action_just_pressed(action):
			buttons |= 1 << i
	var walk := Input.get_vector(prefix + "move_left", prefix + "move_right", prefix + "move_up", prefix + "move_down", 0.2)
	var hands := Input.get_vector(prefix + "stick_left", prefix + "stick_right", prefix + "stick_up", prefix + "stick_down", 0.22)
	return [buttons, squash(walk), squash(hands)]


## A stick position as it crosses the wire: a byte each way.
static func squash(v: Vector2) -> Vector2:
	return Vector2(roundf(clampf(v.x, -1.0, 1.0) * 127.0), roundf(clampf(v.y, -1.0, 1.0) * 127.0)) / 127.0


## Take a frame off the wire. Frames arrive more than once and out of order.
func receive(seq: int, buttons: int, walk: Vector2, hands: Vector2) -> void:
	if seq <= newest:
		return
	newest = seq
	queue.append([seq, buttons & 0xFFFF, walk.limit_length(1.0), hands.limit_length(1.0)])
	# Somebody flooding the host only loses their own oldest frames.
	while queue.size() > 60:
		queue.pop_front()


## Play the next frame. With none waiting the last one is held, so a late
## packet never lets go of a button.
func advance() -> void:
	before = now
	if queue.is_empty():
		if not _filling and ack >= 0:
			_filling = true
			_filled = 0
			_calm = 0
			cushion = mini(cushion + 1, DEEPEST)
		starved += 1
		# Half a second of nothing is a connection in trouble, not a late
		# packet: stand the skater up straight until it clears.
		if starved > 60:
			now = 0
			move = Vector2.ZERO
			stick = Vector2.ZERO
		return
	if _filling:
		# Ran dry a moment ago: let the cushion fill before playing on.
		_filled += 1
		if queue.size() < cushion and _filled < cushion:
			return
		_filling = false
	starved = 0
	_calm += 1
	if _calm > 1800:
		_calm = 0
		cushion = maxi(1, cushion - 1)
	# Behind: drop a frame that changes nothing so the queue stays short.
	while queue.size() > cushion + 2 and (queue[0][1] == now or queue[0][1] == queue[1][1]):
		queue.pop_front()
	var frame: Array = queue.pop_front()
	ack = frame[0]
	now = frame[1]
	move = frame[2]
	stick = frame[3]


func clear() -> void:
	now = 0
	before = 0
	move = Vector2.ZERO
	stick = Vector2.ZERO
	queue.clear()
	_filling = false
