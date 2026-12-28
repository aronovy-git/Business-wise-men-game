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
var language := "ru"
var last_proxy_status := "fallback"
var stats_path := "user://trivia_stats.json"
var stats := {}
var session_start_elo := DEFAULT_ELO


func configure(p_endpoint: String, p_elo: int, fallback: Array, p_language: String = "ru") -> void:
	endpoint = p_endpoint.strip_edges()
	language = p_language if p_language in ["ru", "en", "he"] else "ru"
	_load_stats()
	elo = clampi(p_elo, 100, 3000)
	session_start_elo = elo
	local_fallback = fallback.duplicate(true)
	last_proxy_status = "fallback" if endpoint == "" else "idle"
	_refill_local()


func _default_stats() -> Dictionary:
	return {"elo": DEFAULT_ELO, "total": 0, "correct": 0, "wrong": 0,
		"streak": 0, "best_streak": 0, "wisdom_earned": 0,
		"elo_history": [], "by_difficulty": {}, "by_category": {}}


func _load_stats() -> void:
	stats = _default_stats()
	if FileAccess.file_exists(stats_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(stats_path))
		if parsed is Dictionary:
			for key in parsed:
				stats[key] = parsed[key]


func save_stats() -> void:
	stats["elo"] = elo
	var file := FileAccess.open(stats_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(stats))


func reset_stats() -> void:
	stats = _default_stats()
	elo = DEFAULT_ELO
	session_start_elo = elo
	seen_ids.clear()
	save_stats()


func difficulty_for_elo(value: int) -> String:
	return "easy" if value < 1050 else ("medium" if value < 1350 else "hard")


func stats_snapshot() -> Dictionary:
	var total := int(stats.get("total", 0))
	var correct := int(stats.get("correct", 0))
	var buffers := {"ru": 0, "en": 0, "he": 0}
	buffers[language] = buffer.size()
	return {"elo": elo, "session_delta": elo - session_start_elo,
		"total": total, "correct": correct, "wrong": int(stats.get("wrong", 0)),
		"accuracy": 100.0 * float(correct) / float(maxi(total, 1)) if total > 0 else 0.0,
		"streak": int(stats.get("streak", 0)), "best_streak": int(stats.get("best_streak", 0)),
		"wisdom_earned": int(stats.get("wisdom_earned", 0)),
		"elo_history": stats.get("elo_history", []),
		"by_difficulty": stats.get("by_difficulty", {}),
		"by_category": stats.get("by_category", {}),
		"buffers": buffers, "seen_count": seen_ids.size(),
		"last_proxy_status": last_proxy_status, "source": last_source}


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
		last_proxy_status = "ok"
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


func record_answer(question_elo: int, correct: bool, difficulty: String = "", category: String = "general", wisdom_gain: int = 0) -> int:
	if stats.is_empty():
		_load_stats()
	var expected := 1.0 / (1.0 + pow(10.0, float(question_elo - elo) / 400.0))
	elo = clampi(int(round(float(elo) + K_FACTOR * ((1.0 if correct else 0.0) - expected))), 100, 3000)
	var diff := difficulty if difficulty in ["easy", "medium", "hard"] else difficulty_for_elo(question_elo)
	stats["total"] = int(stats.get("total", 0)) + 1
	stats["correct" if correct else "wrong"] = int(stats.get("correct" if correct else "wrong", 0)) + 1
	stats["streak"] = int(stats.get("streak", 0)) + 1 if correct else 0
	stats["best_streak"] = maxi(int(stats.get("best_streak", 0)), int(stats["streak"]))
	stats["wisdom_earned"] = int(stats.get("wisdom_earned", 0)) + maxi(wisdom_gain, 0)
	var history: Array = stats.get("elo_history", [])
	history.append(elo)
	while history.size() > 100:
		history.pop_front()
	stats["elo_history"] = history
	for bucket_name in ["by_difficulty", "by_category"]:
		var key := diff if bucket_name == "by_difficulty" else category
		var bucket: Dictionary = stats.get(bucket_name, {})
		var row: Dictionary = bucket.get(key, {"total": 0, "correct": 0})
		row["total"] = int(row.get("total", 0)) + 1
		row["correct"] = int(row.get("correct", 0)) + (1 if correct else 0)
		bucket[key] = row
		stats[bucket_name] = bucket
	save_stats()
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
