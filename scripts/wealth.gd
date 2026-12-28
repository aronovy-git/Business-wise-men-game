class_name Wealth
extends RefCounted
const BalanceConfig := preload("res://scripts/balance_config.gd")

## Liquid wealth used by proportional joy: cash plus the current
## market value of shares.  Profile businesses are not liquid shares
## and therefore do not inflate the denominator.


static func total(coins: int, stocks_value: int, floor_value: int = BalanceConfig.WEALTH_FLOOR) -> int:
	return maxi(maxi(floor_value, 1), coins + stocks_value)


static func gain_ratio(delta_wealth: int, total_wealth: int) -> float:
	if delta_wealth <= 0:
		return 0.0
	return float(delta_wealth) / float(maxi(total_wealth, 1))
