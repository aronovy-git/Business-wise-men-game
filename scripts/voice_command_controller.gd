class_name VoiceCommandController
extends Node

signal status_changed(text: String)
signal recognized(text: String)
signal highlighted(button: Button)
signal confirmed(button: Button)

var root: Node
var modal_layer: Node
var language: String = "ru"
var focused_button: Button = null
var pending_critical: Button = null
var _highlight_tween: Tween = null

const SYNONYMS := {
	"roll": ["кубики", "бросок", "бросить", "кости", "dice", "roll", "throw", "קוביות", "זרוק", "הטל"],
	"trade": ["обмен", "торговля", "trade", "exchange", "החלפה", "מסחר"],
	"donate": ["дар", "пожертвование", "donate", "gift", "תרומה", "מתנה"],
	"cards": ["карточки", "карты", "cards", "כרטיסים"],
	"skill": ["навык", "профессия", "выбрать навык", "выбрать профессию", "skill", "profession", "מיומנות", "מקצוע"],
	"end": ["конец хода", "завершить", "end turn", "finish", "סיום תור"],
	"accept": ["принять", "согласен", "accept", "agree", "אישור", "קבל"],
	"decline": ["отклонить", "нет", "decline", "reject", "דחה", "לא"],
	"close": ["закрыть", "close", "סגור"],
	"stats": ["статистика", "statistics", "stats", "סטטיסטיקה"],
	"rules": ["правила", "rules", "כללים"],
	"settings": ["настройки", "settings", "הגדרות"],
	"journal": ["журнал", "journal", "יומן"],
	"mitzvah": ["заповедь", "доброе дело", "mitzvah", "good deed", "מצווה"],
	"exit": ["выйти", "выход", "exit", "quit", "יציאה", "צא"],
	"solo": ["соло", "solo", "יחיד"],
	"create_room": ["создать комнату", "create room", "צור חדר"],
	"join": ["войти", "подключиться", "join", "connect", "הצטרף", "התחבר"],
	"start_party": ["начать партию", "start game", "התחל משחק"],
	"business": ["бизнес", "business", "עסק"],
}
const CONFIRM_WORDS := ["нажми", "нажать", "подтверди", "подтвердить", "да", "ок", "press", "confirm", "ok", "yes", "לחץ", "אשר", "כן"]
const NEXT_WORDS := ["следующая", "следующий", "дальше", "вперёд", "вперед", "next", "הבא"]
const PREV_WORDS := ["предыдущая", "предыдущий", "назад", "previous", "back", "הקודם"]
const CRITICAL_WORDS := ["конец", "принять", "отклонить", "купить", "продать", "схитрить", "выйти", "end", "accept", "decline", "buy", "sell", "cheat", "leave", "סיום", "קבל", "דחה", "קנה"]

func setup(p_root: Node, p_modal_layer: Node, p_language: String) -> void:
	root = p_root
	modal_layer = p_modal_layer
	language = p_language

func language_tag() -> String:
	return "ru-RU" if language == "ru" else ("he-IL" if language == "he" else "en-US")

static func normalize(text: String) -> String:
	var out := text.to_lower().strip_edges()
	for ch in ["?", "!", ".", ",", ":", ";", "«", "»", "\"", "'", "(", ")", "-", "—", "_", "/"]:
		out = out.replace(ch, " ")
	while out.contains("  "):
		out = out.replace("  ", " ")
	return out.strip_edges()

func _similarity(a: String, b: String) -> float:
	if a == "" or b == "":
		return 0.0
	if a == b:
		return 1.0
	if a.contains(b) or b.contains(a):
		return 0.92
	var aw := a.split(" ")
	var bw := b.split(" ")
	var hits := 0
	for w in aw:
		if w in bw:
			hits += 1
	var word_score := float(hits) / float(maxi(aw.size(), bw.size()))
	# Levenshtein ratio for fuzzy ASR variants.
	var prev: Array[int] = []
	for j in b.length() + 1:
		prev.append(j)
	for i in range(1, a.length() + 1):
		var cur: Array[int] = [i]
		for j in range(1, b.length() + 1):
			cur.append(mini(mini(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + (0 if a[i - 1] == b[j - 1] else 1)))
		prev = cur
	var lev := 1.0 - float(prev[b.length()]) / float(maxi(a.length(), b.length()))
	return maxf(word_score, lev)

func _button_terms(button: Button) -> Array[String]:
	var terms: Array[String] = []
	for raw in [button.text, button.tooltip_text, str(button.get_meta("voice_label", "")), button.name]:
		var n := normalize(str(raw))
		if n != "" and n not in terms:
			terms.append(n)
	for key in SYNONYMS.keys():
		for syn in SYNONYMS[key]:
			var ns := normalize(str(syn))
			for term in terms.duplicate():
				if term.contains(ns) or ns.contains(term):
					for extra in SYNONYMS[key]:
						var ne := normalize(str(extra))
						if ne not in terms:
							terms.append(ne)
	return terms

func visible_buttons() -> Array[Button]:
	var out: Array[Button] = []
	var scopes: Array[Node] = []
	if modal_layer != null:
		for child in modal_layer.get_children():
			if child is Control and (child as Control).visible:
				scopes.append(child)
	if scopes.is_empty() and root != null:
		scopes.append(root)
	for scope in scopes:
		_collect_buttons(scope, out)
	return out

func _collect_buttons(node: Node, out: Array[Button]) -> void:
	if node is Button:
		var b := node as Button
		if b.is_visible_in_tree() and not b.disabled and b.focus_mode != Control.FOCUS_NONE:
			out.append(b)
	for child in node.get_children():
		_collect_buttons(child, out)

func find_button(command: String) -> Button:
	var query := normalize(command)
	for prefix in ["выбери", "выбрать", "покажи", "select", "focus", "בחר"]:
		if query.begins_with(prefix + " "):
			query = query.substr(prefix.length()).strip_edges()
	var best: Button = null
	var best_score := 0.0
	for button in visible_buttons():
		for term in _button_terms(button):
			var score := _similarity(query, term)
			if score > best_score:
				best_score = score
				best = button
	return best if best_score >= 0.58 else null

func focus_button(button: Button) -> void:
	if button == null:
		return
	focused_button = button
	button.grab_focus()
	highlighted.emit(button)
	status_changed.emit(button.text if button.text != "" else button.tooltip_text)
	if _highlight_tween != null and _highlight_tween.is_valid():
		_highlight_tween.kill()
	button.modulate = Color(1.25, 1.18, 0.82, 1.0)
	_highlight_tween = create_tween()
	_highlight_tween.tween_interval(0.35)
	_highlight_tween.tween_callback(func():
		if is_instance_valid(button):
			button.modulate = Color.WHITE)

func _is_critical(button: Button) -> bool:
	var text := normalize(button.text + " " + button.tooltip_text)
	for word in CRITICAL_WORDS:
		if text.contains(normalize(str(word))):
			return true
	return false

func _press(button: Button) -> void:
	focus_button(button)
	confirmed.emit(button)
	button.pressed.emit()

func handle_text(text: String) -> bool:
	var query := normalize(text)
	recognized.emit(text)
	if query == "":
		return false
	if query in NEXT_WORDS or query in PREV_WORDS:
		var buttons := visible_buttons()
		if buttons.is_empty():
			return false
		var idx := buttons.find(focused_button)
		idx = (idx + (1 if query in NEXT_WORDS else -1)) % buttons.size()
		if idx < 0:
			idx += buttons.size()
		focus_button(buttons[idx])
		return true
	var confirm := false
	for word in CONFIRM_WORDS:
		if query == normalize(str(word)) or query.begins_with(normalize(str(word)) + " "):
			confirm = true
			query = query.substr(normalize(str(word)).length()).strip_edges()
			break
	if confirm and query == "":
		if pending_critical != null and is_instance_valid(pending_critical):
			var target := pending_critical
			pending_critical = null
			_press(target)
			return true
		if focused_button != null and is_instance_valid(focused_button):
			_press(focused_button)
			return true
		return false
	var button := find_button(query)
	if button == null:
		status_changed.emit("?")
		return false
	if not confirm:
		# Hybrid: direct command only selects/focuses; press/ok confirms.
		pending_critical = button if _is_critical(button) else null
		focus_button(button)
		return true
	if _is_critical(button) and pending_critical != button:
		pending_critical = button
		focus_button(button)
		status_changed.emit("confirm?")
		return true
	pending_critical = null
	_press(button)
	return true
