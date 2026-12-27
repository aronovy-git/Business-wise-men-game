class_name AdvisorExporter
extends RefCounted

## Exports the once-per-lap private consultation as plain text.
## Hard cap: 3800 characters, so clipboard/share payloads stay small
## on Android, iOS and desktop. Truncation prefers a paragraph/line
## boundary and always leaves room for the ellipsis marker.
const MAX_CHARS := 3800


static func format_export(title: String, body: String, max_chars: int = MAX_CHARS) -> String:
	var limit := maxi(max_chars, 32)
	var text := title.strip_edges() + "\n\n" + body.strip_edges()
	if text.length() <= limit:
		return text
	var marker := "\n…"
	var cut := text.substr(0, limit - marker.length())
	var boundary := maxi(cut.rfind("\n\n"), cut.rfind("\n"))
	if boundary > limit / 2:
		cut = cut.substr(0, boundary)
	return cut.strip_edges() + marker


static func copy_to_clipboard(text: String) -> bool:
	if text == "":
		return false
	# DisplayServer clipboard is the universal path: Android, iOS,
	# Windows, macOS and Linux. Reading it back is not reliable on
	# mobile (permissions/focus), so success means "set was issued".
	DisplayServer.clipboard_set(text)
	return true
