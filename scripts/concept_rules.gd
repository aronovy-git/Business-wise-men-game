class_name ConceptRules
extends RefCounted
const BotUtility := preload("res://scripts/bot_utility.gd")
const RulesFacade := preload("res://scripts/rules_facade.gd")

## Annual economy (2026-12-27): one lap = one year. Base START
## salary is deliberately reduced to 55 000 ₪/lap so business,
## dividends and NPC demand are the main capital sources.
const MONTHLY_SALARY := 4583
const BASE_SALARY := 55000
const MAX_WISDOM := 60
const WISDOM_TARGET_PER_LAP := 6.0
const BANKRUPTCY_BASE_CHANCE := 0.15
const BANKRUPTCY_NO_ASSET_FINE := 18000
const SPIRITUAL_NEGATIVE_CHANCE := 0.18
const SPIRITUAL_NEGATIVE_DONATION := 12000
const JOY_MIN := -50
const JOY_MAX := 100
const LEISURE_TILES := [15, 34] # Cafe, Hotel
const STUDY_TILES := [1, 5, 9, 25] # legacy positions; audit below uses stable tile ids
# Stable tile-id audit (BoardData ids survive board reordering):
# commercial business bonus only for real commercial enterprises;
# school/kindergarten/post are municipal/noncommercial and get none.
const NONCOMMERCIAL_ENTERPRISE_IDS := [2, 10, 19] # school, kindergarten, post
const STUDY_BONUS_TILE_IDS := [1, 2, 5, 9, 10, 13, 14, 25, 29, 30, 33]
const DONATION_BONUS_TILE_IDS := [1, 13, 17, 21, 25, 29, 33]
const DEMAND_WEIGHTS := {"daily": 1.35, "services": 1.10, "production": 0.80, "luxury": 0.55, "education": 0.65, "municipal": 0.35}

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
	return RulesFacade.clamp_joy(value)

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


static func victory_index(capital: int, morality: int, joy: int) -> float:
	# Single Victory Index everywhere: capital/12000 + wisdom*2.2 + joy*1.2.
	return float(capital) / 12000.0 + float(morality) * 2.2 + float(joy) * 1.2


static func final_score(capital: int, morality: int, joy: int) -> float:
	return victory_index(capital, morality, joy)


static func demand_rotation(lap: int) -> Dictionary:
	# Deterministic yearly rotation: one category is favoured (+25%),
	# the opposite is cooled (-15%); all clients/host derive the same lap.
	var order := ["daily", "services", "production", "education", "luxury", "municipal"]
	var hot: String = str(order[posmod(maxi(lap, 1) - 1, order.size())])
	var cold: String = str(order[posmod(maxi(lap, 1) + 2, order.size())])
	var out := {}
	for category in order:
		out[category] = 1.25 if category == hot else (0.85 if category == cold else 1.0)
	out["hot"] = hot
	out["cold"] = cold
	return out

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


static func format_display_money(amount_ils: int, currency: String, rate: float) -> String:
	# Internal economy is always ILS; display conversion is rounded only
	# for presentation (USD to 1, RUB to 10, ILS exact) and never stored.
	if currency == "USD":
		return format_money(int(round(float(amount_ils) * maxf(rate, 0.0))), "$")
	if currency == "RUB":
		return format_money(int(round(float(amount_ils) * maxf(rate, 0.0) / 10.0)) * 10, "₽")
	return format_money(amount_ils, "₪")

## 1d6 + three post-landing choices (2026-12-26).
const ACTION_BUSINESS_MONEY := 13800
const ACTION_BUSINESS_TILE_BONUS := 6900
const ACTION_BUSINESS_JOY := -3
const ACTION_STUDY_MORALITY := 1
const ACTION_STUDY_TILE_BONUS := 1
const ACTION_STUDY_JOY := -2
const ACTION_RELAX_COST := 14400  # 1 200 ₪/month of pleasure, per year
const ACTION_RELAX_JOY := 12
const ACTION_RELAX_FREE_JOY := 8
# Manual business/pleasure roll on enterprise tiles: 4-6 success, 1-3 failure.
const ACTION_ROLL_SUCCESS_MIN := 4
const ACTION_BUSINESS_FAIL_MONEY := -6900
const ACTION_BUSINESS_SUCCESS_JOY := 0  # material joy is proportional via Joy/RulesFacade
const ACTION_BUSINESS_FAIL_JOY := -3
const ACTION_PLEASURE_SUCCESS_BONUS := 6900
const ACTION_PLEASURE_FAIL_JOY := -2
const ACTION_PLEASURE_FREE_FAIL_JOY := -2

static func action_can_work(joy: int) -> bool:
	return joy > 0

static func tile_business_bonus(tile_type: String, tile_id: int = -1) -> int:
	if tile_type != "enterprise" or tile_id in NONCOMMERCIAL_ENTERPRISE_IDS:
		return 0
	return ACTION_BUSINESS_TILE_BONUS


static func action_business_money(tile_type: String, tile_id: int = -1) -> int:
	return ACTION_BUSINESS_MONEY + tile_business_bonus(tile_type, tile_id)

static func action_study_morality(tile_type: String, tile_index: int, tile_id: int = -1) -> int:
	var bonus := tile_id in STUDY_BONUS_TILE_IDS if tile_id >= 0 else tile_type in ["mitzvah", "start"] or tile_index in STUDY_TILES
	return ACTION_STUDY_MORALITY + (ACTION_STUDY_TILE_BONUS if bonus else 0)


static func tile_donation_bonus(tile_id: int) -> int:
	return 1 if tile_id in DONATION_BONUS_TILE_IDS else 0

static func action_relax(money: int) -> Array:
	# [cost, joy_gain].  Paid rest requires money >= cost; a positive
	# balance below cost gets budget/free rest, but money <= 0 gets no
	# positive joy (availability also blocks the button/host choice).
	if money <= 0:
		return [0, 0]
	return [ACTION_RELAX_COST, ACTION_RELAX_JOY] if money >= ACTION_RELAX_COST else [0, ACTION_RELAX_FREE_JOY]


static func action_availability(tile_type: String, joy: int, money: int = 999999999, study_allowed: bool = true) -> Dictionary:
	# Fixed Business / Study / Pleasure frame. Unavailable buttons stay
	# visible in the UI and are grayed out; this is the host-side truth.
	# BotUtility owns the same table so bots cannot choose a blocked
	# action and soft-lock the turn (joy <= 0 regression).
	return BotUtility.action_availability(tile_type, joy, money, study_allowed)

static func action_roll_success(roll: int) -> bool:
	return roll >= ACTION_ROLL_SUCCESS_MIN and roll <= 6

static func action_roll_outcome(choice: String, roll: int, money: int, tile_type: String = "enterprise", tile_id: int = -1) -> Array:
	# Returns [money_delta, morality_delta, joy_delta, success].
	var success := action_roll_success(roll)
	if choice == "business":
		if success:
			return [action_business_money(tile_type, tile_id), 0, ACTION_BUSINESS_SUCCESS_JOY, true]
		return [ACTION_BUSINESS_FAIL_MONEY, -1, ACTION_BUSINESS_FAIL_JOY, false]
	# Pleasure on an enterprise: paid rest plus a business dividend on
	# success; on failure the rest cost remains and joy drops by 2.
	if money <= 0:
		return [0, 0, 0, success]
	var relax := action_relax(money)
	var cost := int(relax[0])
	if cost == 0:
		return [0, 0, ACTION_RELAX_FREE_JOY if success else ACTION_PLEASURE_FREE_FAIL_JOY, success]
	if success:
		return [(ACTION_PLEASURE_SUCCESS_BONUS if tile_type == "enterprise" else 0) - cost, 0, ACTION_RELAX_JOY, true]
	return [-cost, 0, ACTION_PLEASURE_FAIL_JOY, false]
