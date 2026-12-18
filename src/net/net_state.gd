class_name NetState
extends RefCounted
## How a skater and the puck cross the wire in an online game: written by the
## host from the real thing, read by the other machines and put onto skaters
## that never move themselves. Everything the model, the camera, the sounds and
## the effects read from a skater is here, squeezed into 45 bytes.

const SHOTS := ["", "WRIST", "SNAP", "SLAP", "BACKHAND", "ONE-TIMER", "FLIP", "CANNON"]
## The stride counter runs on for ever, so it is sent as a place in this loop.
const STRIDE_LOOP := TAU * 8.0

const FROZEN := 1 << 0
const CELEBRATING := 1 << 1
const CHARGING := 1 << 2
const HUSTLE := 1 << 3
const BRAKE := 1 << 4
const VISION := 1 << 5
const PROTECT := 1 << 6
const BLOCKING := 1 << 7
const PASS_HELD := 1 << 8
const TIRED := 1 << 9
const SIDE := 1 << 10
const SHOT_SIDE := 1 << 11
const CANNON := 1 << 12
const JETS := 1 << 13
const GHOST := 1 << 14
const RALLY := 1 << 15


class SkaterState:
	var pos := Vector3.ZERO
	var yaw := 0.0
	var vel := Vector3.ZERO
	var stride := 0.0
	var thrust := 0.0
	var scrape := 0.0
	var charge := 0.0
	var deke := 0.0
	var follow := 0.0
	var flags := 0
	var move := 0
	var style := 0
	var progress := 0.0
	var energy := 1.0
	var crossover := 0.0
	var backstride := 0.0
	var lift := 0.0
	var bump := 0.0
	var bumped := 0.0
	var stick_lock := 0.0
	var shot_follow := 0.0
	var pass_follow := 0.0
	var catch_recoil := 0.0
	var pass_load := 0.0
	var shot := 0
	var pass_kind := -1
	var bump_dir := Vector2.ZERO
	var defend := Vector2.ZERO
	var poke := 0.0
	var down := 0.0
	var down_length := 1.0
	var fall := Vector2.ZERO
	var iced := 0.0
	var pose := 0


class PuckState:
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var state := 0
	var carrier := -1
	var blaze := 0.0


## A number off the wire, or `fallback` if what came isn't one. Whole numbers
## come back as int when the fallback is an int.
static func num(value: Variant, fallback: Variant) -> Variant:
	if value is int or value is float:
		if is_nan(value) or is_inf(value):
			return fallback
		return int(value) if fallback is int else float(value)
	return fallback


static func _u8(value: float, top: float) -> int:
	return clampi(roundi(value / top * 255.0), 0, 255)


static func _s8(value: float, top: float) -> int:
	return clampi(roundi(value / top * 127.0), -127, 127)


static func _s16(value: float, scale: float) -> int:
	return clampi(roundi(value * scale), -32767, 32767)


static func write_skater(out: StreamPeerBuffer, s: Skater) -> void:
	var k := s.skills
	out.put_16(_s16(s.global_position.x, 1000.0))
	out.put_16(_s16(s.global_position.z, 1000.0))
	out.put_16(_s16(wrapf(s.yaw, -PI, PI) / PI, 32767.0))
	out.put_16(_s16(s.velocity.x, 500.0))
	out.put_16(_s16(s.velocity.z, 500.0))
	out.put_u16(clampi(roundi(fposmod(s._stride, STRIDE_LOOP) / STRIDE_LOOP * 65535.0), 0, 65535))
	out.put_u8(_u8(s.thrust, 1.0))
	out.put_u8(_u8(s.scrape, 1.0))
	out.put_u8(_u8(s.charge, 1.0))
	out.put_8(_s8(s.deke, 1.0))
	out.put_u8(_u8(s._follow, 1.0))
	var flags := 0
	flags |= FROZEN if s.frozen else 0
	flags |= CELEBRATING if s.celebrating else 0
	flags |= CHARGING if s._charging else 0
	flags |= HUSTLE if s.intent_hustle else 0
	flags |= BRAKE if s.intent_brake else 0
	flags |= VISION if k.vision else 0
	flags |= PROTECT if k.protect else 0
	flags |= BLOCKING if k.blocking else 0
	flags |= PASS_HELD if k.pass_held else 0
	flags |= TIRED if k.tired else 0
	flags |= SIDE if k.side > 0.0 else 0
	flags |= SHOT_SIDE if k.shot_side > 0.0 else 0
	flags |= CANNON if s.cannon > 0.0 else 0
	flags |= JETS if s.jets > 0.0 else 0
	flags |= GHOST if s.ghost > 0.0 else 0
	flags |= RALLY if s.rally > 0.0 else 0
	out.put_u16(flags)
	out.put_u8((int(k.move) & 15) | (posmod(s.celebrate_style, 4) << 4))
	out.put_u8(_u8(k.progress, 1.0))
	out.put_u8(_u8(k.energy, 1.0))
	out.put_8(_s8(k.crossover, 1.0))
	out.put_u8(_u8(k.backstride, 1.0))
	out.put_u8(_u8(k.lift, 0.3))
	out.put_u8(_u8(k.bump, 0.3))
	out.put_u8(_u8(k.bumped, 0.3))
	out.put_u8(_u8(k.stick_lock, 0.4))
	out.put_u8(_u8(k.shot_follow, 1.0))
	out.put_u8(_u8(k.pass_follow, 1.0))
	out.put_u8(_u8(k.catch_recoil, 1.0))
	out.put_u8(_u8(k.pass_load, 1.0))
	out.put_u8(maxi(0, SHOTS.find(k.shot)))
	out.put_8(clampi(k.pass_kind, -1, 3))
	out.put_8(_s8(k.bump_dir.x, 1.0))
	out.put_8(_s8(k.bump_dir.y, 1.0))
	out.put_8(_s8(k.defend.x, 1.0))
	out.put_8(_s8(k.defend.y, 1.0))
	out.put_u8(_u8(s._poke_time, 0.2))
	out.put_u8(_u8(s.down, 4.0))
	out.put_u8(_u8(s.down_length, 4.0))
	out.put_8(_s8(s.fall.x, 1.0))
	out.put_8(_s8(s.fall.y, 1.0))
	out.put_u8(_u8(s.iced, 4.0))
	out.put_u8(s.pose_reset & 255)


static func read_skater(data: StreamPeerBuffer) -> SkaterState:
	var st := SkaterState.new()
	st.pos = Vector3(data.get_16() / 1000.0, 0.0, data.get_16() / 1000.0)
	st.yaw = data.get_16() / 32767.0 * PI
	st.vel = Vector3(data.get_16() / 500.0, 0.0, data.get_16() / 500.0)
	st.stride = data.get_u16() / 65535.0 * STRIDE_LOOP
	st.thrust = data.get_u8() / 255.0
	st.scrape = data.get_u8() / 255.0
	st.charge = data.get_u8() / 255.0
	st.deke = data.get_8() / 127.0
	st.follow = data.get_u8() / 255.0
	st.flags = data.get_u16()
	var packed := data.get_u8()
	st.move = mini(packed & 15, SkateSkills.Move.size() - 1)
	st.style = (packed >> 4) & 3
	st.progress = data.get_u8() / 255.0
	st.energy = data.get_u8() / 255.0
	st.crossover = data.get_8() / 127.0
	st.backstride = data.get_u8() / 255.0
	st.lift = data.get_u8() / 255.0 * 0.3
	st.bump = data.get_u8() / 255.0 * 0.3
	st.bumped = data.get_u8() / 255.0 * 0.3
	st.stick_lock = data.get_u8() / 255.0 * 0.4
	st.shot_follow = data.get_u8() / 255.0
	st.pass_follow = data.get_u8() / 255.0
	st.catch_recoil = data.get_u8() / 255.0
	st.pass_load = data.get_u8() / 255.0
	st.shot = mini(data.get_u8(), SHOTS.size() - 1)
	st.pass_kind = clampi(data.get_8(), -1, 3)
	st.bump_dir = Vector2(data.get_8(), data.get_8()) / 127.0
	st.defend = Vector2(data.get_8(), data.get_8()) / 127.0
	st.poke = data.get_u8() / 255.0 * 0.2
	st.down = data.get_u8() / 255.0 * 4.0
	st.down_length = maxf(0.05, data.get_u8() / 255.0 * 4.0)
	st.fall = Vector2(data.get_8(), data.get_8()) / 127.0
	st.iced = data.get_u8() / 255.0 * 4.0
	st.pose = data.get_u8()
	return st


static func write_puck(out: StreamPeerBuffer, puck: Puck, carrier: int) -> void:
	out.put_float(puck.global_position.x)
	out.put_float(puck.global_position.y)
	out.put_float(puck.global_position.z)
	out.put_16(_s16(puck.velocity.x, 400.0))
	out.put_16(_s16(puck.velocity.y, 400.0))
	out.put_16(_s16(puck.velocity.z, 400.0))
	out.put_u8(puck.state)
	out.put_8(carrier)
	out.put_u8(_u8(puck.blaze, 1.0))


static func read_puck(data: StreamPeerBuffer) -> PuckState:
	var st := PuckState.new()
	st.pos = Vector3(data.get_float(), data.get_float(), data.get_float())
	st.vel = Vector3(data.get_16(), data.get_16(), data.get_16()) / 400.0
	st.state = clampi(data.get_u8(), 0, Puck.State.size() - 1)
	st.carrier = data.get_8()
	st.blaze = data.get_u8() / 255.0
	if not st.pos.is_finite():
		st.pos = Vector3.ZERO
	return st


## Put a skater where the host had them, part way (t) from one snapshot to the
## next. True if this was a jump (a face-off) rather than a move.
static func place(s: Skater, a: SkaterState, b: SkaterState, t: float, dt: float, shown_pose: int) -> bool:
	var jump := a.pose != b.pose
	var st := b if (jump and t >= 1.0) or not jump else a
	if jump:
		t = 0.0
	var from := a if not jump else st
	var pos := from.pos.lerp(st.pos, t)
	var yaw := lerp_angle(from.yaw, st.yaw, t)
	var vel := from.vel.lerp(st.vel, t)
	var jumped := st.pose != shown_pose
	if jumped:
		s.teleport(pos, yaw)
		s.render_offset = Vector3.ZERO
		s.render_turn = 0.0
	else:
		s._prev_pos = s.global_position
		s._prev_yaw = s.yaw
		s._prev_stride = s._stride
		s.global_position = pos
		s.yaw = yaw
		s.rotation.y = yaw
		s.accel = s.accel.lerp((vel - s.velocity) / dt, 1.0 - exp(-12.0 * dt))
	s.velocity = vel
	# Carry on round the stride loop the short way.
	var gap := fposmod(st.stride - from.stride + STRIDE_LOOP * 0.5, STRIDE_LOOP) - STRIDE_LOOP * 0.5
	var want := fposmod(from.stride + gap * t, STRIDE_LOOP)
	var step := fposmod(want - fposmod(s._stride, STRIDE_LOOP) + STRIDE_LOOP * 0.5, STRIDE_LOOP) - STRIDE_LOOP * 0.5
	var before := floori(s._stride / PI)
	s._stride += step
	if jumped:
		s._prev_stride = s._stride
	s.thrust = lerpf(from.thrust, st.thrust, t)
	s.scrape = lerpf(from.scrape, st.scrape, t)
	var k := s.skills
	k.energy = lerpf(from.energy, st.energy, t)
	k.tired = st.flags & TIRED != 0
	k.crossover = lerpf(from.crossover, st.crossover, t)
	k.backstride = lerpf(from.backstride, st.backstride, t)
	k.move = st.move as SkateSkills.Move
	k.progress = lerpf(from.progress, st.progress, t) if from.move == st.move and st.progress >= from.progress else st.progress
	k.side = 1.0 if st.flags & SIDE else -1.0
	k.vision = st.flags & VISION != 0
	k.protect = st.flags & PROTECT != 0
	k.blocking = st.flags & BLOCKING != 0
	s.intent_hustle = st.flags & HUSTLE != 0
	s.intent_brake = st.flags & BRAKE != 0
	s.down = st.down
	s.down_length = st.down_length
	s.iced = st.iced
	s.jets = 1.0 if st.flags & JETS else 0.0
	s.rally = 1.0 if st.flags & RALLY else 0.0
	# A push from each skate, for the sound of it.
	if not jumped and step > 0.0 and floori(s._stride / PI) > before and s.thrust > 0.18 \
			and not s.intent_brake and k.backstride < 0.5 and not s.frozen:
		s.stride_pushed.emit(clampf(s.thrust * (1.25 if s.intent_hustle and not k.tired else 1.0), 0.2, 1.25))
	return jumped


## Everything about a skater that isn't where they are: the stick, the hands,
## what they are in the middle of.
static func pose(s: Skater, a: SkaterState, b: SkaterState, t: float, dt: float) -> void:
	var st := b
	var k := s.skills
	s.frozen = st.flags & FROZEN != 0
	s.celebrating = st.flags & CELEBRATING != 0
	s.celebrate_style = st.style
	s._charging = st.flags & CHARGING != 0
	s.charge = lerpf(a.charge, st.charge, t) if s._charging and a.flags & CHARGING else st.charge
	s.deke = lerpf(a.deke, st.deke, t)
	s._follow = st.follow
	# A predicted skater's own physics sees to these.
	if s.net_mode != Skater.Net.PREDICTED:
		s._windup = lerpf(s._windup, s.charge, 1.0 - exp(-18.0 * dt))
		s._dribble += dt * 10.0 * clampf(s.velocity.length() / 4.0, 0.35, 1.0)
		k.note_time = maxf(0.0, k.note_time - dt)
	s._poke_time = st.poke
	k.pass_held = st.flags & PASS_HELD != 0
	k.pass_load = st.pass_load
	k.shot_side = 1.0 if st.flags & SHOT_SIDE else -1.0
	k.lift = st.lift
	k.bump = st.bump
	k.bumped = st.bumped
	k.stick_lock = st.stick_lock
	k.shot_follow = st.shot_follow
	k.pass_follow = st.pass_follow
	k.catch_recoil = st.catch_recoil
	k.shot = SHOTS[st.shot]
	k.pass_kind = st.pass_kind
	k.bump_dir = st.bump_dir
	k.defend = st.defend
	s.fall = st.fall
	s.cannon = 1.0 if st.flags & CANNON else 0.0
	s.ghost = 1.0 if st.flags & GHOST else 0.0
