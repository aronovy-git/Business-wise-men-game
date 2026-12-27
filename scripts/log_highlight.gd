class_name LogHighlight
extends RefCounted

## BBCode-подсветка журнала: экранирование и окраска чисел.
## Единая палитра параметров для журнала и информационных областей.
const COLOUR_GAIN := "#43d17c"
const COLOUR_LOSS := "#ff6b6b"
const COLOUR_NEUTRAL := "#ffd166"
const COLOUR_ENTERPRISE := "#ffb35c"
const COLOUR_SPIRITUAL := "#35c4b5"


static func bbcode_escape(text: String) -> String:
	return text.replace("[", "[lb]").replace("]", "[rb]")


static func bbcode_bold_colour(text: String, colour: String) -> String:
	return "[b][color=%s]%s[/color][/b]" % [colour, bbcode_escape(text)]


static func highlight_log_numbers(text: String) -> String:
	# Colour numbers outside existing BBCode highlights. Explicit gains are
	# green, explicit losses red, unsigned/neutral values yellow. Tracking
	# colour depth avoids recolouring bot numbers inside player names and
	# numbers in nested donation/revaluation fragments. Placeholders have
	# already been substituted, so %s/%d cannot be damaged here.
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
			var colour := COLOUR_NEUTRAL
			if token.contains("+"):
				colour = COLOUR_GAIN
			elif token.contains("-") or token.contains("−"):
				colour = COLOUR_LOSS
			result += "[b][color=%s]%s[/color][/b]" % [colour, token]
		cursor = found.get_end()
	result += text.substr(cursor)
	return result
