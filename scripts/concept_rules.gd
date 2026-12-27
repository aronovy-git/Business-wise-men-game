class_name ConceptRules
extends RefCounted

## Annual economy (2026-12-27): one lap = one year. Salary is
## 8 500 ₪/month, paid once per lap as 102 000 ₪/year at START.
const MONTHLY_SALARY := 8500
const BASE_SALARY := 102000
const MAX_WISDOM := 60
const WISDOM_TARGET_PER_LAP := 6.0
const BANKRUPTCY_BASE_CHANCE := 0.15
const BANKRUPTCY_NO_ASSET_FINE := 18000
const SPIRITUAL_NEGATIVE_CHANCE := 0.25
const SPIRITUAL_NEGATIVE_DONATION := 12000
const JOY_MIN := -50
const JOY_MAX := 100
const LEISURE_TILES := [15, 34] # Cafe, Hotel
const STUDY_TILES := [1, 5, 9, 25] # Synagogue/study/library/prayer house

static func start_values(role: String) -> Array:
	# Archetype bases; exact player starts come from CharacterProfiles.
	if role == "sage":
		return [30, 24000, 6]
	if role == "ordinary":
		return [15, 120000, 6]
	return [0, 60000, 6]

static func bankruptcy_saved(wisdom: int, roll: int) -> bool:
	# Saving throw on the 0..60 wisdom scale: roll 1..6 succeeds when
	# it does not exceed the wisdom shield band (same bands as shield).
	return shield_blocks(clampi(wisdom, 0, MAX_WISDOM), roll)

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
	return float(capital) / 12000.0 + float(morality) * 2.2 + float(joy) * 1.2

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

## 1d6 + three post-landing choices (2026-12-26).
const ACTION_BUSINESS_MONEY := 13800
const ACTION_BUSINESS_TILE_BONUS := 6900
const ACTION_BUSINESS_JOY := -6
const ACTION_STUDY_MORALITY := 1
const ACTION_STUDY_TILE_BONUS := 1
const ACTION_STUDY_JOY := -6
const ACTION_RELAX_COST := 14400  # 1 200 ₪/month of pleasure, per year
const ACTION_RELAX_JOY := 25
const ACTION_RELAX_FREE_JOY := 15
# Manual business/pleasure roll on enterprise tiles: 4-6 success, 1-3 failure.
const ACTION_ROLL_SUCCESS_MIN := 4
const ACTION_BUSINESS_FAIL_MONEY := -6900
const ACTION_BUSINESS_SUCCESS_JOY := 6
const ACTION_BUSINESS_FAIL_JOY := -6
const ACTION_PLEASURE_SUCCESS_BONUS := 6900
const ACTION_PLEASURE_FAIL_JOY := -2
const ACTION_PLEASURE_FREE_FAIL_JOY := -2

static func action_can_work(joy: int) -> bool:
	return joy > 0

static func action_business_money(tile_type: String) -> int:
	return ACTION_BUSINESS_MONEY + (ACTION_BUSINESS_TILE_BONUS if tile_type == "enterprise" else 0)

static func action_study_morality(tile_type: String, tile_index: int) -> int:
	return ACTION_STUDY_MORALITY + (ACTION_STUDY_TILE_BONUS if tile_type in ["mitzvah", "start"] or tile_index in STUDY_TILES else 0)

static func action_relax(money: int) -> Array:
	# [cost, joy_gain]; free basic rest prevents a soft-lock.
	return [ACTION_RELAX_COST, ACTION_RELAX_JOY] if money >= ACTION_RELAX_COST else [0, ACTION_RELAX_FREE_JOY]


static func action_availability(tile_type: String, joy: int) -> Dictionary:
	# Fixed Business / Study / Pleasure frame. Unavailable buttons stay
	# visible in the UI and are grayed out; this is the host-side truth.
	var can_work := action_can_work(joy)
	match tile_type:
		"enterprise":
			return {"business": can_work, "study": can_work, "relax": true}
		"loss":
			# Mandatory penalty was already resolved before this choice.
			return {"business": false, "study": can_work, "relax": false}
		_:
			# Mitzvah/start and other moral/spiritual tiles.
			return {"business": false, "study": can_work, "relax": true}

static func action_roll_success(roll: int) -> bool:
	return roll >= ACTION_ROLL_SUCCESS_MIN and roll <= 6

static func action_roll_outcome(choice: String, roll: int, money: int, tile_type: String = "enterprise") -> Array:
	# Returns [money_delta, morality_delta, joy_delta, success].
	var success := action_roll_success(roll)
	if choice == "business":
		if success:
			return [action_business_money("enterprise"), 0, ACTION_BUSINESS_SUCCESS_JOY, true]
		return [ACTION_BUSINESS_FAIL_MONEY, 0, ACTION_BUSINESS_FAIL_JOY, false]
	# Pleasure on an enterprise: paid rest plus a business dividend on
	# success; on failure the rest cost remains and joy drops by 2.
	var relax := action_relax(money)
	var cost := int(relax[0])
	if cost == 0:
		return [0, 0, ACTION_RELAX_FREE_JOY if success else ACTION_PLEASURE_FREE_FAIL_JOY, success]
	if success:
		return [(ACTION_PLEASURE_SUCCESS_BONUS if tile_type == "enterprise" else 0) - cost, 0, ACTION_RELAX_JOY, true]
	return [-cost, 0, ACTION_PLEASURE_FAIL_JOY, false]
