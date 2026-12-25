class_name FieldGuide
extends RefCounted
## Key order on every line: pad, WASD, arrows. The pad and WASD columns
## follow the Controls tab in Settings; the arrow-keys set is fixed.
static func pages(pro: bool, controls: Controls = null) -> Array:
	var set := controls if controls != null else Controls.new()
	# A key by the control it is on, and a pad button by the name the game uses for it.
	var k := func(action: String) -> String: return set.key_name(action)
	var b := func(id: String) -> String: return set.button_name(id)
	var mod_key: String = k.call("modifier")
	var mod_pad: String = b.call("lb")
	return [
		["SKATING & DEFENSE",
			"CONTROLS|Gamepad    /    WASD    /    Arrow keys",
			"HUSTLE|%s   /   %s   /   Period      •      Release to recover" % [b.call("l3" if pro else "rt"), k.call("hustle")],
			"VISION|%s   /   %s   /   U      •      Face the puck or attack end" % [b.call("lt" if pro else "l3"), k.call("vision")],
			"STOP & BUMP|%s   /   %s   /   Slash      •      Close in for light contact" % [b.call("b"), k.call("brake")],
			"PROTECT   /   BLOCK|%s   /   %s   /   O      •      Hold to shield or block" % [
				"%s or %s" % [b.call("a"), b.call("y")] if pro else b.call("r3"), k.call("guard")],
			"POKE|%s   /   %s   /   N      •      Aim the blade with RS" % [b.call("rb" if pro else "x"), k.call("shoot")],
			"STICK LIFT|%s   /   %s + %s   /   B + N" % [
				b.call("x") if pro else "%s + %s" % [mod_pad, b.call("x")], mod_key, k.call("shoot")],
			"SWITCH|%s   /   %s   /   M      •      Without the puck" % [b.call("a"), k.call("pass")]],
		["HANDS & FAKES",
			"MODIFIER|Hold %s   /   %s   /   B with the inputs below" % [mod_pad, mod_key],
			"SHOULDER FAKE|Tap the modifier on its own",
			"TOE DRAG|RS down   /   %s   /   0" % k.call("stick_down"),
			"THROUGH THE LEGS|RS left   /   %s   /   7" % k.call("stick_left"),
			"SPIN-O-RAMA|RS right   /   %s   /   9      •      Set your edges first" % k.call("stick_right"),
			"LOOSE PUCK|RS up   /   %s   /   8      •      Chase the puck down" % k.call("stick_up"),
			"ONE-HAND TUCK|%s   /   %s   /   Comma" % [b.call("y"), k.call("flip")],
			"SKATE KICK|%s   /   %s   /   Slash" % [b.call("b"), k.call("brake")]],
		["MOVE THE PUCK",
			"CONTROLS|Gamepad    /    WASD    /    Arrow keys",
			"PASS|%s   /   %s   /   M      •      Hold for power, release to pass" % [b.call("rt" if pro else "a"), k.call("pass")],
			"LEAD PASS|Aim at a moving teammate or let go for an open lane",
			"SAUCER|%s   /   %s   /   Y      •      Lift over a stick" % [
				b.call("rb") if pro else "%s + %s" % [mod_pad, b.call("rb")], k.call("sauce")],
			"BANK|%s + %s   /   %s + %s   /   B + Y      •      Off the side bank" % [
				mod_pad, b.call("rb" if pro else "rt"), mod_key, k.call("sauce")],
			"GIVE & GO|%s + %s   /   %s + %s   /   B + M      •      Skate for the return" % [mod_pad, b.call("a"), mod_key, k.call("pass")],
			"ONE TOUCH|Press pass just before receiving a pass",
			"FLIP|%s   /   %s   /   Comma      •      Watch the snowbanks" % [
				"%s + %s" % [mod_pad, b.call("rt")] if pro else b.call("y"), k.call("flip")]],
		["FINISHING",
			"SHOOT|%s   /   %s   /   N      •      Aim with movement" % [b.call("x"), k.call("shoot")],
			"SNAP   /   WRIST|Tap for a snap, hold briefly for a wrist shot",
			"SLAP|Hold to full power, then release",
			"SKILL STICK|Pull RS down and flick up   /   %s then %s   /   0 then 8" % [k.call("stick_down"), k.call("stick_up")],
			"DEKE|RS left or right   /   %s or %s   /   7 or 9" % [k.call("stick_left"), k.call("stick_right")],
			"BACKHAND|Hold the puck on the off side while shooting",
			"FAKE SHOT|%s + %s   /   %s + %s   /   B + N" % [mod_pad, b.call("x"), mod_key, k.call("shoot")],
			"ONE-TIMER|Tap shoot just before the pass arrives"],
		["ARCADE RULES",
			"HOW|Game setup      •      RULES      •      ARCADE",
			"HEAT|Passes, shots, steals and hits fill your team's meter",
			"SPECIAL|%s + %s   /   %s   /   6      •      When the meter is full" % [b.call("lt"), b.call("rt"), k.call("special")],
			"BIG HIT|Stop & Bump with a run at them knocks them flat",
			"COLD SNAP   /   CANNON|Two-Way freezes them     •     Sniper's shot can't be stopped",
			"RALLY   /   JETS|Playmaker lifts the team     •     Speedster bowls them over",
			"GHOST   /   AVALANCHE|Dangler can't be touched     •     Grinder flattens them",
			"LONG SHOT|A goal from your own half counts double"]
	]
