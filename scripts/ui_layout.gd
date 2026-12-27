class_name UiLayout
extends RefCounted
## Systemic adaptive UI architecture (issue #77).
##
## Every screen/modal is built from native containers only:
##   MarginContainer (safe area) -> VBoxContainer shell
##     Header (fixed) / ScrollContainer Body (expand) / Footer (sticky)
## Board tiles and token geometry are the only intentionally
## coordinate-based surface; forms, cards, lobby columns and windows
## must never use absolute position/offset layout or fixed heights for
## dynamic text. Layers are fixed so modals cannot be covered by the
## board, HUD or developer controls.

const LAYER_BASE := 1
const LAYER_DEVELOPER := 5
const LAYER_MODAL := 10
const LAYER_ENERGY := 12
const LAYER_ADVISOR := 20
const MODAL_MAX_FRACTION := Vector2(0.90, 0.90)


static func apply_safe_margins(margin: MarginContainer, insets: Vector4, base: Vector4) -> void:
	# base/insets are left, top, right, bottom in viewport units.
	if margin == null:
		return
	margin.add_theme_constant_override("margin_left", int(base.x + insets.x))
	margin.add_theme_constant_override("margin_top", int(base.y + insets.y))
	margin.add_theme_constant_override("margin_right", int(base.z + insets.z))
	margin.add_theme_constant_override("margin_bottom", int(base.w + insets.w))


static func safe_margin(base: Vector4 = Vector4(14, 12, 14, 12)) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.name = "SafeAreaMargin"
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.clip_contents = true
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	apply_safe_margins(margin, Vector4.ZERO, base)
	return margin


static func scroll_body(name: String = "BodyScroll") -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.name = name
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2.ZERO
	scroll.clip_contents = true
	return scroll


static func shell(separation: int = 10) -> Dictionary:
	# Returns {root, header, body_scroll, body, footer}. Header and
	# footer stay visible; only body scrolls when content is taller
	# than the available safe area (20:9 / 21:9 / cutouts).
	var root := VBoxContainer.new()
	root.name = "HeaderBodyFooterShell"
	root.add_theme_constant_override("separation", separation)
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.custom_minimum_size = Vector2.ZERO
	root.clip_contents = true
	var header := VBoxContainer.new()
	header.name = "ShellHeader"
	header.add_theme_constant_override("separation", 6)
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	header.custom_minimum_size = Vector2.ZERO
	root.add_child(header)
	var body_scroll := scroll_body()
	root.add_child(body_scroll)
	var body := VBoxContainer.new()
	body.name = "ShellBody"
	body.add_theme_constant_override("separation", separation)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.custom_minimum_size = Vector2.ZERO
	body_scroll.add_child(body)
	var footer := VBoxContainer.new()
	footer.name = "ShellFooter"
	footer.add_theme_constant_override("separation", 8)
	footer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.size_flags_vertical = Control.SIZE_SHRINK_END
	footer.custom_minimum_size = Vector2.ZERO
	root.add_child(footer)
	return {
		"root": root,
		"header": header,
		"body_scroll": body_scroll,
		"body": body,
		"footer": footer,
	}


static func item_card(style: StyleBox, title: String, lines: Array, title_colour: Color, body_colour: Color, title_size: int = 19, body_size: int = 16) -> PanelContainer:
	# Reusable ItemCard/CharacterCard: each semantic block is its own
	# wrapping label, so long localized text can never overlap.
	var panel := PanelContainer.new()
	panel.name = "ItemCard"
	if style != null:
		panel.add_theme_stylebox_override("panel", style)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	panel.custom_minimum_size = Vector2.ZERO
	panel.clip_contents = true
	var box := VBoxContainer.new()
	box.name = "ItemCardBody"
	box.add_theme_constant_override("separation", 4)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(box)
	if title != "":
		box.add_child(_card_label(title, title_size, title_colour))
	for line_variant in lines:
		var line := str(line_variant)
		if line != "":
			box.add_child(_card_label(line, body_size, body_colour))
	return panel


static func _card_label(text: String, font_size: int, colour: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.clip_text = false
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	label.custom_minimum_size = Vector2.ZERO
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", colour)
	return label


static func contrast_theme(text: Color, panel: Color, accent: Color, disabled_text: Color, disabled_panel: Color) -> Theme:
	# One Theme for readable normal/hover/pressed/focus/disabled and
	# input states. Callers may still override a specific control,
	# but no state is left with Godot's low-contrast defaults.
	var theme := Theme.new()
	for type_name in ["Button", "OptionButton", "CheckBox", "LineEdit", "Label", "RichTextLabel"]:
		theme.set_color("font_color", type_name, text)
		theme.set_color("font_hover_color", type_name, text)
		theme.set_color("font_pressed_color", type_name, text)
		theme.set_color("font_focus_color", type_name, text)
		theme.set_color("font_disabled_color", type_name, disabled_text)
	theme.set_color("font_placeholder_color", "LineEdit", disabled_text)
	theme.set_color("caret_color", "LineEdit", accent)
	theme.set_color("selection_color", "LineEdit", accent)
	theme.set_color("default_color", "RichTextLabel", text)
	for state in ["normal", "hover", "pressed", "focus", "disabled"]:
		var bg := disabled_panel if state == "disabled" else panel
		var style := StyleBoxFlat.new()
		style.bg_color = bg
		style.border_color = accent
		style.set_border_width_all(2 if state in ["hover", "focus"] else 1)
		style.set_corner_radius_all(10)
		style.content_margin_left = 14
		style.content_margin_right = 14
		style.content_margin_top = 8
		style.content_margin_bottom = 8
		for type_name in ["Button", "OptionButton", "LineEdit"]:
			theme.set_stylebox(state, type_name, style)
	return theme
