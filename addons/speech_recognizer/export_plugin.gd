@tool
extends EditorPlugin

# Godot Android plugin v2 packaging: the prebuilt AAR (built from
# android_plugin/ with Gradle) is added to the Gradle Android export.
# The AAR manifest declares RECORD_AUDIO and the v2 plugin meta-data.

var export_plugin: EditorExportPlugin


class SpeechExportPlugin:
	extends EditorExportPlugin

	func _get_name() -> String:
		return "SpeechRecognizerPlugin"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		if debug:
			return PackedStringArray(["res://addons/speech_recognizer/bin/debug/SpeechRecognizerPlugin.aar"])
		return PackedStringArray(["res://addons/speech_recognizer/bin/release/SpeechRecognizerPlugin.aar"])


func _enter_tree() -> void:
	export_plugin = SpeechExportPlugin.new()
	add_export_plugin(export_plugin)


func _exit_tree() -> void:
	remove_export_plugin(export_plugin)
	export_plugin = null
