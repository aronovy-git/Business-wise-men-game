extends Node
## Startup diagnostics and safe-start marker.
## The external Windows launcher owns recovery before Godot scripts can run;
## this autoload records what the engine actually selected once scripts start.

const MARKER_PATH := "user://startup_in_progress.json"
const LAST_SUCCESS_PATH := "user://startup_last_success.json"
const LOG_PATH := "user://logs/startup_diagnostics.log"
const MAX_LOG_BYTES := 262144
const RENDERER_MODES := {
	"default": [],
	"opengl": ["--rendering-method", "gl_compatibility", "--rendering-driver", "opengl3"],
	"angle": ["--rendering-method", "gl_compatibility", "--rendering-driver", "opengl3_angle"],
	"vulkan": ["--rendering-method", "mobile", "--rendering-driver", "vulkan"],
	"d3d12": ["--rendering-method", "mobile", "--rendering-driver", "d3d12"],
}

var previous_marker: Dictionary = {}
var _started_msec: int = 0
var ready_begin_msec: int = 0
var ready_end_msec: int = 0


static func renderer_modes() -> Dictionary:
	return RENDERER_MODES.duplicate(true)


static func next_fallback_mode(mode: String) -> String:
	match mode:
		"default", "opengl":
			return "angle"
		"angle":
			return "vulkan"
		"vulkan":
			return "d3d12"
		_:
			return ""


func _ready() -> void:
	ready_begin_msec = Time.get_ticks_msec()
	_started_msec = ready_begin_msec
	_log("[STARTUP] stage=autoload_startup_diagnostics_ready_begin t_ms=%d" % ready_begin_msec)
	previous_marker = _read_json(MARKER_PATH)
	_write_json(MARKER_PATH, _snapshot("autoload_ready"))
	_log("startup_begin previous_incomplete=%s snapshot=%s" % [str(not previous_marker.is_empty()), JSON.stringify(_snapshot("autoload_ready"))])
	if not previous_marker.is_empty():
		_log("previous_startup_incomplete marker=%s" % JSON.stringify(previous_marker))
	ready_end_msec = Time.get_ticks_msec()
	_log("[STARTUP] stage=autoload_startup_diagnostics_ready_end t_ms=%d elapsed_ms=%d" % [ready_end_msec, ready_end_msec - ready_begin_msec])


func mark_stage(stage: String) -> void:
	_write_json(MARKER_PATH, _snapshot(stage))
	_log("startup_stage stage=%s elapsed_ms=%d" % [stage, Time.get_ticks_msec() - _started_msec])


func mark_success() -> void:
	var snapshot := _snapshot("first_frame")
	_write_json(LAST_SUCCESS_PATH, snapshot)
	if FileAccess.file_exists(MARKER_PATH):
		DirAccess.remove_absolute(MARKER_PATH)
	_log("startup_success elapsed_ms=%d snapshot=%s" % [Time.get_ticks_msec() - _started_msec, JSON.stringify(snapshot)])


func _snapshot(stage: String) -> Dictionary:
	var engine: Dictionary = Engine.get_version_info()
	var memory: Dictionary = OS.get_memory_info()
	return {
		"stage": stage,
		"timestamp": Time.get_datetime_string_from_system(true),
		"app_version": str(ProjectSettings.get_setting("application/config/version", "?")),
		"engine_version": "%s.%s.%s.%s" % [engine.get("major", "?"), engine.get("minor", "?"), engine.get("patch", "?"), engine.get("status", "?")],
		"os": OS.get_name(),
		"os_version": OS.get_version(),
		"display_server": DisplayServer.get_name(),
		"requested_rendering_method": str(ProjectSettings.get_setting("rendering/renderer/rendering_method", "?")),
		# Godot 4.3 has no RenderingServer.get_current_rendering_* API;
		# adapter name/vendor/API below are the actual initialized device.
		"configured_gl_driver": str(ProjectSettings.get_setting("rendering/gl_compatibility/driver", "")),
		"configured_rendering_device_driver": str(ProjectSettings.get_setting("rendering/rendering_device/driver", "")),
		"video_adapter": RenderingServer.get_video_adapter_name(),
		"video_vendor": RenderingServer.get_video_adapter_vendor(),
		"video_api_version": RenderingServer.get_video_adapter_api_version(),
		"processor": OS.get_processor_name(),
		"processor_count": OS.get_processor_count(),
		"memory_physical": int(memory.get("physical", 0)),
		"memory_free": int(memory.get("free", 0)),
		"memory_available": int(memory.get("available", 0)),
		"renderer_args": _renderer_args(),
		"user_data_dir": OS.get_user_data_dir(),
	}


func _renderer_args() -> Array:
	var result: Array = []
	var args := OS.get_cmdline_args()
	for i in range(args.size()):
		if args[i] in ["--rendering-method", "--rendering-driver", "--verbose"]:
			result.append(args[i])
			if args[i] != "--verbose" and i + 1 < args.size():
				result.append(args[i + 1])
	return result


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	return parsed if parsed is Dictionary else {}


func _write_json(path: String, value: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(value, "\t"))
		file.flush()


func _log(message: String) -> void:
	DirAccess.make_dir_recursive_absolute("user://logs")
	if FileAccess.file_exists(LOG_PATH) and FileAccess.get_file_as_bytes(LOG_PATH).size() > MAX_LOG_BYTES:
		var previous := LOG_PATH + ".1"
		if FileAccess.file_exists(previous):
			DirAccess.remove_absolute(previous)
		DirAccess.rename_absolute(LOG_PATH, previous)
	var file := FileAccess.open(LOG_PATH, FileAccess.READ_WRITE)
	if file == null:
		file = FileAccess.open(LOG_PATH, FileAccess.WRITE)
	if file == null:
		return
	file.seek_end()
	file.store_line("[%s] [INFO] [STARTUP] %s" % [Time.get_datetime_string_from_system(true), message])
	file.flush()
	print("[STARTUP] ", message)
