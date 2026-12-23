class_name NetSession
extends Node
## Online play. One machine hosts and runs the real game exactly as it runs a
## local one. Everybody else sends their controls to the host a tick at a time
## and is sent back, sixty times a second, where everything is. Their machines
## run no game of their own: they draw the host's, a moment late and smoothed
## between snapshots, apart from their own skater, which skates at once from
## their own controls and is steered back to where the host says it is.
##
## Machines talk directly over ENet/UDP whenever routers allow it (coordinated
## via a tiny Cloudflare Worker room + STUN hole punching, with zero open ports
## or UPnP). If a guest's router or hotspot blocks direct UDP, only that guest
## automatically falls back through the same room's WebSocket relay.

## Seats or settings changed: draw the lobby again.
signal lobby_changed
## Couldn't connect, was refused, or the host went away.
signal failed(reason: String)
## Not the host: the host dropped the puck. `def` says who is on the ice.
signal started(def: Dictionary)
## Not the host: the final horn, with the numbers for the results page.
signal ended(result: Dictionary)
## Not the host: the host took everybody back to the lobby.
signal back_to_lobby
signal player_left(slot: int)

enum Role { OFF, HOST, CLIENT }
enum Msg { HELLO, WELCOME, REFUSE, LOBBY, SEAT, START, END, TO_LOBBY, EVENTS, INPUT, SNAP, SKIP, PING, PONG }
## Things that happen once and can't be read off a snapshot.
enum Fx { SOUND, BANNER, TOAST, HIDE_BANNER, BURST, RING, FLASH, SHAKE, NOTE, GOAL, SHOT, RUMBLE, PAUSE, REC }

const VERSION := 1
const PORT := 24642
const BEACON_PORT := 24641
const SEATS := 4
## Default Cloudflare Worker room service URL (overridable via --relay=).
const DEFAULT_RELAY_URL := "wss://warming-house-hockey-online.marluni.com"
const PUNCH_TIMEOUT := 2.4
var _punch_bytes := PackedByteArray([0x50, 0x48, 0x43, 0x50])
## A snapshot every this many physics ticks.
const SNAP_EVERY := 2
const UNRELIABLE := MultiplayerPeer.TRANSFER_MODE_UNRELIABLE
const RELIABLE := MultiplayerPeer.TRANSFER_MODE_RELIABLE
## Nothing bigger than this is read.
const BIGGEST := 60000

var game: PondMatch
var role := Role.OFF
## Everybody in the lobby: {slot, peer, away, role, look, pro, ping}. The host
## is always slot 0.
var seats: Array = []
## What the host has picked: {home, away, home_name, away_name, pond,
## pond_name, rules, level}.
var settings := {}
var my_slot := -1
var in_game := false
var port := PORT
## What friends type to join, and whether it works from outside this network:
## "checking", "open" (online room ready) or "lan" (offline / local network only).
var code := ""
var reach := ""
var address := ""
## Connection transport for display: "direct", "relay", or "".
var via := ""
## Games heard on this network: {address, port, title, players, seen}.
var lan_games: Array = []
## The local player's skater moves at once instead of waiting for the host.
var predict := true
var relay_url := DEFAULT_RELAY_URL
var stun_allowed := true
var force_relay := false
## For trying a bad connection on one desk: delay, wobble and loss each way.
var lag_ms := 0
var jitter_ms := 0
var loss := 0.0
## Round trip to the host in milliseconds, as measured.
var rtt := 0.0
## Counts for the tests and for anyone tuning this.
var stats := {"snaps": 0, "corrections": 0, "jumps": 0, "worst": 0.0, "miss": 0.0, "late": 0, "events": 0}

var _api: SceneMultiplayer
var _peer: ENetMultiplayerPeer
var _joined := false
var _outbox: Array = []
var _inbox: Array = []
var _dice := RandomNumberGenerator.new()
var _hello := {}
## Set while packets are being read: why the session has to end once they are.
var _fail := ""
var _polling := false
var _router_try := 0
var _ping_shared := 0.0
var _waited := 0.0
## Host: machines that have connected and not yet said who they are.
var _strangers := {}
## Not the host: the host has the game paused.
var held := false

# The game in progress.
var tick := 0
var _game_id := 0
var _skaters: Array[Skater] = []
var _pads := {}          # host: slot -> NetPad
var _events: Array = []  # host: waiting to go out
var _notes := {}         # host: skater -> note_time last sent
var _paused_sent := false

# The other machines' view of it.
var _snaps: Array = []
var _offsets: Array[float] = []
var _local_tick := 0
var _play_offset := 0.0
var _have_time := false
var play_tick := 0.0
var _pending: Array = []
var _shown := {}         # skater -> pose counter last drawn
var _mine: Skater
var _seq := 0
var _stepped := -1
var _frames: Array = []
var _hist: Array = []
var _fixed_tick := -1
var _refresh := 0
var _carrying := false
var _carry := Vector3.ZERO
var _handed_back: Skater
var _score := Vector2i(-1, -1)
var _phase := -1
var _ping_in := 0.0

# Finding each other (Cloudflare room + STUN hole punch + WS relay + LAN beacon).
var _beacon: PacketPeerUDP
var _beacon_in := 0.0
var _ear: PacketPeerUDP
var _room: RoomLink
var _stun: StunProbe
var _room_stage := ""         # guest: "stun" | "signal" | "punching" | "direct" | "relay"
var _room_retries := 0
var _host_room_ready := false
var _endpoints_sent := false
var _client_port := 0
var _punch_left := 0.0
var _punch_targets: Array = [] # host: [{gid, targets: [[ip, port]], left, next_at}]
var _relay_peers := {}        # host: negative peer_id (-gid) -> true
var _relay_kicks := {}        # host: gid -> seconds until force-kick (like peer_disconnect_later)


class Snap:
	var tick := 0
	var phase := 0
	var overtime := false
	var clock := 0.0
	var score := Vector2i.ZERO
	var heat := Vector2.ZERO
	var puck: NetState.PuckState
	var skaters: Array = []
	var seats := {}


class SeatState:
	var skater := -1
	var ack := -1
	var pos := Vector3.ZERO
	var vel := Vector3.ZERO
	var yaw := 0.0
	var turn := 0.0
	var braking := 0.0
	var start := 0.0
	var side_step := 0.0


func _init() -> void:
	name = "Net"
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Before the controllers read the pads and the skaters move.
	process_physics_priority = -20
	_dice.randomize()


func active() -> bool:
	return role != Role.OFF


func hosting() -> bool:
	return role == Role.HOST


## True on a machine that is drawing a game the host is running.
func watching() -> bool:
	return role == Role.CLIENT and in_game


# ------------------------------------------------------------- getting together --

## Open a game for friends to join. `me` is this player's seat: {role, look, pro}.
func host(me: Dictionary) -> Error:
	leave()
	# Pick a free UDP port. When online room + STUN are active, probe STUN on
	# this exact port first (typically ~30-80ms), then immediately bind ENet to it.
	var picked_port := -1
	var need_stun := relay_url != "" and stun_allowed
	if need_stun:
		for i in 16:
			var probe := StunProbe.new()
			if probe.start(PORT + i, 1.2) == OK:
				picked_port = PORT + i
				_stun = probe
				break
	if picked_port < 0:
		if _open_enet_server() != OK:
			return ERR_CANT_CREATE
	else:
		port = picked_port
	role = Role.HOST
	my_slot = 0
	_joined = true
	seats = [_seat(0, 1, false, me)]
	address = _local_address()
	code = JoinCode.encode(address, port, PORT)
	reach = "lan"
	via = ""
	if relay_url != "":
		reach = "checking"
		_room_retries = 0
		_host_room_ready = false
		_endpoints_sent = false
		_start_host_room(JoinCode.random_room())
	_beacon = PacketPeerUDP.new()
	_beacon.set_broadcast_enabled(true)
	_beacon_in = 0.0
	return OK


## Join a game directly by IP/hostname and port (LAN or typed address).
func join(to: String, at_port: int, me: Dictionary) -> Error:
	leave()
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(to, at_port)
	if err != OK:
		_peer = null
		return err
	_wire()
	role = Role.CLIENT
	via = "direct"
	_hello = me
	_seq = 0
	_waited = 0.0
	return OK


## Join a game via a 6-character Cloudflare room code (direct UDP punch + auto relay fallback).
func join_room(room_code: String, me: Dictionary) -> Error:
	leave()
	if relay_url == "":
		return ERR_UNAVAILABLE
	var normalized := JoinCode.parse_room(room_code)
	if normalized == "":
		return ERR_INVALID_PARAMETER
	role = Role.CLIENT
	code = normalized
	via = ""
	_hello = me
	_seq = 0
	_waited = 0.0
	_client_port = 24660 + _dice.randi_range(0, 10000)
	_room = _make_room_link()
	var err := _room.open_guest(relay_url, normalized)
	if err != OK:
		leave()
		return err
	if stun_allowed and not force_relay:
		_stun = StunProbe.new()
		if _stun.start(_client_port, 1.0) == OK:
			_room_stage = "stun"
		else:
			_stun = null
			_room_stage = "signal"
	else:
		_room_stage = "signal"
	return OK


func leave() -> void:
	_close_enet()
	if _stun != null:
		_stun.close()
		_stun = null
	if _room != null:
		_room.close()
		_room = null
	_fail = ""
	_beacon = null
	role = Role.OFF
	seats.clear()
	settings = {}
	my_slot = -1
	in_game = false
	_joined = false
	code = ""
	reach = ""
	via = ""
	_room_stage = ""
	_host_room_ready = false
	_endpoints_sent = false
	_stun_pub_ep = ""
	_stun_cone = true
	_punch_left = 0.0
	_punch_targets.clear()
	_relay_peers.clear()
	_relay_kicks.clear()
	_pads.clear()
	_strangers.clear()
	_outbox.clear()
	_inbox.clear()
	_events.clear()
	_forget_game()


func _open_enet_server(fixed_port := -1) -> Error:
	_close_enet()
	_peer = ENetMultiplayerPeer.new()
	var err := ERR_CANT_CREATE
	if fixed_port > 0:
		port = fixed_port
		err = _peer.create_server(port, 8)
	else:
		for i in 16:
			port = PORT + i
			err = _peer.create_server(port, 8)
			if err == OK:
				break
	if err != OK:
		_peer = null
		return err
	_wire()
	return OK


func _close_enet() -> void:
	if _peer != null:
		_peer.close()
	_api = null
	_peer = null


func _wire() -> void:
	_api = SceneMultiplayer.new()
	_api.root_path = get_path() if is_inside_tree() else NodePath("/root")
	_api.server_relay = false
	_api.multiplayer_peer = _peer
	_api.peer_connected.connect(_on_peer_connected)
	_api.peer_disconnected.connect(_on_peer_disconnected)
	_api.connected_to_server.connect(_on_connected)
	_api.connection_failed.connect(_on_enet_failed)
	_api.server_disconnected.connect(_on_host_gone)
	_api.peer_packet.connect(_on_packet)


func _make_room_link() -> RoomLink:
	var link := RoomLink.new()
	link.room_ready.connect(_on_room_ready)
	link.guest_hello.connect(_on_room_guest_hello)
	link.punch_requested.connect(_on_room_punch)
	link.relay_peer_joined.connect(_on_relay_peer_joined)
	link.relay_peer_left.connect(_on_relay_peer_left)
	link.relay_ready.connect(_on_relay_ready)
	link.relay_packet.connect(_on_packet)
	link.host_gone.connect(_on_host_gone)
	link.room_error.connect(_on_room_error)
	return link


func _start_host_room(room_code: String) -> void:
	if _room != null:
		_room.close()
	_room = _make_room_link()
	if _room.open_host(relay_url, room_code) != OK:
		_room = null
		reach = "lan"
		lobby_changed.emit()


func _try_send_host_endpoints() -> void:
	if _endpoints_sent or not _host_room_ready or _room == null or _stun != null or _peer == null:
		return
	_endpoints_sent = true
	var pub_ep := ""
	var cone := true
	if _stun_pub_ep != "":
		pub_ep = _stun_pub_ep
		cone = _stun_cone
	var lan_ep := "%s:%d" % [address, port]
	_room.send_endpoints(pub_ep, lan_ep, cone)


var _stun_pub_ep := ""
var _stun_cone := true


func _on_room_ready(room_code: String) -> void:
	if role != Role.HOST:
		return
	_host_room_ready = true
	code = room_code
	reach = "open"
	_try_send_host_endpoints()
	lobby_changed.emit()


func _on_room_guest_hello(_gid: int) -> void:
	if role != Role.CLIENT or _room == null:
		return
	_try_send_guest_join()


func _try_send_guest_join() -> void:
	if role != Role.CLIENT or _room == null or _room.gid <= 0 or _stun != null:
		return
	if _room_stage in ["punching", "direct", "relay"]:
		return
	if force_relay or (_stun_pub_ep != "" and not _stun_cone):
		_start_relay_fallback()
		return
	_room_stage = "signal"
	var lan_ep := "%s:%d" % [_local_address(), _client_port]
	_room.send_join(_stun_pub_ep, lan_ep, _stun_cone or not stun_allowed)


func _on_room_punch(gid: int, pub_ep: String, lan_ep: String, other_cone: bool, same_net: bool) -> void:
	var local_relay := relay_url.begins_with("ws://127.0.0.1") or relay_url.begins_with("ws://localhost")
	if role == Role.HOST:
		if _punch_targets.size() >= 8:
			return
		var targets: Array = []
		if same_net and lan_ep != "":
			targets.append(_split_ep(lan_ep, local_relay))
		if pub_ep != "":
			targets.append(_split_ep(pub_ep, local_relay))
		if local_relay and not same_net and pub_ep == "" and lan_ep != "":
			targets.append(_split_ep(lan_ep, true))
		var valid: Array = []
		for t: Array in targets:
			if t.size() == 2:
				valid.append(t)
		if not valid.is_empty():
			_punch_targets.append({"gid": gid, "targets": valid, "left": PUNCH_TIMEOUT + 0.6, "next_at": 0.0})
		return

	# Guest: try direct ENet over UDP first, or jump straight to relay if NAT can't punch.
	if role != Role.CLIENT or _room == null or _room.relayed:
		return
	if force_relay or (pub_ep == "" and lan_ep == "") or (not same_net and not other_cone and pub_ep != ""):
		_start_relay_fallback()
		return
	var chosen := lan_ep if (same_net and lan_ep != "") else (pub_ep if pub_ep != "" else (lan_ep if local_relay else ""))
	var hp := _split_ep(chosen, local_relay)
	if hp.size() != 2:
		_start_relay_fallback()
		return
	_close_enet()
	_peer = ENetMultiplayerPeer.new()
	var err := _peer.create_client(hp[0], hp[1], 0, 0, 0, _client_port)
	if err != OK:
		_peer = null
		_start_relay_fallback()
		return
	_wire()
	_room_stage = "punching"
	_punch_left = PUNCH_TIMEOUT
	# Send an immediate UDP punch out through ENet's socket as well.
	if _peer.host != null:
		_peer.host.socket_send(hp[0], hp[1], _punch_bytes)


func _start_relay_fallback() -> void:
	if role != Role.CLIENT or _room == null or _room_stage == "relay":
		return
	_close_enet()
	_room_stage = "relay"
	_punch_left = 0.0
	_room.send_relay()


func _on_relay_peer_joined(gid: int) -> void:
	if role != Role.HOST or gid < 2:
		return
	var pid := -gid
	_relay_peers[pid] = true
	_drop_punch(gid)
	_on_peer_connected(pid)


func _on_relay_peer_left(gid: int) -> void:
	if role != Role.HOST or gid < 2:
		return
	var pid := -gid
	_relay_peers.erase(pid)
	_relay_kicks.erase(gid)
	_on_peer_disconnected(pid)


func _on_relay_ready(_gid: int) -> void:
	if role != Role.CLIENT:
		return
	via = "relay"
	_room_stage = "relay"
	_waited = 0.0
	_on_connected()


func _on_room_error(err_code: String, why: String) -> void:
	if role == Role.HOST:
		if err_code == "in_use" and _room_retries < 3:
			_room_retries += 1
			_start_host_room(JoinCode.random_room())
			return
		# Matchmaking server unreachable — stay alive for local network / direct IP!
		if _room != null:
			_room.close()
			_room = null
		reach = "lan"
		code = JoinCode.encode(address, port, PORT)
		lobby_changed.emit()
		return
	if role == Role.CLIENT and _room_stage != "direct":
		_on_refused(why)


func _on_enet_failed() -> void:
	if role == Role.CLIENT and _room_stage == "punching" and _room != null:
		_start_relay_fallback()
		return
	_on_refused("Nobody answered at that address")


func _drop_punch(gid: int) -> void:
	for i in range(_punch_targets.size() - 1, -1, -1):
		if _punch_targets[i].gid == gid:
			_punch_targets.remove_at(i)


static func _split_ep(ep: String, allow_loopback := false) -> Array:
	var colon := ep.rfind(":")
	if colon <= 0:
		return []
	var ip := ep.substr(0, colon)
	var p_str := ep.substr(colon + 1)
	if not p_str.is_valid_int():
		return []
	var port_num := int(p_str)
	# Reject privileged ports (<1024), invalid IPv4 octets, 0.x, multicast/reserved (224-255.x),
	# and loopback unless talking to a local loopback test server.
	if port_num < 1024 or port_num > 65535:
		return []
	var parts := ip.split(".")
	if parts.size() != 4:
		return []
	var octets: Array[int] = []
	for part in parts:
		if not part.is_valid_int():
			return []
		var n := int(part)
		if n < 0 or n > 255:
			return []
		octets.append(n)
	if octets[0] == 0 or octets[0] >= 224:
		return []
	if octets[0] == 127 and not allow_loopback:
		return []
	return [ip, port_num]


func _seat(slot: int, peer: int, away: bool, me: Dictionary) -> Dictionary:
	var look: Variant = me.get("look", {})
	var role_id: Variant = me.get("role", 0)
	return {
		"slot": slot, "peer": peer, "away": away,
		"role": clampi(int(role_id) if role_id is int or role_id is float else 0, 0, SkateSkills.ROLES.size() - 1),
		"look": SkaterLook.from_dict(look if look is Dictionary else {}).to_dict(),
		"pro": me.get("pro", false) == true, "ping": 0,
	}


func seat(slot: int) -> Dictionary:
	for entry: Dictionary in seats:
		if entry.slot == slot:
			return entry
	return {}


func count_side(away: bool) -> int:
	var count := 0
	for entry: Dictionary in seats:
		count += int(entry.away == away)
	return count


## Change this player's side or role. The host does it; anyone else asks.
func set_seat(away: bool, role_id: int) -> void:
	if role == Role.HOST:
		_change_seat(0, away, role_id)
	elif role == Role.CLIENT:
		_send_var(Msg.SEAT, {"away": away, "role": role_id}, 1)


func _change_seat(slot: int, away: bool, role_id: int) -> void:
	var entry := seat(slot)
	if entry.is_empty() or in_game:
		return
	entry.away = away
	entry.role = clampi(role_id, 0, SkateSkills.ROLES.size() - 1)
	share_lobby()


## Host: tell everybody who is here and what has been picked.
func share_lobby() -> void:
	if role != Role.HOST:
		return
	_send_var(Msg.LOBBY, {"seats": seats, "settings": settings, "playing": in_game}, 0)
	lobby_changed.emit()


func _on_connected() -> void:
	if role == Role.CLIENT and _room_stage == "punching":
		via = "direct"
		_room_stage = "direct"
		_punch_left = 0.0
		if _room != null:
			_room.send_direct_ok()
	_hello["v"] = VERSION
	_send_var(Msg.HELLO, _hello, 1)


func _on_refused(reason: String) -> void:
	if _fail != "":
		return
	_fail = reason
	if not _polling:
		_give_up()


func _on_host_gone() -> void:
	_on_refused("The host left the game" if _joined else "Nobody answered at that address")


## Close the session and say why. Never done half way through reading packets.
func _give_up() -> void:
	var reason := _fail
	if reason == "":
		return
	leave()
	failed.emit(reason)


func _on_peer_connected(id: int) -> void:
	if role == Role.HOST:
		_strangers[id] = 0.0
		if id > 0 and _peer != null:
			var link := _peer.get_peer(id)
			if link != null:
				link.set_timeout(0, 4000, 9000)
	elif id == 1 and _peer != null:
		var link := _peer.get_peer(1)
		if link != null:
			link.set_timeout(0, 4000, 9000)


func _on_peer_disconnected(id: int) -> void:
	if role != Role.HOST:
		return
	_strangers.erase(id)
	for entry: Dictionary in seats:
		if entry.peer == id:
			seats.erase(entry)
			_pads.erase(entry.slot)
			player_left.emit(entry.slot)
			share_lobby()
			return


## Host: say no to somebody, and hang up once they have heard it.
func _refuse(id: int, why: String) -> void:
	_send_var(Msg.REFUSE, {"why": why}, id)
	if id < 0:
		# Let Msg.REFUSE flush to the guest before forcing the relay socket closed
		# (mirrors ENet's peer_disconnect_later).
		_relay_kicks[-id] = 0.4
		_relay_peers.erase(id)
		_strangers.erase(id)
	elif _peer != null:
		var link := _peer.get_peer(id)
		if link != null:
			link.peer_disconnect_later()


func _welcome(id: int, hello: Dictionary) -> void:
	if hello.get("v") != VERSION:
		_refuse(id, "That game is on a different version of Warming House Hockey")
		return
	for entry: Dictionary in seats:
		if entry.peer == id:
			return
	if in_game:
		_refuse(id, "That game is under way. Try again after the final horn")
		return
	if seats.size() >= SEATS:
		_refuse(id, "That game is full")
		return
	_strangers.erase(id)
	var slot := 0
	while not seat(slot).is_empty():
		slot += 1
	seats.append(_seat(slot, id, count_side(true) < count_side(false), hello))
	_pads[slot] = NetPad.new()
	_send_var(Msg.WELCOME, {"slot": slot}, id)
	share_lobby()


# ------------------------------------------------------------------- the wire --

func _can_send() -> bool:
	if _api != null and _peer != null and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		return true
	if _room != null and (_room.relayed or (role == Role.HOST and not _relay_peers.is_empty())):
		return true
	return false


func _transmit(bytes: PackedByteArray, to: int, mode: int) -> void:
	if role == Role.CLIENT and _room != null and _room.relayed:
		_room.send_relay_from_guest(bytes)
		return
	if role == Role.HOST:
		if to < 0:
			if _room != null and _relay_peers.has(to):
				_room.send_relay_from_host(-to, bytes)
			return
		if to == 0 and _room != null and not _relay_peers.is_empty():
			_room.send_relay_from_host(0, bytes)
		if _api != null and _peer != null and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			if to > 1 or (to == 0 and not _api.get_peers().is_empty()):
				_api.send_bytes(bytes, to, mode, 1 if mode == UNRELIABLE else 0)
		return
	if _api != null and _peer != null and _peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
		_api.send_bytes(bytes, to, mode, 1 if mode == UNRELIABLE else 0)


func _send(kind: int, body: PackedByteArray, to: int, mode: int) -> void:
	if not _can_send():
		return
	var bytes := PackedByteArray([kind])
	bytes.append_array(body)
	if lag_ms > 0 or loss > 0.0:
		if mode == UNRELIABLE and _dice.randf() < loss:
			return
		if _outbox.size() < 512:
			var due := Time.get_ticks_msec() + lag_ms + (_dice.randi_range(0, jitter_ms) if mode == UNRELIABLE else 0)
			_outbox.append([due, bytes, to, mode])
		return
	_transmit(bytes, to, mode)


func _send_var(kind: int, what: Variant, to: int) -> void:
	_send(kind, var_to_bytes(what), to, RELIABLE)


func _on_packet(from: int, bytes: PackedByteArray) -> void:
	if bytes.is_empty() or bytes.size() > BIGGEST:
		return
	if lag_ms > 0:
		if _inbox.size() < 512:
			_inbox.append([Time.get_ticks_msec() + lag_ms, from, bytes])
	else:
		_read(from, bytes)


## Send what is due, take what has arrived. Every physics tick.
func poll(dt := 0.0) -> void:
	if role == Role.OFF:
		return
	# Hold references across polling so a disconnect callback can't invalidate them mid-step.
	var api := _api
	var peer := _peer
	var room := _room
	var now := Time.get_ticks_msec()
	if not _outbox.is_empty():
		var later: Array = []
		for item: Array in _outbox:
			if item[0] <= now:
				_transmit(item[1], item[2], item[3])
			else:
				later.append(item)
		_outbox = later
	_polling = true
	if room != null:
		room.poll(dt)
	if api != null and _fail == "":
		api.poll()
	while not _inbox.is_empty() and _inbox[0][0] <= now and _fail == "":
		var item: Array = _inbox.pop_front()
		_read(item[1], item[2])
	_polling = false
	if _fail != "":
		_give_up()
	elif peer != null and peer.host != null:
		peer.host.flush()


func _read(from: int, bytes: PackedByteArray) -> void:
	if role == Role.OFF or _fail != "":
		return
	var kind := bytes[0]
	var body := bytes.slice(1)
	if role == Role.HOST:
		match kind:
			Msg.HELLO:
				var hello: Variant = _unpack(body)
				if hello is Dictionary:
					_welcome(from, hello)
			Msg.SEAT:
				var want: Variant = _unpack(body)
				if want is Dictionary:
					for entry: Dictionary in seats:
						if entry.peer == from and want.get("away") is bool and want.get("role") is int:
							_change_seat(entry.slot, want.away, want.role)
			Msg.INPUT:
				_read_input(from, body)
			Msg.SKIP:
				if in_game and _seat_of(from) >= 0:
					game.net_skip()
			Msg.PING:
				if body.size() >= 4:
					var entry := seat(_seat_of(from))
					if not entry.is_empty():
						entry.ping = body.decode_u16(2)
					_send(Msg.PONG, body.slice(0, 2), from, UNRELIABLE)
	elif role == Role.CLIENT and from == 1:
		match kind:
			Msg.WELCOME:
				var hi: Variant = _unpack(body)
				if hi is Dictionary and hi.get("slot") is int:
					my_slot = clampi(hi.slot, 0, SEATS - 1)
					_joined = true
			Msg.REFUSE:
				var no: Variant = _unpack(body)
				_on_refused(str(no.get("why", "The host said no")).left(90) if no is Dictionary else "The host said no")
			Msg.LOBBY:
				var lobby: Variant = _unpack(body)
				if lobby is Dictionary:
					_read_lobby(lobby)
			Msg.START:
				var def: Variant = _unpack(body)
				if def is Dictionary and _joined:
					_forget_game()
					_game_id = NetState.num(def.get("id"), 0) & 255
					in_game = true
					started.emit(def)
			Msg.END:
				var result: Variant = _unpack(body)
				if result is Dictionary and in_game:
					_run_events(true)
					in_game = false
					ended.emit(result)
			Msg.TO_LOBBY:
				in_game = false
				back_to_lobby.emit()
			Msg.EVENTS:
				var list: Variant = _unpack(body)
				if list is Array and in_game:
					for idx in mini((list as Array).size(), 64):
						if _pending.size() >= 128:
							break
						var item: Variant = list[idx]
						if item is Array and item.size() == 3 and item[0] is int and item[1] is int and item[2] is Array:
							_pending.append(item)
			Msg.SNAP:
				_read_snap(body)
			Msg.PONG:
				if body.size() >= 2:
					var took := (Time.get_ticks_msec() - body.decode_u16(0)) & 0xFFFF
					if took < 5000:
						rtt = float(took) if rtt <= 0.0 else lerpf(rtt, float(took), 0.3)


func _unpack(body: PackedByteArray) -> Variant:
	if body.size() < 4:
		return null
	# Godot 4's bytes_to_var() never deserializes Objects (unlike bytes_to_var_with_objects).
	return bytes_to_var(body)


func _seat_of(peer: int) -> int:
	for entry: Dictionary in seats:
		if entry.peer == peer:
			return entry.slot
	return -1


func _read_lobby(lobby: Dictionary) -> void:
	var list: Variant = lobby.get("seats")
	var picked: Variant = lobby.get("settings")
	if not (list is Array) or not (picked is Dictionary):
		return
	var fresh: Array = []
	for item: Variant in list:
		if item is Dictionary and item.get("slot") is int and fresh.size() < SEATS:
			var entry := _seat(clampi(item.slot, 0, SEATS - 1), NetState.num(item.get("peer"), 0), item.get("away") == true, item)
			entry.ping = clampi(NetState.num(item.get("ping"), 0), 0, 999)
			fresh.append(entry)
	for entry: Dictionary in seats:
		var gone := true
		for other: Dictionary in fresh:
			gone = gone and other.slot != entry.slot
		if gone:
			player_left.emit(entry.slot)
	seats = fresh
	settings = {
		"home": NetState.num(picked.get("home"), 0), "away": NetState.num(picked.get("away"), 1),
		"home_name": CustomClub.clean(str(picked.get("home_name", "HOME"))),
		"away_name": CustomClub.clean(str(picked.get("away_name", "AWAY"))),
		"pond": posmod(NetState.num(picked.get("pond"), 0), Pond.COUNT),
		"rules": clampi(NetState.num(picked.get("rules"), 0), 0, 1),
		"level": clampi(NetState.num(picked.get("level"), 1), 0, 2),
	}
	lobby_changed.emit()


func _physics_process(dt: float) -> void:
	if role == Role.OFF:
		_listen(dt)
		return
	# Advance non-blocking STUN probe before handing off the port to ENet.
	if _stun != null and _stun.poll(dt):
		_stun_pub_ep = _stun.endpoint()
		_stun_cone = _stun.cone
		var probed_port := _stun.local_port
		_stun = null
		if role == Role.HOST:
			if _open_enet_server(probed_port) != OK:
				_open_enet_server()
			_try_send_host_endpoints()
		elif role == Role.CLIENT:
			_try_send_guest_join()
	poll(dt)
	if role == Role.HOST:
		# Send periodic UDP punch packets to waiting guests.
		if _peer != null and _peer.host != null and not _punch_targets.is_empty():
			for i in range(_punch_targets.size() - 1, -1, -1):
				var entry: Dictionary = _punch_targets[i]
				entry.left -= dt
				entry.next_at -= dt
				if entry.next_at <= 0.0:
					entry.next_at = 0.15
					for hp: Array in entry.targets:
						_peer.host.socket_send(hp[0], hp[1], _punch_bytes)
				if entry.left <= 0.0:
					_punch_targets.remove_at(i)
		_beacon_in -= dt
		if _beacon_in <= 0.0:
			_beacon_in = 1.0
			_shout()
		# Force-close any refused relayed peers that didn't hang up on their own.
		for gid: int in _relay_kicks.keys():
			_relay_kicks[gid] -= dt
			if _relay_kicks[gid] <= 0.0:
				_relay_kicks.erase(gid)
				if _room != null:
					_room.send_kick(gid)
		# Anybody who connects and doesn't join is shown the door.
		for id: int in _strangers.keys():
			_strangers[id] += dt
			if _strangers[id] > 6.0:
				_strangers.erase(id)
				if id < 0:
					if _room != null:
						_room.send_kick(-id)
					_relay_peers.erase(id)
				elif _peer != null:
					var link := _peer.get_peer(id)
					if link != null:
						link.peer_disconnect_later()
		# Let everybody see everybody's ping while they wait.
		_ping_shared += dt
		if _ping_shared > 2.0 and not in_game and seats.size() > 1:
			_ping_shared = 0.0
			share_lobby()
		if in_game:
			if get_tree().paused:
				# Nothing moves while the host has the game paused, but
				# everybody still has to hear that it is.
				for pad: NetPad in _pads.values():
					pad.queue.clear()
				_flush_events()
			else:
				for pad: NetPad in _pads.values():
					pad.advance()
	elif role == Role.CLIENT:
		if not _joined:
			if _room_stage == "punching":
				_punch_left -= dt
				if _punch_left <= 0.0:
					_start_relay_fallback()
			# Nobody waits forever if neither direct nor relay answers.
			_waited += dt
			var limit := 12.0 if _room != null else 8.0
			if _waited > limit:
				_on_refused("Nobody answered at that address")
				return
		_ping_in -= dt
		if _ping_in <= 0.0 and _joined:
			_ping_in = 0.5
			var body := PackedByteArray([0, 0, 0, 0])
			body.encode_u16(0, Time.get_ticks_msec() & 0xFFFF)
			body.encode_u16(2, clampi(roundi(rtt), 0, 999))
			_send(Msg.PING, body, 1, UNRELIABLE)
		if in_game:
			_watch(dt)
	if _peer != null and _peer.host != null:
		_peer.host.flush()


# -------------------------------------------------------------- the host's game --

## Host: get ready for a game before the match builds it, so that anything it
## says while starting is passed on.
func prepare() -> void:
	_forget_game()
	_game_id = (_game_id + 1) & 255
	in_game = true
	tick = 0
	for pad: NetPad in _pads.values():
		pad.clear()


## Host: the match is built. Tell everybody what is on the ice.
func begin(def: Dictionary) -> void:
	adopt()
	def["id"] = _game_id
	_send_var(Msg.START, def, 0)
	share_lobby()


## Both ends: these are the skaters, in the order they are numbered.
func adopt() -> void:
	_skaters.clear()
	_skaters.append_array(game.home.skaters)
	_skaters.append_array(game.away.skaters)
	_shown.clear()
	_notes.clear()


func pad_for(slot: int) -> NetPad:
	return _pads.get(slot)


## Host: something happened that the others have to be told about.
func event(kind: int, args: Array) -> void:
	if role == Role.HOST and in_game and seats.size() > 1:
		_events.append([tick, kind, args])


func index_of(skater: Skater) -> int:
	return _skaters.find(skater)


func skater_at(index: int) -> Skater:
	return _skaters[index] if index >= 0 and index < _skaters.size() and is_instance_valid(_skaters[index]) else null


## Host: after every tick of the game.
func host_after_tick() -> void:
	tick += 1
	# A line over a skater's head is said once.
	for i in _skaters.size():
		var s := _skaters[i]
		var left: float = _notes.get(s, 0.0)
		if s.skills.note_time > left + 0.02 and s.is_human:
			event(Fx.NOTE, [i, s.skills.note, s.skills.note_time])
		_notes[s] = s.skills.note_time
	if _paused_sent:
		_paused_sent = false
		event(Fx.PAUSE, [false])
	_flush_events()
	if tick % SNAP_EVERY == 0 and seats.size() > 1:
		_send(Msg.SNAP, _write_snap(), 0, UNRELIABLE)


## Host: the game is paused. Say so once.
func host_paused() -> void:
	if not _paused_sent:
		_paused_sent = true
		event(Fx.PAUSE, [true])


func _flush_events() -> void:
	if _events.is_empty():
		return
	_send_var(Msg.EVENTS, _events, 0)
	_events = []


## Host: the final horn.
func finish(result: Dictionary) -> void:
	_flush_events()
	_send_var(Msg.END, result, 0)
	in_game = false
	share_lobby()


## Host: everybody back to the lobby.
func to_lobby() -> void:
	in_game = false
	_events.clear()
	_send_var(Msg.TO_LOBBY, {}, 0)
	share_lobby()


func _read_input(from: int, body: PackedByteArray) -> void:
	var pad: NetPad = _pads.get(_seat_of(from))
	if pad == null or body.size() < 1:
		return
	var count := mini(body[0], 4)
	if body.size() < 1 + count * 10:
		return
	# Optional trailing camera flag for the directional defensive stick.
	# Movement is already in world space, including during client prediction.
	pad.orientation = clampi(body.decode_s8(body.size() - 1), -1, 1) if body.size() == 2 + count * 10 else 0
	# Newest first on the wire; they are wanted oldest first.
	for i in range(count - 1, -1, -1):
		var at := 1 + i * 10
		pad.receive(body.decode_u32(at), body.decode_u16(at + 4),
			Vector2(body.decode_s8(at + 6), body.decode_s8(at + 7)) / 127.0,
			Vector2(body.decode_s8(at + 8), body.decode_s8(at + 9)) / 127.0)


func _write_snap() -> PackedByteArray:
	var out := StreamPeerBuffer.new()
	out.put_u8(_game_id)
	out.put_u32(tick)
	out.put_u8((int(game.phase) & 7) | (8 if game.overtime else 0))
	out.put_float(game.clock)
	out.put_u8(clampi(game.home.score, 0, 255))
	out.put_u8(clampi(game.away.score, 0, 255))
	for team: Team in [game.home, game.away]:
		out.put_u8(NetState._u8(game.arcade.heat(team), Arcade.FULL) if game.arcade != null else 0)
	NetState.write_puck(out, game.puck, _skaters.find(game.puck.carrier))
	out.put_u8(_skaters.size())
	for s in _skaters:
		NetState.write_skater(out, s)
	var players := game.roster.players
	out.put_u8(players.size())
	for player in players:
		var s := player.skater
		var pad: NetPad = _pads.get(player.slot)
		var index := _skaters.find(s) if is_instance_valid(s) else -1
		out.put_u8(player.slot)
		out.put_8(index)
		out.put_u32(maxi(pad.ack, 0) if pad != null else 0)
		if index < 0:
			continue
		# The player's own skater in full, for their machine to skate on from.
		out.put_float(s.global_position.x)
		out.put_float(s.global_position.z)
		out.put_float(s.yaw)
		out.put_float(s.velocity.x)
		out.put_float(s.velocity.z)
		out.put_16(NetState._s16(s._turn_velocity, 1000.0))
		out.put_u8(NetState._u8(s._braking, 1.0))
		out.put_u8(NetState._u8(s._start_time, 2.55))
		out.put_16(NetState._s16(s.skills._side_step, 1000.0))
	return out.data_array


# ----------------------------------------------------------- everybody else's --

func _forget_game() -> void:
	_snaps.clear()
	_offsets.clear()
	_pending.clear()
	_frames.clear()
	_hist.clear()
	_skaters.clear()
	_shown.clear()
	_notes.clear()
	_have_time = false
	_mine = null
	_stepped = -1
	_fixed_tick = -1
	_carrying = false
	_score = Vector2i(-1, -1)
	_phase = -1
	_paused_sent = false
	held = false


func _read_snap(body: PackedByteArray) -> void:
	if not in_game or _skaters.is_empty() or body.size() < 30 or body[0] != _game_id:
		return
	var data := StreamPeerBuffer.new()
	data.data_array = body
	data.seek(1)
	var snap := Snap.new()
	snap.tick = data.get_u32()
	if not _snaps.is_empty() and snap.tick <= (_snaps.back() as Snap).tick:
		stats.late += 1
		return
	var packed := data.get_u8()
	snap.phase = clampi(packed & 7, 0, 4)
	snap.overtime = packed & 8 != 0
	snap.clock = data.get_float()
	snap.score = Vector2i(data.get_u8(), data.get_u8())
	snap.heat = Vector2(data.get_u8(), data.get_u8()) / 255.0 * Arcade.FULL
	snap.puck = NetState.read_puck(data)
	var count := data.get_u8()
	if count != _skaters.size() or data.get_available_bytes() < count * 45 + 1:
		return
	for i in count:
		snap.skaters.append(NetState.read_skater(data))
	var people := mini(data.get_u8(), SEATS)
	for i in people:
		if data.get_available_bytes() < 6:
			return
		var who := SeatState.new()
		var slot := data.get_u8()
		who.skater = data.get_8()
		who.ack = data.get_u32()
		if who.skater >= count:
			return
		if who.skater >= 0:
			if data.get_available_bytes() < 26:
				return
			who.pos = Vector3(data.get_float(), 0.0, data.get_float())
			who.yaw = data.get_float()
			who.vel = Vector3(data.get_float(), 0.0, data.get_float())
			who.turn = data.get_16() / 1000.0
			who.braking = data.get_u8() / 255.0
			who.start = data.get_u8() / 255.0 * 2.55
			who.side_step = data.get_16() / 1000.0
			if not (who.pos.is_finite() and who.vel.is_finite() and is_finite(who.yaw)):
				return
		snap.seats[slot] = who
	if not is_finite(snap.clock):
		return
	_snaps.append(snap)
	_offsets.append(float(snap.tick - _local_tick))
	if _offsets.size() > 90:
		_offsets.pop_front()
	stats.snaps += 1


## Draw the host's game: a tick of it.
func _watch(dt: float) -> void:
	_local_tick += 1
	if _skaters.is_empty():
		return
	if not _snaps.is_empty():
		var newest: Snap = _snaps.back()
		# Stay far enough behind the newest snapshot that the next one has
		# nearly always arrived by the time it is needed.
		var want: float = _offsets.min() - (SNAP_EVERY + 1.0)
		if not _have_time or absf(want - _play_offset) > 40.0:
			_play_offset = want
			_have_time = true
		else:
			_play_offset = move_toward(_play_offset, want, maxf(0.03, absf(want - _play_offset) * 0.02))
		play_tick = _local_tick + _play_offset
		if play_tick > newest.tick:
			# Out of snapshots: wait here for the next.
			play_tick = newest.tick
			_play_offset = play_tick - _local_tick
		while _snaps.size() > 2 and (_snaps[1] as Snap).tick <= play_tick:
			_snaps.pop_front()
		var a: Snap = _snaps[0]
		var b: Snap = _snaps[1] if _snaps.size() > 1 else a
		var t := clampf((play_tick - a.tick) / maxf(1.0, b.tick - a.tick), 0.0, 1.0)
		_control(newest)
		_show(a, b, t, newest, dt)
		_run_events(false)
		if predict and _mine != null and not held:
			if _stepped >= 0:
				_hist.append([_stepped, _mine.global_position, _mine.velocity, _mine.yaw])
				if _hist.size() > 240:
					_hist.pop_front()
			if newest.tick != _fixed_tick:
				_fixed_tick = newest.tick
				_correct(newest, dt)
	_send_controls()


## Who is on which skater, as of the newest word from the host.
func _control(newest: Snap) -> void:
	var mine: Skater
	for player in game.roster.players:
		var who: SeatState = newest.seats.get(player.slot)
		var s: Skater = _skaters[who.skater] if who != null and who.skater >= 0 else null
		if player.slot == my_slot:
			mine = s
		if player.skater != s:
			if s != null and s.player != null:
				s.player.control(null)
			player.control(s)
			game.net_control(player)
	if mine == _mine:
		return
	# This machine's player has a new skater: stop skating the old one here
	# and start on the new, without either of them jumping.
	if is_instance_valid(_mine):
		_mine.net_mode = Skater.Net.PUPPET
		_mine.set_physics_process(false)
		_handed_back = _mine
	_mine = mine if predict else null
	_hist.clear()
	_stepped = -1
	_fixed_tick = -1
	if _mine != null:
		_mine.net_mode = Skater.Net.PREDICTED
		_mine.set_physics_process(not held)


## Not the host: the host paused or resumed. This player's skater waits too,
## and nothing pressed in the meantime is skated over again afterwards.
func hold(on: bool) -> void:
	held = on
	if is_instance_valid(_mine):
		_mine.set_physics_process(not on)
	_hist.clear()
	_frames.clear()
	_stepped = -1


func _show(a: Snap, b: Snap, t: float, newest: Snap, dt: float) -> void:
	var now: Snap = b if t >= 1.0 else a
	game.clock = lerpf(a.clock, b.clock, t) if absf(a.clock - b.clock) < 1.0 else now.clock
	game.overtime = now.overtime
	if game.arcade != null:
		game.arcade.set_heat(game.home, lerpf(a.heat.x, b.heat.x, t))
		game.arcade.set_heat(game.away, lerpf(a.heat.y, b.heat.y, t))
	for i in _skaters.size():
		var s := _skaters[i]
		var shown: int = _shown.get(s, -1)
		if s == _mine:
			# Where they are is this machine's guess; what they are doing
			# with the stick is the host's latest word.
			var st: NetState.SkaterState = newest.skaters[i]
			if st.pose != shown:
				_shown[s] = st.pose
				_jump(s, newest)
			NetState.pose(s, st, st, 1.0, dt)
			continue
		var before := s.global_position
		if NetState.place(s, a.skaters[i], b.skaters[i], t, dt, shown):
			_shown[s] = (b.skaters[i] if t >= 1.0 else a.skaters[i]).pose
		elif s == _handed_back:
			# Just handed back by this machine's player: ease across from
			# where the guess had them.
			s.render_offset += before - s.global_position
			s._prev_pos = s.global_position
		if s == _handed_back:
			_handed_back = null
		NetState.pose(s, a.skaters[i], b.skaters[i], t, dt)
	_show_puck(a.puck, b.puck, t, dt)
	if now.score != _score:
		_score = now.score
		game.net_score(now.score.x, now.score.y)
	if now.phase != _phase:
		_phase = now.phase
		game.net_phase(now.phase)


func _show_puck(a: NetState.PuckState, b: NetState.PuckState, t: float, dt: float) -> void:
	var puck := game.puck
	var jump := a.pos.distance_to(b.pos) > 2.5
	var st := b if t >= 1.0 or (not jump and t >= 0.5) else a
	var pos := (b.pos if t >= 1.0 else a.pos) if jump else a.pos.lerp(b.pos, t)
	var vel := st.vel if jump else a.vel.lerp(b.vel, t)
	var carrier: Skater = _skaters[st.carrier] if st.carrier >= 0 and st.carrier < _skaters.size() and st.state == Puck.State.CARRIED else null
	for s in _skaters:
		s.puck = puck if s == carrier else null
	if puck.carrier != carrier:
		puck.carrier = carrier
	puck.state = st.state as Puck.State
	puck.blaze = 1.0 if st.blaze > 0.75 else (0.5 if st.blaze > 0.25 else 0.0)
	puck._sink = minf(1.0, puck._sink + dt * 3.0) if st.state == Puck.State.BURIED else 0.0
	var was := puck.global_position
	if carrier != null and carrier == _mine:
		# On this player's own stick: keep it on the blade they can see.
		var blade := _mine.get_blade_position()
		var to := blade - _carry
		to.y = 0.0
		if not _carrying or to.length() > puck.carry_break_distance:
			_carry = blade
		else:
			_carry += (to * puck.carry_stiffness + _mine.velocity) * dt
		pos = Vector3(_carry.x, Puck.REST_Y, _carry.z)
		vel = _mine.velocity
		if not _carrying:
			puck.render_offset += was - pos
		_carrying = true
	elif _carrying:
		_carrying = false
		puck.render_offset += was - pos
	if puck.render_offset.length() > 2.5:
		puck.render_offset = Vector3.ZERO
	puck._prev_pos = pos if jump and was.distance_to(pos) > 2.5 else was
	puck.global_position = pos
	puck.velocity = vel


func _run_events(everything: bool) -> void:
	if _pending.is_empty():
		return
	var later: Array = []
	for item: Array in _pending:
		if everything or not _have_time or item[0] <= play_tick + 1.0:
			stats.events += 1
			game.net_event(item[1], item[2])
		else:
			later.append(item)
	_pending = later


## The local player's controls: send them, and skate on them here at once.
func _send_controls() -> void:
	var frame: Array = [0, Vector2.ZERO, Vector2.ZERO]
	var me := game.roster.me()
	if me != null and not game.menu.visible:
		frame = NetPad.sample(me.prefix)
		frame[1] = BroadcastCamera.ice_direction(frame[1], game.camera.orientation())
	_seq += 1
	_frames.append([_seq, frame[0], frame[1], frame[2]])
	while _frames.size() > 240:
		_frames.pop_front()
	var count := mini(3, _frames.size())
	var body := PackedByteArray()
	body.resize(2 + count * 10)
	body.encode_s8(body.size() - 1, game.camera.orientation())
	body[0] = count
	for i in count:
		var f: Array = _frames[_frames.size() - 1 - i]
		var at := 1 + i * 10
		body.encode_u32(at, f[0])
		body.encode_u16(at + 4, f[1])
		body.encode_s8(at + 6, roundi(f[2].x * 127.0))
		body.encode_s8(at + 7, roundi(f[2].y * 127.0))
		body.encode_s8(at + 8, roundi(f[3].x * 127.0))
		body.encode_s8(at + 9, roundi(f[3].y * 127.0))
	_send(Msg.INPUT, body, 1, UNRELIABLE)
	if predict and _mine != null and not held:
		_drive(_mine, _frames.back(), me != null and me.pro)
		_stepped = _seq


## What a frame of controls asks a skater's legs to do. The same reading of
## them as PlayerController makes on the host.
func _drive(s: Skater, frame: Array, pro: bool) -> void:
	var buttons: int = frame[1]
	var mod := buttons & NetPad.bit("modifier") != 0
	var has_puck := s.puck != null
	var guard := buttons & NetPad.bit("guard") != 0
	s.intent_move = frame[2]
	s.intent_hustle = buttons & NetPad.bit("hustle") != 0 and not mod
	s.intent_brake = buttons & NetPad.bit("brake") != 0 and not mod
	s.intent_look = Vector2.ZERO
	s.skills.vision = buttons & NetPad.bit("vision") != 0
	s.skills.protect = has_puck and not mod and (guard or (pro and buttons & NetPad.bit("pad_a") != 0))
	s.skills.blocking = not has_puck and not mod and (guard or (pro and buttons & NetPad.bit("pad_y") != 0))


## The host's word on where this player's skater really was, some ticks ago.
## If the guess made here at the time was off, start again from the host's
## answer and skate the ticks since over again.
func _correct(newest: Snap, dt: float) -> void:
	var who: SeatState = newest.seats.get(my_slot)
	var at := _skaters.find(_mine)
	if who == null or who.skater != at:
		return
	var st: NetState.SkaterState = newest.skaters[at]
	while not _hist.is_empty() and _hist[0][0] < who.ack:
		_hist.pop_front()
	while not _frames.is_empty() and _frames[0][0] <= who.ack:
		_frames.pop_front()
	_refresh += 1
	var k := _mine.skills
	var off: bool = _hist.is_empty() or _hist[0][0] != who.ack or _refresh >= 30
	if not off:
		var then: Array = _hist[0]
		var miss: float = (then[1] as Vector3).distance_to(who.pos)
		stats.worst = maxf(stats.worst, miss)
		stats.miss = miss
		off = miss > 0.02 or (then[2] as Vector3).distance_to(who.vel) > 0.3 \
			or absf(angle_difference(then[3], who.yaw)) > 0.03
	off = off or int(k.move) != st.move or k.tired != (st.flags & NetState.TIRED != 0) \
		or (_mine.down > 0.0) != (st.down > 0.0) or (_mine.iced > 0.0) != (st.iced > 0.0)
	if not off:
		return
	_refresh = 0
	stats.corrections += 1
	var before := _mine.global_position
	var before_yaw := _mine.yaw
	_mine.global_position = who.pos
	_mine.velocity = who.vel
	_mine.yaw = who.yaw
	_mine.rotation.y = who.yaw
	_mine._turn_velocity = who.turn
	_mine._braking = who.braking
	_mine._start_time = who.start
	_mine.thrust = st.thrust
	_mine.scrape = st.scrape
	_mine.down = st.down
	_mine.down_length = st.down_length
	_mine.iced = st.iced
	_mine.jets = 1.0 if st.flags & NetState.JETS else 0.0
	_mine.rally = 1.0 if st.flags & NetState.RALLY else 0.0
	_mine.steady = 0.0
	k.energy = st.energy
	k.tired = st.flags & NetState.TIRED != 0
	k.crossover = st.crossover
	k.backstride = st.backstride
	k.move = st.move as SkateSkills.Move
	k.progress = st.progress
	k.side = 1.0 if st.flags & NetState.SIDE else -1.0
	k._side_step = who.side_step
	_hist.clear()
	var me := game.roster.me()
	var pro := me != null and me.pro
	_mine.replaying = true
	for frame: Array in _frames:
		if frame[0] > _stepped:
			break
		_drive(_mine, frame, pro)
		_mine._physics_process(dt)
		_hist.append([frame[0], _mine.global_position, _mine.velocity, _mine.yaw])
	_mine.replaying = false
	var slip := before - _mine.global_position
	if slip.length() > 3.0:
		stats.jumps += 1
		_mine.render_offset = Vector3.ZERO
		_mine.render_turn = 0.0
		_mine._prev_pos = _mine.global_position
		_mine._prev_yaw = _mine.yaw
	else:
		_mine.render_offset += slip
		_mine.render_turn += angle_difference(_mine.yaw, before_yaw)


## A face-off: this player's skater is put on its spot like everybody else's.
func _jump(s: Skater, newest: Snap) -> void:
	var who: SeatState = newest.seats.get(my_slot)
	if who == null:
		return
	s.teleport(who.pos, who.yaw)
	s.render_offset = Vector3.ZERO
	s.render_turn = 0.0
	_hist.clear()
	_fixed_tick = -1


## Not the host: ask to skip the goal replay.
func ask_skip() -> void:
	if watching():
		_send(Msg.SKIP, PackedByteArray(), 1, RELIABLE)


# ------------------------------------------------------------ finding each other --

func _local_address() -> String:
	var best := ""
	for candidate in IP.get_local_addresses():
		if ":" in candidate or candidate.begins_with("127.") or candidate.begins_with("169.254."):
			continue
		if best == "" or candidate.begins_with("192.168."):
			best = candidate
	return best if best != "" else "127.0.0.1"


## Host: tell this network there is a game here.
func _shout() -> void:
	if _beacon == null:
		return
	var title: String = settings.get("home_name", "POND HOCKEY")
	var words := "PHC%d|%d|%d|%d|%s" % [VERSION, port, seats.size(), int(in_game), title]
	var targets := ["255.255.255.255"]
	var parts := _local_address().split(".")
	if parts.size() == 4:
		targets.append("%s.%s.%s.255" % [parts[0], parts[1], parts[2]])
	for target: String in targets:
		_beacon.set_dest_address(target, BEACON_PORT)
		_beacon.put_packet(words.to_utf8_buffer())


## Listen for games on this network. Call with false to stop.
func listen(on: bool) -> void:
	if on and _ear == null:
		_ear = PacketPeerUDP.new()
		if _ear.bind(BEACON_PORT) != OK:
			_ear = null
	elif not on:
		if _ear != null:
			_ear.close()
		_ear = null
		lan_games.clear()


func _listen(_dt: float) -> void:
	if _ear == null:
		return
	var now := Time.get_ticks_msec()
	var changed := false
	while _ear.get_available_packet_count() > 0:
		var bytes := _ear.get_packet()
		var from := _ear.get_packet_ip()
		if bytes.size() > 80:
			continue
		var parts := bytes.get_string_from_utf8().split("|")
		if parts.size() != 5 or parts[0] != "PHC%d" % VERSION or not parts[1].is_valid_int():
			continue
		var found := false
		for entry: Dictionary in lan_games:
			if entry.address == from and entry.port == int(parts[1]):
				found = true
				changed = changed or entry.players != int(parts[2]) or entry.playing != (parts[3] == "1")
				entry.players = clampi(int(parts[2]), 1, SEATS)
				entry.playing = parts[3] == "1"
				entry.seen = now
		if not found and lan_games.size() < 4:
			lan_games.append({"address": from, "port": clampi(int(parts[1]), 1, 65535), "players": clampi(int(parts[2]), 1, SEATS),
				"playing": parts[3] == "1", "title": CustomClub.clean(parts[4]), "seen": now})
			changed = true
	for entry: Dictionary in lan_games.duplicate():
		if now - int(entry.seen) > 3500:
			lan_games.erase(entry)
			changed = true
	if changed:
		lobby_changed.emit()


func _exit_tree() -> void:
	leave()
	listen(false)
