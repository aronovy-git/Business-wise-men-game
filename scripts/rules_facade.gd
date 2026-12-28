class_name RulesFacade
extends RefCounted
const BalanceConfig := preload("res://scripts/balance_config.gd")
const Wealth := preload("res://scripts/wealth.gd")
const Joy := preload("res://scripts/joy.gd")
const Morale := preload("res://scripts/morale.gd")
const BotUtility := preload("res://scripts/bot_utility.gd")

## Compatibility facade for the extracted rule classes.  Existing
## callers may keep using ConceptRules/BotAI; new code should prefer
## BalanceConfig, Wealth, Joy, Morale and BotUtility through here or
## directly.  No state lives in the facade.


static func balance_defaults() -> Dictionary:
	return BalanceConfig.defaults()


static func total_wealth(coins: int, stocks_value: int, floor_value: int = BalanceConfig.WEALTH_FLOOR) -> int:
	return Wealth.total(coins, stocks_value, floor_value)


static func joy_from_wealth_gain(delta_wealth: int, total_wealth: int, scale: float = BalanceConfig.JOY_WEALTH_SCALE, cap: int = BalanceConfig.JOY_WEALTH_CAP) -> int:
	return Joy.wealth_gain(delta_wealth, total_wealth, scale, cap)


static func joy_from_wealth_gain_exact(delta_wealth: int, total_wealth: int, scale: float = BalanceConfig.JOY_WEALTH_SCALE, cap: int = BalanceConfig.JOY_WEALTH_CAP) -> float:
	return Joy.wealth_gain_exact(delta_wealth, total_wealth, scale, cap)


static func clamp_joy(value: int) -> int:
	return Joy.clamp_value(value)


static func passive_wisdom(source: String = "") -> int:
	return Morale.passive_wisdom(source)


static func bot_choice(joy: int, tile_type: String, money: int = 999999999, relax_cost: int = 14400, study_allowed: bool = true) -> String:
	return BotUtility.post_landing_choice(joy, tile_type, money, relax_cost, study_allowed)


static func bot_fallback_kind(pending_kind: String) -> String:
	return BotUtility.fallback_kind(pending_kind)
