class_name BalanceConfig
extends RefCounted

## Single source for the 6.0.1 rule coefficients.  Values may be
## overridden by balance_config.json through main.gd's _cfg_* helpers;
## these constants are the safe defaults and the manual's numbers.

const WEALTH_FLOOR := 1000
const JOY_WEALTH_SCALE := 14.0
const JOY_WEALTH_CAP := 8
const LOG_NEXT_DELAY_SEC := 2.0
const BOT_WATCHDOG_SEC := 4.0
const MORALE_PASSIVE_WISDOM := 0
const MORALE_SERVICE_WISDOM := 1
const MORALE_PERFORMER_WISDOM := 0
const MORALE_LAP_EVENT_PASSIVE_CAP := 1
const MORALE_LAP_EVENT_CHOICE_CAP := 2
const SAGE_WISDOM_TARGET_MIN := 55
const SAGE_WISDOM_TARGET_MAX := 60
const SAGE_WISDOM_TARGET_LAP_MIN := 9
const SAGE_WISDOM_TARGET_LAP_MAX := 10


static func defaults() -> Dictionary:
	return {
		"wealth_floor": WEALTH_FLOOR,
		"joy_wealth_scale": JOY_WEALTH_SCALE,
		"joy_wealth_cap": JOY_WEALTH_CAP,
		"log_next_delay_sec": LOG_NEXT_DELAY_SEC,
		"bot_watchdog_sec": BOT_WATCHDOG_SEC,
		"morale_passive_wisdom": MORALE_PASSIVE_WISDOM,
		"morale_service_wisdom": MORALE_SERVICE_WISDOM,
		"morale_performer_wisdom": MORALE_PERFORMER_WISDOM,
	}


static func value(config: Dictionary, key: String, fallback: Variant) -> Variant:
	return config.get(key, defaults().get(key, fallback))
