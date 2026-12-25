class_name OwnershipPie
extends Control

## Круговая диаграмма владения предприятием: цветные сектора акционеров
## и серый сектор свободной доли. Доли задаются в процентах (сумма 100).

var slices: Array = []  # [{pct: float, colour: Color, free: bool}]

func set_slices(new_slices: Array) -> void:
	slices = new_slices.duplicate(true)
	queue_redraw()

func _draw() -> void:
	var radius := minf(size.x, size.y) * 0.5 - 4.0
	if radius <= 4.0:
		return
	var centre := size * 0.5
	# Подложка-круг, чтобы диаграмма читалась на любой теме.
	draw_circle(centre, radius + 3.0, Color(0, 0, 0, 0.25))
	if slices.is_empty():
		draw_circle(centre, radius, Color(0.55, 0.55, 0.58))
		return
	var angle := -PI * 0.5  # начинаем сверху
	for slice in slices:
		var pct := float(slice.get("pct", 0.0))
		if pct <= 0.0:
			continue
		var sweep := TAU * pct / 100.0
		var colour: Color = slice.get("colour", Color.GRAY)
		if pct >= 99.9:
			draw_circle(centre, radius, colour)
		else:
			var points := PackedVector2Array()
			points.append(centre)
			var steps := maxi(int(ceil(sweep / 0.08)), 2)
			for i in range(steps + 1):
				var a := angle + sweep * float(i) / float(steps)
				points.append(centre + Vector2(cos(a), sin(a)) * radius)
			draw_colored_polygon(points, colour)
			# Граница сектора.
			draw_line(centre, centre + Vector2(cos(angle), sin(angle)) * radius, Color(0, 0, 0, 0.45), 2.0)
			# Свободная доля — «штриховка» точками, чтобы отличалась от игроков.
			if bool(slice.get("free", false)):
				for ring in range(1, 5):
					var r := radius * float(ring) / 5.0
					var dot_count := maxi(int(sweep * r / 16.0), 1)
					for d in range(dot_count + 1):
						var a2 := angle + sweep * float(d) / float(maxi(dot_count, 1))
						draw_circle(centre + Vector2(cos(a2), sin(a2)) * r, 2.2, Color(0, 0, 0, 0.35))
		angle += sweep
	draw_arc(centre, radius, 0.0, TAU, 72, Color(0, 0, 0, 0.5), 2.0)
