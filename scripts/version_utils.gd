class_name VersionUtils
extends RefCounted

## Сравнение версий игры и разбор файла проверки обновлений.
## Вынесено из main.gd без изменения поведения.


static func parse_version_info(body: String) -> Dictionary:
	var text := body.strip_edges()
	if text == "":
		return {}
	var parsed = JSON.parse_string(text)
	if parsed is Dictionary:
		return {"version": str(parsed.get("version", "")), "version_code": int(parsed.get("version_code", 0)), "url": str(parsed.get("url", ""))}
	var parts := text.split(" ", false)
	if parts.size() >= 2:
		return {"version": str(parts[0]), "version_code": 0, "url": str(parts[1])}
	return {}


static func version_is_newer(info: Dictionary, local_version: String, local_version_code: int) -> bool:
	var code := int(info.get("version_code", 0))
	if code > 0:
		return code > local_version_code
	var remote := str(info.get("version", "")).split(".")
	var local := local_version.split(".")
	for i in maxi(remote.size(), local.size()):
		var r := int(remote[i]) if i < remote.size() else 0
		var l := int(local[i]) if i < local.size() else 0
		if r != l:
			return r > l
	return false


static func version_parts(version: String) -> Array:
	var parts: Array = []
	for piece in version.strip_edges().split("."):
		parts.append(int(piece))
	while parts.size() < 3:
		parts.append(0)
	return parts


static func version_compatible(client_version: String, host_version: String) -> bool:
	# п.1 v2.0: MAJOR и MINOR должны совпадать; PATCH может отличаться.
	if client_version.strip_edges() == "":
		return false
	var client := version_parts(client_version)
	var host := version_parts(host_version)
	return int(client[0]) == int(host[0]) and int(client[1]) == int(host[1])
