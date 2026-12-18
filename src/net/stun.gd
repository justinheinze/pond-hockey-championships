class_name StunProbe
extends RefCounted
## Non-blocking RFC 5389 STUN binding probe on a specific local UDP port.
## Closes its temporary UDP socket the moment it finishes so ENet can bind
## the exact same local port and inherit the router's NAT mapping.

const SERVERS := [
	["stun.cloudflare.com", 3478],
	["stun.l.google.com", 19302],
]
const MAGIC := 0x2112A442

var local_port := 0
var public_ip := ""
var public_port := 0
var cone := false
var done := false

var _udp: PacketPeerUDP
var _elapsed := 0.0
var _timeout := 1.2
var _first_reply := -1.0
var _queries: Array = []    # [{host, port, dns_id, ip, tid, sent, reply_ip, reply_port}]
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


func start(port: int, timeout_sec := 1.2) -> Error:
	close()
	local_port = port
	public_ip = ""
	public_port = 0
	cone = false
	done = false
	_elapsed = 0.0
	_timeout = timeout_sec
	_first_reply = -1.0
	_queries.clear()

	_udp = PacketPeerUDP.new()
	var err := _udp.bind(local_port)
	if err != OK:
		_udp = null
		done = true
		return err
	if local_port == 0:
		local_port = _udp.get_local_port()

	for entry: Array in SERVERS:
		var tid := PackedByteArray()
		tid.resize(12)
		for i in 12:
			tid[i] = _rng.randi_range(0, 255)
		var host_name: String = entry[0]
		var dns_id := IP.resolve_hostname_queue_item(host_name, IP.TYPE_IPV4)
		_queries.append({
			"host": host_name,
			"port": int(entry[1]),
			"dns_id": dns_id,
			"ip": "",
			"tid": tid,
			"sent": false,
			"resend_at": 0.0,
			"reply_ip": "",
			"reply_port": 0,
		})
	return OK


func endpoint() -> String:
	return "%s:%d" % [public_ip, public_port] if public_ip != "" and public_port > 0 else ""


func poll(dt: float) -> bool:
	if done:
		return true
	_elapsed += dt
	if _udp == null:
		done = true
		return true

	# Advance async DNS and send/re-send binding requests.
	for q: Dictionary in _queries:
		if q.reply_ip != "":
			continue
		if q.ip == "" and q.dns_id != IP.RESOLVER_INVALID_ID:
			var st := IP.get_resolve_item_status(q.dns_id)
			if st == IP.RESOLVER_STATUS_DONE:
				q.ip = IP.get_resolve_item_address(q.dns_id)
				IP.erase_resolve_item(q.dns_id)
				q.dns_id = IP.RESOLVER_INVALID_ID
			elif st == IP.RESOLVER_STATUS_ERROR:
				IP.erase_resolve_item(q.dns_id)
				q.dns_id = IP.RESOLVER_INVALID_ID
		if q.ip != "" and (not q.sent or _elapsed >= q.resend_at):
			_send_request(q.ip, q.port, q.tid)
			q.sent = true
			q.resend_at = _elapsed + 0.35

	# Drain STUN replies.
	while _udp.get_available_packet_count() > 0:
		var pkt := _udp.get_packet()
		var parsed := _parse_reply(pkt)
		if parsed.is_empty():
			continue
		for q: Dictionary in _queries:
			if q.reply_ip == "" and q.tid == parsed.tid:
				q.reply_ip = parsed.ip
				q.reply_port = parsed.port
				if _first_reply < 0.0:
					_first_reply = _elapsed
				break

	var replies := 0
	for q: Dictionary in _queries:
		if q.reply_ip != "":
			replies += 1

	# Finish once all servers answered, or 0.35s after the first answer, or on timeout.
	if replies == _queries.size() or (_first_reply >= 0.0 and _elapsed - _first_reply >= 0.35) or _elapsed >= _timeout:
		_finish()
		return true
	return false


func close() -> void:
	for q: Dictionary in _queries:
		if q.get("dns_id", IP.RESOLVER_INVALID_ID) != IP.RESOLVER_INVALID_ID:
			IP.erase_resolve_item(q.dns_id)
			q.dns_id = IP.RESOLVER_INVALID_ID
	if _udp != null:
		_udp.close()
		_udp = null
	done = true


func _finish() -> void:
	var ips: Array[String] = []
	var ports: Array[int] = []
	for q: Dictionary in _queries:
		if q.reply_ip != "" and q.reply_port > 0:
			ips.append(q.reply_ip)
			ports.append(q.reply_port)
	if not ips.is_empty():
		public_ip = ips[0]
		public_port = ports[0]
		# Cone NAT preserves the same mapped external port across independent servers.
		cone = true
		for p in ports:
			if p != public_port:
				cone = false
				break
	close()


func _send_request(ip: String, port: int, tid: PackedByteArray) -> void:
	var req := PackedByteArray()
	req.resize(20)
	# Message Type: Binding Request (0x0001), Length: 0 (0x0000), Magic Cookie: 0x2112A442
	req[0] = 0x00
	req[1] = 0x01
	req[2] = 0x00
	req[3] = 0x00
	req[4] = 0x21
	req[5] = 0x12
	req[6] = 0xA4
	req[7] = 0x42
	for i in 12:
		req[8 + i] = tid[i]
	_udp.set_dest_address(ip, port)
	_udp.put_packet(req)


static func _parse_reply(pkt: PackedByteArray) -> Dictionary:
	if pkt.size() < 20:
		return {}
	# Binding Success Response (0x0101) + Magic Cookie.
	if pkt[0] != 0x01 or pkt[1] != 0x01:
		return {}
	if pkt[4] != 0x21 or pkt[5] != 0x12 or pkt[6] != 0xA4 or pkt[7] != 0x42:
		return {}
	var tid := pkt.slice(8, 20)
	var msg_len := (pkt[2] << 8) | pkt[3]
	var limit := mini(20 + msg_len, pkt.size())
	var pos := 20
	var mapped_ip := ""
	var mapped_port := 0
	while pos + 4 <= limit:
		var attr_type := (pkt[pos] << 8) | pkt[pos + 1]
		var attr_len := (pkt[pos + 2] << 8) | pkt[pos + 3]
		var vpos := pos + 4
		if vpos + attr_len > limit:
			break
		# XOR-MAPPED-ADDRESS (0x0020) or MAPPED-ADDRESS (0x0001), IPv4 (family == 0x01).
		if attr_type == 0x0020 and attr_len >= 8 and pkt[vpos + 1] == 0x01:
			var xport := ((pkt[vpos + 2] << 8) | pkt[vpos + 3]) ^ 0x2112
			var ip := "%d.%d.%d.%d" % [
				pkt[vpos + 4] ^ 0x21,
				pkt[vpos + 5] ^ 0x12,
				pkt[vpos + 6] ^ 0xA4,
				pkt[vpos + 7] ^ 0x42,
			]
			return {"tid": tid, "ip": ip, "port": xport}
		if attr_type == 0x0001 and attr_len >= 8 and pkt[vpos + 1] == 0x01:
			mapped_port = (pkt[vpos + 2] << 8) | pkt[vpos + 3]
			mapped_ip = "%d.%d.%d.%d" % [pkt[vpos + 4], pkt[vpos + 5], pkt[vpos + 6], pkt[vpos + 7]]
		pos = vpos + attr_len + ((4 - (attr_len % 4)) % 4)
	if mapped_ip != "" and mapped_port > 0:
		return {"tid": tid, "ip": mapped_ip, "port": mapped_port}
	return {}
