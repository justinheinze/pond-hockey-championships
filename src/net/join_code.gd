class_name JoinCode
extends RefCounted
## The code a host reads out to their friends: their address and port as eight
## letters and digits, like  7KQ2-M9XA. It hides nothing, it is only easier
## to say than an address. An address typed in full works as well.

## No I, L, O or U: they read as 1, 1, 0 and V.
const LETTERS := "0123456789ABCDEFGHJKMNPQRSTVWXYZ"
const ROOM_LEN := 6


## Generate a random 6-character room code (e.g. K7M-4NP) for Cloudflare room matchmaking.
static func random_room() -> String:
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var raw := ""
	for _i in ROOM_LEN:
		raw += LETTERS[rng.randi_range(0, LETTERS.length() - 1)]
	return raw.substr(0, 3) + "-" + raw.substr(3, 3)


## Return canonical room code ("XXX-XXX") if `text` is a 6-char room code, else "".
static func parse_room(text: String) -> String:
	var tidy := text.strip_edges().to_upper()
	if tidy == "" or "." in tidy or ":" in tidy:
		return ""
	var code := ""
	for letter in tidy:
		if letter in "- ":
			continue
		code += {"I": "1", "L": "1", "O": "0", "U": "V"}.get(letter, letter)
	if code.length() != ROOM_LEN:
		return ""
	for letter in code:
		if LETTERS.find(letter) < 0:
			return ""
	return code.substr(0, 3) + "-" + code.substr(3, 3)


## The code for an IPv4 address and a port no more than 15 above `base`.
## Empty if the address or port can't be put in a code.
static func encode(address: String, port: int, base: int) -> String:
	var parts := address.split(".")
	if parts.size() != 4 or port < base or port > base + 15:
		return ""
	var value := 0
	for part in parts:
		if not part.is_valid_int() or int(part) < 0 or int(part) > 255:
			return ""
		value = (value << 8) | int(part)
	value = (value << 4) | (port - base)
	value = (value << 4) | _check(value)
	var text := ""
	for i in 8:
		text = LETTERS[value & 31] + text
		value >>= 5
	return text.substr(0, 4) + "-" + text.substr(4)


## Where a room code, legacy IP code, or typed address leads:
## {"room": "XXX-XXX"} for a 6-char room code, or {"address", "port"} for a
## direct address / 8-char legacy code, or empty if it can't be read.
static func decode(text: String, base: int) -> Dictionary:
	var room := parse_room(text)
	if room != "":
		return {"room": room}
	var tidy := text.strip_edges().to_upper()
	if tidy == "":
		return {}
	var code := ""
	for letter in tidy:
		if letter in "- ":
			continue
		code += {"I": "1", "L": "1", "O": "0", "U": "V"}.get(letter, letter)
	if code.length() == 8 and "." not in tidy and ":" not in tidy:
		var value := 0
		var ok := true
		for letter in code:
			var at := LETTERS.find(letter)
			ok = ok and at >= 0
			value = (value << 5) | maxi(at, 0)
		if ok and (value & 15) == _check(value >> 4):
			var port := base + ((value >> 4) & 15)
			var ip := value >> 8
			return {"address": "%d.%d.%d.%d" % [(ip >> 24) & 255, (ip >> 16) & 255, (ip >> 8) & 255, ip & 255], "port": port}
	# An address, with or without a port.
	var address := text.strip_edges().to_lower()
	var port := base
	var colon := address.rfind(":")
	if colon > 0 and address.count(":") == 1:
		var tail := address.substr(colon + 1)
		if not tail.is_valid_int() or int(tail) < 1 or int(tail) > 65535:
			return {}
		port = int(tail)
		address = address.substr(0, colon)
	if address.length() < 3 or address.length() > 253 or "." not in address and address != "localhost":
		return {}
	for letter in address:
		if letter not in "abcdefghijklmnopqrstuvwxyz0123456789.-":
			return {}
	return {"address": address, "port": port}


## Four bits that catch most slips of the tongue.
static func _check(value: int) -> int:
	var sum := 7
	while value > 0:
		sum = (sum * 3 + (value & 15)) & 0xFFFF
		value >>= 4
	return sum & 15


## True for an address that only works on the same network (or not at all
## from outside): 10.x, 172.16-31.x, 192.168.x, and a carrier's 100.64-127.x.
static func private(address: String) -> bool:
	var parts := address.split(".")
	if parts.size() != 4:
		return true
	var a := int(parts[0])
	var b := int(parts[1])
	return a == 10 or a == 127 or (a == 172 and b >= 16 and b <= 31) or (a == 192 and b == 168) \
		or (a == 100 and b >= 64 and b <= 127) or (a == 169 and b == 254) or a == 0
