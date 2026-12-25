class_name LocalRoster
extends RefCounted
## The lobby keeps seats through rematches and cup rounds. Skater bindings
## last only for the current game. Solo uses a single unfiltered seat.
var players: Array[LocalPlayer] = []
var local := false
var pro := false
var solo_role := SkateSkills.Role.TWO_WAY
var capacity := 4
var notice := ""
## Online play: every seat is a person on some machine, and `mine` is which of
## `players` sits at this one.
var online := false
var mine := 0


## True when the seats were filled before the game: shared screen or online.
func seated() -> bool:
	return local or online


## The player at this machine: the first one, except in an online game.
func me() -> LocalPlayer:
	if players.is_empty():
		return null
	return players[clampi(mine, 0, players.size() - 1)]


func in_slot(slot: int) -> LocalPlayer:
	for player in players:
		if player.slot == slot:
			return player
	return null


func find_device(device: int) -> LocalPlayer:
	for player in players:
		if player.device == device:
			return player
	return null


func missing_player() -> LocalPlayer:
	for player in players:
		if player.missing:
			return player
	return null


func count_side(away: bool) -> int:
	var count := 0
	for player in players:
		if player.away == away:
			count += 1
	return count


func join(device: int) -> void:
	notice = ""
	if find_device(device) != null:
		return
	if players.size() >= LocalPlayer.COLORS.size():
		notice = "All four players have joined"
		return
	var used := []
	for player in players:
		used.append(player.slot)
	var slot := 0
	while slot in used:
		slot += 1
	var player := LocalPlayer.new(slot, device, count_side(true) < count_side(false))
	player.role = solo_role
	players.append(player)


func leave(device: int) -> void:
	var player := find_device(device)
	if player != null:
		player.unbind_input()
		players.erase(player)
	notice = ""


func side(device: int, away: bool) -> void:
	var player := find_device(device)
	if player == null or player.away == away:
		return
	if count_side(away) >= capacity:
		notice = "That side is full"
		return
	notice = ""
	player.away = away


## True if a person starts the game on this skater.
func seat_taken(away: bool, index: int) -> bool:
	if not seated():
		return not away and index == 0
	return index < count_side(away)


## Which player starts the game on this skater, or -1 for the computer.
func slot_for(away: bool, index: int) -> int:
	if not seated():
		return 0 if not away and index == 0 else -1
	var seat := 0
	for player in players:
		if player.away == away:
			if seat == index:
				return player.slot
			seat += 1
	return -1


func role_for(away: bool, index: int) -> SkateSkills.Role:
	if not seated() and not away and index == 0:
		return solo_role
	var seat := 0
	for player in players:
		if player.away == away:
			if seat == index:
				return player.role
			seat += 1
	var roles := [SkateSkills.Role.TWO_WAY, SkateSkills.Role.SNIPER, SkateSkills.Role.PLAYMAKER,
		SkateSkills.Role.GRINDER, SkateSkills.Role.SPEEDSTER, SkateSkills.Role.DANGLER]
	return roles[index]


func cycle_role(device: int, step: int) -> void:
	var player := find_device(device)
	if player != null:
		player.role = posmod(player.role + step, SkateSkills.ROLES.size()) as SkateSkills.Role


func start_game() -> void:
	if not seated():
		var solo := LocalPlayer.new()
		solo.role = solo_role
		players.append(solo)
	for player in players:
		# Somebody on another machine keeps the layout they play with there.
		if player.device != LocalPlayer.REMOTE:
			player.pro = pro
		player.seat = -1
		player.bind_input()


func release_skaters() -> void:
	for player in players:
		player.control(null)


func clear() -> void:
	release_skaters()
	for player in players:
		player.unbind_input()
	players.clear()
	local = false
	online = false
	mine = 0
	notice = ""


## Everybody back on their own skater for a face-off. The first one of a game
## hands the skaters out in the order the players are in, which is the order
## the looks were handed out in; after that each player keeps theirs, so one
## who joins a game late, or comes back to it, does not move anybody along.
func line_up(home: Team, away: Team) -> void:
	release_skaters()
	for visitors: bool in [false, true]:
		var team := away if visitors else home
		var taken := {}
		for player in players:
			if player.away != visitors:
				continue
			if player.seat >= 0 and player.seat < team.skaters.size() and not taken.has(player.seat):
				taken[player.seat] = true
			else:
				player.seat = -1
		var next := 0
		for player in players:
			if player.away != visitors:
				continue
			if player.seat < 0:
				while taken.has(next):
					next += 1
				player.seat = next
				taken[next] = true
			if player.seat < team.skaters.size():
				player.control(team.skaters[player.seat])


## True if one of the players on this side lines up on this skater.
func place_taken(away: bool, place: int) -> bool:
	for player in players:
		if player.away == away and player.seat == place:
			return true
	return false


## The first of a side's `count` skaters that no player lines up on. Those in
## `kept` are passed over while there is another to be had.
func free_place(away: bool, count: int, kept: Array = []) -> int:
	var spare := -1
	for place in count:
		if place_taken(away, place):
			continue
		if place not in kept:
			return place
		if spare < 0:
			spare = place
	return spare


func pickup(carrier: Skater) -> void:
	# With multiple people on a team, leave the others in position and
	# transfer the closest teammate's controls only for an unclaimed pickup.
	if carrier.is_human:
		return
	var nearest: LocalPlayer
	var distance := INF
	for player in players:
		var s := player.skater
		if s == null or s.team != carrier.team:
			continue
		var d := s.global_position.distance_squared_to(carrier.global_position)
		if d < distance:
			nearest = player
			distance = d
	if nearest != null:
		nearest.control(carrier)


func switch_from(current: Skater, puck: Puck) -> void:
	if not current.is_human or current.puck != null:
		return
	var nearest: Skater
	var distance := INF
	for mate in current.team.skaters:
		if mate.is_human:
			continue
		var d := mate.global_position.distance_squared_to(puck.global_position)
		if d < distance:
			nearest = mate
			distance = d
	if nearest != null:
		current.player.control(nearest)


func rejoin(device: int) -> bool:
	var player := find_device(device)
	if player == null:
		player = missing_player()
	if player == null or not player.missing:
		return false
	player.device = device
	player.missing = false
	player.bind_input()
	return true


func help_text() -> String:
	var lines := PackedStringArray()
	var controls := Controls.live if Controls.live != null else Controls.new()
	if find_device(LocalPlayer.WASD) != null:
		lines.append("WASD    SHOOT  %s     PASS  %s     FLIP  %s     HUSTLE  %s     STOP  %s" % [
			Controls.name_of(controls.seat_key("shoot")), Controls.name_of(controls.seat_key("pass")),
			Controls.name_of(controls.seat_key("flip")), Controls.name_of(controls.seat_key("hustle")),
			Controls.name_of(controls.seat_key("brake"))])
	if find_device(LocalPlayer.ARROWS) != null:
		lines.append("ARROWS    SHOOT  N     PASS  M     FLIP  ,     HUSTLE  .     STOP  /")
	for player in players:
		if player.device >= 0:
			var on := func(id: String) -> String: return controls.button_name(id)
			if pro:
				lines.append("PAD    SHOOT  %s     PASS  %s     VISION  %s     HUSTLE  %s     STOP  %s" % [
					on.call("x"), on.call("rt"), on.call("lt"), on.call("l3"), on.call("b")])
			else:
				lines.append("PAD    SHOOT  %s     PASS  %s     VISION  %s     HUSTLE  %s     STOP  %s" % [
					on.call("x"), on.call("a"), on.call("l3"), on.call("rt"), on.call("lt")])
			break
	var mute := "V" if find_device(LocalPlayer.ARROWS) != null else "M"
	lines.append("PAUSE  Esc / Start     MUTE  %s     HIDE  %s" % [mute, controls.key_name("toggle_help")])
	return "\n".join(lines)
