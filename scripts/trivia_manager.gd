class_name TriviaManager
extends RefCounted

# One question bank only: data/trivia_bank.json in the repo, refreshed
# weekly by GitHub Actions, downloaded by the client and cached locally.
# No proxy/endpoint code. Offline: cached bank, then local fallback.
const DEFAULT_ELO := 1200
const K_FACTOR := 32.0
const MAX_BUFFER := 500
const BANK_URL := "https://raw.githubusercontent.com/aronovy-git/Business-wise-men-game/main/data/trivia_bank.json"
const BANK_REFRESH_SECONDS := 7 * 24 * 3600
const NEW_SHARE := 0.75  # 75% new / 25% history review
const REPEAT_MIN_GAP := 3  # a question repeats only after >=3 others
const MASTERED_CORRECT := 2

var elo := DEFAULT_ELO
var buffer: Array = []
var bank: Array = []
var local_fallback: Array = []
var last_source := "local"
var language := "ru"
var last_bank_status := "fallback"
var stats_path := "user://trivia_stats.json"
var bank_cache_path := "user://trivia_cache.json"
var built_in: Array = []
var last_updated_timestamp := ""
var built_in_generated_at := ""
var stats := {}
var session_start_elo := DEFAULT_ELO
var user_name := "player"
var answered_ids: Array = []
var last_selection_log := ""
var _all_cache: Array = []
var _all_cache_dirty := true


func configure(p_elo: int, fallback: Array, p_language: String = "ru", p_user: String = "player") -> void:
	user_name = p_user.strip_edges().to_lower() if p_user.strip_edges() != "" else "player"
	stats_path = "user://trivia_user_%s.json" % user_name.validate_filename()
	language = p_language if p_language in ["ru", "en", "he"] else "ru"
	_load_stats()
	answered_ids = stats.get("answered_ids", [])
	elo = clampi(int(stats.get("elo", p_elo)), 100, 3000) if FileAccess.file_exists(stats_path) else clampi(p_elo, 100, 3000)
	session_start_elo = elo
	local_fallback = fallback.duplicate(true)
	_load_built_in()
	_load_bank_cache()
	_refill()


func _default_stats() -> Dictionary:
	return {"elo": DEFAULT_ELO, "total": 0, "correct": 0, "wrong": 0,
		"streak": 0, "best_streak": 0, "wisdom_earned": 0,
		"elo_history": [], "by_difficulty": {}, "by_category": {},
		"question_history": {}, "bank_downloaded_at": 0, "answered_ids": [], "user": "player", "cache_meta": {}}


func _load_stats() -> void:
	stats = _default_stats()
	if FileAccess.file_exists(stats_path):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(stats_path))
		if parsed is Dictionary:
			for key in parsed:
				stats[key] = parsed[key]


func save_stats() -> void:
	stats["elo"] = elo; stats["answered_ids"] = answered_ids; stats["user"] = user_name; stats["cache_meta"] = {"bank_size": all_questions().size(), "updated": last_updated_timestamp}
	var file := FileAccess.open(stats_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(stats))


func reset_stats() -> void:
	var downloaded := int(stats.get("bank_downloaded_at", 0))
	stats = _default_stats()
	stats["bank_downloaded_at"] = downloaded
	elo = DEFAULT_ELO
	session_start_elo = elo
	save_stats()


func difficulty_for_elo(value: int) -> String:
	return "easy" if value < 1050 else ("medium" if value < 1350 else "hard")


func _history() -> Dictionary:
	return stats.get("question_history", {})


func mastered_count() -> int:
	var count := 0
	for qid in _history():
		if int(_history()[qid].get("correct", 0)) >= MASTERED_CORRECT:
			count += 1
	return count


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
		"buffers": buffers, "seen_count": _history().size(),
		"history_count": _history().size(), "mastered_count": mastered_count(),
		"bank_size": all_questions().size(), "last_updated": last_updated_timestamp if last_updated_timestamp != "" else built_in_generated_at, "bank_status": last_bank_status,
"source": last_source}


func needs_bank_refresh(now_unix: int = 0) -> bool:
	var now := now_unix if now_unix > 0 else int(Time.get_unix_time_from_system())
	return now - int(stats.get("bank_downloaded_at", 0)) >= BANK_REFRESH_SECONDS


func _load_bank_cache() -> void:
	_all_cache_dirty = true
	if FileAccess.file_exists(bank_cache_path):
		var cache_file := FileAccess.open(bank_cache_path, FileAccess.READ)
		if cache_file == null or cache_file.get_length() > 8 * 1024 * 1024:
			last_bank_status = "cache_too_large"
			return
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(bank_cache_path))
		if parsed is Dictionary and parsed.get("questions", []) is Array:
			bank = parsed["questions"]
			last_updated_timestamp = str(parsed.get("last_updated_timestamp", ""))
			last_bank_status = "cache"


func ingest_bank(payload: Variant, now_unix: int = 0) -> int:
	var items: Array = []
	if payload is Array:
		items = payload
	elif payload is Dictionary:
		items = payload.get("questions", [])
	var clean: Array = []
	for raw in items:
		if raw is Dictionary and str(raw.get("question", "")) != "":
			clean.append(raw)
	if clean.is_empty():
		last_bank_status = "error"
		return 0
	bank = clean.slice(0, 5000)
	_all_cache_dirty = true
	last_bank_status = "ok"
	last_source = "bank"
	stats["bank_downloaded_at"] = now_unix if now_unix > 0 else int(Time.get_unix_time_from_system())
	save_stats()
	var file := FileAccess.open(bank_cache_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"questions": bank}))
	_refill()
	return bank.size()


func _question_id(item: Dictionary) -> String:
	return str(item.get("id", str(item.get("question", "")).hash()))


func _eligible(item: Dictionary) -> bool:
	var row: Dictionary = _history().get(_question_id(item), {})
	if row.is_empty():
		return true
	return int(stats.get("total", 0)) - int(row.get("last_total", -99)) >= REPEAT_MIN_GAP


func next_question(force_history: bool = false) -> Dictionary:
	if buffer.is_empty():
		_refill()
	var fresh: Array = []
	var review: Array = []
	for item in buffer:
		if not _eligible(item):
			continue
		if _history().has(_question_id(item)):
			review.append(item)
		else:
			fresh.append(item)
	var pool := review if force_history and not review.is_empty() else fresh
	if not force_history and not review.is_empty() and (fresh.is_empty() or randf() >= NEW_SHARE):
		pool = review
	if pool.is_empty():
		pool = fresh if not fresh.is_empty() else review
	if pool.is_empty():
		return {}
	pool.sort_custom(func(a,b): return int(a.get("added_at",0)) > int(b.get("added_at",0)) if int(a.get("added_at",0)) != int(b.get("added_at",0)) else str(a.get("id","")) > str(b.get("id","")))
	var best: Dictionary = pool[0]
	for item in pool:
		if absi(int(item.get("elo", DEFAULT_ELO)) - elo) < absi(int(best.get("elo", DEFAULT_ELO)) - elo):
			best = item
	buffer.erase(best)
	last_selection_log = "user=%s source=cache order=newest_first id=%s added_at=%d policy=1to25" % [user_name, _question_id(best), int(best.get("added_at",0))]
	last_source = str(best.get("source", "bank"))
	return best


func record_answer(question_elo: int, correct: bool, difficulty: String = "", category: String = "general", wisdom_gain: int = 0, question_id: String = "") -> int:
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
	if question_id != "":
		var qhist := _history()
		var qrow: Dictionary = qhist.get(question_id, {"attempts": 0, "correct": 0, "last_total": -99})
		qrow["attempts"] = int(qrow.get("attempts", 0)) + 1
		qrow["correct"] = int(qrow.get("correct", 0)) + (1 if correct else 0)
		qrow["mastered"] = int(qrow["correct"]) >= MASTERED_CORRECT
		qrow["last_total"] = int(stats["total"])
		qhist[question_id] = qrow
		if question_id not in answered_ids: answered_ids.append(question_id)
		stats["question_history"] = qhist
	save_stats()
	return elo


func _refill() -> void:
	buffer.clear()
	var source_items := all_questions()
	if source_items.is_empty(): source_items = local_fallback
	for raw in source_items:
		if buffer.size() >= MAX_BUFFER:
			break
		if raw is Dictionary:
			var item: Dictionary = raw.duplicate(true)
			item["source"] = str(item.get("source", "built-in"))
			if not item.has("elo"):
				item["elo"] = DEFAULT_ELO
			if not item.has("id"):
				item["id"] = str(item.get("question", "")).hash()
			buffer.append(item)


func _normalize(text: String) -> String:
	return text.xml_unescape().strip_edges().to_lower()

func question_hash(item: Dictionary) -> String:
	var answers: Array = []
	for a in item.get("answers", []): answers.append(_normalize(str(a)))
	answers.sort()
	return (_normalize(str(item.get("question", ""))) + "|" + "|".join(answers)).sha256_text()

func _load_built_in() -> void:
	built_in.clear()
	_all_cache_dirty = true
	if FileAccess.file_exists("res://data/trivia_bank.json"):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/trivia_bank.json"))
		if parsed is Dictionary:
			built_in_generated_at = str(parsed.get("generated_at", ""))
			for raw in parsed.get("questions", []):
				if raw is Dictionary:
					var item: Dictionary = raw.duplicate(true); item["source"] = "built-in"; built_in.append(item)

func all_questions() -> Array:
	if not _all_cache_dirty:
		return _all_cache
	var seen := {}; var out: Array = []
	for raw in built_in + bank:
		if out.size() >= 5000:
			break
		if raw is Dictionary:
			var h := question_hash(raw)
			if not seen.has(h): seen[h] = true; out.append(raw)
	_all_cache = out
	_all_cache_dirty = false
	return out

func ingest_opentdb(payload: Variant) -> int:
	if not payload is Dictionary: return -1
	var code := int(payload.get("response_code", -1))
	if code != 0: return -code if code > 0 else -1
	var seen := {}
	for item in all_questions(): seen[question_hash(item)] = true
	var added := 0
	for raw in payload.get("results", []):
		if not raw is Dictionary: continue
		var answers: Array = [str(raw.get("correct_answer", "")).xml_unescape()]
		for a in raw.get("incorrect_answers", []): answers.append(str(a).xml_unescape())
		var item := {"question": str(raw.get("question", "")).xml_unescape(), "answers": answers, "correct": 0, "category": str(raw.get("category", "general")).xml_unescape(), "difficulty": str(raw.get("difficulty", "medium")), "elo": 900 if str(raw.get("difficulty", "")) == "easy" else (1500 if str(raw.get("difficulty", "")) == "hard" else 1200), "source": "cache", "added_at": int(Time.get_unix_time_from_system())}
		var h := question_hash(item); item["id"] = h.substr(0, 16)
		if item["question"] != "" and not seen.has(h): seen[h] = true; bank.append(item); added += 1
	if added > 0:
		_all_cache_dirty = true
		last_updated_timestamp = Time.get_datetime_string_from_system(true)
		last_bank_status = "ok"; last_source = "cache"
		var file := FileAccess.open(bank_cache_path, FileAccess.WRITE)
		if file != null: file.store_string(JSON.stringify({"last_updated_timestamp": last_updated_timestamp, "questions": bank}))
		_refill()
	return added
