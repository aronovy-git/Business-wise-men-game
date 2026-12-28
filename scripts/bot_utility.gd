class_name BotUtility
extends RefCounted

## Pure bot decisions shared by BotAI compatibility wrappers and the
## host watchdog.  The important invariant: a bot never selects an
## action that ConceptRules.action_availability() has blocked.


static func action_availability(tile_type: String, joy: int, money: int = 999999999, study_allowed: bool = true) -> Dictionary:
	var can_work := joy > 0
	var can_study := can_work and study_allowed
	# Voluntary rest is not a free joy farm in debt: at money <= 0 it is
	# unavailable.  A positive balance below the paid cost may still use
	# the budget/free rest, which prevents a burnout soft-lock.
	var can_relax := money > 0
	match tile_type:
		"enterprise":
			return {"business": can_work, "study": can_study, "relax": can_relax}
		"loss":
			return {"business": false, "study": can_study, "relax": false}
		_:
			return {"business": false, "study": can_study, "relax": can_relax}


static func available_choice(joy: int, tile_type: String, preferred: String, money: int = 999999999, study_allowed: bool = true, bot_risky_guard: bool = false) -> String:
	var availability := action_availability(tile_type, joy, money, study_allowed)
	if bot_risky_guard:
		# Bots never take a paid/risky action that can put them below 0:
		# Business worst roll is -6,900; paid Relax costs 14,400.
		if money < 6900:
			availability["business"] = false
		if money < 14400:
			availability["relax"] = false
	if bool(availability.get(preferred, false)):
		return preferred
	# Burnout (joy <= 0) is the historical soft-lock: Business/Study
	# are blocked, so the bot must rest where rest exists.
	for choice in ["relax", "study", "business"]:
		if bool(availability.get(choice, false)):
			return choice
	return ""


static func post_landing_choice(joy: int, tile_type: String, money: int = 999999999, relax_cost: int = 14400, study_allowed: bool = true) -> String:
	var preferred := "study"
	if tile_type == "loss":
		preferred = "study"
	elif joy >= 90:
		preferred = "business" if tile_type == "enterprise" else "study"
	elif joy <= -3 and money > 0 and (money >= relax_cost or joy <= -10):
		preferred = "relax"
	elif tile_type == "enterprise":
		preferred = "business"
	return available_choice(joy, tile_type, preferred, money, study_allowed, true)


static func fallback_kind(pending_kind: String) -> String:
	if pending_kind == "":
		return "end_or_roll"
	if pending_kind in ["buy_shares", "buy_counter", "action", "action_roll", "question", "tithe", "contract_employer", "contract_duration", "contract_consent", "contract_end_offer", "lap_event", "event_notice", "trial"]:
		return "resolve_pending"
	return "clear_unknown_pending"
