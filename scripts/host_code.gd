class_name HostCode
extends RefCounted

## Разбор кода хоста (адрес:порт) и relay-кодов комнат.
## Вынесено из main.gd без изменения поведения.


static func parse_host_code(text: String, default_port: int) -> Array:
	# Код хоста: "адрес", "адрес:порт", "ddns.example:7777" или URL-подобный ввод.
	var value := text.strip_edges()
	if value.begins_with("udp://"):
		value = value.substr(6)
	elif value.begins_with("http://"):
		value = value.substr(7)
	elif value.begins_with("https://"):
		value = value.substr(8)
	value = value.split("/")[0].strip_edges()
	var port := default_port
	var colon := value.rfind(":")
	if colon > 0:
		var port_text := value.substr(colon + 1)
		if port_text.is_valid_int():
			var parsed_port := int(port_text)
			if parsed_port > 0 and parsed_port <= 65535:
				port = parsed_port
				value = value.substr(0, colon)
	return [value.strip_edges(), port]


static func host_code_text(address: String, port: int) -> String:
	return "%s:%d" % [address, port]


static func make_relay_room_code() -> String:
	var alphabet := "ABCDEFGHJKMNPQRSTUVWXYZ23456789"
	var code := ""
	for i in 8:
		code += alphabet[randi_range(0, alphabet.length() - 1)]
	return code


static func normalize_relay_code(text: String) -> String:
	# v4.5: strict code = exactly 8 chars from the generator alphabet
	# (no I/L/O/0/1). Pasted invite text: extract the standalone code token.
	var upper := text.strip_edges().to_upper()
	var compact := ""
	for ch in upper:
		if RelayPeer.ROOM_CODE_ALPHABET.contains(ch):
			compact += ch
		elif ch in [" ", "-", "\n", "\r", "\t"]:
			continue
		else:
			compact = ""
			break
	if RelayPeer.is_valid_room_code(compact):
		return compact
	var regex := RegEx.new()
	if regex.compile("(?<![A-Z0-9])[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{8}(?![A-Z0-9])") == OK:
		for m in regex.search_all(upper):
			var candidate := m.get_string()
			if RelayPeer.is_valid_room_code(candidate):
				return candidate
	return ""


static func is_relay_code(text: String) -> bool:
	if text.strip_edges().contains(".") and normalize_relay_code(text) == "":
		return false
	return RelayPeer.is_valid_room_code(normalize_relay_code(text))
