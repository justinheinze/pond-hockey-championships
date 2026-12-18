class_name SkateSkills
extends RefCounted
## Per-skater state. Roles stay with the jersey when a player switches.
enum Role { TWO_WAY, SNIPER, PLAYMAKER, SPEEDSTER, DANGLER, GRINDER }
const ROLES := ["TWO-WAY", "SNIPER", "PLAYMAKER", "SPEEDSTER", "DANGLER", "GRINDER"]
const FOCUS := ["Balanced on both sides of the puck", "Harder shots and tighter aim",
	"Longer leads and softer catches", "Faster starts, turns and top speed",
	"Quicker hands and safer dekes", "Stronger on the puck and in contact"]
enum Move { NONE, FAKE, TOE, LEGS, SPIN, LOOSE, TUCK, KICK, FAKE_SHOT }
const NAMES := ["", "SHOULDER FAKE", "TOE DRAG", "THROUGH THE LEGS", "SPIN-O-RAMA",
	"LOOSE PUCK", "ONE-HAND TUCK", "SKATE KICK", "FAKE SHOT"]
const LENGTH := [0.0, 0.34, 0.46, 0.55, 0.68, 0.42, 0.5, 0.45, 0.38]

var role := Role.TWO_WAY
var vision := false
var protect := false
var blocking := false
var energy := 1.0
var tired := false
var crossover := 0.0
var backstride := 0.0
var move := Move.NONE
var progress := 0.0
var side := 1.0
var cooldown := 0.0
var lift := 0.0
var bump := 0.0
var bumped := 0.0
var stick_lock := 0.0
var defend := Vector2.ZERO
var pass_load := 0.0
var pass_held := false
var note := ""
var note_time := 0.0
var shot := ""
var accuracy := 1.0
var aim_result := ""
var return_to: Skater
var return_time := 0.0
var cut_time := 0.0
var queued := ""
var queue_time := 0.0
var shot_follow := 0.0
var shot_side := 1.0
var pass_kind := -1
var pass_follow := 0.0
var catch_recoil := 0.0
var bump_dir := Vector2.ZERO
var _side_step := 0.0


func notify(text: String, duration := 0.75) -> void:
	note = text
	note_time = duration


func reset_input() -> void:
	vision = false
	protect = false
	blocking = false
	defend = Vector2.ZERO
	pass_held = false
	pass_load = 0.0
	queued = ""
	queue_time = 0.0


func reset() -> void:
	reset_input()
	move = Move.NONE
	cooldown = 0.0
	lift = 0.0
	bump = 0.0
	bumped = 0.0
	stick_lock = 0.0
	crossover = 0.0
	backstride = 0.0
	energy = 1.0
	tired = false
	return_to = null
	cut_time = 0.0
	note_time = 0.0
	note = ""
	shot_follow = 0.0
	shot_side = 1.0
	pass_kind = -1
	pass_follow = 0.0
	catch_recoil = 0.0
	bump_dir = Vector2.ZERO


func start(s: Skater, trick: Move) -> void:
	if s.puck == null or cooldown > 0 or stick_lock > 0 or s.frozen or trick == Move.NONE:
		return
	s.cancel_charge()
	side = signf(s.deke) if absf(s.deke) > 0.3 else s.stick_side
	move = trick
	progress = 0.0
	_side_step = 0.0
	var duration := duration_for(trick)
	cooldown = duration + (0.06 if role == Role.DANGLER else 0.16)
	notify(NAMES[trick])
	# At speed a difficult move needs clean edges. Lose the puck along
	# the original path if the turn or contact upsets the skater.
	var unstable := s.scrape + bumped * 2.0 + maxf(0, s.velocity.length() - 7.0) * 0.16
	if trick in [Move.SPIN, Move.LEGS, Move.KICK, Move.TUCK] and unstable > (1.38 if role == Role.DANGLER else 0.92):
		s.puck.knock_loose(s.velocity * 0.85 + s.facing() * 2.5, s)
		s.lose_puck(0.35)
		notify("LOST EDGE")
		return
	if trick == Move.LOOSE:
		# A real free puck. The player must beat the defender to the other side.
		s.puck.knock_loose(s.velocity * 0.8 + s.facing() * 4.4 + s.facing().cross(Vector3.UP) * side * 2.2, s)
		s.lose_puck(0.26)


func duration_for(trick: Move) -> float:
	return LENGTH[trick] * (0.84 if role == Role.DANGLER else 1.0)


func tick(s: Skater, dt: float) -> void:
	cooldown = maxf(0, cooldown - dt)
	note_time = maxf(0, note_time - dt)
	stick_lock = maxf(0, stick_lock - dt)
	lift = maxf(0, lift - dt)
	bump = maxf(0, bump - dt)
	bumped = maxf(0, bumped - dt)
	shot_follow = maxf(0, shot_follow - dt * 3.3)
	pass_follow = maxf(0, pass_follow - dt * 4.0)
	catch_recoil = maxf(0, catch_recoil - dt * 6.0)
	cut_time = maxf(0, cut_time - dt)
	return_time -= dt
	if return_time <= 0:
		return_to = null
	queue_time -= dt
	if queue_time <= 0:
		queued = ""
	if s.intent_hustle and not tired and s.intent_move.length_squared() > 0.1 and not s.intent_brake and not vision:
		energy = maxf(0, energy - dt * 0.32 * (Arcade.DRAIN if Arcade.live != null else 1.0))
		if energy == 0:
			tired = true
	else:
		energy = minf(1, energy + dt * (0.14 if s.intent_hustle else 0.28))
		if energy >= 0.42:
			tired = false
	if move != Move.NONE:
		var prior := progress
		progress = minf(1, progress + dt / duration_for(move))
		if move == Move.SPIN:
			s.yaw += TAU * side * (smoothstep(0, 1, progress) - smoothstep(0, 1, prior))
		elif move in [Move.FAKE, Move.LOOSE, Move.TOE]:
			var step := -side * sin(PI * progress) * (2.2 if move == Move.LOOSE else 1.25)
			s.velocity += s.facing().cross(Vector3.UP) * (step - _side_step)
			_side_step = step
		if progress >= 1.0:
			if move in [Move.LEGS, Move.KICK]:
				s.deke = -side
			move = Move.NONE


func blade(base: Vector3) -> Vector3:
	var arc := sin(progress * PI)
	match move:
		Move.FAKE: return base.lerp(Vector3(-side * 0.96, 0, 0.83), arc)
		Move.TOE: return base.lerp(Vector3(side * 0.48, 0, 0.28), arc)
		Move.LEGS:
			# Pull back down the forehand side, thread between skates,
			# and exit on the opposite blade edge.
			var across := side * lerpf(-0.45, 1.02, smoothstep(0.14, 0.92, progress))
			return Vector3(across, 0, lerpf(base.z, 0.69, progress) - arc * 1.06)
		Move.SPIN: return base.lerp(Vector3(-side * 0.84, 0, 0.18), arc)
		Move.TUCK: return base.lerp(Vector3(-side * 1.18, 0, 0.95), arc)
		Move.KICK:
			var boot := Vector3(-side * 0.18, 0, 0.16)
			if progress < 0.44:
				return base.lerp(boot, smoothstep(0, 0.44, progress))
			return boot.lerp(Vector3(side * 1.02, 0, 0.69), smoothstep(0.44, 0.89, progress))
		Move.FAKE_SHOT: return base.lerp(Vector3(-side * 0.77, 0, 0.12), arc)
	return base


func shielded(s: Skater, opponent: Skater) -> bool:
	if not protect or s.puck == null:
		return false
	var toward := (opponent.global_position - s.global_position).normalized()
	return toward.dot((s.puck.global_position - s.global_position).normalized()) < -0.15


func contact(s: Skater, stick_lift: bool) -> void:
	if s.frozen or s.puck != null or bump > 0 or lift > 0 or cooldown > 0 or s.helpless():
		return
	var best: Skater
	var distance := 1.65 if stick_lift else 1.22
	if Arcade.live != null and not stick_lift:
		distance = Arcade.CHECK_REACH
	var aim := s.facing()
	if s.intent_move.length() > 0.3:
		aim = Vector3(s.intent_move.x, 0, s.intent_move.y).normalized()
	for other in Skater.all:
		if other.team == s.team or other.frozen or other.down > 0.0 or other.ghost > 0.0:
			continue
		var offset := other.global_position - s.global_position
		if offset.length() < distance and aim.dot(offset.normalized()) > 0.12:
			best = other
			distance = offset.length()
	if not stick_lift and best == null:
		return
	cooldown = 0.55
	if stick_lift:
		lift = 0.28
	else:
		bump = 0.25
	if best == null or best.skills.shielded(best, s):
		return
	var normal := (best.global_position - s.global_position).normalized()
	if stick_lift:
		if s.get_blade_position().distance_to(best.get_blade_position()) > 1.3:
			return
		best.skills.stick_lock = 0.36
		best.cancel_charge()
		notify("STICK LIFT")
		s.stick_lifted.emit(best)
	else:
		var impact := clampf((s.velocity - best.velocity).dot(normal) * 0.38, 0.7, 3.0)
		if role == Role.GRINDER:
			impact *= 1.22
		if best.skills.role == Role.GRINDER:
			impact *= 0.65
		best.velocity += normal * impact
		s.velocity -= normal * impact * 0.55
		bump_dir = Vector2(normal.x, normal.z)
		best.skills.bump_dir = Vector2(normal.x, normal.z)
		best.skills.bumped = 0.28
		s.body_bumped.emit(best, impact)
		if best.is_human:
			best.player.rumble(0.3, 0.25, 0.13)
		# Arcade: with enough behind it, they go down and the puck comes free.
		if Arcade.live != null and Arcade.live.body_check(s, best, normal, impact):
			return
		if impact < 2.55:
			return
	if best.puck != null and best._settle_time <= 0:
		best.puck.knock_loose(best.velocity * 0.55 + normal * 1.4, s)
		best.lose_puck(0.48)
		best.stripped.emit(s)
