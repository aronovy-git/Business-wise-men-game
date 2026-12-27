class_name LogHighlight
extends RefCounted

## BBCode-подсветка журнала: экранирование и окраска чисел.
## Единая палитра параметров для журнала и информационных областей.
const COLOUR_GAIN := "#43d17c"
const COLOUR_LOSS := "#ff6b6b"
const COLOUR_NEUTRAL := "#ffd166"
const COLOUR_ENTERPRISE := "#ffb35c"
const COLOUR_SPIRITUAL := "#35c4b5"
const ColourUtils := preload("res://scripts/color_utils.gd")
const DEFAULT_BG := Color(0.07, 0.09, 0.11)


static var _palette_cache: Dictionary = {}


static func palette_for_background(bg: Color) -> Dictionary:
	# Automatic contrast: semantic hues are kept, lightness is moved
	# until WCAG >= 4.5 against the actual surface (dark or light).
	var cache_key := bg.to_html(false)
	if _palette_cache.has(cache_key):
		return _palette_cache[cache_key]
	var palette := {
		"gain": "#" + ColourUtils.contrast_safe(Color.html(COLOUR_GAIN), bg).to_html(false),
		"loss": "#" + ColourUtils.contrast_safe(Color.html(COLOUR_LOSS), bg).to_html(false),
		"neutral": "#" + ColourUtils.contrast_safe(Color.html(COLOUR_NEUTRAL), bg).to_html(false),
		"enterprise": "#" + ColourUtils.contrast_safe(Color.html(COLOUR_ENTERPRISE), bg).to_html(false),
		"spiritual": "#" + ColourUtils.contrast_safe(Color.html(COLOUR_SPIRITUAL), bg).to_html(false),
	}
	_palette_cache[cache_key] = palette
	return palette


static func bbcode_escape(text: String) -> String:
	return text.replace("[", "[lb]").replace("]", "[rb]")


static func bbcode_bold_colour(text: String, colour: String) -> String:
	return "[b][color=%s]%s[/color][/b]" % [colour, bbcode_escape(text)]


static func highlight_log_numbers(text: String, bg: Color = DEFAULT_BG) -> String:
	# Colour numbers outside existing BBCode highlights. Explicit gains are
	# green, explicit losses red, unsigned/neutral values yellow. Tracking
	# colour depth avoids recolouring bot numbers inside player names and
	# numbers in nested donation/revaluation fragments. Placeholders have
	# already been substituted, so %s/%d cannot be damaged here.
	var palette := palette_for_background(bg)
	var regex := RegEx.new()
	if regex.compile("\\[[^\\]]+\\]|\u2066?[+\\-−]?\\d+(?:[ .,]\\d+)?%?\u2069?") != OK:
		return text
	var result := ""
	var cursor := 0
	var colour_depth := 0
	for found in regex.search_all(text):
		var token := found.get_string()
		result += text.substr(cursor, found.get_start() - cursor)
		if token.begins_with("[color="):
			colour_depth += 1
			result += token
		elif token == "[/color]":
			colour_depth = maxi(0, colour_depth - 1)
			result += token
		elif token.begins_with("["):
			result += token
		elif colour_depth > 0:
			result += token
		else:
			var colour := str(palette["neutral"])
			if token.contains("+"):
				colour = str(palette["gain"])
			elif token.contains("-") or token.contains("−"):
				colour = str(palette["loss"])
			result += "[b][color=%s]%s[/color][/b]" % [colour, token]
		cursor = found.get_end()
	result += text.substr(cursor)
	return result
