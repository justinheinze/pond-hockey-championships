class_name RoomLink
extends RefCounted
## Client for the Warming House Hockey Cloudflare Worker room (signaling + WS relay).
## Handles 6-character room registration, STUN endpoint exchange for direct UDP
## hole punching, and seamless binary WebSocket relay fallback.

signal room_ready(room_code: String)
signal guest_hello(gid: int)
signal punch_requested(gid: int, pub_ep: String, lan_ep: String, cone: bool, same_net: bool)
signal relay_peer_joined(gid: int)
signal relay_peer_left(gid: int)
signal relay_ready(gid: int)
signal relay_packet(from_peer: int, bytes: PackedByteArray)
signal host_gone
signal room_error(code: String, why: String)

const KEEPALIVE_SEC := 25.0
const CONNECT_TIMEOUT := 8.0

var is_host := false
var room_code := ""
var gid := 0
var relayed := false
var connected := false

var _ws: WebSocketPeer
var _url := ""
var _retries := 0
var _retry_in := 0.0
var _was_open := false
var _closing_expected := false
var _error_emitted := false
var _ping_in := KEEPALIVE_SEC
var _connect_time := 0.0


func open_host(base_url: String, code: String) -> Error:
	return _open(base_url, code, true)


func open_guest(base_url: String, code: String) -> Error:
	return _open(base_url, code, false)


func _open(base_url: String, code: String, host_role: bool) -> Error:
	close()
	var clean_base := base_url.strip_edges().trim_suffix("/")
	if clean_base == "":
		return ERR_INVALID_PARAMETER
	var raw_code := code.replace("-", "").replace(" ", "").to_upper()
	_url = "%s/room/%s?role=%s&v=%d" % [clean_base, raw_code, "host" if host_role else "guest", NetSession.VERSION]
	_retries = 0
	_retry_in = 0.0
	is_host = host_role
	room_code = code
	gid = 0
	relayed = false
	connected = false
	_was_open = false
	_closing_expected = false
	_error_emitted = false
	_ping_in = KEEPALIVE_SEC
	_connect_time = 0.0
	return _connect_socket()


func _connect_socket() -> Error:
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 524288
	_ws.outbound_buffer_size = 524288
	_ws.max_queued_packets = 2048
	var err := _ws.connect_to_url(_url)
	if err != OK:
		_ws = null
		return err
	_connect_time = 0.0
	return OK


func active() -> bool:
	return _ws != null


func send_endpoints(pub_ep: String, lan_ep: String, cone: bool) -> void:
	_send_json({"t": "endpoints", "pub": pub_ep, "lan": lan_ep, "cone": cone})


func send_join(pub_ep: String, lan_ep: String, cone: bool) -> void:
	_send_json({"t": "join", "pub": pub_ep, "lan": lan_ep, "cone": cone})


func send_direct_ok() -> void:
	_closing_expected = true
	_send_json({"t": "direct_ok"})


func send_relay() -> void:
	_send_json({"t": "relay"})


func send_kick(target_gid: int) -> void:
	_send_json({"t": "kick", "gid": target_gid})


func send_relay_from_guest(bytes: PackedByteArray) -> void:
	if _ws == null or not relayed or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	_ws.put_packet(bytes)


func send_relay_from_host(target_gid: int, bytes: PackedByteArray) -> void:
	if _ws == null or not is_host or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	var wrapped := PackedByteArray([target_gid & 0xFF])
	wrapped.append_array(bytes)
	_ws.put_packet(wrapped)


func close() -> void:
	_closing_expected = true
	_retry_in = 0.0
	if _ws != null:
		var st := _ws.get_ready_state()
		if st == WebSocketPeer.STATE_OPEN or st == WebSocketPeer.STATE_CONNECTING:
			_ws.close(1000, "leave")
		_ws = null
	connected = false
	relayed = false
	_was_open = false
	gid = 0


func poll(dt: float) -> void:
	if _ws == null:
		if _retry_in > 0.0 and not _closing_expected and _url != "":
			_retry_in -= dt
			if _retry_in <= 0.0 and _connect_socket() != OK:
				_emit_error("unreachable", "Couldn't reach the matchmaking service")
		return
	_ws.poll()
	var state := _ws.get_ready_state()
	if state == WebSocketPeer.STATE_CONNECTING:
		_connect_time += dt
		if _connect_time >= CONNECT_TIMEOUT:
			_ws.close()
			_ws = null
			_emit_error("timeout", "Couldn't reach the matchmaking service")
		return
	if state == WebSocketPeer.STATE_OPEN or state == WebSocketPeer.STATE_CLOSING:
		if state == WebSocketPeer.STATE_OPEN:
			_was_open = true
			connected = true
			_ping_in -= dt
			if _ping_in <= 0.0:
				_ping_in = KEEPALIVE_SEC
				_ws.send_text("ping")
		while _ws != null and _ws.get_available_packet_count() > 0:
			var pkt := _ws.get_packet()
			var is_text := _ws.was_string_packet()
			if is_text:
				_read_text(pkt.get_string_from_utf8())
			else:
				_read_binary(pkt)
		return
	if state == WebSocketPeer.STATE_CLOSED:
		# Drain any final packets sent right before close (like Msg.REFUSE or {"t":"err",...}).
		while _ws != null and _ws.get_available_packet_count() > 0:
			var pkt := _ws.get_packet()
			if _ws.was_string_packet():
				_read_text(pkt.get_string_from_utf8())
			else:
				_read_binary(pkt)
		if _ws == null:
			return
		var close_code := _ws.get_close_code()
		_ws = null
		connected = false
		if _closing_expected or _error_emitted:
			return
		if close_code == 4009:
			_emit_error("in_use", "Room code already in use")
		elif close_code == 4004:
			_emit_error("not_found", "No game found with that code")
		elif close_code == 4008:
			_emit_error("full", "That game room is busy")
		elif not is_host and relayed:
			host_gone.emit()
		elif not _was_open:
			if _retries < 1 and _url != "":
				_retries += 1
				_retry_in = 0.4
			else:
				_emit_error("unreachable", "Couldn't reach the matchmaking service")
		else:
			_emit_error("closed", "Connection to the room closed")


func _send_json(obj: Dictionary) -> void:
	if _ws == null or _ws.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return
	_ws.send_text(JSON.stringify(obj))


func _emit_error(code: String, why: String) -> void:
	if _error_emitted:
		return
	_error_emitted = true
	room_error.emit(code, why)


func _read_binary(pkt: PackedByteArray) -> void:
	if pkt.is_empty():
		return
	if is_host:
		if pkt.size() < 2:
			return
		var from_gid := int(pkt[0])
		if from_gid >= 2:
			relay_packet.emit(-from_gid, pkt.slice(1))
	else:
		if relayed:
			relay_packet.emit(1, pkt)


func _read_text(text: String) -> void:
	if text == "pong" or text == "":
		return
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return
	var msg: Dictionary = parsed
	var kind := str(msg.get("t", ""))
	match kind:
		"ready":
			room_code = str(msg.get("code", room_code))
			room_ready.emit(room_code)
		"hello":
			gid = int(msg.get("gid", 0))
			guest_hello.emit(gid)
		"punch":
			punch_requested.emit(
				int(msg.get("gid", 0)),
				str(msg.get("pub", "")),
				str(msg.get("lan", "")),
				msg.get("cone", false) == true,
				msg.get("same_net", false) == true,
			)
		"relay_join":
			relay_peer_joined.emit(int(msg.get("gid", 0)))
		"relay_left":
			relay_peer_left.emit(int(msg.get("gid", 0)))
		"relay_ok":
			gid = int(msg.get("gid", gid))
			relayed = true
			relay_ready.emit(gid)
		"host_left":
			_closing_expected = true
			host_gone.emit()
		"err":
			_emit_error(str(msg.get("code", "err")), str(msg.get("why", "Room error")))
