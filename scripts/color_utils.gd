class_name ColorUtils
extends RefCounted

## Контраст WCAG, палитры фишек и поправка яркости/контраста.
## Вынесено из main.gd без изменения поведения.


static func adjust(colour: Color, brightness: float, contrast: float) -> Color:
	var r := clampf((colour.r * brightness - 0.5) * contrast + 0.5, 0.0, 1.0)
	var g := clampf((colour.g * brightness - 0.5) * contrast + 0.5, 0.0, 1.0)
	var b := clampf((colour.b * brightness - 0.5) * contrast + 0.5, 0.0, 1.0)
	return Color(r, g, b, colour.a)


static func relative_luminance(colour: Color) -> float:
	var channels := [colour.r, colour.g, colour.b]
	var linear: Array[float] = []
	for channel in channels:
		linear.append(channel / 12.92 if channel <= 0.03928 else pow((channel + 0.055) / 1.055, 2.4))
	return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]


static func readable_on(bg: Color) -> Color:
	# п.25: текст всегда с максимальным контрастом к фону (чёрный или
	# белый — что читается лучше по WCAG), светлое на светлом невозможно.
	return Color.BLACK if contrast_ratio(Color.BLACK, bg) >= contrast_ratio(Color.WHITE, bg) else Color.WHITE


static func contrast_ratio(a: Color, b: Color) -> float:
	var la := relative_luminance(a)
	var lb := relative_luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


static func contrast_safe(colour: Color, bg: Color, minimum: float = 4.5) -> Color:
	# п.6: цвет текста доводится до читаемого контраста к фону:
	# на тёмном фоне осветляется, на светлом затемняется, оттенок сохраняется.
	var result := colour
	var step := 0.08
	while contrast_ratio(result, bg) < minimum and step <= 1.0:
		result = colour.lightened(step) if relative_luminance(bg) < 0.18 else colour.darkened(step)
		step += 0.08
	if contrast_ratio(result, bg) < minimum:
		result = readable_on(bg)
	return result


static func player_colour(colour_index: int, theme_name: String, brightness: float, contrast: float) -> Color:
	var palette: Array
	if theme_name == "colorblind":
		# Палитра Окабе–Ито, различимая при дальтонизме.
		palette = [Color("#0072b2"), Color("#e69f00"), Color("#009e73"), Color("#cc79a7"), Color("#d55e00"), Color("#56b4e9"), Color("#f0e442"), Color("#000000")]
	elif theme_name == "blue":
		# На тёмно-синем поле синяя фишка потерялась бы: коралл, мята,
		# янтарь и лаванда — все различимы и между собой, и на клетках.
		palette = [Color("#ff6b6b"), Color("#38e1c6"), Color("#ffd166"), Color("#c792ea"), Color("#7ee787"), Color("#ffa657"), Color("#79c0ff"), Color("#f2f2f2")]
	else:
		palette = [Color("#e45757"), Color("#4a90d9"), Color("#43a047"), Color("#fb8c00"), Color("#8e44ad"), Color("#00838f"), Color("#c2185b"), Color("#5d4037")]
	return adjust(palette[clampi(colour_index, 0, palette.size() - 1)], brightness, contrast)
