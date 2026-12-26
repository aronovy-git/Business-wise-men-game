class_name ConceptRules
extends RefCounted

## Concept update (2026-12-26): unequal starts, joy, shield, Israel economy.
const JOY_MIN := -50
const JOY_MAX := 100
const LEISURE_TILES := [15, 34] # Cafe, Hotel
const STUDY_TILES := [1, 5, 9, 25] # Synagogue/study/library/prayer house

static func start_values(role: String) -> Array:
	if role == "sage":
		return [18, 14000, 6]
	return [4, 42000, 6]

static func clamp_joy(value: int) -> int:
	return clampi(value, JOY_MIN, JOY_MAX)

static func joy_block_reason(joy: int, tile_index: int) -> String:
	if joy >= 0:
		return ""
	if tile_index in LEISURE_TILES:
		return "joy_block_leisure"
	if tile_index in STUDY_TILES:
		return "joy_block_study"
	return ""

static func joy_business_coeff(joy: int) -> float:
	# v0.3-balanced-nis: negative joy cuts income by 35%, high joy +15%.
	if joy < 0:
		return 0.65
	if joy >= 15:
		return 1.15
	return 1.0


static func final_score(capital: int, morality: int, joy: int) -> float:
	return float(capital) / 1000.0 + float(morality) * 2.2 + float(joy) * 1.2

static func shield_threshold(morality: int) -> int:
	if morality >= 50:
		return 6
	if morality >= 40:
		return 5
	if morality >= 30:
		return 4
	if morality >= 20:
		return 3
	if morality >= 10:
		return 2
	return 1

static func shield_blocks(morality: int, roll: int) -> bool:
	return roll >= 1 and roll <= shield_threshold(morality)

static func format_money(amount: int, symbol: String = "₪") -> String:
	var sign := "-" if amount < 0 else ""
	var digits := str(absi(amount))
	var out := ""
	while digits.length() > 3:
		out = " " + digits.right(3) + out
		digits = digits.left(digits.length() - 3)
	return sign + digits + out + " " + symbol
