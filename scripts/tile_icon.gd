class_name TileIcon
extends Control

## Нарисованная иконка клетки (v1.10). Эмодзи в шрифте Godot на части
## устройств выглядят как пустые квадратики, поэтому иконки рисуются
## линиями и фигурами: банк, кафе, магазин, аптека, вокзал и т.д.
## видны одинаково на любом телефоне и в любой теме.

var icon_kind: String = "mitzvah"
var icon_colour: Color = Color(0.15, 0.35, 0.55)
static var _svg_cache: Dictionary = {}
# Единая палитра board_theme: SVG монохромно-белые (#FFFFFF), цвет задаёт
# self_modulate; акцент используется для свечения/второго контура.
static var palette_primary: Color = Color.html("#7A5A24")
static var palette_accent: Color = Color.html("#F3D98B")
static var palette_trim: Color = Color.html("#B89F6D")
static var palette_glow: Color = Color.html("#D9B86C")


static func set_palette(primary: Color, accent: Color, trim: Color, glow: Color) -> void:
	palette_primary = primary
	palette_accent = accent
	palette_trim = trim
	palette_glow = glow


func _resolved_colour() -> Color:
	# Вызывающий код задаёт требуемую светлостную роль (тёмная иконка на
	# пергаменте / светлая на цветной кнопке), оттенок берётся из темы.
	return palette_accent if icon_colour.get_luminance() > 0.62 else palette_primary


func set_icon(kind: String, colour: Color) -> void:
	icon_kind = kind
	icon_colour = colour
	self_modulate = _resolved_colour()
	queue_redraw()


func _p(x: float, y: float) -> Vector2:
	# Координаты иконки заданы в сетке 0..10 и масштабируются под размер.
	return Vector2(x * size.x / 10.0, y * size.y / 10.0)


func _line(a: Vector2, b: Vector2, width: float = -1.0) -> void:
	var w := width if width > 0.0 else maxf(size.x / 11.0, 1.6)
	draw_line(_p(a.x, a.y), _p(b.x, b.y), icon_colour, w, true)


func _poly(points: Array, filled: bool = false) -> void:
	var pts := PackedVector2Array()
	for point in points:
		pts.append(_p(point.x, point.y))
	if filled:
		draw_colored_polygon(pts, icon_colour)
	else:
		pts.append(pts[0])
		draw_polyline(pts, icon_colour, maxf(size.x / 11.0, 1.6), true)


func _circle(centre: Vector2, radius: float, filled: bool = false) -> void:
	if filled:
		draw_circle(_p(centre.x, centre.y), radius * size.x / 10.0, icon_colour)
	else:
		draw_arc(_p(centre.x, centre.y), radius * size.x / 10.0, 0.0, TAU, 32, icon_colour, maxf(size.x / 11.0, 1.6), true)


func _rect(x: float, y: float, w: float, h: float, filled: bool = false) -> void:
	var rect := Rect2(_p(x, y), Vector2(w * size.x / 10.0, h * size.y / 10.0))
	if filled:
		draw_rect(rect, icon_colour)
	else:
		draw_rect(rect, icon_colour, false, maxf(size.x / 11.0, 1.6))


func _star(centre: Vector2, radius: float) -> void:
	# Звезда Давида двумя треугольниками — знак клеток заповедей.
	var up: Array = []
	var down: Array = []
	for i in 3:
		var angle_up := -PI / 2.0 + float(i) * TAU / 3.0
		up.append(centre + Vector2(cos(angle_up), sin(angle_up)) * radius)
		var angle_down := PI / 2.0 + float(i) * TAU / 3.0
		down.append(centre + Vector2(cos(angle_down), sin(angle_down)) * radius)
	_poly(up)
	_poly(down)


func _cross(centre: Vector2, arm: float, thick: float) -> void:
	_rect(centre.x - thick / 2.0, centre.y - arm, thick, arm * 2.0, true)
	_rect(centre.x - arm, centre.y - thick / 2.0, arm * 2.0, thick, true)


func _book() -> void:
	_poly([Vector2(5, 2.2), Vector2(2.2, 1.4), Vector2(2.2, 8.2), Vector2(5, 9.0)])
	_poly([Vector2(5, 2.2), Vector2(7.8, 1.4), Vector2(7.8, 8.2), Vector2(5, 9.0)])
	_line(Vector2(5, 2.2), Vector2(5, 9.0))



# --- v2.0 п.7: золотые ангельские мотивы по референсу Юрия ---
# Крылатый доллар с нимбом, весы с монетами и сердцем-свитком,
# крылатый портфель, монета с голубем, крылатый ключ, свиток,
# щит с сердцем, нимб и стопка монет. Золото рисуется заливкой с
# тёмным контуром, поэтому читается на светлых и тёмных темах.

func _gold() -> Color:
	return palette_trim


func _gold_light() -> Color:
	return palette_accent


func _gold_dark() -> Color:
	return palette_primary.darkened(0.25)


func _line_c(a: Vector2, b: Vector2, colour: Color, width: float = -1.0) -> void:
	var w := width if width > 0.0 else maxf(size.x / 12.0, 1.4)
	draw_line(_p(a.x, a.y), _p(b.x, b.y), colour, w, true)


func _poly_c(points: Array, colour: Color, filled: bool = true) -> void:
	var pts := PackedVector2Array()
	for point in points:
		pts.append(_p(point.x, point.y))
	if filled:
		draw_colored_polygon(pts, colour)
	else:
		pts.append(pts[0])
		draw_polyline(pts, colour, maxf(size.x / 12.0, 1.4), true)


func _circle_c(centre: Vector2, radius: float, colour: Color, filled: bool = true) -> void:
	if filled:
		draw_circle(_p(centre.x, centre.y), radius * size.x / 10.0, colour)
	else:
		draw_arc(_p(centre.x, centre.y), radius * size.x / 10.0, 0.0, TAU, 36, colour, maxf(size.x / 12.0, 1.4), true)


func _wings(cy: float = 5.2) -> void:
	for side in [-1.0, 1.0]:
		for i in 3:
			var y := cy - 1.1 + float(i) * 0.95
			var inner := Vector2(5.0 + side * 1.15, y + 0.55)
			var tip := Vector2(5.0 + side * (4.35 - float(i) * 0.45), y - 0.75)
			var lower := Vector2(5.0 + side * (3.55 - float(i) * 0.35), y + 0.75)
			_poly_c([inner, tip, lower], _gold_light() if i == 0 else _gold())
			_poly_c([inner, tip, lower], _gold_dark(), false)


func _halo(centre: Vector2 = Vector2(5, 1.55), rx: float = 1.55) -> void:
	var pts := PackedVector2Array()
	for i in 33:
		var a := float(i) * TAU / 32.0
		pts.append(_p(centre.x + cos(a) * rx, centre.y + sin(a) * rx * 0.34))
	draw_polyline(pts, _gold(), maxf(size.x / 9.0, 1.8), true)
	draw_polyline(pts, _gold_dark(), maxf(size.x / 28.0, 0.7), true)


func _gold_coin(centre: Vector2, radius: float) -> void:
	_circle_c(centre, radius, _gold())
	_circle_c(centre, radius, _gold_dark(), false)
	_circle_c(centre, radius * 0.72, _gold_light(), false)
	_line_c(centre + Vector2(0, -radius * 0.55), centre + Vector2(0, radius * 0.55), _gold_dark(), maxf(size.x / 14.0, 1.2))
	draw_arc(_p(centre.x, centre.y - radius * 0.18), radius * 0.34 * size.x / 10.0, PI * 0.15, PI * 1.55, 16, _gold_dark(), maxf(size.x / 16.0, 1.0), true)
	draw_arc(_p(centre.x, centre.y + radius * 0.22), radius * 0.34 * size.x / 10.0, PI * 1.1, PI * 2.55, 16, _gold_dark(), maxf(size.x / 16.0, 1.0), true)


func _heart(centre: Vector2, scale_h: float, colour: Color) -> void:
	_poly_c([
		centre + Vector2(0, 1.55 * scale_h),
		centre + Vector2(-1.65 * scale_h, 0.05 * scale_h),
		centre + Vector2(-1.25 * scale_h, -1.15 * scale_h),
		centre + Vector2(0, -0.45 * scale_h),
		centre + Vector2(1.25 * scale_h, -1.15 * scale_h),
		centre + Vector2(1.65 * scale_h, 0.05 * scale_h)], colour)


func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	# Эталонный набор: кастомные SVG с двойным контуром и золотым градиентом.
	if icon_kind in ["close", "prev", "next", "joy"]:
		_svg_cache[icon_kind] = null
	elif not _svg_cache.has(icon_kind):
		var path := "res://assets/ui_ref/%s.svg" % icon_kind
		_svg_cache[icon_kind] = load(path) if ResourceLoader.exists(path) else null
	var svg_texture: Texture2D = _svg_cache.get(icon_kind)
	if svg_texture != null:
		var side := minf(size.x, size.y) * 0.78  # единый гравированный вес и отступы
		var rect := Rect2((size - Vector2(side, side)) * 0.5, Vector2(side, side))
		# Свечение темы под монохромной иконкой; основной цвет — self_modulate.
		var glow := palette_glow
		glow.a = 0.34
		draw_texture_rect(svg_texture, rect.grow(side * 0.045), false, glow)
		draw_texture_rect(svg_texture, Rect2(rect.position + Vector2(1.5, 2.0), rect.size), false, Color(0.16, 0.10, 0.04, 0.45))  # тиснение
		self_modulate = _resolved_colour()
		draw_texture_rect(svg_texture, rect, false, Color.WHITE)
		return
	icon_colour = _resolved_colour()
	match icon_kind:
		"start":
			_line(Vector2(2.5, 1.2), Vector2(2.5, 9.2))
			_poly([Vector2(2.5, 1.4), Vector2(8.4, 3.0), Vector2(2.5, 4.8)], true)
		"synagogue":
			_poly([Vector2(1.6, 9.0), Vector2(1.6, 4.2), Vector2(5, 1.4), Vector2(8.4, 4.2), Vector2(8.4, 9.0)])
			_star(Vector2(5, 5.8), 1.7)
		"mitzvah":
			_star(Vector2(5, 5.0), 3.4)
		"charity":
			# Щит с золотым сердцем и нимбом.
			_halo(Vector2(5, 1.25), 1.35)
			_poly_c([Vector2(5, 2.0), Vector2(8.2, 3.1), Vector2(7.8, 6.4), Vector2(5, 9.2), Vector2(2.2, 6.4), Vector2(1.8, 3.1)], _gold())
			_poly_c([Vector2(5, 2.0), Vector2(8.2, 3.1), Vector2(7.8, 6.4), Vector2(5, 9.2), Vector2(2.2, 6.4), Vector2(1.8, 3.1)], _gold_dark(), false)
			_heart(Vector2(5, 5.15), 1.05, Color(0.85, 0.16, 0.20))
		"school":
			_book()
			_line(Vector2(2.2, 1.4), Vector2(5, 0.7))
			_line(Vector2(7.8, 1.4), Vector2(5, 0.7))
		"kindergarten":
			_circle(Vector2(5, 4.2), 2.0)
			for i in 8:
				var angle := float(i) * TAU / 8.0
				var dir := Vector2(cos(angle), sin(angle))
				_line(Vector2(5, 4.2) + dir * 2.6, Vector2(5, 4.2) + dir * 3.6)
			_line(Vector2(1.4, 9.0), Vector2(8.6, 9.0))
		"shop", "market", "mall":
			_poly([Vector2(1.4, 4.0), Vector2(2.2, 1.6), Vector2(7.8, 1.6), Vector2(8.6, 4.0)])
			_line(Vector2(1.4, 4.0), Vector2(8.6, 4.0))
			for x in [3.2, 5.0, 6.8]:
				_line(Vector2(x, 1.6), Vector2(x, 4.0))
			_rect(2.2, 4.8, 5.6, 4.2)
			_rect(4.1, 6.2, 1.8, 2.8)
		"bakery":
			# Буханка с надрезами.
			draw_arc(_p(5, 5.6), 3.3 * size.x / 10.0, PI, TAU, 24, icon_colour, maxf(size.x / 11.0, 1.6), true)
			_line(Vector2(1.7, 5.6), Vector2(1.7, 8.2))
			_line(Vector2(8.3, 5.6), Vector2(8.3, 8.2))
			_line(Vector2(1.7, 8.2), Vector2(8.3, 8.2))
			for x in [3.4, 5.0, 6.6]:
				_line(Vector2(x - 0.5, 3.4), Vector2(x + 0.5, 4.4))
		"cafe":
			_poly([Vector2(2.0, 3.4), Vector2(7.2, 3.4), Vector2(6.6, 8.0), Vector2(2.6, 8.0)])
			draw_arc(_p(7.9, 5.2), 1.15 * size.x / 10.0, -PI / 2.0, PI / 2.0, 16, icon_colour, maxf(size.x / 11.0, 1.6), true)
			_line(Vector2(1.6, 9.0), Vector2(8.4, 9.0))
			_line(Vector2(3.6, 1.2), Vector2(3.6, 2.4))
			_line(Vector2(5.4, 1.2), Vector2(5.4, 2.4))
		"workshop":
			# Шестерёнка.
			_circle(Vector2(5, 5), 2.5)
			_circle(Vector2(5, 5), 0.9, true)
			for i in 8:
				var angle := float(i) * TAU / 8.0
				var dir := Vector2(cos(angle), sin(angle))
				_line(Vector2(5, 5) + dir * 2.5, Vector2(5, 5) + dir * 3.7, size.x / 7.0)
		"bookshop", "library", "publishing":
			_book()
		"pharmacy", "hospital", "treatment":
			_circle(Vector2(5, 5), 3.8)
			_cross(Vector2(5, 5), 2.2, 1.5)
		"post":
			_rect(1.4, 2.4, 7.2, 5.4)
			_poly([Vector2(1.4, 2.4), Vector2(5, 5.8), Vector2(8.6, 2.4)])
		"bank":
			_poly([Vector2(1.2, 3.6), Vector2(5, 1.2), Vector2(8.8, 3.6)])
			_line(Vector2(1.2, 3.6), Vector2(8.8, 3.6))
			for x in [2.2, 3.9, 6.1, 7.8]:
				_line(Vector2(x, 4.4), Vector2(x, 7.8))
			_line(Vector2(1.4, 8.6), Vector2(8.6, 8.6))
		"station":
			_rect(2.2, 1.6, 5.6, 5.6)
			_line(Vector2(2.2, 4.4), Vector2(7.8, 4.4))
			_circle(Vector2(3.7, 6.0), 0.55, true)
			_circle(Vector2(6.3, 6.0), 0.55, true)
			_line(Vector2(3.2, 7.2), Vector2(1.8, 9.2))
			_line(Vector2(6.8, 7.2), Vector2(8.2, 9.2))
		"factory":
			_poly([Vector2(1.4, 9.0), Vector2(1.4, 5.2), Vector2(4.2, 6.8), Vector2(4.2, 5.2), Vector2(7.0, 6.8), Vector2(7.0, 9.0)])
			_rect(7.2, 2.0, 1.4, 7.0)
		"construction":
			_line(Vector2(2.4, 9.2), Vector2(2.4, 1.6))
			_line(Vector2(1.2, 1.6), Vector2(8.8, 1.6))
			_line(Vector2(2.4, 3.4), Vector2(6.4, 1.6))
			_line(Vector2(7.6, 1.6), Vector2(7.6, 4.6))
			_rect(6.7, 4.6, 1.8, 1.5)
			_line(Vector2(1.2, 9.2), Vector2(8.8, 9.2))
		"hotel":
			_rect(2.6, 1.4, 4.8, 7.8)
			for row in [2.8, 4.6, 6.4]:
				for x in [3.8, 5.6]:
					_rect(x, row, 0.9, 0.9, true)
		"farm":
			_poly([Vector2(1.6, 9.0), Vector2(1.6, 4.6), Vector2(5, 1.8), Vector2(8.4, 4.6), Vector2(8.4, 9.0)])
			_poly([Vector2(3.8, 9.0), Vector2(3.8, 6.2), Vector2(6.2, 6.2), Vector2(6.2, 9.0)])
			_line(Vector2(3.8, 6.2), Vector2(6.2, 9.0))
			_line(Vector2(6.2, 6.2), Vector2(3.8, 9.0))
		"jewellery":
			_poly([Vector2(2.0, 3.2), Vector2(4.0, 1.6), Vector2(6.0, 1.6), Vector2(8.0, 3.2), Vector2(5.0, 8.8)])
			_line(Vector2(2.0, 3.2), Vector2(8.0, 3.2))
			_line(Vector2(4.0, 1.6), Vector2(5.0, 3.2))
			_line(Vector2(6.0, 1.6), Vector2(5.0, 3.2))
			_line(Vector2(3.4, 3.2), Vector2(5.0, 8.8))
			_line(Vector2(6.6, 3.2), Vector2(5.0, 8.8))
		"oldcity":
			_poly([Vector2(2.0, 9.0), Vector2(2.0, 3.0), Vector2(3.4, 3.0), Vector2(3.4, 1.6), Vector2(4.8, 1.6), Vector2(4.8, 3.0), Vector2(6.2, 3.0), Vector2(6.2, 1.6), Vector2(7.6, 1.6), Vector2(7.6, 3.0), Vector2(8.4, 3.0), Vector2(8.4, 9.0)])
			draw_arc(_p(5.2, 9.0), 1.5 * size.x / 10.0, PI, TAU, 20, icon_colour, maxf(size.x / 11.0, 1.6), true)
		"prison":
			_rect(1.8, 1.6, 6.4, 7.2)
			for x in [3.4, 5.0, 6.6]:
				_line(Vector2(x, 1.6), Vector2(x, 8.8))
		"fine", "tax":
			_poly([Vector2(2.6, 1.2), Vector2(6.4, 1.2), Vector2(7.6, 2.6), Vector2(7.6, 8.8), Vector2(2.6, 8.8)])
			_line(Vector2(6.4, 1.2), Vector2(6.4, 2.6))
			_line(Vector2(6.4, 2.6), Vector2(7.6, 2.6))
			_circle(Vector2(4.2, 4.4), 0.45, true)
			_circle(Vector2(6.0, 6.6), 0.45, true)
			_line(Vector2(6.2, 4.0), Vector2(4.0, 7.0))
		"repair":
			# Гаечный ключ по диагонали.
			draw_arc(_p(3.2, 3.2), 1.9 * size.x / 10.0, PI * 0.75, PI * 2.1, 20, icon_colour, size.x / 6.5, true)
			_line(Vector2(4.3, 4.3), Vector2(8.2, 8.2), size.x / 5.5)
		"accident":
			_poly([Vector2(5, 1.4), Vector2(8.8, 8.6), Vector2(1.2, 8.6)])
			_line(Vector2(5, 4.2), Vector2(5, 6.4), size.x / 7.0)
			_circle(Vector2(5, 7.6), 0.45, true)
		"flood":
			for row in [3.2, 5.6, 8.0]:
				var pts: Array = []
				for i in 17:
					var x := 1.2 + float(i) * 7.6 / 16.0
					pts.append(Vector2(x, row + sin(float(i) * PI / 4.0) * 0.55))
				var packed := PackedVector2Array()
				for point in pts:
					packed.append(_p(point.x, point.y))
				draw_polyline(packed, icon_colour, maxf(size.x / 11.0, 1.6), true)
		"lawsuit":
			_line(Vector2(5, 1.4), Vector2(5, 8.2))
			_line(Vector2(1.8, 2.6), Vector2(8.2, 2.6))
			_circle(Vector2(5, 1.6), 0.55, true)
			for cx in [1.8, 8.2]:
				_line(Vector2(cx, 2.6), Vector2(cx - 1.1, 5.2))
				_line(Vector2(cx, 2.6), Vector2(cx + 1.1, 5.2))
				draw_arc(_p(cx, 5.2), 1.1 * size.x / 10.0, 0.0, PI, 16, icon_colour, maxf(size.x / 11.0, 1.6), true)
			_line(Vector2(3.2, 8.8), Vector2(6.8, 8.8))
		"fire":
			_poly([Vector2(5.2, 1.0), Vector2(6.4, 3.8), Vector2(8.2, 5.4), Vector2(7.4, 8.4), Vector2(5.0, 9.2), Vector2(2.6, 8.4), Vector2(1.9, 5.6), Vector2(3.6, 3.8), Vector2(4.2, 5.4)])
		"coin", "money":
			# Крылатый доллар с нимбом.
			_wings(5.5)
			_halo()
			_gold_coin(Vector2(5, 5.65), 2.35)
		"shares", "chart":
			_line(Vector2(1.6, 8.8), Vector2(8.8, 8.8))
			_line(Vector2(1.6, 8.8), Vector2(1.6, 1.6))
			_poly([Vector2(2.2, 7.2), Vector2(4.2, 5.0), Vector2(5.8, 6.0), Vector2(8.4, 2.6)])
			_poly([Vector2(6.6, 2.6), Vector2(8.6, 2.4), Vector2(8.4, 4.4)], true)
		"joy":
			# Readable vector emblem: halo + heart, no emoji font needed.
			_halo(Vector2(5, 1.45), 1.55)
			_heart(Vector2(5, 5.25), 1.55, Color(0.85, 0.16, 0.20))
			_circle(Vector2(3.9, 4.35), 0.28, true)
			_circle(Vector2(6.1, 4.35), 0.28, true)
		"points":
			_halo(Vector2(5, 1.35), 1.45)
			_poly_c([Vector2(5, 2.5), Vector2(6.0, 4.9), Vector2(8.6, 5.1), Vector2(6.6, 6.7), Vector2(7.3, 9.2), Vector2(5, 7.8), Vector2(2.7, 9.2), Vector2(3.4, 6.7), Vector2(1.4, 5.1), Vector2(4.0, 4.9)], _gold())
			_poly_c([Vector2(5, 2.5), Vector2(6.0, 4.9), Vector2(8.6, 5.1), Vector2(6.6, 6.7), Vector2(7.3, 9.2), Vector2(5, 7.8), Vector2(2.7, 9.2), Vector2(3.4, 6.7), Vector2(1.4, 5.1), Vector2(4.0, 4.9)], _gold_dark(), false)
		"dice":
			_rect(1.8, 1.8, 6.4, 6.4)
			for c in [Vector2(3.6, 3.6), Vector2(6.4, 3.6), Vector2(5, 5), Vector2(3.6, 6.4), Vector2(6.4, 6.4)]:
				_circle(c, 0.55, true)
		"gear", "settings":
			_circle(Vector2(5, 5), 2.4)
			_circle(Vector2(5, 5), 0.9, true)
			for i in 8:
				var a := float(i) * TAU / 8.0
				var d := Vector2(cos(a), sin(a))
				_line(Vector2(5, 5) + d * 2.4, Vector2(5, 5) + d * 3.8, size.x / 6.0)
		"stats":
			_line(Vector2(1.6, 8.8), Vector2(8.8, 8.8))
			_rect(2.2, 5.4, 1.3, 3.4, true)
			_rect(4.4, 3.4, 1.3, 5.4, true)
			_rect(6.6, 1.8, 1.3, 7.0, true)
		"trophy", "standings":
			_poly([Vector2(2.6, 1.6), Vector2(7.4, 1.6), Vector2(7.0, 5.4), Vector2(3.0, 5.4)])
			draw_arc(_p(2.6, 3.2), 1.2 * size.x / 10.0, PI / 2.0, PI * 1.5, 14, icon_colour, maxf(size.x / 11.0, 1.6), true)
			draw_arc(_p(7.4, 3.2), 1.2 * size.x / 10.0, -PI / 2.0, PI / 2.0, 14, icon_colour, maxf(size.x / 11.0, 1.6), true)
			_line(Vector2(5, 5.4), Vector2(5, 7.6))
			_line(Vector2(3.2, 8.8), Vector2(6.8, 8.8))
			_line(Vector2(3.8, 7.6), Vector2(6.2, 7.6))
		"trade":
			_line(Vector2(1.8, 3.6), Vector2(7.6, 3.6))
			_poly([Vector2(6.2, 2.2), Vector2(8.6, 3.6), Vector2(6.2, 5.0)], true)
			_line(Vector2(8.2, 6.8), Vector2(2.4, 6.8))
			_poly([Vector2(3.8, 5.4), Vector2(1.4, 6.8), Vector2(3.8, 8.2)], true)
		"contract", "doc", "scroll":
			# Золотой свиток с сердцем.
			_poly_c([Vector2(2.7, 1.8), Vector2(7.3, 1.8), Vector2(7.3, 8.4), Vector2(2.7, 8.4)], _gold_light())
			_poly_c([Vector2(2.7, 1.8), Vector2(7.3, 1.8), Vector2(7.3, 8.4), Vector2(2.7, 8.4)], _gold_dark(), false)
			_circle_c(Vector2(2.7, 1.8), 0.65, _gold())
			_circle_c(Vector2(7.3, 1.8), 0.65, _gold())
			_circle_c(Vector2(2.7, 8.4), 0.65, _gold())
			_circle_c(Vector2(7.3, 8.4), 0.65, _gold())
			_heart(Vector2(5, 4.7), 0.72, Color(0.85, 0.16, 0.20))
			for y in [6.7, 7.7]:
				_line_c(Vector2(3.6, y), Vector2(6.4, y), _gold_dark())
		"question":
			draw_arc(_p(5, 3.8), 2.0 * size.x / 10.0, PI * 0.95, PI * 2.25, 22, icon_colour, size.x / 6.0, true)
			_line(Vector2(5, 5.6), Vector2(5, 6.6), size.x / 6.0)
			_circle(Vector2(5, 8.4), 0.55, true)
		"wifi", "host":
			for r in [1.4, 2.6, 3.8]:
				draw_arc(_p(5, 7.6), r * size.x / 10.0, PI * 1.18, PI * 1.82, 20, icon_colour, maxf(size.x / 11.0, 1.6), true)
			_circle(Vector2(5, 7.8), 0.6, true)
		"bot":
			_rect(2.0, 3.0, 6.0, 5.2)
			_line(Vector2(5, 3.0), Vector2(5, 1.6))
			_circle(Vector2(5, 1.4), 0.5, true)
			_circle(Vector2(3.8, 5.2), 0.55, true)
			_circle(Vector2(6.2, 5.2), 0.55, true)
			_line(Vector2(3.8, 7.0), Vector2(6.2, 7.0))
		"play":
			_poly([Vector2(3.0, 1.8), Vector2(8.2, 5.0), Vector2(3.0, 8.2)], true)
		"sound":
			_poly([Vector2(1.8, 4.0), Vector2(3.6, 4.0), Vector2(6.0, 2.0), Vector2(6.0, 8.0), Vector2(3.6, 6.0), Vector2(1.8, 6.0)], true)
			for r in [1.5, 2.6]:
				draw_arc(_p(6.2, 5), r * size.x / 10.0, -PI / 3.0, PI / 3.0, 14, icon_colour, maxf(size.x / 11.0, 1.6), true)
		"globe", "language":
			_circle(Vector2(5, 5), 3.7)
			_line(Vector2(1.3, 5), Vector2(8.7, 5))
			draw_arc(_p(5, 5), 1.9 * size.x / 10.0, 0.0, TAU, 24, icon_colour, maxf(size.x / 13.0, 1.2), true)
		"palette", "theme":
			_circle(Vector2(5, 5), 3.7)
			for c in [Vector2(3.6, 3.8), Vector2(6.2, 3.4), Vector2(3.4, 6.2), Vector2(6.4, 6.4)]:
				_circle(c, 0.6, true)
		"crescent":
			draw_arc(_p(5.6, 5), 3.4 * size.x / 10.0, PI * 0.42, PI * 1.58, 26, icon_colour, size.x / 5.0, true)
			_poly([Vector2(7.4, 2.6), Vector2(7.9, 3.8), Vector2(9.1, 3.9), Vector2(8.2, 4.7), Vector2(8.5, 5.9), Vector2(7.4, 5.2), Vector2(6.4, 5.9), Vector2(6.7, 4.7), Vector2(5.8, 3.9), Vector2(7.0, 3.8)], true)
		"church":
			_poly([Vector2(2.0, 9.0), Vector2(2.0, 4.6), Vector2(5, 2.6), Vector2(8.0, 4.6), Vector2(8.0, 9.0)])
			_cross(Vector2(5, 5.6), 1.7, 0.85)
		"music":
			_line(Vector2(6.6, 1.8), Vector2(6.6, 7.2))
			_poly([Vector2(6.6, 1.8), Vector2(8.8, 2.8), Vector2(8.8, 4.4), Vector2(6.6, 3.4)], true)
			draw_arc(_p(5.2, 7.4), 1.5 * size.x / 10.0, 0.0, TAU, 20, icon_colour, maxf(size.x / 11.0, 1.6), true)
		"knife":
			_poly([Vector2(2.0, 8.6), Vector2(6.8, 2.0), Vector2(8.6, 1.4), Vector2(7.8, 3.4), Vector2(3.4, 8.8)])
			_line(Vector2(2.0, 8.6), Vector2(1.4, 9.2), size.x / 5.0)
		"person", "player":
			_circle(Vector2(5, 3.4), 1.9)
			draw_arc(_p(5, 9.4), 3.0 * size.x / 10.0, PI, TAU, 20, icon_colour, maxf(size.x / 11.0, 1.6), true)
		"check":
			_poly([Vector2(1.8, 5.4), Vector2(4.2, 7.8), Vector2(8.4, 2.2)])
		"lock":
			_rect(2.4, 4.6, 5.2, 4.4)
			draw_arc(_p(5, 4.6), 1.8 * size.x / 10.0, PI, TAU, 18, icon_colour, maxf(size.x / 11.0, 1.6), true)
			_circle(Vector2(5, 6.8), 0.55, true)
		"close":
			_line(Vector2(2.4, 2.4), Vector2(7.6, 7.6), size.x / 6.0)
			_line(Vector2(7.6, 2.4), Vector2(2.4, 7.6), size.x / 6.0)
		"prev":
			_poly([Vector2(6.8, 1.8), Vector2(3.2, 5.0), Vector2(6.8, 8.2)])
		"next":
			_poly([Vector2(3.2, 1.8), Vector2(6.8, 5.0), Vector2(3.2, 8.2)])
		"plus":
			_cross(Vector2(5, 5), 3.0, 1.6)
		"minus":
			_rect(2.0, 4.2, 6.0, 1.6, true)
		"up":
			_poly([Vector2(5, 2.0), Vector2(8.4, 6.4), Vector2(6.2, 6.4), Vector2(6.2, 8.6), Vector2(3.8, 8.6), Vector2(3.8, 6.4), Vector2(1.6, 6.4)], true)
		"down":
			_poly([Vector2(5, 8.4), Vector2(8.4, 4.0), Vector2(6.2, 4.0), Vector2(6.2, 1.8), Vector2(3.8, 1.8), Vector2(3.8, 4.0), Vector2(1.6, 4.0)], true)
		"exit", "leave":
			_poly([Vector2(2.0, 1.6), Vector2(6.0, 1.6), Vector2(6.0, 8.4), Vector2(2.0, 8.4)])
			_line(Vector2(4.4, 5.0), Vector2(8.4, 5.0))
			_poly([Vector2(6.8, 3.4), Vector2(8.8, 5.0), Vector2(6.8, 6.6)], true)
		"info":
			_circle(Vector2(5, 5), 3.8)
			_line(Vector2(5, 4.4), Vector2(5, 7.4), size.x / 6.0)
			_circle(Vector2(5, 2.8), 0.55, true)
		"table":
			_rect(1.6, 2.0, 6.8, 6.0)
			_line(Vector2(1.6, 4.0), Vector2(8.4, 4.0))
			_line(Vector2(1.6, 6.0), Vector2(8.4, 6.0))
			_line(Vector2(4.2, 2.0), Vector2(4.2, 8.0))
			_line(Vector2(6.4, 2.0), Vector2(6.4, 8.0))
		"briefcase", "business":
			# Крылатый золотой портфель.
			_wings(5.9)
			_poly_c([Vector2(2.3, 3.7), Vector2(7.7, 3.7), Vector2(7.7, 8.7), Vector2(2.3, 8.7)], _gold())
			_poly_c([Vector2(2.3, 3.7), Vector2(7.7, 3.7), Vector2(7.7, 8.7), Vector2(2.3, 8.7)], _gold_dark(), false)
			_poly_c([Vector2(3.8, 3.7), Vector2(3.8, 2.2), Vector2(6.2, 2.2), Vector2(6.2, 3.7)], _gold_dark(), false)
			_line_c(Vector2(2.3, 6.0), Vector2(7.7, 6.0), _gold_dark())
			_gold_coin(Vector2(5, 6.0), 0.72)
		"shield":
			_halo(Vector2(5, 1.15), 1.3)
			_poly_c([Vector2(5, 1.9), Vector2(8.4, 3.0), Vector2(8.0, 6.4), Vector2(5, 9.2), Vector2(2.0, 6.4), Vector2(1.6, 3.0)], _gold())
			_poly_c([Vector2(5, 1.9), Vector2(8.4, 3.0), Vector2(8.0, 6.4), Vector2(5, 9.2), Vector2(2.0, 6.4), Vector2(1.6, 3.0)], _gold_dark(), false)
			_heart(Vector2(5, 5.0), 1.0, Color(0.85, 0.16, 0.20))
		"refresh", "test":
			draw_arc(_p(5, 5), 3.2 * size.x / 10.0, PI * 0.15, PI * 1.75, 24, icon_colour, size.x / 6.0, true)
			_poly([Vector2(7.6, 1.4), Vector2(8.8, 3.8), Vector2(6.2, 3.6)], true)
		"eye":
			_poly([Vector2(1.2, 5.0), Vector2(3.4, 2.8), Vector2(6.6, 2.8), Vector2(8.8, 5.0), Vector2(6.6, 7.2), Vector2(3.4, 7.2)])
			_circle(Vector2(5, 5), 1.4, true)
		"home":
			_poly([Vector2(1.6, 5.2), Vector2(5, 1.8), Vector2(8.4, 5.2)])
			_poly([Vector2(2.6, 4.6), Vector2(2.6, 8.8), Vector2(7.4, 8.8), Vector2(7.4, 4.6)])
		"send":
			_poly([Vector2(1.6, 5.0), Vector2(8.8, 1.8), Vector2(6.4, 8.6), Vector2(4.6, 6.2)], true)
		"hide":
			_poly([Vector2(1.2, 5.0), Vector2(3.4, 2.8), Vector2(6.6, 2.8), Vector2(8.8, 5.0), Vector2(6.6, 7.2), Vector2(3.4, 7.2)])
			_line(Vector2(2.2, 8.4), Vector2(7.8, 1.8), size.x / 6.0)
		"mic":
			_rect(4.0, 1.4, 2.0, 4.6, true)
			draw_arc(_p(5, 5.2), 2.4 * size.x / 10.0, 0.0, PI, 18, icon_colour, size.x / 7.0, true)
			_line(Vector2(5, 7.6), Vector2(5, 9.0))
		"save":
			_poly([Vector2(2.0, 1.6), Vector2(7.2, 1.6), Vector2(8.6, 3.0), Vector2(8.6, 8.6), Vector2(2.0, 8.6)])
			_rect(3.2, 1.8, 3.4, 2.6, true)
			_rect(3.2, 5.6, 4.2, 2.8, true)
		"load":
			_poly([Vector2(1.6, 3.0), Vector2(4.2, 3.0), Vector2(5.2, 4.2), Vector2(8.6, 4.2), Vector2(8.6, 8.6), Vector2(1.6, 8.6)])
			_line(Vector2(5.0, 1.4), Vector2(5.0, 5.2), size.x / 6.0)
			_poly([Vector2(3.6, 4.0), Vector2(6.4, 4.0), Vector2(5.0, 5.8)], true)
		"stop":
			_rect(2.4, 2.4, 5.2, 5.2, true)
		"angel":
			# п.46: ангел — нимб, крылья, одеяние (доброе дело/заповедь).
			draw_arc(_p(5, 1.9), 1.5 * size.x / 10.0, 0.0, TAU, 24, icon_colour, size.x / 8.0, true)
			_circle(Vector2(5, 3.6), 1.15)
			_poly([Vector2(5, 4.6), Vector2(3.4, 9.0), Vector2(6.6, 9.0)])
			_poly([Vector2(4.2, 5.0), Vector2(1.2, 3.2), Vector2(2.0, 6.4), Vector2(4.0, 6.6)])
			_poly([Vector2(5.8, 5.0), Vector2(8.8, 3.2), Vector2(8.0, 6.4), Vector2(6.0, 6.6)])
		"devil":
			# п.46: чёрт — рога, хвост со стрелкой, трезубец (грех/обман).
			_poly([Vector2(3.4, 3.0), Vector2(2.6, 1.2), Vector2(4.2, 2.2)], true)
			_poly([Vector2(6.6, 3.0), Vector2(7.4, 1.2), Vector2(5.8, 2.2)], true)
			_circle(Vector2(5, 3.8), 1.5)
			_poly([Vector2(5, 5.2), Vector2(3.8, 8.8), Vector2(6.2, 8.8)])
			_line(Vector2(6.0, 7.6), Vector2(8.2, 8.6))
			_poly([Vector2(8.2, 7.8), Vector2(9.2, 8.8), Vector2(7.9, 9.2)], true)
			_line(Vector2(1.8, 9.0), Vector2(1.8, 4.2))
			_line(Vector2(1.0, 4.2), Vector2(1.0, 2.6))
			_line(Vector2(1.8, 4.2), Vector2(1.8, 2.4))
			_line(Vector2(2.6, 4.2), Vector2(2.6, 2.6))
		"scales":
			# Весы: монеты против свитка с сердцем.
			_halo(Vector2(5, 0.95), 1.15)
			_line_c(Vector2(5, 1.7), Vector2(5, 8.3), _gold_dark(), maxf(size.x / 10.0, 1.6))
			_line_c(Vector2(1.9, 2.7), Vector2(8.1, 2.7), _gold_dark(), maxf(size.x / 10.0, 1.6))
			_gold_coin(Vector2(5, 1.7), 0.55)
			for cx in [1.9, 8.1]:
				_line_c(Vector2(cx, 2.7), Vector2(cx - 1.15, 5.4), _gold_dark())
				_line_c(Vector2(cx, 2.7), Vector2(cx + 1.15, 5.4), _gold_dark())
				draw_arc(_p(cx, 5.4), 1.2 * size.x / 10.0, 0.0, PI, 18, _gold(), maxf(size.x / 8.0, 1.8), true)
			_gold_coin(Vector2(1.55, 4.85), 0.48)
			_gold_coin(Vector2(2.35, 4.95), 0.42)
			_heart(Vector2(8.1, 4.85), 0.48, Color(0.85, 0.16, 0.20))
			_line_c(Vector2(3.1, 8.9), Vector2(6.9, 8.9), _gold_dark(), maxf(size.x / 9.0, 1.8))
		"key":
			# Крылатый золотой ключ.
			_wings(4.4)
			_circle_c(Vector2(3.6, 4.2), 1.55, _gold())
			_circle_c(Vector2(3.6, 4.2), 1.55, _gold_dark(), false)
			_circle_c(Vector2(3.6, 4.2), 0.75, Color(0, 0, 0, 0))
			_line_c(Vector2(4.8, 5.2), Vector2(8.3, 8.5), _gold(), maxf(size.x / 6.0, 2.2))
			_line_c(Vector2(7.1, 7.3), Vector2(8.5, 6.7), _gold(), maxf(size.x / 8.0, 1.8))
			_line_c(Vector2(7.9, 8.1), Vector2(9.1, 7.7), _gold(), maxf(size.x / 8.0, 1.8))
		"dove":
			# Монета с голубем.
			_gold_coin(Vector2(5, 5.4), 3.0)
			_poly_c([Vector2(3.2, 6.2), Vector2(4.7, 4.0), Vector2(6.3, 3.4), Vector2(7.4, 2.7), Vector2(7.0, 4.2), Vector2(7.8, 5.8), Vector2(5.9, 6.8), Vector2(4.0, 7.0)], Color.WHITE)
			_circle_c(Vector2(6.75, 3.65), 0.22, _gold_dark())
		"coin_stack":
			for i in 4:
				var y := 8.2 - float(i) * 1.35
				_poly_c([Vector2(2.2, y), Vector2(7.8, y), Vector2(7.8, y - 0.85), Vector2(2.2, y - 0.85)], _gold() if i % 2 == 0 else _gold_light())
				_poly_c([Vector2(2.2, y), Vector2(7.8, y), Vector2(7.8, y - 0.85), Vector2(2.2, y - 0.85)], _gold_dark(), false)
			_halo(Vector2(5, 1.7), 1.5)
		"halo":
			_halo(Vector2(5, 4.6), 3.0)
			_wings(7.0)
		"card", "cards":
			_wings(5.6)
			_poly_c([Vector2(3.0, 1.8), Vector2(7.0, 1.8), Vector2(7.0, 8.6), Vector2(3.0, 8.6)], _gold_light())
			_poly_c([Vector2(3.0, 1.8), Vector2(7.0, 1.8), Vector2(7.0, 8.6), Vector2(3.0, 8.6)], _gold_dark(), false)
			_heart(Vector2(5, 4.6), 0.8, Color(0.85, 0.16, 0.20))
			_gold_coin(Vector2(5, 7.25), 0.72)
		_:
			# Убыточная клетка без своей иконки: треугольник с восклицанием.
			_poly([Vector2(5, 1.4), Vector2(8.8, 8.6), Vector2(1.2, 8.6)])
			_line(Vector2(5, 4.2), Vector2(5, 6.4), size.x / 7.0)
			_circle(Vector2(5, 7.6), 0.45, true)
