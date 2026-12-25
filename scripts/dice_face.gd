class_name DiceFace
extends Control

## Нарисованный кубик с выпавшим значением (v1.19 п.25): точки как на
## настоящем кубике + цифра значения, чтобы результат хода читался
## картинкой, а не только текстом.

var value: int = 0
var face_colour: Color = Color.WHITE
var pip_colour: Color = Color(0.12, 0.12, 0.14)
var border_colour: Color = Color(0.12, 0.12, 0.14)


func set_value(new_value: int, face: Color, pip: Color) -> void:
	value = clampi(new_value, 0, 6)
	face_colour = face
	pip_colour = pip
	border_colour = pip
	queue_redraw()


func _draw() -> void:
	if size.x <= 4.0 or size.y <= 4.0:
		return
	var rect := Rect2(Vector2(1.5, 1.5), size - Vector2(3, 3))
	var style := StyleBoxFlat.new()
	style.bg_color = face_colour if value > 0 else face_colour.darkened(0.25)
	style.border_color = border_colour
	style.set_border_width_all(2)
	style.set_corner_radius_all(int(minf(size.x, size.y) * 0.22))
	style.shadow_color = Color(0, 0, 0, 0.4)
	style.shadow_size = 5
	style.shadow_offset = Vector2(0, 2)
	draw_style_box(style, rect)
	# объём: блик по верхнему краю
	draw_rect(Rect2(rect.position + Vector2(4, 3), Vector2(rect.size.x - 8, rect.size.y * 0.28)), Color(1, 1, 1, 0.18))
	if value <= 0:
		# п.10: кубик ещё не брошен — красивый знак вопроса вместо пустоты.
		var font := get_theme_default_font()
		var font_size := int(minf(size.x, size.y) * 0.78)
		var text_size := font.get_string_size("?", HORIZONTAL_ALIGNMENT_CENTER, -1, font_size)
		var pos := Vector2((size.x - text_size.x) * 0.5, (size.y + text_size.y) * 0.5 - font.get_descent(font_size))
		draw_string(font, pos + Vector2(1.5, 1.5), "?", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color(0, 0, 0, 0.25))
		draw_string(font, pos, "?", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, pip_colour)
		return
	var spots := {
		1: [Vector2(0.5, 0.5)],
		2: [Vector2(0.28, 0.28), Vector2(0.72, 0.72)],
		3: [Vector2(0.26, 0.26), Vector2(0.5, 0.5), Vector2(0.74, 0.74)],
		4: [Vector2(0.28, 0.28), Vector2(0.72, 0.28), Vector2(0.28, 0.72), Vector2(0.72, 0.72)],
		5: [Vector2(0.26, 0.26), Vector2(0.74, 0.26), Vector2(0.5, 0.5), Vector2(0.26, 0.74), Vector2(0.74, 0.74)],
		6: [Vector2(0.28, 0.24), Vector2(0.72, 0.24), Vector2(0.28, 0.5), Vector2(0.72, 0.5), Vector2(0.28, 0.76), Vector2(0.72, 0.76)],
	}
	var radius := minf(size.x, size.y) * 0.085
	for spot in spots[value]:
		draw_circle(Vector2(spot.x * size.x, spot.y * size.y), radius, pip_colour)
