class_name Morale
extends RefCounted
const BalanceConfig := preload("res://scripts/balance_config.gd")

## Morality/wisdom audit rules.  Wisdom is earned by the acting
## player; passive money and being selected as a performer/owner do
## not grant wisdom.

const PASSIVE_SOURCES := [
	"passive_income", "passive_income_in", "performer", "owner",
	"dividends", "asset_income", "npc_demand", "banker_commission",
	"salary", "money_start_in", "money_dividends_in",
	"money_asset_income_in", "money_npc_demand_in",
]


static func passive_wisdom(_source: String = "") -> int:
	return BalanceConfig.MORALE_PASSIVE_WISDOM


static func is_passive_source(source: String) -> bool:
	return source in PASSIVE_SOURCES


static func performer_wisdom() -> int:
	return BalanceConfig.MORALE_PERFORMER_WISDOM


static func service_wisdom() -> int:
	return BalanceConfig.MORALE_SERVICE_WISDOM


static func lap_event_delta(delta: int, has_choice: bool) -> int:
	if delta <= 0:
		return delta
	var cap := BalanceConfig.MORALE_LAP_EVENT_CHOICE_CAP if has_choice else BalanceConfig.MORALE_LAP_EVENT_PASSIVE_CAP
	return mini(delta, cap)


static func target_reached(wisdom: float, lap: int) -> bool:
	return lap >= BalanceConfig.SAGE_WISDOM_TARGET_LAP_MIN and lap <= BalanceConfig.SAGE_WISDOM_TARGET_LAP_MAX and wisdom >= float(BalanceConfig.SAGE_WISDOM_TARGET_MIN) and wisdom <= float(BalanceConfig.SAGE_WISDOM_TARGET_MAX)
