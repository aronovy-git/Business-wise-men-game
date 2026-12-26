extends HBoxContainer
## Глобальное правило адаптивности вкладок: ряд вкладок живёт в
## горизонтальном ScrollContainer без видимого скроллбара (свайп пальцем/
## мышью), кнопки сохраняют читаемый минимум и не сжимаются на узких
## экранах, а стрелки ◀/▶ появляются только когда вкладки не помещаются:
## ◀ — когда можно прокрутить назад, ▶ — когда справа ещё есть вкладки.

var left_button: Button
var right_button: Button
var scroll: ScrollContainer
var box: HBoxContainer
var arrow_width: float = 40.0
var _tween: Tween = null
var _selected: Control = null


func _init() -> void:
	layout_direction = Control.LAYOUT_DIRECTION_LTR
	add_theme_constant_override("separation", 4)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_button = _make_arrow(-1)
	add_child(left_button)
	scroll = ScrollContainer.new()
	scroll.name = "TabScroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.follow_focus = true
	add_child(scroll)
	box = HBoxContainer.new()
	box.name = "TabBox"
	box.add_theme_constant_override("separation", 6)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(box)
	right_button = _make_arrow(1)
	add_child(right_button)
	left_button.pressed.connect(func() -> void: scroll_by(-1))
	right_button.pressed.connect(func() -> void: scroll_by(1))
	scroll.get_h_scroll_bar().value_changed.connect(func(_v: float) -> void: _update_arrows())
	resized.connect(_refresh)
	scroll.resized.connect(_refresh)


func _make_arrow(direction: int) -> Button:
	var b := Button.new()
	b.text = ""
	b.set_meta("arrow_direction", direction)
	var polygon := Polygon2D.new()
	polygon.name = "ArrowPolygon"
	polygon.color = Color.html("#D9B86C")
	polygon.polygon = PackedVector2Array([Vector2(26, 10), Vector2(14, 22), Vector2(26, 34)]) if direction < 0 else PackedVector2Array([Vector2(14, 10), Vector2(26, 22), Vector2(14, 34)])
	b.add_child(polygon)
	b.custom_minimum_size = Vector2(arrow_width, 44)
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	b.visible = false
	return b


func content_min_width() -> float:
	var total := 0.0
	var count := 0
	for child in box.get_children():
		var c := child as Control
		if c == null or not c.visible:
			continue
		total += maxf(c.custom_minimum_size.x, c.get_combined_minimum_size().x)
		count += 1
	if count > 1:
		total += float(box.get_theme_constant("separation")) * float(count - 1)
	return total


func max_scroll() -> int:
	return maxi(0, int(ceil(content_min_width() - scroll.size.x)))


func overflows() -> bool:
	# Все помещаются в полную ширину ряда — стрелок нет. Не помещаются —
	# стрелка справа сужает вьюпорт и появляется реальная прокрутка.
	return content_min_width() > size.x + 1.0 and size.x > 0.0


func _refresh() -> void:
	if box == null or scroll == null:
		return
	# Контент не уже вьюпорта: помещающиеся вкладки растягиваются поровну,
	# непомещающиеся сохраняют читаемый минимум и уезжают в прокрутку.
	box.custom_minimum_size.x = maxf(scroll.size.x, content_min_width())
	_update_arrows()


func _update_arrows() -> void:
	if left_button == null:
		return
	var over := overflows()
	left_button.visible = over and scroll.scroll_horizontal > 2
	right_button.visible = over and scroll.scroll_horizontal < max_scroll() - 2


func refresh(selected: Control = null) -> void:
	if selected != null:
		_selected = selected
	_refresh()
	call_deferred("_refresh")
	if _selected != null and is_instance_valid(_selected):
		call_deferred("ensure_visible", _selected)


func scroll_to(target: int) -> void:
	target = clampi(target, 0, max_scroll())
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if not is_inside_tree() or absf(float(target - scroll.scroll_horizontal)) < 1.0:
		scroll.scroll_horizontal = target
		_update_arrows()
		return
	_tween = create_tween()
	_tween.tween_property(scroll, "scroll_horizontal", target, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_callback(_update_arrows)


func scroll_by(direction: int) -> void:
	# На ширину полутора вкладок (1–2 вкладки за нажатие).
	var step := scroll.size.x * 0.6
	var widths: Array[float] = []
	for child in box.get_children():
		var c := child as Control
		if c != null and c.visible:
			widths.append(maxf(c.size.x, c.custom_minimum_size.x))
	if not widths.is_empty():
		widths.sort()
		step = widths[widths.size() / 2] * 1.5
	scroll_to(scroll.scroll_horizontal + int(round(step)) * direction)


func ensure_visible(tab: Control) -> void:
	if tab == null or not is_instance_valid(tab) or tab.get_parent() != box:
		return
	_selected = tab
	_refresh()
	var left := tab.position.x
	var right := left + maxf(tab.size.x, tab.custom_minimum_size.x)
	var view_left := float(scroll.scroll_horizontal)
	var view_right := view_left + scroll.size.x
	if left < view_left:
		scroll_to(int(left))
	elif right > view_right:
		scroll_to(int(right - scroll.size.x))
	else:
		_update_arrows()

func set_rtl(rtl: bool) -> void:
	# Hebrew RTL: visual arrow direction flips, scroll semantics stay LTR.
	for button in [left_button, right_button]:
		var polygon := button.get_node_or_null("ArrowPolygon") as Polygon2D
		if polygon != null:
			polygon.scale.x = -1.0 if rtl else 1.0
			polygon.position.x = 40.0 if rtl else 0.0
