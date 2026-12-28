extends Node
## GameLogger (v4.3, backlog item 6): in-memory ring buffer with level
## filtering and a WhatsApp-ready report. Collection runs always (so errors
## are already there when the developer name YURA is entered); the UI that
## exposes it is developer-only (item 7, gated in main.gd).

enum LogLevel { DEBUG = 0, INFO = 1, WARNING = 2, ERROR = 3 }

const MAX_ENTRIES := 1500
const REGULAR_RING_MAX := 100
var developer_mode := false
func set_developer_mode(v: bool) -> void:
	developer_mode = v
	_trim_buffers()
func _trim_buffers() -> void:
	var cap := MAX_ENTRIES if developer_mode else REGULAR_RING_MAX
	while entries.size() > cap: entries.pop_front()
	while _session_lines.size() > (SESSION_BUFFER_MAX if developer_mode else REGULAR_RING_MAX + 1): _session_lines.remove_at(1)
const SESSION_LOG_DIR := "user://logs"
const MAX_SESSION_LOGS := 10
const SESSION_BUFFER_MAX := 1500
const LEVEL_TAGS := ["DBG", "INF", "WRN", "ERR"]
const LEVEL_NAMES := ["DEBUG", "INFO", "WARNING", "ERROR"]

var entries: Array[Dictionary] = []
var min_level: int = LogLevel.INFO
const MATCH_LOG_DIR := "user://match_logs"
const MAX_MATCH_LOGS := 30
var _match_file: FileAccess = null
var _match_path: String = ""
var _session_file: FileAccess = null
var _session_path: String = ""
var _session_lines: Array[String] = []
var disable_file_logging: bool = false  # --simulate: без файлов/flush/буфера


func _ready() -> void:
	var ready_begin_msec := Time.get_ticks_msec()
	var cfg := ConfigFile.new()
	if cfg.load("user://settings.cfg") == OK:
		min_level = clampi(int(cfg.get_value("developer", "log_level", LogLevel.INFO)), 0, 3)
	if "--simulate" in OS.get_cmdline_user_args():
		disable_file_logging = true
	_open_session_log()
	var diag := get_node_or_null("/root/StartupDiagnostics")
	if diag != null:
		info("STARTUP", "[STARTUP] stage=autoload_startup_diagnostics_ready_begin t_ms=%d" % int(diag.get("ready_begin_msec")))
		info("STARTUP", "[STARTUP] stage=autoload_startup_diagnostics_ready_end t_ms=%d" % int(diag.get("ready_end_msec")))
	info("STARTUP", "[STARTUP] stage=autoload_game_logger_ready_begin t_ms=%d" % ready_begin_msec)
	info("SYS", "GameLogger ready version=%s os=%s model=%s filter=%s+ session=%s" % [str(ProjectSettings.get_setting("application/config/version", "?")), OS.get_name(), OS.get_model_name(), LEVEL_NAMES[min_level], _session_path])
	info("STARTUP", "[STARTUP] stage=autoload_game_logger_ready_end t_ms=%d elapsed_ms=%d" % [Time.get_ticks_msec(), Time.get_ticks_msec() - ready_begin_msec])


func _open_session_log() -> void:
	if disable_file_logging:
		return
	DirAccess.make_dir_recursive_absolute(SESSION_LOG_DIR)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	_session_path = "%s/game_%s.log" % [SESSION_LOG_DIR, stamp]
	_session_file = FileAccess.open(_session_path, FileAccess.WRITE)
	_prune_session_logs()


func _prune_session_logs() -> void:
	var dir := DirAccess.open(SESSION_LOG_DIR)
	if dir == null:
		return
	var files: Array = []
	for file_name in dir.get_files():
		if file_name.begins_with("game_") and file_name.ends_with(".log"):
			files.append(file_name)
	files.sort()
	while files.size() > MAX_SESSION_LOGS:
		var oldest := str(files.pop_front())
		if SESSION_LOG_DIR + "/" + oldest != _session_path:
			DirAccess.remove_absolute(SESSION_LOG_DIR + "/" + oldest)


func session_log_path() -> String:
	return _session_path


func get_session_log() -> String:
	# Export order is newest first; the on-disk session file stays
	# chronological because it is append-only.
	var lines: Array[String] = []
	if not _session_lines.is_empty():
		lines.append(_session_lines[0])
	for i in range(_session_lines.size() - 1, 0, -1):
		lines.append(_session_lines[i])
	return "\n".join(lines)


func copy_to_clipboard() -> void:
	DisplayServer.clipboard_set(get_session_log())


func debug(category: String, msg: String) -> void:
	_add(LogLevel.DEBUG, msg, category)


func info(category: String, msg: String) -> void:
	_add(LogLevel.INFO, msg, category)


func warn(category: String, msg: String) -> void:
	_add(LogLevel.WARNING, msg, category)


func error(category: String, msg: String) -> void:
	_add(LogLevel.ERROR, msg, category)


func set_min_level(level: int) -> void:
	min_level = clampi(level, 0, 3)
	var cfg := ConfigFile.new()
	cfg.load("user://settings.cfg")
	cfg.set_value("developer", "log_level", min_level)
	cfg.save("user://settings.cfg")


func _add(level: int, message: String, tag: String) -> void:
	if disable_file_logging:
		if level == LogLevel.WARNING:
			push_warning(message)
		elif level == LogLevel.ERROR:
			push_error(message)
		return
	var now := Time.get_time_dict_from_system()
	var stamp := "%02d:%02d:%02d" % [int(now.hour), int(now.minute), int(now.second)]
	entries.append({
		"timestamp": stamp,
		"level": level,
		"tag": tag,
		"message": message,
	})
	_trim_buffers()
	var line := "[%s] [%s] [%s] %s" % [stamp, LEVEL_NAMES[level], tag, message]
	_session_lines.append(line)
	_trim_buffers()
	if _session_file != null:
		_session_file.store_line(line)
		_session_file.flush()
	if _match_file != null:
		_match_file.store_line(line)
		_match_file.flush()
	match level:
		LogLevel.WARNING:
			push_warning(line)
		LogLevel.ERROR:
			push_error(line)
		LogLevel.INFO:
			print(line)
		_:
			pass  # DEBUG: файл+буфер, консоль не спамим (симуляции)


func log_debug(message: String, tag: String = "APP") -> void:
	_add(LogLevel.DEBUG, message, tag)


func log_info(message: String, tag: String = "APP") -> void:
	_add(LogLevel.INFO, message, tag)


func log_warning(message: String, tag: String = "APP") -> void:
	_add(LogLevel.WARNING, message, tag)


func log_error(message: String, tag: String = "APP") -> void:
	_add(LogLevel.ERROR, message, tag)


func _mask_room_codes(text: String) -> String:
	var regex := RegEx.new()
	if regex.compile("(?<![A-Z0-9])([ABCDEFGHJKMNPQRSTUVWXYZ23456789]{2})[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{4}([ABCDEFGHJKMNPQRSTUVWXYZ23456789]{2})(?![A-Z0-9])") != OK:
		return text
	return regex.sub(text, "$1***$2", true)


func mask_sensitive(text: String) -> String:
	return _mask_room_codes(text)


func get_filtered_logs(p_min_level: int, max_chars: int = 3500) -> String:
	var header_lines: Array[String] = []
	header_lines.append("«Мудрец и Бизнесмен» log report")
	header_lines.append("Version: %s" % str(ProjectSettings.get_setting("application/config/version", "?")))
	header_lines.append("Platform: %s / %s" % [OS.get_name(), OS.get_model_name()])
	header_lines.append("Filter: %s+" % LEVEL_NAMES[clampi(p_min_level, 0, 3)])
	header_lines.append("Order: newest first")
	header_lines.append("---")
	var body_lines: Array[String] = []
	for entry_index in range(entries.size() - 1, -1, -1):
		var entry: Dictionary = entries[entry_index]
		if int(entry.get("level", 0)) >= p_min_level:
			body_lines.append("[%s] [%s] [%s] %s" % [
				str(entry.get("timestamp", "")),
				LEVEL_NAMES[clampi(int(entry.get("level", 0)), 0, 3)],
				str(entry.get("tag", "APP")),
				str(entry.get("message", "")),
			])
	if body_lines.is_empty():
		body_lines.append("(no entries at this level)")
	# Length guard: body is newest first, keep the freshest entries.
	var header := "\n".join(header_lines) + "\n"
	var budget := maxi(max_chars - header.length(), 200)
	var kept: Array[String] = []
	var used := 0
	for line in body_lines:
		var cost := line.length() + 1
		if used + cost > budget and not kept.is_empty():
			break
		kept.append(line)
		used += cost
	return _mask_room_codes(header + "\n".join(kept))


func start_match_log(code: String) -> String:
	if disable_file_logging:
		return ""
	end_match_log()
	DirAccess.make_dir_recursive_absolute(MATCH_LOG_DIR)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	var safe_code := code.strip_edges().to_upper()
	if safe_code == "":
		safe_code = "LOCAL"
	_match_path = "%s/match_%s_%s.log" % [MATCH_LOG_DIR, stamp, safe_code]
	_match_file = FileAccess.open(_match_path, FileAccess.WRITE)
	if _match_file != null:
		_match_file.store_line("«Мудрец и Бизнесмен» match log")
		_match_file.store_line("Version: %s" % str(ProjectSettings.get_setting("application/config/version", "?")))
		_match_file.store_line("Platform: %s / %s" % [OS.get_name(), OS.get_model_name()])
		_match_file.store_line("Room/code: %s" % safe_code)
		_match_file.store_line("Started: %s" % Time.get_datetime_string_from_system())
		_match_file.store_line("---")
		_match_file.flush()
	_prune_match_logs()
	return _match_path


func end_match_log() -> void:
	if _match_file != null:
		_match_file.store_line("--- match ended %s" % Time.get_datetime_string_from_system())
		_match_file.close()
		_match_file = null
	_match_path = ""


func current_match_path() -> String:
	return _match_path


func list_match_logs() -> Array:
	var result: Array = []
	var dir := DirAccess.open(MATCH_LOG_DIR)
	if dir == null:
		return result
	for file_name in dir.get_files():
		if not file_name.ends_with(".log"):
			continue
		var path := MATCH_LOG_DIR + "/" + file_name
		result.append({
			"name": file_name,
			"path": path,
			"size": FileAccess.get_file_as_bytes(path).size(),
			"mtime": FileAccess.get_modified_time(path),
		})
	# History UI and reports: newest match first.
	result.sort_custom(func(a, b):
		if int(a["mtime"]) == int(b["mtime"]):
			return str(a["name"]) > str(b["name"])
		return int(a["mtime"]) > int(b["mtime"]))
	return result


func _prune_match_logs() -> void:
	var logs := list_match_logs()
	while logs.size() > MAX_MATCH_LOGS:
		var oldest: Dictionary = logs.pop_back()
		if str(oldest["path"]) != _match_path:
			DirAccess.remove_absolute(str(oldest["path"]))


func delete_match_logs(paths: Array) -> int:
	var deleted := 0
	for path_variant in paths:
		var path := str(path_variant)
		if path == _match_path:
			continue
		if DirAccess.remove_absolute(path) == OK:
			deleted += 1
	return deleted


func _line_level(line: String) -> int:
	for i in LEVEL_TAGS.size():
		if line.contains("[" + LEVEL_TAGS[i] + "]") or line.contains("[" + LEVEL_NAMES[i] + "]"):
			return i
	return -1


func compile_match_report(paths: Array, p_min_level: int, max_chars: int = 3500) -> String:
	# Отчёт по выбранным матчам: свежие матчи и записи первыми.
	var selected: Array = []
	for item in list_match_logs():
		if str(item["path"]) in paths:
			selected.append(item)
	var header := "«Мудрец и Бизнесмен» match logs report\nVersion: %s\nPlatform: %s / %s\nFilter: %s+\nOrder: newest first\nMatches: %d\n---" % [
		str(ProjectSettings.get_setting("application/config/version", "?")), OS.get_name(), OS.get_model_name(),
		LEVEL_NAMES[clampi(p_min_level, 0, 3)], selected.size()]
	var sections: Array[String] = []
	for item in selected:
		var lines: Array[String] = ["=== %s (%d bytes) ===" % [str(item["name"]), int(item["size"])]]
		var raw_lines := FileAccess.get_file_as_string(str(item["path"])).split("\n")
		var file_header: Array[String] = []
		var body: Array[String] = []
		var in_header := true
		for line in raw_lines:
			if in_header:
				file_header.append(line)
				if line == "---":
					in_header = false
				continue
			var lvl := _line_level(line)
			if lvl == -1 or lvl >= p_min_level:
				body.append(line)
		lines.append_array(file_header)
		for i in range(body.size() - 1, -1, -1):
			lines.append(body[i])
		sections.append("\n".join(lines))
	var full := _mask_room_codes(header + "\n" + "\n\n".join(sections))
	if full.length() <= max_chars:
		return full
	return full.substr(0, maxi(max_chars - 40, 200)) + "\n…(truncated; newest entries kept, full report in ZIP/clipboard)"
