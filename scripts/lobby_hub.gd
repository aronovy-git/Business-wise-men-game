class_name LobbyHub
extends Control
## Lobby redesign (Cards + Hub): theme tokens, header, mode cards,
## two-column host/join hub. Existing main.gd controls stay hidden and
## authoritative for network/save/settings logic; this layer only
## presents and forwards actions.

const STAGE := 5
var pal_bg := Color("#0E1311")
var pal_bg2 := Color("#121916")
var pal_card := Color("#16201C")
var pal_card2 := Color("#1B2823")
var pal_gold_frame := Color("#7A683B")
var pal_gold_frame2 := Color("#A68B4B")
var pal_cta := Color("#1E6B47")
var pal_cta2 := Color("#268558")
var pal_text := Color("#F2EFE9")
var pal_muted := Color("#B9B2A0")
var pal_gold := Color("#D4AF37")
var pal_active_bg := Color("#21382E")
var pal_exit_bg := Color("#6E2B2B")
var pal_exit_bg2 := Color("#8C3838")

var main: Node
var screen := "home"
var body: VBoxContainer
var back_button: Button
var profile_chip: Button
var status_label: Label
var solo_bots := 3
var solo_bots_label: Label
var room_name_edit: LineEdit
var join_ip_edit: LineEdit
var hero_name_edit: LineEdit
var role_sage_button: Button
var role_biz_button: Button
var difficulty_option: OptionButton
var confession_option: OptionButton
var participants_box: VBoxContainer
var margin_container: MarginContainer
var title_label: Label
var cancel_button: Button
var logs_button: Button
var lan_box: VBoxContainer
var network_accordion: VBoxContainer
var _refresh_accum := 0.0
var _lan_signature := ""
var bg_rect: ColorRect
var root_container: VBoxContainer
var header_row: Control
var _palette_rebuild := false

func _palette(key: String) -> Color:
	return main.call("_theme_colour", key)

func _read_palette() -> void:
	# Lobby windows follow the main palette (dark-dark / light-light
	# fields are normalized in main._normalize_theme_fields).
	pal_bg = _palette("bg")
	pal_bg2 = _palette("centre")
	pal_card = _palette("panel")
	pal_card2 = _palette("secondary")
	pal_gold_frame = _palette("border")
	pal_gold_frame2 = _palette("accent2")
	pal_cta = _palette("accent")
	pal_cta2 = _palette("accent").lightened(0.12)
	pal_text = main.call("_contrast_safe", _palette("text"), pal_card)
	pal_muted = main.call("_contrast_safe", pal_text.lerp(pal_card, 0.35), pal_card)
	pal_gold = main.call("_contrast_safe", _palette("accent2"), pal_card)
	pal_active_bg = _palette("secondary").lerp(_palette("accent"), 0.25)
	pal_exit_bg = _palette("tile_penalty").darkened(0.35)
	pal_exit_bg2 = _palette("tile_penalty").darkened(0.15)

func apply_palette() -> void:
	if main == null or bg_rect == null:
		return
	_read_palette()
	bg_rect.color = pal_bg
	if header_row != null and is_instance_valid(header_row):
		var index := header_row.get_index()
		root_container.remove_child(header_row)
		header_row.queue_free()
		header_row = _build_header()
		root_container.add_child(header_row)
		root_container.move_child(header_row, index)
	status_label.add_theme_color_override("font_color", pal_muted)
	_palette_rebuild = true
	show_screen(screen)
	_palette_rebuild = false

func setup(p_main: Node) -> void:
	main = p_main
	_read_palette()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layout_direction = Control.LAYOUT_DIRECTION_RTL if str(main.get("language")) == "he" else Control.LAYOUT_DIRECTION_LTR
	var bg := ColorRect.new()
	bg_rect = bg
	bg.color = pal_bg
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	margin_container = MarginContainer.new()
	var margin := margin_container
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.clip_contents = true
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	add_child(margin)
	var root := VBoxContainer.new()
	root_container = root
	root.clip_contents = true
	root.custom_minimum_size = Vector2.ZERO
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)
	header_row = _build_header()
	root.add_child(header_row)
	body = VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.custom_minimum_size = Vector2.ZERO
	body.clip_contents = true
	body.add_theme_constant_override("separation", 10)
	root.add_child(body)
	status_label = _label("", 15, pal_muted)
	status_label.custom_minimum_size = Vector2(0, 36)
	status_label.size_flags_vertical = Control.SIZE_SHRINK_END
	status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.clip_text = true
	status_label.custom_minimum_size = Vector2(0, 36)
	root.add_child(status_label)
	show_screen("home")

func apply_safe_area(insets: Vector4) -> void:
	if margin_container == null:
		return
	margin_container.add_theme_constant_override("margin_left", int(18.0 + insets.x))
	margin_container.add_theme_constant_override("margin_right", int(18.0 + insets.z))
	margin_container.add_theme_constant_override("margin_top", int(10.0 + insets.y))
	margin_container.add_theme_constant_override("margin_bottom", int(10.0 + insets.w))

func _tr(key: String) -> String:
	return str(main.call("_tr", key))

func _style(bg: Color, border: Color, width: int = 1, radius: int = 11) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(width)
	s.set_corner_radius_all(radius)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	s.shadow_color = Color(0, 0, 0, 0.35)
	s.shadow_size = 4
	s.shadow_offset = Vector2(0, 2)
	return s

func _label(text: String, size: int = 17, color: Color = pal_text) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(0, 0)
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	return l

func _icon(kind: String, px: float = 30.0) -> Control:
	var icon: Control = main.call("_make_icon", kind, px, "")
	icon.custom_minimum_size = Vector2(px, px)
	return icon

func _button(text: String, kind: String = "", cta: bool = false, exit_style: bool = false, voice: String = "", align_left: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	b.clip_text = true
	if align_left:
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b.custom_minimum_size = Vector2(0, 50)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_size_override("font_size", 18)
	var normal := pal_exit_bg if exit_style else (pal_cta if cta else pal_card2)
	var hover := pal_exit_bg2 if exit_style else (pal_cta2 if cta else pal_active_bg)
	b.add_theme_color_override("font_color", main.call("_readable_on", normal))
	b.add_theme_color_override("font_hover_color", main.call("_readable_on", hover))
	b.add_theme_color_override("font_pressed_color", main.call("_readable_on", hover))
	b.add_theme_color_override("font_focus_color", main.call("_readable_on", hover))
	b.add_theme_color_override("font_disabled_color", pal_muted)
	b.add_theme_stylebox_override("normal", _style(normal, pal_gold_frame2 if cta or exit_style else pal_gold_frame, 2 if cta else 1))
	b.add_theme_stylebox_override("hover", _style(hover, pal_gold, 2))
	b.add_theme_stylebox_override("pressed", _style(hover, pal_gold, 2))
	b.add_theme_stylebox_override("focus", _style(hover, pal_gold, 2))
	b.add_theme_stylebox_override("disabled", _style(pal_card, pal_gold_frame, 1))
	if voice != "":
		b.set_meta("voice_label", voice)
	if kind != "":
		var icon := _icon(kind, 28.0)
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		# Explicit offsets: set_anchors_preset() alone left the icon
		# rect stretched across the button, so its glyph drew in the
		# centre over the text instead of strictly left of it.
		if text == "" and not align_left:
			icon.anchor_left = 0.5
			icon.anchor_top = 0.5
			icon.anchor_right = 0.5
			icon.anchor_bottom = 0.5
			icon.offset_left = -14
			icon.offset_top = -14
			icon.offset_right = 14
			icon.offset_bottom = 14
		else:
			icon.anchor_left = 0.0
			icon.anchor_top = 0.5
			icon.anchor_right = 0.0
			icon.anchor_bottom = 0.5
			icon.offset_left = 10
			icon.offset_top = -14
			icon.offset_right = 38
			icon.offset_bottom = 14
			for style_name in ["normal", "hover", "pressed", "focus", "disabled"]:
				var sb := b.get_theme_stylebox(style_name).duplicate() as StyleBoxFlat
				sb.content_margin_left = 44
				b.add_theme_stylebox_override(style_name, sb)
		if align_left and text == "":
			for style_name in ["normal", "hover", "pressed", "focus", "disabled"]:
				var sb2 := b.get_theme_stylebox(style_name).duplicate() as StyleBoxFlat
				sb2.content_margin_left = 44
				b.add_theme_stylebox_override(style_name, sb2)
		b.add_child(icon)
	return b

func _line_edit(text: String = "", placeholder: String = "", font_size: int = 18) -> LineEdit:
	# Lobby fields are not registered in main.themed_edits, so style
	# them here with explicit high-contrast text/placeholder colours;
	# otherwise Godot's default grey-on-grey reads as disabled.
	var edit := LineEdit.new()
	edit.text = text
	edit.placeholder_text = placeholder
	edit.custom_minimum_size = Vector2(0, 50)
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.add_theme_font_size_override("font_size", font_size)
	var field_bg := pal_bg2
	var field_text: Color = main.call("_contrast_safe", pal_text, field_bg)
	var placeholder_colour: Color = main.call("_contrast_safe", pal_muted, field_bg)
	edit.add_theme_stylebox_override("normal", _style(field_bg, pal_gold_frame2, 1, 9))
	edit.add_theme_stylebox_override("focus", _style(field_bg, pal_gold, 2, 9))
	edit.add_theme_stylebox_override("read_only", _style(pal_card, pal_gold_frame, 1, 9))
	edit.add_theme_color_override("font_color", field_text)
	edit.add_theme_color_override("font_placeholder_color", placeholder_colour)
	edit.add_theme_color_override("font_selected_color", main.call("_readable_on", pal_cta))
	edit.add_theme_color_override("selection_color", pal_cta)
	edit.add_theme_color_override("caret_color", pal_gold)
	edit.add_theme_color_override("clear_button_color", field_text)
	return edit

func _card() -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _style(pal_card, pal_gold_frame, 1, 12))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size = Vector2.ZERO
	panel.clip_contents = true
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	box.set_meta("panel", panel)
	return box

func _build_header() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.custom_minimum_size = Vector2(0, 52)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.clip_contents = true
	back_button = _button(_tr("lobby_back_modes"), "back", false, false, "назад back חזרה")
	back_button.custom_minimum_size = Vector2(222, 48)
	back_button.size_flags_stretch_ratio = 0.0
	back_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	back_button.pressed.connect(func() -> void: show_screen("home"))
	row.add_child(back_button)
	title_label = _label(_tr("app_title"), 21, pal_text)
	title_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_label.clip_text = true
	title_label.custom_minimum_size = Vector2(0, 48)
	title_label.size_flags_stretch_ratio = 0.0
	title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(title_label)
	var header_spacer := Control.new()
	header_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_spacer.custom_minimum_size = Vector2(0, 1)
	row.add_child(header_spacer)
	profile_chip = _button("", "profile", false, false, "профиль profile פרופיל", true)
	profile_chip.custom_minimum_size = Vector2(180, 52)
	profile_chip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	profile_chip.size_flags_horizontal = Control.SIZE_SHRINK_END
	profile_chip.clip_text = true
	profile_chip.pressed.connect(func() -> void: show_screen("host"))
	row.add_child(profile_chip)
	var actions := [["short_load", "load", "_open_save_overlay", "загрузить load טען"],
		["short_rules", "book", "_open_rules_overlay", "правила rules כללים"],
		["settings_button", "gear", "_open_settings_overlay", "настройки settings הגדרות"]]
	for a in actions:
		var b := _button("", str(a[1]), false, false, str(a[3]))
		b.tooltip_text = _tr(str(a[0]))
		b.custom_minimum_size = Vector2(52, 48)
		b.size_flags_horizontal = Control.SIZE_SHRINK_END
		var method := str(a[2])
		b.pressed.connect(func() -> void: main.call(method))
		row.add_child(b)
	logs_button = _button("", "journal", false, false, "логи дебаг logs debug יומנים")
	logs_button.tooltip_text = _tr("logs_debug_title")
	logs_button.custom_minimum_size = Vector2(52, 48)
	logs_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	logs_button.visible = bool(main.call("is_developer_mode"))
	logs_button.pressed.connect(func() -> void: main.call("_open_logs_overlay"))
	row.add_child(logs_button)
	var exit_b := _button(_tr("lobby_exit"), "exit_door", false, true, "выйти выход exit יציאה")
	exit_b.text = ""
	exit_b.tooltip_text = _tr("lobby_exit")
	exit_b.custom_minimum_size = Vector2(52, 48)
	exit_b.size_flags_horizontal = Control.SIZE_SHRINK_END
	exit_b.pressed.connect(func() -> void: main.call("_show_exit_confirm"))
	row.add_child(exit_b)
	_refresh_profile_chip()
	return row

func _player_name() -> String:
	var n := str(main.get("saved_name")).strip_edges()
	return n if n != "" else _tr("lobby_player1")

func _refresh_profile_chip() -> void:
	if profile_chip == null:
		return
	# Top badge shows only the player name (Yuri, 2026-12-27);
	# character/role/path stay in the hero column and player card.
	profile_chip.text = _player_name()
	profile_chip.tooltip_text = profile_chip.text


func _make_profile_selector() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	var manual := CheckBox.new()
	manual.text = _tr("profile_manual")
	manual.button_pressed = bool(main.get("profile_manual"))
	manual.custom_minimum_size = Vector2(0, 38)
	manual.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	manual.clip_text = true
	manual.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	manual.add_theme_font_size_override("font_size", 17)
	manual.add_theme_color_override("font_color", pal_text)
	manual.toggled.connect(func(enabled: bool) -> void:
		main.call("_set_profile_manual", enabled)
		show_screen(screen))
	box.add_child(manual)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var option := OptionButton.new()
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	option.custom_minimum_size = Vector2(0, 46)
	option.clip_text = true
	option.add_theme_font_size_override("font_size", 16)
	for i in CharacterProfiles.count():
		option.add_item(str(main.call("_profile_summary_text", i)))
	option.selected = int(main.get("my_profile_index"))
	option.disabled = not bool(main.get("profile_manual"))
	option.item_selected.connect(func(index: int) -> void:
		main.call("_select_profile", index, true)
		show_screen(screen))
	row.add_child(option)
	var reroll := _button(_tr("profile_reroll"), "dice")
	reroll.custom_minimum_size = Vector2(176, 46)
	reroll.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	reroll.autowrap_mode = TextServer.AUTOWRAP_OFF
	reroll.add_theme_font_size_override("font_size", 16)
	reroll.disabled = bool(main.get("profile_manual"))
	reroll.pressed.connect(func() -> void:
		main.call("_reroll_profile")
		show_screen(screen))
	row.add_child(reroll)
	box.add_child(row)
	# Preview every character before choosing: skills/inclinations and
	# assets are visible in a scrollable card list; tapping a card is
	# a manual choice. Collapsed by default to keep the lobby compact.
	var preview_toggle := _button(_tr("profile_preview_all"), "profile")
	preview_toggle.toggle_mode = true
	preview_toggle.custom_minimum_size = Vector2(0, 44)
	box.add_child(preview_toggle)
	var preview_scroll := ScrollContainer.new()
	preview_scroll.custom_minimum_size = Vector2(0, 220)
	preview_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	preview_scroll.visible = false
	var preview_list := VBoxContainer.new()
	preview_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_list.add_theme_constant_override("separation", 8)
	preview_scroll.add_child(preview_list)
	var preview_hint := _label(_tr("profile_preview_hint"), 15, pal_muted)
	preview_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview_list.add_child(preview_hint)
	for i in CharacterProfiles.count():
		var card := _button(str(main.call("_profile_preview_text", i)), "profile")
		card.alignment = HORIZONTAL_ALIGNMENT_LEFT
		card.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		card.clip_text = false
		card.custom_minimum_size = Vector2(0, 92)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.add_theme_font_size_override("font_size", 15)
		if i == int(main.get("my_profile_index")):
			card.modulate = Color(1.15, 1.1, 0.85)
		var profile_index := i
		card.pressed.connect(func() -> void:
			main.call("_select_profile", profile_index, true)
			show_screen(screen))
		preview_list.add_child(card)
	box.add_child(preview_scroll)
	preview_toggle.toggled.connect(func(enabled: bool) -> void:
		preview_scroll.visible = enabled)
	# Invisible background NPCs: count only, no tokens/cards/turns.
	var npc_row := HBoxContainer.new()
	npc_row.name = "NpcBackgroundRow"
	npc_row.add_theme_constant_override("separation", 8)
	npc_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	npc_row.custom_minimum_size = Vector2(0, 44)
	var npc_label := _label(_tr("npc_background"), 16, pal_text)
	npc_label.name = "NpcBackgroundLabel"
	npc_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	npc_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	npc_label.custom_minimum_size = Vector2(0, 0)
	npc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	npc_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	npc_label.tooltip_text = _tr("npc_background_hint")
	npc_row.add_child(npc_label)
	var npc_spin := SpinBox.new()
	npc_spin.min_value = 0
	npc_spin.max_value = 200
	npc_spin.step = 1
	npc_spin.value = int(main.call("_npc_count"))
	npc_spin.custom_minimum_size = Vector2(110, 44)
	npc_spin.size_flags_horizontal = Control.SIZE_SHRINK_END
	npc_spin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	npc_spin.alignment = HORIZONTAL_ALIGNMENT_CENTER
	npc_spin.tooltip_text = _tr("npc_background_hint")
	npc_spin.value_changed.connect(func(value: float) -> void:
		main.call("_set_npc_background_count", int(value)))
	npc_row.add_child(npc_spin)
	box.add_child(npc_row)
	var npc_hint := _label(_tr("npc_background_hint"), 13, pal_muted)
	npc_hint.name = "NpcBackgroundHint"
	npc_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	npc_hint.custom_minimum_size = Vector2(0, 0)
	npc_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(npc_hint)
	return box

func _make_confession_selector() -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	box.add_child(_label(_tr("your_confession"), 17, pal_muted))
	confession_option = OptionButton.new()
	for key in ["confession_judaism_desc", "confession_islam_desc", "confession_christianity_desc", "confession_atheism_desc"]:
		confession_option.add_item(_tr(key))
	var confessions := ["judaism", "islam", "christianity", "science"]
	confession_option.selected = maxi(confessions.find(str(main.get("my_confession"))), 0)
	confession_option.custom_minimum_size = Vector2(0, 46)
	confession_option.add_theme_font_size_override("font_size", 17)
	confession_option.item_selected.connect(func(index: int) -> void:
		main.call("_select_confession", index)
		_refresh_profile_chip())
	box.add_child(confession_option)
	return box

func show_screen(next: String) -> void:
	if next == "home" and not _palette_rebuild and str(main.get("phase")) == "lobby":
		# Returning to mode cards is a mode switch: cancel ENet/MQTT
		# waiting state so Solo/bots can always start.
		main.call("_reset_network_for_singleplayer")
	screen = next
	for child in body.get_children():
		child.queue_free()
	back_button.visible = next != "home"
	_refresh_profile_chip()
	if next == "home":
		_build_home()
	elif next == "host":
		_build_hub(true)
	else:
		_build_hub(false)
	_refresh_status()

func _build_home() -> void:
	if STAGE < 2:
		body.add_child(_label(_tr("lobby_modes"), 22))
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(row)
	# Solo card
	var solo := _card()
	row.add_child(solo.get_meta("panel"))
	solo.add_child(_icon("solo", 48.0))
	solo.add_child(_label(_tr("lobby_solo"), 24))
	solo.add_child(_label(_tr("lobby_solo_desc"), 16, pal_muted))
	solo.add_child(_make_profile_selector())
	solo.add_child(_make_confession_selector())
	var stepper := HBoxContainer.new()
	stepper.alignment = BoxContainer.ALIGNMENT_CENTER
	stepper.add_theme_constant_override("separation", 12)
	var minus := _button("", "minus")
	minus.custom_minimum_size = Vector2(52, 48)
	minus.pressed.connect(func() -> void: _set_solo_bots(solo_bots - 1))
	stepper.add_child(minus)
	solo_bots_label = _label(str(solo_bots), 24)
	solo_bots_label.custom_minimum_size = Vector2(48, 48)
	solo_bots_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stepper.add_child(solo_bots_label)
	var plus := _button("", "plus")
	plus.custom_minimum_size = Vector2(52, 48)
	plus.pressed.connect(func() -> void: _set_solo_bots(solo_bots + 1))
	stepper.add_child(plus)
	solo.add_child(stepper)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	solo.add_child(spacer)
	var play := _button(_tr("lobby_play"), "play", true, false, "соло играть solo play יחיד שחק")
	play.custom_minimum_size = Vector2(0, 58)
	play.pressed.connect(_on_solo_pressed)
	solo.add_child(play)
	# Create room card
	var create := _card()
	row.add_child(create.get_meta("panel"))
	create.add_child(_icon("host_wifi", 48.0))
	create.add_child(_label(_tr("lobby_create_room"), 24))
	create.add_child(_label(_tr("lobby_create_desc"), 16, pal_muted))
	room_name_edit = _line_edit(_tr("lobby_room_of") % _player_name())
	create.add_child(room_name_edit)
	var spacer2 := Control.new()
	spacer2.size_flags_vertical = Control.SIZE_EXPAND_FILL
	create.add_child(spacer2)
	var create_b := _button(_tr("lobby_create"), "host_wifi", true, false, "создать комнату create room צור חדר")
	create_b.custom_minimum_size = Vector2(0, 58)
	create_b.pressed.connect(func() -> void: show_screen("host"))
	create.add_child(create_b)
	# Join card
	var join := _card()
	row.add_child(join.get_meta("panel"))
	join.add_child(_icon("join_plug", 48.0))
	join.add_child(_label(_tr("lobby_join_game"), 24))
	join.add_child(_label(_tr("lobby_join_desc"), 16, pal_muted))
	join_ip_edit = _line_edit("", "192.168.1.45")
	join.add_child(join_ip_edit)
	var spacer3 := Control.new()
	spacer3.size_flags_vertical = Control.SIZE_EXPAND_FILL
	join.add_child(spacer3)
	var join_b := _button(_tr("lobby_connect"), "join_plug", true, false, "войти подключиться join connect הצטרף התחבר")
	join_b.custom_minimum_size = Vector2(0, 58)
	join_b.pressed.connect(_on_join_card_pressed)
	join.add_child(join_b)

func _set_solo_bots(value: int) -> void:
	solo_bots = clampi(value, 1, 7)
	if solo_bots_label != null:
		solo_bots_label.text = str(solo_bots)
	var opt: OptionButton = main.get("bot_count_option")
	if opt != null:
		opt.select(solo_bots - 1)

func _on_solo_pressed() -> void:
	_set_solo_bots(solo_bots)
	main.call("_on_bot_pressed")

func _on_join_card_pressed() -> void:
	var ip := join_ip_edit.text.strip_edges() if join_ip_edit != null else ""
	if ip == "":
		show_screen("join")
		return
	var edit: LineEdit = main.get("join_ip_edit")
	if edit != null:
		edit.text = ip
	main.call("_on_join_pressed")

func _hero_column() -> VBoxContainer:
	var col := _card()
	col.get_meta("panel").size_flags_stretch_ratio = 0.4
	col.add_child(_label(_tr("lobby_your_hero"), 22))
	hero_name_edit = _line_edit(_player_name(), "", 19)
	hero_name_edit.max_length = 16
	hero_name_edit.custom_minimum_size = Vector2(0, 52)
	hero_name_edit.text_changed.connect(func(t: String) -> void:
		var edit: LineEdit = main.get("name_edit")
		if edit != null:
			edit.text = t
		main.call("_remember_name", t)
		main.call("_refresh_developer_tools")
		_refresh_profile_chip())
	col.add_child(hero_name_edit)
	col.add_child(_make_profile_selector())
	col.add_child(_make_confession_selector())
	col.add_child(_label(_tr("lobby_ai_difficulty"), 17, pal_muted))
	difficulty_option = OptionButton.new()
	for key in ["lobby_diff_easy", "lobby_diff_medium", "lobby_diff_hard"]:
		difficulty_option.add_item(_tr(key))
	difficulty_option.selected = 1
	difficulty_option.custom_minimum_size = Vector2(0, 50)
	difficulty_option.add_theme_font_size_override("font_size", 18)
	col.add_child(difficulty_option)
	_refresh_role_buttons()
	return col

func _select_role(index: int) -> void:
	main.call("_select_role", index)
	main.call("_on_character_changed_in_lobby")
	_refresh_role_buttons()
	_refresh_profile_chip()

func _refresh_role_buttons() -> void:
	var biz := str(main.get("my_role")) == "businessman"
	for pair in [[role_sage_button, not biz], [role_biz_button, biz]]:
		var b: Button = pair[0]
		if b == null:
			continue
		b.set_pressed_no_signal(bool(pair[1]))
		b.add_theme_stylebox_override("normal", _style(pal_active_bg if bool(pair[1]) else pal_card2, pal_gold if bool(pair[1]) else pal_gold_frame, 2 if bool(pair[1]) else 1))

func _accordion() -> VBoxContainer:
	# Framed spoiler panel pinned to the top of its section; it must
	# never float in the middle of an otherwise empty LAN area.
	var panel := PanelContainer.new()
	panel.name = "NetworkSettingsPanel"
	panel.add_theme_stylebox_override("panel", _style(pal_card2, pal_gold_frame, 1, 10))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	panel.clip_contents = true
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 6)
	panel.add_child(box)
	box.set_meta("panel", panel)
	var toggle := _button(_tr("lobby_network_extra"), "chevron_down", false, false, "настройки сети network הגדרות רשת", true)
	toggle.name = "NetworkSettingsToggle"
	toggle.custom_minimum_size = Vector2(0, 46)
	toggle.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(toggle)
	network_accordion = VBoxContainer.new()
	network_accordion.visible = false
	network_accordion.add_theme_constant_override("separation", 6)
	var port := _line_edit("7777", _tr("lobby_port"))
	network_accordion.add_child(port)
	var password := _line_edit("", _tr("lobby_password"))
	password.secret = true
	network_accordion.add_child(password)
	box.add_child(network_accordion)
	toggle.pressed.connect(func() -> void: network_accordion.visible = not network_accordion.visible)
	return box

func _build_hub(host_mode: bool) -> void:
	if STAGE < 3:
		body.add_child(_label(_tr("lobby_modes"), 22))
		return
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.custom_minimum_size = Vector2.ZERO
	row.clip_contents = true
	body.add_child(row)
	var hero := _hero_column()
	row.add_child(hero.get_meta("panel"))
	var right := _card()
	right.get_meta("panel").size_flags_stretch_ratio = 0.6
	row.add_child(right.get_meta("panel"))
	if host_mode:
		right.add_child(_label(_tr("lobby_participants"), 22))
		participants_box = VBoxContainer.new()
		participants_box.add_theme_constant_override("separation", 6)
		participants_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		right.add_child(participants_box)
		_refresh_participants()
		var host_network := _accordion()
		right.add_child(host_network.get_meta("panel"))
		var party_actions := HBoxContainer.new()
		party_actions.add_theme_constant_override("separation", 10)
		right.add_child(party_actions)
		var start := _button(_tr("lobby_start_party"), "play", true, false, "начать партию start party התחל משחק")
		start.custom_minimum_size = Vector2(0, 60)
		start.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		start.pressed.connect(_on_start_party_pressed)
		party_actions.add_child(start)
		cancel_button = _button(_tr("lobby_cancel_game"), "close", false, true, "отменить игру cancel game בטל משחק")
		cancel_button.custom_minimum_size = Vector2(215, 60)
		cancel_button.size_flags_horizontal = Control.SIZE_SHRINK_END
		cancel_button.pressed.connect(_on_cancel_game_pressed)
		party_actions.add_child(cancel_button)
		_refresh_cancel_button()
	else:
		right.add_child(_label(_tr("lobby_available_games"), 22))
		var join_network := _accordion()
		right.add_child(join_network.get_meta("panel"))
		lan_box = VBoxContainer.new()
		lan_box.name = "LanGamesBox"
		lan_box.add_theme_constant_override("separation", 6)
		lan_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		lan_box.clip_contents = true
		right.add_child(lan_box)
		_lan_signature = "__unset__"
		_refresh_lan()
		var ip_row := HBoxContainer.new()
		ip_row.add_theme_constant_override("separation", 8)
		join_ip_edit = _line_edit("", "192.168.1.45")
		ip_row.add_child(join_ip_edit)
		right.add_child(ip_row)
		var connect := _button(_tr("lobby_connect_upper"), "join_plug", true, false, "подключиться connect התחבר")
		connect.custom_minimum_size = Vector2(0, 60)
		connect.pressed.connect(_on_join_card_pressed)
		right.add_child(connect)

func _refresh_cancel_button() -> void:
	if cancel_button == null or not is_instance_valid(cancel_button):
		return
	# Always visible in the host hub: preparation itself is cancellable,
	# and a hidden-until-network button read as missing on the phone.
	cancel_button.visible = screen == "host"

func _on_cancel_game_pressed() -> void:
	main.call("_cancel_lobby_game")
	show_screen("home")

func _on_start_party_pressed() -> void:
	if bool(main.get("is_host")):
		main.call("_on_start_pressed")
	else:
		main.call("_on_host_pressed")
		_refresh_participants()
		_refresh_cancel_button()
		_refresh_status()

func _refresh_participants() -> void:
	if participants_box == null or not is_instance_valid(participants_box):
		return
	for child in participants_box.get_children():
		child.queue_free()
	var order: Array = main.get("player_order")
	var players: Dictionary = main.get("players")
	for slot in 4:
		var text := ""
		if slot < order.size():
			var p: Dictionary = players.get(order[slot], {})
			text = "%s · %s" % [str(p.get("name", _player_name())), _tr("archetype_" + str(p.get("role", "sage")))]
		elif slot == 0:
			text = "%s · %s" % [_player_name(), _tr("archetype_" + str(main.get("my_role")))]
		else:
			text = _tr("lobby_slot_ai") % slot
		var row := _button(text, "profile")
		row.custom_minimum_size = Vector2(0, 52)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.clip_text = true
		row.disabled = slot >= maxi(order.size(), 1)
		participants_box.add_child(row)

func _refresh_lan() -> void:
	if lan_box == null or not is_instance_valid(lan_box):
		return
	var hosts: Dictionary = main.get("discovered_hosts")
	var signature := ",".join(hosts.keys())
	if signature == _lan_signature:
		return
	_lan_signature = signature
	for child in lan_box.get_children():
		child.queue_free()
	if hosts.is_empty():
		var empty_panel := PanelContainer.new()
		empty_panel.name = "LanSearchingPlaceholder"
		empty_panel.add_theme_stylebox_override("panel", _style(pal_bg2, pal_gold_frame, 1, 10))
		empty_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		empty_panel.clip_contents = true
		var empty_box := VBoxContainer.new()
		empty_box.add_theme_constant_override("separation", 4)
		empty_panel.add_child(empty_box)
		var searching := _label(_tr("lobby_searching_games"), 18, pal_text)
		searching.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_box.add_child(searching)
		var hint := _label(_tr("lobby_no_games"), 15, pal_muted)
		hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_box.add_child(hint)
		lan_box.add_child(empty_panel)
	for ip in hosts.keys():
		var info: Dictionary = hosts[ip]
		var b := _button("%s · %s · %s" % [str(info.get("name", "Host")), str(ip), _tr("lobby_join_short")], "host_wifi", false, false, "войти join הצטרף")
		b.custom_minimum_size = Vector2(0, 54)
		var chosen_ip := str(ip)
		b.pressed.connect(func() -> void:
			var edit: LineEdit = main.get("join_ip_edit")
			if edit != null:
				edit.text = chosen_ip
			main.call("_on_join_pressed"))
		lan_box.add_child(b)

func _refresh_status() -> void:
	if status_label == null:
		return
	var label: Label = main.get("status_label")
	status_label.text = label.text if label != null else ""

func _process(delta: float) -> void:
	_refresh_accum += delta
	if _refresh_accum < 0.5:
		return
	_refresh_accum = 0.0
	if not visible or str(main.get("phase")) != "lobby":
		return
	_refresh_status()
	if logs_button != null and is_instance_valid(logs_button):
		logs_button.visible = bool(main.call("is_developer_mode"))
	if screen == "join":
		_refresh_lan()
	elif screen == "host":
		_refresh_participants()
		_refresh_cancel_button()
