class_name TriviaManager
extends RefCounted

# Client-side trivia buffer with Elo matching. No endpoint/credentials are
# bundled: with an empty endpoint (default) it serves local fallback items.
const DEFAULT_ELO := 1200
const K_FACTOR := 32.0
const MAX_BUFFER := 50
const LOW_WATER := 5

var endpoint := ""
var elo := DEFAULT_ELO
var buffer: Array = []
var local_fallback: Array = []
var seen_ids := {}
var last_source := "local"


func configure(p_endpoint: String, p_elo: int, fallback: Array) -> void:
	endpoint = p_endpoint.strip_edges()
	elo = clampi(p_elo, 100, 3000)
	local_fallback = fallback.duplicate(true)
	_refill_local()


func needs_prefetch() -> bool:
	return endpoint != "" and buffer.size() <= LOW_WATER


func prefetch_url(count: int = 10) -> String:
	if endpoint == "":
		return ""
	var sep := "&" if "?" in endpoint else "?"
	return "%s%scount=%d&elo=%d" % [endpoint, sep, clampi(count, 1, MAX_BUFFER), elo]


func ingest(payload: Variant) -> int:
	var items: Array = []
	if payload is Array:
		items = payload
	elif payload is Dictionary:
		items = payload.get("questions", payload.get("results", []))
	var added := 0
	for raw in items:
		if not raw is Dictionary or buffer.size() >= MAX_BUFFER:
			continue
		var item: Dictionary = raw
		var qid := str(item.get("id", item.get("question", ""))).hash()
		if seen_ids.has(qid) or str(item.get("question", "")) == "":
			continue
		seen_ids[qid] = true
		buffer.append({
			"id": qid, "question": str(item.get("question", "")),
			"answers": item.get("answers", item.get("options", [])),
			"correct": int(item.get("correct", item.get("correct_index", 0))),
			"elo": int(item.get("elo", item.get("rating", DEFAULT_ELO))),
			"source": "proxy",
		})
		added += 1
	if added > 0:
		last_source = "proxy"
	return added


func next_question() -> Dictionary:
	if buffer.is_empty():
		_refill_local()
	if buffer.is_empty():
		return {}
	# Closest Elo first: fair difficulty for current wisdom/rating.
	var best := 0
	for i in buffer.size():
		if absi(int(buffer[i].get("elo", DEFAULT_ELO)) - elo) < absi(int(buffer[best].get("elo", DEFAULT_ELO)) - elo):
			best = i
	var item: Dictionary = buffer[best]
	buffer.remove_at(best)
	last_source = str(item.get("source", "local"))
	return item


func record_answer(question_elo: int, correct: bool) -> int:
	var expected := 1.0 / (1.0 + pow(10.0, float(question_elo - elo) / 400.0))
	elo = clampi(int(round(float(elo) + K_FACTOR * ((1.0 if correct else 0.0) - expected))), 100, 3000)
	return elo


func _refill_local() -> void:
	for raw in local_fallback:
		if buffer.size() >= MAX_BUFFER:
			break
		if raw is Dictionary:
			var item: Dictionary = raw.duplicate(true)
			item["source"] = "local"
			if not item.has("elo"):
				item["elo"] = DEFAULT_ELO
			buffer.append(item)
