class_name Joy
extends RefCounted
const BalanceConfig := preload("res://scripts/balance_config.gd")
const Wealth := preload("res://scripts/wealth.gd")

## Joy rules.  Material joy is proportional to the player's liquid
## wealth before the gain; rest and moral joy stay fixed elsewhere.

const JOY_MIN := -50
const JOY_MAX := 100


static func clamp_value(value: int) -> int:
	return clampi(value, JOY_MIN, JOY_MAX)


static func wealth_gain_exact(delta_wealth: int, total_wealth: int, scale: float = BalanceConfig.JOY_WEALTH_SCALE, cap: int = BalanceConfig.JOY_WEALTH_CAP) -> float:
	if delta_wealth <= 0:
		return 0.0
	var exact := scale * log(1.0 + Wealth.gain_ratio(delta_wealth, total_wealth))
	return minf(exact, float(maxi(cap, 0)))


static func wealth_gain(delta_wealth: int, total_wealth: int, scale: float = BalanceConfig.JOY_WEALTH_SCALE, cap: int = BalanceConfig.JOY_WEALTH_CAP) -> int:
	return int(round(wealth_gain_exact(delta_wealth, total_wealth, scale, cap)))
