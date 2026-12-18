class_name Arcade
extends Node3D
## Arcade rules: big hits, a heat meter for each team, and a special for every
## role. One of these exists only while a game is played by arcade rules. `live`
## is null the rest of the time, and everything arcade in the skater, the puck
## and the computer's play checks it first, so pond rules are left untouched.

## A team's meter just filled.
signal charged(team: Team)
signal special_used(skater: Skater, title: String)
signal big_hit(victim: Skater, by: Skater)
signal cannon_fired(by: Skater)
## Something heavy happened: shake the camera this much, 0..1.
signal thump(amount: float)
## A small bang in the air (fireworks).
signal popped

static var live: Arcade

const FULL := 100.0
## What fills the meter. A team that has just been scored on gets the most.
const HEAT := {"shot": 5.0, "pass": 5.0, "steal": 12.0, "hit": 10.0, "goal": 15.0, "conceded": 35.0}
## Heat a second just for playing.
const TRICKLE := 1.0

## Everybody skates a little quicker, shoots harder and barely tires.
const PACE := 1.06
const SHOT_POWER := 1.1
const DRAIN := 0.3
## A puck leaving the stick this fast trails fire.
const HOT_SHOT := 30.0

## Body checks reach further, and one with this much behind it flattens.
const CHECK_REACH := 1.5
const FLATTEN := 1.55
## How much of the checker's own speed toward them counts.
const RUN_UP := 0.24
const DOWN_SECONDS := 1.3
const STEADY_SECONDS := 1.0

const NAMES := ["COLD SNAP", "CANNON", "RALLY", "JETS", "GHOST", "AVALANCHE"]
const NOTES := [
	"Freezes every opponent close by in a block of ice",
	"The next shot is a rocket that flattens anyone in its way",
	"The whole team gets quicker, with softer hands",
	"A few seconds flat out, bowling over whoever is in the way",
	"Can't be checked, stripped or knocked down",
	"A shockwave that knocks down everyone close",
]
const TINTS := [Color("7fdcff"), Color("ff7a1f"), Color("ffd23e"), Color("42f0ff"), Color("c79bff"), Color("f4fbff")]
const COLD_REACH := 7.5
const COLD_SECONDS := 2.3
const CANNON_SECONDS := 7.0
const CANNON_POWER := 1.5
const RALLY_SECONDS := 6.0
const RALLY_PACE := 1.18
const RALLY_HANDS := 1.4
const JETS_SECONDS := 4.0
const JETS_PACE := 1.42
const GHOST_SECONDS := 5.0
const AVALANCHE_REACH := 5.2

const FIRE := Color("ff7a1f")
const SNOW := Color(0.97, 0.99, 1.0)
const RING_SHADER := preload("res://shaders/arcade_ring.gdshader")

var puck: Puck
var teams: Array[Team] = []
## Set by the match: true only while the puck is live.
var running := false

var _heat := {}   # Team -> 0..FULL
var _rigs := {}   # Skater -> Rig
var _flake: QuadMesh
var _ice_mesh: BoxMesh
var _ice_look: StandardMaterial3D
# Looks only. Kept apart from the game's own dice so effects never change a result.
var _dice := RandomNumberGenerator.new()
## Online: the host calls this with ("burst" / "ring" / "flash", [arguments])
## for every effect, so the other machines can set off the same one.
var relay: Callable


## The extra pieces drawn around one skater.
class Rig:
	var visual: SkaterVisual
	var parts: Array[GeometryInstance3D] = []
	var ice: MeshInstance3D
	var aura: MeshInstance3D
	var sparks: CPUParticles3D
	var ghosted := false
	var iced := false


func _init() -> void:
	name = "Arcade"
	# Pose the fallen after the skaters have posed themselves and before a
	# replay records them.
	process_priority = 10
	# After the skaters and the puck have moved.
	process_physics_priority = 15
	_dice.seed = 1961


func _enter_tree() -> void:
	live = self


func _exit_tree() -> void:
	if live == self:
		live = null


func setup(home: Team, away: Team, the_puck: Puck) -> void:
	teams = [home, away]
	puck = the_puck
	_heat = {home: 0.0, away: 0.0}
	puck.shot.connect(_on_shot)
	_flake = QuadMesh.new()
	_flake.size = Vector2.ONE
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	paint.vertex_color_use_as_albedo = true
	paint.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	paint.billboard_keep_scale = true
	paint.disable_fog = true
	var dot := GradientTexture2D.new()
	dot.width = 32
	dot.height = 32
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(0.5, 0.0)
	var soft := Gradient.new()
	soft.set_color(0, Color.WHITE)
	soft.set_color(1, Color(1, 1, 1, 0))
	soft.add_point(0.55, Color.WHITE)
	dot.gradient = soft
	paint.albedo_texture = dot
	_flake.material = paint
	_ice_mesh = BoxMesh.new()
	_ice_mesh.size = Vector3(1.0, 2.0, 1.0)
	_ice_look = StandardMaterial3D.new()
	_ice_look.albedo_color = Color(0.62, 0.88, 1.0, 0.5)
	_ice_look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_ice_look.roughness = 0.08
	_ice_look.metallic_specular = 0.9
	_ice_look.emission_enabled = true
	_ice_look.emission = Color(0.25, 0.55, 0.8)
	_ice_look.emission_energy_multiplier = 0.5
	_ice_look.cull_mode = BaseMaterial3D.CULL_DISABLED


# ------------------------------------------------------------------------ heat --

func heat(team: Team) -> float:
	return _heat.get(team, 0.0)


func ready(team: Team) -> bool:
	return heat(team) >= FULL


## Online, on a machine that is only drawing the game: what the host says.
func set_heat(team: Team, amount: float) -> void:
	var before: float = _heat.get(team, 0.0)
	_heat[team] = clampf(amount, 0.0, FULL)
	if before < FULL - 0.5 and _heat[team] >= FULL - 0.5:
		charged.emit(team)


func add_heat(team: Team, amount: float) -> void:
	if not _heat.has(team) or amount <= 0.0:
		return
	var before: float = _heat[team]
	_heat[team] = minf(FULL, before + amount)
	if before < FULL and _heat[team] >= FULL:
		charged.emit(team)


func earn(team: Team, what: String) -> void:
	add_heat(team, HEAT[what])


# -------------------------------------------------------------------- specials --

## Fire the skater's special if their team's meter is full.
func use(skater: Skater) -> bool:
	if not running or not ready(skater.team) or skater.frozen or skater.helpless():
		return false
	_heat[skater.team] = 0.0
	var role := skater.skills.role
	var tint: Color = TINTS[role]
	var at := skater.global_position
	match role:
		SkateSkills.Role.TWO_WAY:
			for foe in foes_near(skater, COLD_REACH):
				freeze(foe, skater)
			_ring(at, tint, COLD_REACH, 0.55)
			_burst(at + Vector3.UP * 0.8, tint, 70, 8.0, 0.8, 0.11)
		SkateSkills.Role.SNIPER:
			skater.cannon = CANNON_SECONDS
			_ring(at, tint, 2.2, 0.4)
		SkateSkills.Role.PLAYMAKER:
			for mate in skater.team.skaters:
				mate.rally = RALLY_SECONDS
				mate.skills.energy = 1.0
				mate.skills.tired = false
				_ring(mate.global_position, tint, 1.8, 0.45)
		SkateSkills.Role.SPEEDSTER:
			skater.jets = JETS_SECONDS
			skater.skills.energy = 1.0
			skater.skills.tired = false
			_ring(at, tint, 2.2, 0.4)
		SkateSkills.Role.DANGLER:
			skater.ghost = GHOST_SECONDS
			_ring(at, tint, 2.2, 0.4)
		SkateSkills.Role.GRINDER:
			for foe in foes_near(skater, AVALANCHE_REACH):
				var out := foe.global_position - at
				out.y = 0.0
				out = out.normalized() if out.length() > 0.05 else skater.facing()
				knock_down(foe, skater, out * 8.5, 1.6, false)
			_ring(at, tint, AVALANCHE_REACH, 0.5)
			_burst(at + Vector3.UP * 0.3, SNOW, 110, 9.0, 0.9, 0.16)
			thump.emit(1.0)
	_flash(at, tint, 5.0)
	skater.skills.notify(NAMES[role], 1.3)
	skater.team.count("specials")
	special_used.emit(skater, NAMES[role])
	return true


## Would the computer use this skater's special right now?
func wants(skater: Skater) -> bool:
	if skater.frozen or skater.helpless():
		return false
	var carrier := puck.carrier
	var ours := carrier != null and carrier.team == skater.team
	var at := skater.global_position
	match skater.skills.role:
		SkateSkills.Role.TWO_WAY:
			var near := foes_near(skater, COLD_REACH * 0.85)
			return near.size() >= 2 or (carrier != null and carrier in near)
		SkateSkills.Role.SNIPER:
			# With the puck and close enough to hit the goal.
			return skater.puck != null and at.distance_to(skater.team.target_goal.global_position) < 15.0
		SkateSkills.Role.PLAYMAKER:
			return ours
		SkateSkills.Role.SPEEDSTER:
			if skater.puck != null:
				return at.distance_to(skater.team.target_goal.global_position) > 13.0
			var chase := puck.global_position.distance_to(at)
			return not ours and chase > 5.0 and chase < 18.0
		SkateSkills.Role.DANGLER:
			return skater.puck != null and not foes_near(skater, 3.2).is_empty()
		SkateSkills.Role.GRINDER:
			var near := foes_near(skater, AVALANCHE_REACH * 0.8)
			return near.size() >= 2 or (carrier != null and carrier in near)
	return false


func foes_near(skater: Skater, reach: float) -> Array[Skater]:
	var found: Array[Skater] = []
	for other in Skater.all:
		if other.team != skater.team and other.global_position.distance_to(skater.global_position) < reach:
			found.append(other)
	return found


func freeze(victim: Skater, by: Skater) -> void:
	if victim.frozen or victim.ghost > 0.0 or victim.down > 0.0:
		return
	victim.iced = COLD_SECONDS
	victim.jets = 0.0
	_drop_puck(victim, by, victim.velocity * 0.4, COLD_SECONDS)
	victim.team.count("frozen")


## Put a skater flat on the ice, sliding the way they were shoved. False if
## they can't be knocked down just now.
func knock_down(victim: Skater, by: Skater, shove: Vector3, seconds := DOWN_SECONDS, earned := true) -> bool:
	if victim.frozen or victim.down > 0.0 or victim.ghost > 0.0 or victim.steady > 0.0:
		return false
	shove.y = 0.0
	if victim.iced > 0.0:
		# The ice goes with them.
		victim.iced = 0.0
		_burst(victim.global_position + Vector3.UP, TINTS[0], 40, 6.0, 0.7, 0.13)
	victim.down = seconds
	victim.down_length = seconds
	victim.jets = 0.0
	victim.velocity = (victim.velocity * 0.3 + shove).limit_length(11.0)
	var way := Vector2(shove.x, shove.z)
	victim.fall = way.normalized() if way.length() > 0.05 else Vector2(sin(victim.yaw), cos(victim.yaw)) * -1.0
	_drop_puck(victim, by, shove * 0.45, seconds)
	victim.team.count("knocked_down")
	by.team.count("big_hits")
	if earned:
		earn(by.team, "hit")
		by.skills.notify("BIG HIT", 0.9)
	if victim.is_human:
		victim.player.rumble(0.8, 0.9, 0.3)
	if by.is_human:
		by.player.rumble(0.5, 0.4, 0.15)
	_burst(victim.global_position + Vector3.UP * 0.5, SNOW, 48, 6.5, 0.7, 0.17)
	_ring(victim.global_position, SNOW, 1.9, 0.28)
	big_hit.emit(victim, by)
	thump.emit(0.55)
	return true


## A body check that landed (SkateSkills.contact). True if it flattened them.
func body_check(by: Skater, victim: Skater, normal: Vector3, impact: float) -> bool:
	# Running into them counts as much as the two of them closing: a skater
	# caught from behind at full stride goes down too.
	var drive := maxf(impact, by.velocity.dot(normal) * RUN_UP)
	if drive < FLATTEN:
		return false
	return knock_down(victim, by, normal * (4.0 + minf(drive, 3.0) * 1.5) + by.velocity * 0.25)


## How much quicker this skater is than under pond rules.
func pace(skater: Skater) -> float:
	if skater.jets > 0.0:
		return PACE * JETS_PACE
	if skater.rally > 0.0:
		return PACE * RALLY_PACE
	return PACE


## A loaded cannon has just been let go (Skater.release_shot).
func fire_cannon(by: Skater) -> void:
	puck.blaze = 1.0
	by.team.count("cannons")
	by.skills.notify("CANNON", 1.0)
	_burst(puck.global_position + Vector3.UP * 0.3, FIRE, 46, 7.0, 0.5, 0.14)
	_flash(puck.global_position, FIRE, 6.0)
	cannon_fired.emit(by)
	thump.emit(0.7)


## Fireworks over a goal that was just scored on.
func celebrate(at: Vector3, color: Color) -> void:
	thump.emit(0.5)
	var show := create_tween()
	var shades := [color, Color("ffd23e"), Color.WHITE, color.lightened(0.35), Color("ffd23e")]
	for i in shades.size():
		var where := at + Vector3(-signf(at.x) * _dice.randf_range(0.5, 6.5), _dice.randf_range(2.4, 4.4), _dice.randf_range(-3.5, 4.5))
		show.tween_callback(_firework.bind(where, shades[i]))
		show.tween_interval(0.2)


func _firework(at: Vector3, color: Color) -> void:
	_burst(at, color, 120, 8.5, 1.15, 0.24, 2.5)
	_flash(at, color, 3.0)
	popped.emit()


func _drop_puck(victim: Skater, by: Skater, way: Vector3, recover: float) -> void:
	victim.cancel_charge()
	if victim.puck == null:
		return
	var loose := victim.puck
	loose.knock_loose(way, by)
	victim.lose_puck(recover)
	victim.stripped.emit(by)


func _on_shot(speed: float) -> void:
	puck.blaze = 0.5 if speed >= HOT_SHOT else 0.0


# ------------------------------------------------------------------ every tick --

func _physics_process(dt: float) -> void:
	if not running:
		return
	for team: Team in teams:
		add_heat(team, TRICKLE * dt)
	# Jets bowl people over.
	for skater in Skater.all:
		var speed := skater.velocity.length()
		if skater.jets <= 0.0 or speed < 6.0:
			continue
		for foe in foes_near(skater, 1.05):
			var side := foe.global_position - skater.global_position
			side.y = 0.0
			knock_down(foe, skater, skater.velocity * 0.5 + side.normalized() * 3.0, DOWN_SECONDS, false)
	# A cannon shot goes through anyone on the other side.
	var shooter := puck.last_shooter
	if puck.blaze >= 1.0 and puck.state == Puck.State.FREE and shooter != null and puck.global_position.y < 1.3:
		var at := puck.global_position
		for foe in Skater.all:
			if foe.team == shooter.team:
				continue
			if Vector2(foe.global_position.x - at.x, foe.global_position.z - at.z).length() < 0.85:
				knock_down(foe, shooter, puck.velocity.normalized() * 7.0, 1.5, false)


func _process(_dt: float) -> void:
	for skater in Skater.all:
		var rig := _rig(skater)
		if rig == null:
			continue
		var at := skater.render_position()
		var ghost := skater.ghost > 0.0
		if ghost != rig.ghosted:
			rig.ghosted = ghost
			for part in rig.parts:
				if is_instance_valid(part):
					part.transparency = 0.62 if ghost else 0.0

		var iced := skater.iced > 0.0
		if iced != rig.iced:
			rig.iced = iced
			rig.ice.visible = iced
			if not iced and skater.down <= 0.0:
				# Every machine sees the ice go for itself: not passed on.
				burst(at + Vector3.UP, TINTS[0], 36, 5.0, 0.6, 0.12)
		if iced:
			rig.ice.global_position = at + Vector3.UP * 0.98

		var glow := -1
		if skater.cannon > 0.0:
			glow = SkateSkills.Role.SNIPER
		elif skater.jets > 0.0:
			glow = SkateSkills.Role.SPEEDSTER
		elif skater.ghost > 0.0:
			glow = SkateSkills.Role.DANGLER
		elif skater.rally > 0.0:
			glow = SkateSkills.Role.PLAYMAKER
		rig.aura.visible = glow >= 0 and skater.down <= 0.0
		rig.sparks.emitting = rig.aura.visible and glow != SkateSkills.Role.DANGLER
		if glow >= 0:
			var tint: Color = TINTS[glow]
			var beat := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.012)
			rig.aura.global_position = Vector3(at.x, 0.03, at.z)
			rig.aura.scale = Vector3.ONE * (1.05 + 0.12 * beat)
			(rig.aura.material_override as ShaderMaterial).set_shader_parameter("tint", tint)
			rig.sparks.color = tint
			rig.sparks.global_position = skater.get_blade_position() + Vector3.UP * 0.12 if glow == SkateSkills.Role.SNIPER \
				else at + Vector3.UP * 0.5


func _rig(skater: Skater) -> Rig:
	if _rigs.has(skater):
		return _rigs[skater]
	var visual := skater.get_node_or_null("Visual") as SkaterVisual
	if visual == null:
		return null
	var rig := Rig.new()
	rig.visual = visual
	for node in visual.find_children("*", "GeometryInstance3D", true, false):
		# Name tags and markers keep their own look.
		if node is MeshInstance3D and (node as MeshInstance3D).get_parent() != visual:
			rig.parts.append(node)
	rig.ice = MeshInstance3D.new()
	rig.ice.mesh = _ice_mesh
	rig.ice.material_override = _ice_look
	rig.ice.rotation.y = _dice.randf_range(-0.5, 0.5)
	rig.ice.visible = false
	add_child(rig.ice)
	rig.aura = _ring_mesh(Color.WHITE, 0.34)
	rig.aura.visible = false
	add_child(rig.aura)
	rig.sparks = CPUParticles3D.new()
	rig.sparks.mesh = _flake
	rig.sparks.amount = 34
	rig.sparks.lifetime = 0.5
	rig.sparks.emitting = false
	rig.sparks.direction = Vector3.UP
	rig.sparks.spread = 70.0
	rig.sparks.initial_velocity_min = 0.5
	rig.sparks.initial_velocity_max = 2.2
	rig.sparks.gravity = Vector3(0.0, 1.5, 0.0)
	rig.sparks.scale_amount_min = 0.08
	rig.sparks.scale_amount_max = 0.2
	rig.sparks.color_ramp = _fade()
	add_child(rig.sparks)
	_rigs[skater] = rig
	return rig


# --------------------------------------------------------------------- effects --

func _fade() -> Gradient:
	var ramp := Gradient.new()
	ramp.set_color(0, Color.WHITE)
	ramp.set_color(1, Color(1, 1, 1, 0))
	return ramp


## A puff of bits thrown out from a point, then gone.
func _burst(at: Vector3, color: Color, amount: int, speed: float, life := 0.7, size := 0.1, fall := 9.0) -> void:
	if relay.is_valid():
		relay.call("burst", [at, color, amount, speed, life, size, fall])
	burst(at, color, amount, speed, life, size, fall)


func burst(at: Vector3, color: Color, amount: int, speed: float, life := 0.7, size := 0.1, fall := 9.0) -> void:
	var bits := CPUParticles3D.new()
	bits.mesh = _flake
	bits.one_shot = true
	bits.explosiveness = 0.94
	bits.amount = amount
	bits.lifetime = life
	bits.direction = Vector3.UP
	bits.spread = 180.0
	bits.initial_velocity_min = speed * 0.35
	bits.initial_velocity_max = speed
	bits.damping_min = 1.5
	bits.damping_max = 3.0
	bits.gravity = Vector3(0.0, -fall, 0.0)
	bits.scale_amount_min = size * 0.6
	bits.scale_amount_max = size * 1.6
	bits.color = color
	bits.color_ramp = _fade()
	bits.position = at
	add_child(bits)
	bits.emitting = true
	get_tree().create_timer(life + 0.4, false).timeout.connect(bits.queue_free)


func _ring_mesh(color: Color, width: float) -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = Vector2(2.0, 2.0)
	var look := ShaderMaterial.new()
	look.shader = RING_SHADER
	look.set_shader_parameter("tint", color)
	look.set_shader_parameter("width", width)
	var hoop := MeshInstance3D.new()
	hoop.mesh = plane
	hoop.material_override = look
	hoop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return hoop


## A ring that spreads across the ice out to `reach` metres and fades.
func _ring(at: Vector3, color: Color, reach: float, seconds: float) -> void:
	if relay.is_valid():
		relay.call("ring", [at, color, reach, seconds])
	ring(at, color, reach, seconds)


func ring(at: Vector3, color: Color, reach: float, seconds: float) -> void:
	var hoop := _ring_mesh(color, 0.22)
	hoop.position = Vector3(at.x, 0.04, at.z)
	hoop.scale = Vector3.ONE * 0.3
	add_child(hoop)
	var grow := create_tween()
	grow.set_parallel(true)
	grow.tween_property(hoop, "scale", Vector3.ONE * reach, seconds).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	grow.tween_method(func(v: float) -> void: (hoop.material_override as ShaderMaterial).set_shader_parameter("fade", v), 1.0, 0.0, seconds)
	grow.chain().tween_callback(hoop.queue_free)


func _flash(at: Vector3, color: Color, energy: float) -> void:
	if relay.is_valid():
		relay.call("flash", [at, color, energy])
	flash(at, color, energy)


func flash(at: Vector3, color: Color, energy: float) -> void:
	var lamp := OmniLight3D.new()
	lamp.light_color = color
	lamp.light_energy = energy
	lamp.omni_range = 9.0
	lamp.light_specular = 0.0
	lamp.shadow_enabled = false
	lamp.position = at + Vector3.UP * 1.2
	add_child(lamp)
	var dim := create_tween()
	dim.tween_property(lamp, "light_energy", 0.0, 0.45)
	dim.tween_callback(lamp.queue_free)
