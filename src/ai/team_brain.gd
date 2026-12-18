class_name TeamBrain
extends Node
## Drives every computer-controlled skater on one team.
##
## A few times a second it reads the game (who has the puck, where, the score
## and the clock) and hands each skater a job. Every physics tick it then
## steers each skater toward doing that job by writing the same intent_*
## variables the player's controller writes. It skips whichever skaters people
## are driving, and plays around them.
##
## Two things shape the decisions: `skill` (how sharp the skaters are) and the
## team's TeamStyle (what kind of hockey the club plays).
##
## Pond hockey has no goalie, so one skater normally hangs back near the goal.

enum Job {
	HOLD,      ## Stand at a spot (puck drops).
	CHASE,     ## Go and get a loose puck, or step into a pass.
	CARRY,     ## Has the puck: skate it, pass it or shoot it.
	SUPPORT,   ## Get open for a pass.
	SAFETY,    ## Trail the play as the outlet and the first one back.
	PRESSURE,  ## Go at the puck carrier and take it off them.
	MARK,      ## Stay goal-side of an opponent, stick in the passing lane.
	GUARD,     ## Stand between the puck and our goal. Blocks shots.
	CONTAIN,   ## Back up in front of the carrier, keeping a gap.
	RECEIVE,   ## A pass is on its way to this skater.
}

## How the whole team is playing right now.
enum Plan {
	NORMAL,
	ALL_OUT,    ## Trailing late: nobody stays back.
	LOCK_DOWN,  ## Leading late: extra skater back, no risks.
}

class Order:
	var job := Job.HOLD
	var target := Vector3.ZERO
	var spot := ""             # which support spot this is, so skaters keep theirs
	var mark: Skater           # who a marker is covering
	var decide_at := 0.0       # carrier: earliest time to pass, shoot or deke
	var release_at := -1.0     # carrier: winding up a shot until this time
	var aim := Vector3.ZERO
	var poke_at := 0.0
	var deke_at := 0.0
	var one_timer := false     # receiver: shoot it first touch, at `aim`
	var reading := false       # defender: a shot is being wound up or is on its way
	var will_block := false    # defender: has decided to get in front of this one
	var drift := Vector3.ZERO  # how far off the ideal spot a weaker skater stands
	var drift_at := 0.0

var team: Team
var foes: Team
var puck: Puck
var rink: Rink
## 0..1. Higher reads the play sooner, passes and shoots straighter, and uses
## more of the game: saucers, bank passes, one-timers, stick lifts.
var skill := 0.6
var active := true
## Set by the match while the clock runs.
var seconds_left := INF
var sudden_death := false
var plan := Plan.NORMAL

var _style := TeamStyle.new()
var _orders := {}  # Skater -> Order
var _time := 0.0
var _think_at := 0.0
var _half := Vector2(22.0, 11.0)
var _rng := RandomNumberGenerator.new()


func setup(new_team: Team, new_foes: Team, new_puck: Puck, new_rink: Rink) -> void:
	team = new_team
	foes = new_foes
	puck = new_puck
	rink = new_rink
	_half = rink.half_extents()
	_rng.seed = Skater.sim_rng.randi()
	if team.style != null:
		_style = team.style


func _ready() -> void:
	# Decide before the skaters move.
	process_physics_priority = -20


func _physics_process(dt: float) -> void:
	_time += dt
	if not active or team == null:
		return
	if _time >= _think_at:
		_think_at = _time + 0.12
		_read_game()
		_assign_jobs()
	if Arcade.live != null:
		_use_special()
	for skater in team.skaters:
		if skater.is_human or skater.frozen or skater.helpless():
			continue
		_release_controls(skater)
		if skater.skills.cut_time > 0 and skater.puck == null and puck.last_touch != null and puck.last_touch.team == team:
			_skate_to(skater, _clamp_to_rink(skater.global_position + Vector3(team.attack_dir * 6, 0, 0)), true, 0.25)
			continue
		if skater.puck != null and is_instance_valid(skater.skills.return_to):
			skater.intent_brake = true
			if skater._settle_time <= 0.08:
				var runner := skater.skills.return_to
				skater.skills.return_to = null
				skater.pass_to(runner, 0.44)
			continue
		_drive(skater, _order(skater))


## Arcade: with a full meter, the skater nearest the play whose special would
## help right now uses it. A team with people on it leaves that to them.
func _use_special() -> void:
	var rules := Arcade.live
	if not rules.ready(team):
		return
	var order: Array[Skater] = []
	for skater in team.skaters:
		if skater.is_human:
			return
		order.append(skater)
	var at := puck.global_position
	order.sort_custom(func(a: Skater, b: Skater) -> bool:
		return a.global_position.distance_squared_to(at) < b.global_position.distance_squared_to(at))
	for skater in order:
		if rules.wants(skater) and rules.use(skater):
			return


## Stop steering and let everyone coast (end of the game).
func stand_down() -> void:
	active = false
	for skater in team.skaters:
		if skater.is_human:
			continue
		_release_controls(skater)
		skater.intent_move = Vector2.ZERO
		skater.intent_hustle = false
		skater.intent_brake = false


## The extra controls a brain holds down are let go every tick and pressed
## again only by the job that wants them.
func _release_controls(skater: Skater) -> void:
	skater.skills.vision = false
	skater.skills.blocking = false
	skater.skills.protect = false
	skater.skills.defend = Vector2.ZERO
	skater.stick_input = 0.0


# ------------------------------------------------------------- reading the game --

func _read_game() -> void:
	plan = Plan.NORMAL
	# It takes some hockey sense to play the scoreboard.
	if sudden_death or skill < 0.3:
		return
	var lead := team.score - foes.score
	if lead < 0 and (seconds_left < 45.0 or (lead <= -2 and seconds_left < 80.0)):
		plan = Plan.ALL_OUT
	elif lead > 0 and seconds_left < 40.0:
		plan = Plan.LOCK_DOWN


## How far up the ice a point is for us: negative in our end, positive in theirs.
func _advance_of(p: Vector3) -> float:
	return p.x * team.attack_dir


# ------------------------------------------------------------- handing out jobs --

func _assign_jobs() -> void:
	var carrier := puck.carrier
	if puck.state == Puck.State.HELD or puck.state == Puck.State.BURIED:
		_assign_shape()
	elif carrier != null and carrier.team == team:
		_assign_attack(carrier, false)
	elif carrier != null:
		_assign_defence(carrier)
	else:
		_assign_loose()


## Puck is dead: spread out in a loose diamond on our side of it.
func _assign_shape() -> void:
	var d := team.attack_dir
	var centre := puck.global_position
	var spots: Array[Vector3] = [
		Vector3(centre.x - d * 2.5, 0, centre.z),
		Vector3(centre.x - d * 5.0, 0, centre.z - 5.5),
		Vector3(centre.x - d * 5.0, 0, centre.z + 5.5),
		_guard_spot(),
	]
	_hand_out(team.skaters.duplicate(), spots, ["centre", "left", "right", "back"], Job.SUPPORT)


func _assign_loose() -> void:
	var target := puck.pass_target
	var moving := puck.velocity.length() > 4.0
	# A pass in flight is treated as already belonging to whoever it is for.
	if is_instance_valid(target) and moving and puck.global_position.y < 1.2:
		if target.team == team:
			_assign_attack(target, true)
			return
		# It takes a moment to see that the puck has gone and where to. Until
		# then everyone is still defending the play as it was.
		if puck.pass_age < lerpf(0.5, 0.14, skill):
			return
		_assign_defence(target)
		# Anyone who can get a stick in the lane goes for the pick.
		var thief: Skater = null
		var best := 0.0
		for skater in team.skaters:
			var gain := _pick_chance(skater, target)
			if gain > best:
				best = gain
				thief = skater
		if thief != null:
			_set_job(thief, Job.CHASE, Vector3.ZERO)
		return

	var free: Array = team.skaters.duplicate()
	var ours := puck.reserved_team == null or puck.reserved_team == team
	var point := _intercept_point(null)
	var winning := true
	# A shot coming at our goal: whoever is home stays in front of it and
	# leaves the rebound to someone else.
	var home_goal := team.own_goal.global_position
	var shot_at_us := moving and puck.pass_target == null and is_instance_valid(puck.last_shooter) \
			and puck.last_shooter.team != team and puck.velocity.dot(home_goal - puck.global_position) > 0.0
	if shot_at_us and plan != Plan.ALL_OUT and free.size() > 1:
		var home := _keeper(free)
		free.erase(home)
		_set_job(home, Job.GUARD, _guard_spot())
	if ours:
		# Whoever can get there first goes. If that's a person, the nearest
		# computer skater backs them up from the defensive side instead.
		var chaser := _quickest(free, point, Job.CHASE)
		free.erase(chaser)
		_set_job(chaser, Job.CHASE, Vector3.ZERO)
		var rival := _quickest(foes.skaters, point, Job.HOLD)
		winning = rival == null or _eta(chaser, point) < _eta(rival, point) + 0.35
		if chaser.is_human and not free.is_empty():
			var backup := _nearest(free, puck.global_position)
			free.erase(backup)
			_set_job(backup, Job.SUPPORT, puck.global_position + _toward_own_goal(puck.global_position) * 4.0)
	if plan != Plan.ALL_OUT and not shot_at_us:
		var safety := _keeper(free)
		if safety != null:
			free.erase(safety)
			_set_job(safety, Job.GUARD, _guard_spot())
	var d := team.attack_dir
	var p := puck.global_position
	var spots: Array[Vector3]
	if winning and ours:
		# Expecting to come up with it: one either side ahead, one behind.
		spots = [Vector3(p.x + d * 4.0, 0, p.z - 6.0), Vector3(p.x + d * 4.0, 0, p.z + 6.0),
			Vector3(p.x - d * 5.0, 0, p.z * 0.3)]
	else:
		# Second to it: get on the right side of the puck before it turns over.
		spots = [Vector3(p.x - d * 4.5, 0, p.z * 0.5), Vector3(p.x - d * 7.0, 0, p.z - 5.0),
			Vector3(p.x - d * 7.0, 0, p.z + 5.0)]
	_hand_out(free, spots, ["left", "right", "back"], Job.SUPPORT)


## We have it (or a pass is about to arrive). Everyone else gives the carrier
## options: someone at the net, someone wide, someone behind.
func _assign_attack(carrier: Skater, incoming: bool) -> void:
	var free: Array = team.skaters.duplicate()
	free.erase(carrier)
	_set_job(carrier, Job.RECEIVE if incoming else Job.CARRY, Vector3.ZERO)

	var d := team.attack_dir
	var p := carrier.global_position
	var goal := team.target_goal.global_position
	var adv := _advance_of(p)
	var weak := -1.0 if p.z > 0.0 else 1.0   # the side of the ice away from the puck

	if plan == Plan.LOCK_DOWN:
		var keeper := _keeper(free)
		if keeper != null:
			free.erase(keeper)
			_set_job(keeper, Job.GUARD, _guard_spot())
	if plan != Plan.ALL_OUT:
		# One trails the play: the pass back if the carrier is in trouble,
		# and the first skater home if it turns over.
		var safety := _keeper(free)
		if safety != null:
			free.erase(safety)
			var depth := lerpf(0.72, 0.42, _style.caution)
			var back_x := lerpf(team.own_goal.global_position.x, p.x, depth)
			back_x = d * minf(_advance_of(Vector3(back_x, 0, 0)), adv - 5.0)
			_set_job(safety, Job.SAFETY, _clamp_to_rink(Vector3(back_x, 0, -p.z * 0.3)))

	var spots: Array[Vector3]
	var names: Array
	if adv < -6.0:
		# Breaking out of our end: an outlet up the near bank, a stretch
		# skater through the middle, and one filling in behind them.
		var stretch := lerpf(1.0, 7.0, _style.tempo)
		spots = [Vector3(p.x + d * 7.0, 0, -weak * 8.0), Vector3(d * stretch, 0, weak * 4.5),
			Vector3(p.x + d * 3.5, 0, weak * 3.0)]
		names = ["wing", "net", "high"]
	elif adv < 7.5:
		# On the rush: fill three lanes. One wide, one driving the middle,
		# one trailing for the drop pass.
		var drive_x := d * minf(adv + 9.0, _advance_of(goal) - 4.0)
		spots = [Vector3(p.x + d * 6.0, 0, weak * 6.5), Vector3(drive_x, 0, weak * 1.6),
			Vector3(p.x - d * 4.0, 0, weak * 2.5)]
		names = ["wing", "net", "high"]
	else:
		# Set up in their end: far post, high slot, and the near half-wall.
		spots = [Vector3(goal.x - d * 3.2, 0, weak * 2.7), Vector3(goal.x - d * 9.5, 0, weak * 1.2),
			Vector3(goal.x - d * 11.5, 0, -weak * 5.5)]
		names = ["net", "high", "wing"]
		# Teams that move the puck swap the net and slot skaters every few
		# seconds, which drags their markers around.
		if _style.passing > 0.6 and int(_time / 3.2) % 2 == 1:
			names = ["high", "net", "wing"]
	for i in spots.size():
		spots[i] = _clamp_to_rink(spots[i])
	_hand_out(free, spots, names, Job.SUPPORT)
	# Now that everyone knows their spot, shuffle to where the pass can get through.
	for skater: Skater in free:
		var order := _order(skater)
		if order.job == Job.SUPPORT:
			order.target = _open_spot(skater, order, p)


func _assign_defence(carrier: Skater) -> void:
	var free: Array = team.skaters.duplicate()
	var p := carrier.global_position
	var their_end := _advance_of(p) > 6.0   # the puck is a long way from our goal
	var our_goal := team.own_goal.global_position

	# Somebody is always home first. The last skater back never leaves to
	# chase: they come out on their own if the carrier walks in alone.
	var all_up := plan == Plan.ALL_OUT and their_end
	if not all_up and free.size() > 1:
		var home := _keeper(free)
		free.erase(home)
		_set_job(home, Job.GUARD, _guard_spot())

	# The quickest of the rest goes at the carrier. If a person is nearest and
	# close, that's their job, and the computer covers behind them.
	var presser := _quickest(free, p, Job.PRESSURE)
	free.erase(presser)
	var sit_back := their_end and _style.forecheck < 0.25 and plan != Plan.ALL_OUT
	_set_job(presser, Job.CONTAIN if sit_back or (plan == Plan.LOCK_DOWN and their_end) else Job.PRESSURE, Vector3.ZERO)
	var second := false
	if presser.is_human and presser.global_position.distance_to(p) > 7.0:
		second = true
	elif plan == Plan.ALL_OUT:
		second = true
	elif plan == Plan.NORMAL and _style.forecheck > 0.7 and _advance_of(p) > 3.0:
		second = true
	if second and not free.is_empty():
		var helper := _quickest(free, p, Job.PRESSURE)
		free.erase(helper)
		_set_job(helper, Job.PRESSURE, Vector3.ZERO)

	if all_up and not free.is_empty():
		# Nothing to protect: the last skater comes up to hold the middle.
		var last := _keeper(free)
		free.erase(last)
		_set_job(last, Job.CONTAIN, Vector3.ZERO)
	# Protecting a lead, and careful teams all the time once the puck is in
	# their half: a second skater drops into the slot in front of the guard.
	var pack_it_in := plan == Plan.LOCK_DOWN or (_style.caution > 0.7 and plan == Plan.NORMAL and _advance_of(p) < -5.0)
	if pack_it_in and free.size() > 1:
		var slot := _nearest(free, our_goal)
		free.erase(slot)
		_set_job(slot, Job.CONTAIN, Vector3.ZERO)

	# Everyone else picks up the most dangerous opponent without the puck.
	var threats: Array = foes.skaters.duplicate()
	threats.erase(carrier)
	threats.sort_custom(func(a: Skater, b: Skater) -> bool:
		return a.global_position.distance_squared_to(our_goal) < b.global_position.distance_squared_to(our_goal))
	for threat: Skater in threats:
		if free.is_empty():
			break
		# Stay with the same check where possible. Switching leaves someone open.
		var marker: Skater = null
		var best := INF
		for skater: Skater in free:
			var cost := skater.global_position.distance_to(threat.global_position)
			if _order(skater).mark == threat and _order(skater).job == Job.MARK:
				cost -= 2.5
			if cost < best:
				best = cost
				marker = skater
		free.erase(marker)
		_set_job(marker, Job.MARK, _mark_spot(threat))
		_order(marker).mark = threat
	for skater: Skater in free:
		_set_job(skater, Job.CONTAIN, Vector3.ZERO)


## Give each remaining skater a spot: the nearest one, with a preference for
## the spot they already had so two skaters never swap back and forth.
func _hand_out(free: Array, spots: Array[Vector3], names: Array, job: Job) -> void:
	var open: Array = range(spots.size())
	for skater: Skater in free:
		if open.is_empty():
			_set_job(skater, job, _clamp_to_rink(skater.global_position))
			continue
		var order := _order(skater)
		var pick: int = open[0]
		var best := INF
		for i: int in open:
			var cost := skater.global_position.distance_to(spots[i])
			if order.job == job and order.spot == names[i]:
				cost -= 3.0
			if cost < best:
				best = cost
				pick = i
		open.erase(pick)
		_set_job(skater, job, _clamp_to_rink(spots[pick]))
		order.spot = names[pick]


func _set_job(skater: Skater, job: Job, target: Vector3) -> void:
	var order := _order(skater)
	if order.job != job:
		order.release_at = -1.0
		order.spot = ""
		order.mark = null
		if job != Job.RECEIVE:
			order.one_timer = false
		if job == Job.CARRY:
			# A beat to get their head up before doing anything clever with it.
			order.decide_at = _time + lerpf(0.55, 0.16, skill)
	# Weaker skaters are a stride or two out of position.
	if _time >= order.drift_at:
		order.drift_at = _time + _rng.randf_range(1.5, 3.0)
		var loose := lerpf(2.4, 0.0, smoothstep(0.1, 0.8, skill))
		order.drift = Vector3(_rng.randf_range(-loose, loose), 0, _rng.randf_range(-loose, loose))
	# A checker works out their own route every tick. Don't wipe it here.
	if job != Job.PRESSURE or order.job != job:
		order.target = target
	order.job = job
	if job in [Job.SUPPORT, Job.MARK, Job.SAFETY]:
		order.target = _clamp_to_rink(target + order.drift)


func _order(skater: Skater) -> Order:
	if not _orders.has(skater):
		_orders[skater] = Order.new()
	return _orders[skater]


## What a skater is doing right now. For tests and tools.
func job_of(skater: Skater) -> Job:
	return _order(skater).job


# ------------------------------------------------------------------ doing the job --

func _drive(skater: Skater, order: Order) -> void:
	skater.intent_brake = false
	skater.intent_look = _flat(puck.global_position - skater.global_position)
	match order.job:
		Job.CHASE:
			_skate_to(skater, _intercept_point(skater), true, 0.0)
		Job.RECEIVE:
			_receive(skater, order)
		Job.CARRY:
			_carry(skater, order)
		Job.PRESSURE:
			_pressure(skater, order)
		Job.CONTAIN:
			_contain(skater, order)
		Job.GUARD:
			_guard(skater, order)
		Job.MARK:
			_mark(skater, order)
		Job.HOLD:
			skater.intent_move = Vector2.ZERO
			skater.intent_hustle = false
		_:
			var dist := skater.global_position.distance_to(order.target)
			_skate_to(skater, order.target, dist > lerpf(9.0, 5.0, _style.tempo), 0.8)


func _receive(skater: Skater, order: Order) -> void:
	if puck.state != Puck.State.FREE:
		return
	var p := puck.global_position
	var away := p.distance_to(skater.global_position)
	var flat_velocity := Vector3(puck.velocity.x, 0.0, puck.velocity.z)
	var pace := flat_velocity.length()
	var spot := _intercept_point(skater)
	var coming := pace > 1.0 and (skater.global_position - p).dot(flat_velocity) > 0.0
	if coming and p.y < 0.25:
		# Get to the puck's line a step further on and wait there with the
		# stick down. Charging at a hard pass only bounces it off the blade.
		var dir := flat_velocity / pace
		var along := (skater.global_position - p).dot(dir)
		spot = _clamp_to_rink(p + dir * (along + 0.4))
	_skate_to(skater, spot, false, 0.3 if coming else 0.0)
	if order.one_timer and away < 4.5:
		# Open up to the goal and let it go first touch.
		skater.intent_move = Vector2(order.aim.x, order.aim.z)
		skater.intent_brake = false
		skater.skills.queued = "shot"
		skater.skills.queue_time = 0.3


func _carry(skater: Skater, order: Order) -> void:
	if skater.puck == null:
		return
	var pos := skater.global_position
	var from := puck.global_position
	var goal := team.target_goal
	var normal := goal.front_normal()
	var threat := _nearest(foes.skaters, pos)
	var heat := INF if threat == null else threat.global_position.distance_to(pos)
	var right := skater.facing().cross(Vector3.UP)
	# Under pressure: someone is on them, or will be in under half a second.
	var pressed := heat < 2.8
	if threat != null and not pressed and heat < 7.0:
		var closing := (threat.velocity - skater.velocity).dot((pos - threat.global_position) / heat)
		pressed = closing > 1.0 and (heat - 1.8) / closing < lerpf(0.25, 0.55, skill)

	# Hands: keep the puck on the far side of the nearest stick.
	if threat != null and heat < 3.4 and skill > 0.3 and not skater.is_charging():
		var on_right := signf((threat.global_position - pos).dot(right))
		skater.stick_input = -on_right * smoothstep(3.4, 1.8, heat)
		# Pinned with someone on their back: shield it.
		var behind := (threat.global_position - pos).dot(skater.facing()) < 0.0
		skater.skills.protect = behind and heat < 1.7 and skater.velocity.length() < 5.0

	# Arcade: a loaded cannon is for shooting, from anywhere with a look at the
	# goal, and before it runs out.
	if skater.cannon > 0.0 and order.release_at < 0.0:
		var shot := _best_shot(from)
		if float(shot.quality) > 0.0 or skater.cannon < 3.0:
			var at: Vector3 = shot.mouth
			if float(shot.quality) <= 0.0:
				at = goal.mouth_targets()[0 if pos.z > 0.0 else 1]
			order.aim = (at - from).normalized()
			order.aim.y = 0.0
			order.release_at = _time + 0.22
			skater.begin_charge()
			return

	# Mid wind-up: hold the aim, then let it go.
	if order.release_at >= 0.0:
		skater.intent_move = Vector2(order.aim.x, order.aim.z)
		skater.intent_hustle = false
		if _time >= order.release_at:
			skater.release_shot()
			order.release_at = -1.0
			order.decide_at = _time + 0.4
		return

	if _time >= order.decide_at:
		order.decide_at = _time + 0.2
		var look := _best_shot(from)
		var quality: float = look.quality
		# How good a look this team needs before it pulls the trigger.
		var need := lerpf(0.42, 0.12, _style.shooting)
		if plan == Plan.ALL_OUT:
			need *= 0.6
		elif plan == Plan.LOCK_DOWN:
			need *= 1.5
		if heat < 2.2:
			need *= 0.75
		var option := _best_pass(skater, heat)
		var mate: Skater = option.mate
		# A teammate with a much better look gets the puck instead.
		var better: bool = mate != null and float(option.quality) > quality + lerpf(0.4, 0.12, _style.passing)
		if quality > need and not better:
			var mouth: Vector3 = look.mouth
			var dist := from.distance_to(mouth)
			var miss := _rng.randfn(0.0, lerpf(0.11, 0.02, skill))
			order.aim = ((mouth - from).normalized()).rotated(Vector3.UP, miss)
			order.release_at = _time + lerpf(0.18, 0.5, clampf(dist / _shot_range(), 0.0, 1.0))
			if heat < 2.0:
				# No time for a wind-up with someone on top of them.
				order.release_at = _time + 0.1
			skater.begin_charge()
			return

		if mate != null:
			# How good a pass has to be. Pressure, a passing team, or a
			# teammate in a scoring spot all make it an easier choice.
			var bar := lerpf(3.2, 1.2, _style.passing)
			if pressed:
				bar -= 1.3
			if better:
				bar -= 1.5
			if float(option.score) > bar:
				_make_pass(skater, option)
				order.decide_at = _time + 0.5
				return

		# A defender square in front and closing: try to go through them.
		if threat != null and heat < 2.6 and _time >= order.deke_at:
			var ahead := (threat.global_position - pos).normalized().dot(skater.facing()) > 0.6
			if ahead and _rng.randf() < _style.flair * lerpf(0.15, 0.75, skill):
				order.deke_at = _time + 2.5
				_deke(skater, threat, right)
				return

	# Otherwise carry it, going around defenders.
	var spot := goal.global_position + normal * 6.5
	spot.z = clampf(pos.z, -4.0, 4.0)
	if plan == Plan.LOCK_DOWN:
		# Kill the clock in the corner furthest from trouble.
		spot = Vector3(team.attack_dir * (_half.x - 6.0), 0, signf(pos.z + 0.01) * (_half.y - 3.5))
	var dir := (_around_goals(pos, spot) - pos)
	dir.y = 0.0
	dir = dir.normalized()
	var side := dir.cross(Vector3.UP)
	for foe in foes.skaters:
		var to := foe.global_position - pos
		var dist := to.length()
		if dist < 4.5 and dist > 0.01 and (to / dist).dot(dir) > 0.3:
			var which := -signf(to.dot(side))
			if which == 0.0:
				which = 1.0
			dir += side * which * (1.0 - dist / 4.5) * 1.5
	dir = _steer_off_banks(pos, dir.normalized())
	skater.intent_move = Vector2(dir.x, dir.z)
	skater.intent_hustle = _may_hustle(skater, true)


## Try to beat a defender with a move, going away from their stick.
func _deke(skater: Skater, threat: Skater, right: Vector3) -> void:
	var on_right := signf((threat.global_position - skater.global_position).dot(right))
	if on_right == 0.0:
		on_right = 1.0
	# Positive breaks to the skater's left, which is away from a defender on the right.
	skater.deke = on_right
	var moves := [SkateSkills.Move.FAKE, SkateSkills.Move.TOE]
	if skill > 0.55:
		moves.append(SkateSkills.Move.LEGS)
	if skill > 0.8 and skater.velocity.length() < 7.0:
		moves.append(SkateSkills.Move.SPIN)
	skater.skills.start(skater, moves[_rng.randi() % moves.size()])
	if skater.skills.move != SkateSkills.Move.NONE:
		team.count("dekes")


func _make_pass(skater: Skater, option: Dictionary) -> void:
	var mate: Skater = option.mate
	var kind: Skater.Pass = option.kind
	# A quick give-and-go when there is ice to skate into.
	if kind == Skater.Pass.FLAT and _style.passing > 0.55 and skill > 0.45 and not mate.is_human \
			and float(option.dist) < 9.0 and float(option.quality) < 0.25 and _advance_of(skater.global_position) > -4.0 \
			and _rng.randf() < 0.3:
		kind = Skater.Pass.GIVE_GO
	skater.pass_to(mate, 0.25 if kind == Skater.Pass.FLAT else 0.4, kind)
	# Everyone reacts to the pass straight away.
	_think_at = _time
	match kind:
		Skater.Pass.SAUCER: team.count("saucers")
		Skater.Pass.BANK: team.count("banks")
		Skater.Pass.GIVE_GO: team.count("give_and_gos")
	if mate.is_human or kind == Skater.Pass.GIVE_GO:
		return
	# With a look at the goal, the receiver is told to shoot it first touch.
	var order := _order(mate)
	order.one_timer = false
	if float(option.quality) > 0.22 and kind != Skater.Pass.BANK and _rng.randf() < lerpf(0.0, 0.9, skill) * (0.55 + 0.45 * _style.passing):
		var look := _best_shot(mate.global_position + mate.velocity * 0.3)
		if float(look.quality) > 0.15:
			var mouth: Vector3 = look.mouth
			var miss := _rng.randfn(0.0, lerpf(0.16, 0.04, skill))
			order.aim = (mouth - mate.global_position).normalized().rotated(Vector3.UP, miss)
			order.aim.y = 0.0
			order.one_timer = true


func _pressure(skater: Skater, order: Order) -> void:
	var carrier := puck.carrier
	if carrier == null:
		# The puck has just left their stick. Finish the route until the
		# next read of the play.
		if is_instance_valid(puck.pass_target) and puck.pass_target.team != team:
			_skate_to(skater, order.target, true, 0.2)
		else:
			_skate_to(skater, _intercept_point(skater), true, 0.0)
		return
	var p := puck.global_position
	# Come at the puck from our goal's side and from the middle of the ice, so
	# the only way left for the carrier is toward the snowbank.
	var target := p + carrier.velocity * 0.22 + _toward_own_goal(p) * 0.6
	target.z -= signf(p.z) * 0.35
	order.target = target
	_skate_to(skater, target, true, 0.2)
	_active_stick(skater, p, 2.6)
	_check(skater, order, carrier)


## Close enough to do something about the puck carrier: poke, lift or lean.
func _check(skater: Skater, order: Order, carrier: Skater) -> void:
	if _time < order.poke_at or skater.puck != null:
		return
	var p := puck.global_position
	var gap := skater.global_position.distance_to(carrier.global_position)
	var wait := lerpf(2.4, 1.0, skill) + _rng.randf() * 0.6
	# A stick lift takes the shot away from someone winding up.
	if carrier.is_charging() and gap < 1.55 and _rng.randf() < lerpf(0.1, 0.8, skill):
		skater.skills.contact(skater, true)
		if skater.skills.lift > 0.0:
			team.count("lifts")
			order.poke_at = _time + wait
			return
	# Arcade: everybody finishes their checks, and with a run at them.
	if Arcade.live != null and gap < Arcade.CHECK_REACH and skater.velocity.length() > 3.5 and _rng.randf() < 0.3 + _style.physical * 0.5:
		skater.skills.contact(skater, false)
		if skater.skills.bump > 0.0:
			team.count("bumps")
			order.poke_at = _time + wait * 0.6
			return
	# Physical teams finish the check with a shoulder.
	if gap < 1.15 and _rng.randf() < _style.physical * 0.6:
		skater.skills.contact(skater, false)
		if skater.skills.bump > 0.0:
			team.count("bumps")
			order.poke_at = _time + wait
			return
	var blade := skater.get_blade_position()
	var reach := Vector2(blade.x - p.x, blade.z - p.z).length()
	if reach < skater.poke_reach * 1.6 or gap < 1.5:
		skater.poke()
		order.poke_at = _time + wait


## Gap control: back up between the carrier and our goal, facing the play,
## giving ground slowly and closing as they get near the goal.
func _contain(skater: Skater, order: Order) -> void:
	var p := puck.global_position
	var carrier := puck.carrier
	if carrier != null:
		p += carrier.velocity * 0.25
	var home := team.own_goal.global_position
	var to_goal := home - p
	to_goal.y = 0.0
	var room := to_goal.length()
	var gap := clampf(room * 0.34, 2.4, 6.5)
	if _style.forecheck < 0.25 and plan != Plan.LOCK_DOWN:
		# The trap waits in the middle of the ice for them to come.
		gap = maxf(gap, 5.0)
	var spot := _clamp_to_rink(p + to_goal.normalized() * minf(gap, room - 1.2))
	var away := skater.global_position.distance_to(spot)
	skater.skills.vision = away < 4.5
	_skate_to(skater, spot, away > 6.0, 0.35)
	if _block_shot(skater, order, 1.3):
		return
	if carrier != null and carrier.team != team and skater.global_position.distance_to(carrier.global_position) < 2.3:
		_check(skater, order, carrier)


## The last skater back plays like a goalie who is allowed out of the crease:
## on the line between the puck and the goal, down to block when a shot is
## coming, out to challenge when nobody else will.
func _guard(skater: Skater, order: Order) -> void:
	var goal := team.own_goal
	var home := goal.global_position
	var normal := goal.front_normal()
	var p := puck.global_position
	var carrier := puck.carrier
	var danger := p.distance_to(home)
	var out := clampf(danger * 0.2, 1.5, 3.6)
	var line := p - home
	line.y = 0.0
	var spot := home + line.normalized() * out
	# Never drift behind the goal line or wide of the box.
	if (spot - home).dot(normal) < 0.9:
		spot = home + normal * 0.9 + Vector3(0, 0, clampf(p.z - home.z, -1.5, 1.5))
	var away := skater.global_position.distance_to(spot)
	var facing_foe := carrier != null and carrier.team != team
	skater.skills.vision = facing_foe and away < 3.5
	_skate_to(skater, spot, away > 5.0, 0.3)
	if _block_shot(skater, order, 2.2) or not facing_foe:
		return
	# Step out and take the puck if the carrier has walked in alone.
	var close := carrier.global_position.distance_to(skater.global_position)
	var help := INF
	for mate in team.skaters:
		if mate != skater:
			help = minf(help, mate.global_position.distance_to(carrier.global_position))
	# Careful teams wait for the carrier to come to them.
	if danger < lerpf(8.5, 5.0, _style.caution) and help > 2.6 and close < 4.0:
		_skate_to(skater, p + _toward_own_goal(p) * 0.5, false, 0.2)
	if close < 2.3:
		_check(skater, order, carrier)


## Get in front of a shot. Whether a skater commits to one is decided once
## per wind-up: sharper and heavier teams do it more. Returns true while the
## skater is busy with it.
func _block_shot(skater: Skater, order: Order, reach: float) -> bool:
	var home := team.own_goal.global_position
	var p := puck.global_position
	var carrier := puck.carrier
	var winding := carrier != null and carrier.team != team and carrier.is_charging() and p.distance_to(home) < 15.0
	var flat_velocity := Vector3(puck.velocity.x, 0, puck.velocity.z)
	var flying := carrier == null and puck.state == Puck.State.FREE and puck.pass_target == null \
			and is_instance_valid(puck.last_shooter) and puck.last_shooter.team != team \
			and flat_velocity.length() > 9.0 and flat_velocity.dot(home - p) > 0.0
	if not winding and not flying:
		order.reading = false
		return false
	if not order.reading:
		order.reading = true
		order.will_block = _rng.randf() < lerpf(0.0, 0.5, skill) * lerpf(0.8, 1.2, _style.physical)
	if not order.will_block:
		return false
	# Where the puck is going: along its own path once it is away, at the
	# middle of the goal until then.
	var line := flat_velocity.normalized() if flying else (home - p).slide(Vector3.UP).normalized()
	var rel := skater.global_position - p
	var along := rel.dot(line)
	var off := (rel - line * along).length()
	if along < 0.0 or off > reach:
		return false
	skater.skills.blocking = true
	skater.skills.vision = true
	if flying:
		# Slide across into it.
		_skate_to(skater, p + line * along, false, 0.12)
	return true


func _mark(skater: Skater, order: Order) -> void:
	var man := order.mark
	if not is_instance_valid(man):
		_skate_to(skater, order.target, false, 0.8)
		return
	var spot := _clamp_to_rink(_mark_spot(man) + order.drift)
	var away := skater.global_position.distance_to(spot)
	# In position: turn to watch the puck, stick toward the passing lane.
	skater.skills.vision = away < 2.5
	_skate_to(skater, spot, away > 5.0, 0.5)
	if away < 2.5:
		_active_stick(skater, puck.global_position, 30.0)


## The best defenders don't just carry their stick: they point it at the puck,
## which takes away the pass through them and makes the poke check longer.
func _active_stick(skater: Skater, at: Vector3, within: float) -> void:
	if skill < 0.75 or skater.puck != null:
		return
	var to := at - skater.global_position
	to.y = 0.0
	var dist := to.length()
	if dist > 0.4 and dist < within:
		skater.skills.defend = Vector2(to.x, to.z) / dist


## Head for a point, easing off and stopping as it gets there.
func _skate_to(skater: Skater, target: Vector3, hustle: bool, stop_radius: float) -> void:
	var pos := skater.global_position
	var to := _clamp_to_rink(target) - pos
	to.y = 0.0
	var dist := to.length()
	var speed := skater.velocity.length()
	if dist > stop_radius:
		# Go around a goal, not into the back of it.
		var via := _around_goals(pos, pos + to)
		if not via.is_equal_approx(pos + to):
			to = via - pos
			to.y = 0.0
			dist = maxf(to.length(), stop_radius + 0.5)
	if dist <= stop_radius:
		skater.intent_move = Vector2.ZERO
		skater.intent_hustle = false
		skater.intent_brake = speed > 1.5
		return
	var dir := to / dist
	# Don't bunch up with teammates.
	for mate in team.skaters:
		if mate == skater:
			continue
		var away := pos - mate.global_position
		away.y = 0.0
		var gap := away.length()
		if gap < 1.8 and gap > 0.01:
			dir += away / gap * (1.8 - gap) * 0.6
	dir = dir.normalized()
	# Arrive: the closer the target, the slower we want to be going.
	var wanted := 12.0 if stop_radius <= 0.0 else minf(dist * 2.2 + 1.0, 12.0)
	var heading_there := speed > 0.1 and skater.velocity.normalized().dot(dir) > 0.5
	skater.intent_brake = heading_there and speed > wanted * 1.4
	skater.intent_move = Vector2(dir.x, dir.z) if speed < wanted or not heading_there else Vector2.ZERO
	skater.intent_hustle = hustle and dist > 3.0 and _may_hustle(skater, stop_radius <= 0.25)


## Sprinting costs energy. Save the last of it for when it matters.
func _may_hustle(skater: Skater, urgent: bool) -> bool:
	if skater.skills.tired:
		return false
	if plan == Plan.ALL_OUT or urgent:
		return skater.skills.energy > 0.12
	return skater.skills.energy > lerpf(0.6, 0.25, _style.tempo)


# ------------------------------------------------------------------------ helpers --

func _shot_range() -> float:
	return lerpf(8.0, 13.5, skill) * lerpf(0.9, 1.2, _style.shooting)


## The better of the two goal mouths to shoot at from a spot, and how good the
## look is: 0 is no shot, 1 is point blank and square to an open mouth.
func _best_shot(from: Vector3) -> Dictionary:
	var goal := team.target_goal
	var normal := goal.front_normal()
	var reach := _shot_range()
	var best := {"quality": 0.0, "mouth": goal.global_position}
	for mouth in goal.mouth_targets():
		var to := mouth - from
		to.y = 0.0
		var dist := to.length()
		var square := -to.normalized().dot(normal)  # 1 straight on, 0 from the side
		if to.dot(normal) > -0.8 or dist > reach or square < 0.3:
			continue
		# Better shooters see the skater who is about to get in front of it.
		if _lane_blocked(from, mouth, lerpf(0.45, 0.9, skill)):
			continue
		var quality := square * (1.0 - 0.75 * dist / reach)
		if quality > float(best.quality):
			best = {"quality": quality, "mouth": mouth}
	return best


## The best pass on offer: who to, how to get it there, and how good it is.
func _best_pass(from: Skater, heat: float) -> Dictionary:
	var best := {"mate": null, "kind": Skater.Pass.FLAT, "score": -INF, "quality": 0.0, "dist": 0.0}
	var start := puck.global_position
	for mate in team.skaters:
		if mate == from:
			continue
		var mp := mate.global_position
		var dist := start.distance_to(mp)
		if dist < 3.5 or dist > 26.0:
			continue
		var marker := _nearest(foes.skaters, mp)
		var room := 6.0 if marker == null else minf(6.0, marker.global_position.distance_to(mp))
		if room < 1.6:
			continue
		var kind := _pass_kind(start, mate)
		if kind < 0:
			continue
		var advance := (mp.x - from.global_position.x) * team.attack_dir
		# Going backward is for getting out of trouble, not a habit.
		if advance < -2.0 and heat > 3.2 and plan != Plan.LOCK_DOWN:
			continue
		var quality: float = _best_shot(mp + mate.velocity * 0.3).quality
		var score := advance * 0.22 + room * 0.35 + quality * 4.0 - dist * 0.04
		# Anything fancier than tape to tape is harder to handle.
		if kind != Skater.Pass.FLAT:
			score -= 1.4
		if plan == Plan.LOCK_DOWN:
			score -= maxf(0.0, advance) * 0.2
		# Weaker skaters misjudge what is on.
		score += _rng.randfn(0.0, lerpf(1.1, 0.0, skill))
		if score > float(best.score):
			best = {"mate": mate, "kind": kind, "score": score, "quality": quality, "dist": dist}
	return best


## How a pass could reach a teammate: along the ice, lifted over a stick in the
## lane, or off the bank. -1 if there is no way through.
func _pass_kind(start: Vector3, mate: Skater) -> int:
	var dist := start.distance_to(mate.global_position)
	var pace := clampf(9.0 + dist * 0.75, 11.0, 19.0) + 2.0
	# The pass is led, so judge the lane to where the teammate will be.
	var mp := mate.global_position + mate.velocity * minf(1.2, dist / pace) * 0.84
	mp = _clamp_to_rink(mp)
	# A stick already on the puck takes anything that isn't sent away from it.
	var out := mp - start
	out.y = 0.0
	out = out.normalized()
	for foe in foes.skaters:
		var blade := foe.get_blade_position() - start
		blade.y = 0.0
		if (blade - out * clampf(blade.dot(out), 0.0, 2.2)).length() < 1.05:
			return -1
	if _pass_clear(start, mp, pace, 0.0, 1.0):
		return Skater.Pass.FLAT
	# Sloppy skaters throw it into traffic anyway.
	if skill < 0.3 and _rng.randf() < 0.25:
		return Skater.Pass.FLAT
	var edge := _half.y - absf(mp.z)
	# A saucer flies over the middle of the lane, but a stick at either end
	# still gets it. It needs room to land, well inside the snowbank.
	if skill > 0.35 and edge > 2.5 and absf(mp.x) < _half.x - 2.5 and dist > 6.0 \
			and _pass_clear(start, mp, pace, 0.0, 0.2) and _pass_clear(start, mp, pace, 0.72, 1.0):
		return Skater.Pass.SAUCER
	# Off the nearer bank, if both of us are on that side of the ice.
	if skill > 0.5:
		var side := 1.0 if start.z + mp.z >= 0.0 else -1.0
		var wall := side * (_half.y - 0.2)
		var a := absf(wall - start.z)
		var b := absf(wall - mp.z) * 2.3
		if a < 7.0 and absf(wall - mp.z) < 7.0 and a + b > 1.0 and absf(start.x - mp.x) > 6.0:
			var bounce := Vector3(lerpf(start.x, mp.x, a / (a + b)), 0, wall)
			if _pass_clear(start, bounce, 22.0, 0.0, 1.0) and _pass_clear(bounce, mp, 14.0, 0.0, 1.0):
				return Skater.Pass.BANK
	return -1


## True if a pass from a to b at `pace` gets there before any opponent can get
## a stick on it. The further along the lane, the longer they have to step in.
## `from_t` and `to_t` limit the check to part of the lane (0 is a, 1 is b).
func _pass_clear(a: Vector3, b: Vector3, pace: float, from_t: float, to_t: float) -> bool:
	var ab := b - a
	ab.y = 0.0
	var length := ab.length()
	if length < 0.1:
		return true
	var dir := ab / length
	# How well this team reads a lane. Weak skaters only see what is in the way now.
	var read := lerpf(0.45, 1.0, skill)
	for foe in foes.skaters:
		var ap := foe.global_position - a
		ap.y = 0.0
		var along := clampf(ap.dot(dir), 0.0, length)
		var t := along / length
		if t < from_t or t > to_t:
			continue
		var off := (ap - dir * along).length()
		# A stick reaches about a metre and a half; after that they have to skate,
		# and what they are already doing counts.
		var closing := maxf(0.0, -foe.velocity.dot((ap - dir * along).normalized())) if off > 0.05 else 0.0
		var cover := 1.5 + (2.6 + closing * 0.6) * (along / pace) * read
		if t > 0.85:
			# At the far end our skater is going to the puck too.
			cover = minf(cover, 1.7)
		if off < cover:
			return false
	return true


## True if an opponent stands within `width` of the straight line from a to b.
## `from_t` and `to_t` limit the check to part of the line (0 is a, 1 is b).
func _lane_blocked(a: Vector3, b: Vector3, width: float, from_t := 0.04, to_t := 0.97) -> bool:
	var ab := b - a
	ab.y = 0.0
	var length_sq := ab.length_squared()
	if length_sq < 0.01:
		return false
	for foe in foes.skaters:
		var ap := foe.global_position - a
		ap.y = 0.0
		var t := ap.dot(ab) / length_sq
		if t < from_t or t > to_t:
			continue
		if (ap - ab * t).length() < width:
			return true
	return false


## Look around a support spot for somewhere nearby that is open: away from
## defenders, with a clear lane back to the puck, and for the net and slot
## skaters a look at the goal.
func _open_spot(skater: Skater, order: Order, from: Vector3) -> Vector3:
	var base := order.target
	var best := base
	var best_score := -INF
	var shooter := order.spot == "net" or order.spot == "high"
	for i in 7:
		var spot := base
		if i > 0:
			var angle := TAU * i / 6.0 + _time * 0.2
			spot = _clamp_to_rink(base + Vector3(cos(angle), 0, sin(angle)) * 2.3)
		var marker := _nearest(foes.skaters, spot)
		var room := 5.0 if marker == null else minf(5.0, marker.global_position.distance_to(spot))
		var score := room * 0.5 - spot.distance_to(base) * 0.25
		if _pass_clear(from, spot, 16.0, 0.0, 1.0):
			score += 2.0
		if shooter:
			score += float(_best_shot(spot).quality) * 2.0
		# Stay put unless somewhere else is clearly better.
		score -= spot.distance_to(skater.global_position) * 0.12
		if score > best_score:
			best_score = score
			best = spot
	return best


## Where a marker should stand to cover an opponent: goal-side of them and a
## step toward the puck, in the passing lane. A check far from our goal is
## covered loosely, from the slot.
func _mark_spot(man: Skater) -> Vector3:
	var tp := man.global_position + man.velocity * 0.2
	var our_goal := team.own_goal.global_position
	var spot := tp + (our_goal - tp).normalized() * 1.6 + (puck.global_position - tp).normalized() * 0.8
	var far := smoothstep(14.0, 26.0, tp.distance_to(our_goal))
	return spot.lerp(our_goal + team.own_goal.front_normal() * 7.0, far * 0.45)


## How worthwhile it is for a skater to jump a pass meant for `target`.
## Zero or less means leave it.
func _pick_chance(skater: Skater, target: Skater) -> float:
	if skater.is_human:
		return 0.0
	var p := puck.global_position
	var v := Vector3(puck.velocity.x, 0, puck.velocity.z)
	var pace := v.length()
	if pace < 4.0 or puck.global_position.y > 0.3 or skill < 0.3:
		return 0.0
	var dir := v / pace
	var rel := skater.global_position - p
	var along := rel.dot(dir)
	var total := (target.global_position - p).dot(dir)
	if along < 1.0 or along > total - 0.5:
		return 0.0
	var off := (rel - dir * along).length()
	# Can the skater get to the lane before the puck gets to that point?
	var puck_time := along / pace
	var our_time := maxf(0.0, off - skater.pickup_radius) / 7.0
	if our_time > puck_time * lerpf(0.7, 1.15, skill):
		return 0.0
	return 3.0 - off


## Where a loose puck will be by the time a skater could reach it. For a puck
## that is really travelling, that is the nearest point on its path.
func _intercept_point(skater: Skater) -> Vector3:
	var p := puck.global_position
	var flat_velocity := Vector3(puck.velocity.x, 0.0, puck.velocity.z)
	var pace := flat_velocity.length()
	# A puck in the air can't be played until it comes down: go to where it lands.
	if p.y > 0.25 or puck.velocity.y > 1.0:
		var vy := puck.velocity.y
		var air := (vy + sqrt(vy * vy + 2.0 * puck.gravity * maxf(0.0, p.y))) / puck.gravity
		return _clamp_to_rink(p + flat_velocity * (air + 0.06))
	if skater != null and pace > 6.0:
		var dir := flat_velocity / pace
		var along := (skater.global_position - p).dot(dir)
		if along > 0.5:
			return _clamp_to_rink(p + dir * (along + 0.3))
	var lead := 0.35
	if skater != null:
		lead = clampf(skater.global_position.distance_to(p) / 10.0, 0.0, 0.9)
	return _clamp_to_rink(p + flat_velocity * lead)


## Rough seconds for a skater to reach a point, allowing for which way they
## are already going.
func _eta(skater: Skater, point: Vector3) -> float:
	var to := point - skater.global_position
	to.y = 0.0
	var dist := to.length()
	if dist < 0.05:
		return 0.0
	var closing := skater.velocity.dot(to / dist)
	return dist / 8.5 - closing * 0.07 + (1.0 - skater.facing().dot(to / dist)) * 0.12


## Whoever can get to a point soonest. The skater already doing `job` keeps
## it unless someone else is clearly better placed.
func _quickest(group: Array, point: Vector3, job: Job) -> Skater:
	var best: Skater = null
	var best_time := INF
	for skater: Skater in group:
		var time := _eta(skater, point)
		if job != Job.HOLD and skater.team == team and _order(skater).job == job:
			time -= 0.25
		if time < best_time:
			best_time = time
			best = skater
	return best


## Who stays back. The current last skater back keeps the job.
func _keeper(group: Array) -> Skater:
	var home := team.own_goal.global_position
	var best: Skater = null
	var best_dist := INF
	for skater: Skater in group:
		var dist := skater.global_position.distance_to(home)
		if _order(skater).job in [Job.GUARD, Job.SAFETY]:
			dist -= 4.0
		# Leave a person free to play. A computer skater minds the goal.
		if skater.is_human:
			dist += 6.0
		if dist < best_dist:
			best_dist = dist
			best = skater
	return best


## The spot the stay-back skater holds: out front of our goal, shaded toward the puck.
func _guard_spot() -> Vector3:
	var goal := team.own_goal
	var front := goal.global_position + goal.front_normal() * 2.2
	front.z = clampf(puck.global_position.z * 0.3, -1.3, 1.3)
	return front


## The next point to head for on the way to `target`. The goals are low wooden
## boxes that skaters can't go through, so a trip that would cross one is sent
## by its nearest corner instead.
func _around_goals(pos: Vector3, target: Vector3) -> Vector3:
	for goal in rink.goals:
		var centre := goal.global_position - goal.front_normal() * Goal.DEPTH * 0.5
		var hx := Goal.DEPTH * 0.5 + 0.55
		var hz := Goal.WIDTH * 0.5 + 0.55
		var rel := pos - centre
		var end := target - centre
		# A puck lying against the wood is still reachable from its own side.
		if absf(end.x) < hx and absf(end.z) < hz:
			hx -= 0.4
			hz -= 0.4
		if absf(rel.x) < hx and absf(rel.z) < hz:
			# Jammed against it: back straight out first.
			var out := Vector3(signf(rel.x), 0, 0) if hx - absf(rel.x) < hz - absf(rel.z) else Vector3(0, 0, signf(rel.z))
			if _crosses_box(pos + out * 1.2, target, centre, hx, hz):
				return pos + out * 1.2
			continue
		if not _crosses_box(pos, target, centre, hx, hz):
			continue
		var best := target
		var shortest := INF
		for sx: float in [-1.0, 1.0]:
			for sz: float in [-1.0, 1.0]:
				var corner := centre + Vector3(sx * (hx + 0.45), 0, sz * (hz + 0.45))
				if _crosses_box(pos, corner, centre, hx, hz):
					continue
				var trip := pos.distance_to(corner) + corner.distance_to(target)
				if trip < shortest:
					shortest = trip
					best = corner
		return best
	return target


## True if the straight line from a to b passes through a box on the ice.
func _crosses_box(a: Vector3, b: Vector3, centre: Vector3, hx: float, hz: float) -> bool:
	var t0 := 0.0
	var t1 := 1.0
	for axis in 2:
		var from := (a.x - centre.x) if axis == 0 else (a.z - centre.z)
		var delta := (b.x - a.x) if axis == 0 else (b.z - a.z)
		var half := hx if axis == 0 else hz
		if absf(delta) < 0.0001:
			if absf(from) >= half:
				return false
			continue
		var near := (-half - from) / delta
		var far := (half - from) / delta
		t0 = maxf(t0, minf(near, far))
		t1 = minf(t1, maxf(near, far))
		if t0 > t1:
			return false
	return true


func _toward_own_goal(from: Vector3) -> Vector3:
	var to := team.own_goal.global_position - from
	to.y = 0.0
	return to.normalized() if to.length_squared() > 0.01 else Vector3.ZERO


func _steer_off_banks(pos: Vector3, dir: Vector3) -> Vector3:
	var margin := 1.6
	if absf(pos.x) > _half.x - margin and signf(dir.x) == signf(pos.x):
		dir.x *= 0.2
	if absf(pos.z) > _half.y - margin and signf(dir.z) == signf(pos.z):
		dir.z *= 0.2
	return dir.normalized() if dir.length_squared() > 0.001 else dir


func _clamp_to_rink(p: Vector3) -> Vector3:
	return Vector3(
		clampf(p.x, -_half.x + 1.0, _half.x - 1.0), 0.0,
		clampf(p.z, -_half.y + 1.0, _half.y - 1.0))


func _nearest(group: Array, to: Vector3) -> Skater:
	var best: Skater = null
	var best_dist := INF
	for skater: Skater in group:
		var dist := skater.global_position.distance_squared_to(to)
		if dist < best_dist:
			best_dist = dist
			best = skater
	return best


func _flat(v: Vector3) -> Vector2:
	return Vector2(v.x, v.z)
