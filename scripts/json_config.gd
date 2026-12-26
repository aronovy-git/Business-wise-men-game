class_name JsonConfig
extends RefCounted

## Чтение JSON-конфигов и разворачивание вложенной game_model в плоские веса.
## Вынесено из main.gd без изменения поведения; значения по умолчанию
## передаёт main.gd из своих констант.


static func read_dict_checked(path: String) -> Dictionary:
	# Broken syntax must never crash: {ok, data, error}.
	if not FileAccess.file_exists(path):
		return {"ok": false, "data": {}, "error": "missing"}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "data": {}, "error": "unreadable"}
	var text := f.get_as_text()
	f.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		return {"ok": false, "data": {}, "error": "line %d: %s" % [json.get_error_line(), json.get_error_message()]}
	if not (json.data is Dictionary):
		return {"ok": false, "data": {}, "error": "root is not an object"}
	return {"ok": true, "data": json.data, "error": ""}


static func flatten_game_model(model: Dictionary, defaults: Dictionary) -> Dictionary:
	# v4.0: вложенная модель game_model.json -> плоские веса движка.
	var out := {}
	if model.is_empty():
		return out
	var start: Dictionary = model.get("morality", {}).get("equal_start", {})
	out["start_budget"] = int(start.get("total_budget", int(defaults.get("start_budget", 2400))))
	out["coins_per_morality"] = int(start.get("coins_per_morality", int(defaults.get("coins_per_morality", 15))))
	var types: Dictionary = model.get("tile_types", {})
	var mitz: Dictionary = types.get("mitzvah", {})
	var biz: Dictionary = types.get("business", {})
	var pen: Dictionary = types.get("penalty", {})
	out["event_chance"] = float(mitz.get("event_chance", float(defaults.get("event_chance", 0.45))))
	out["event_points"] = int(mitz.get("event", {}).get("actor_morality", {}).get("base", int(defaults.get("event_points", 6))))
	out["mitzvah_only_points"] = int(mitz.get("question", {}).get("correct_morality", {}).get("base", int(defaults.get("mitzvah_only_points", 3))))
	out["mitzvah_points"] = int(biz.get("question", {}).get("correct_morality", {}).get("base", int(defaults.get("mitzvah_points", 3))))
	out["mitzvah_consolation"] = int(mitz.get("question", {}).get("wrong_morality", {}).get("base", int(defaults.get("mitzvah_consolation", 2))))
	var svc: Dictionary = biz.get("service_event", {})
	out["profession_event_chance"] = float(svc.get("chance", float(defaults.get("profession_event_chance", 0.25))))
	out["profession_event_points"] = int(svc.get("payer_morality", {}).get("base", int(defaults.get("profession_event_points", 3))))
	out["service_fee_scale"] = float(svc.get("fee_scale_of_base", float(defaults.get("service_fee_scale", 0.80))))
	var clamp_arr: Array = pen.get("penalty_clamp", [10, 25])
	out["penalty_tile_min"] = int(clamp_arr[0]) if clamp_arr.size() > 0 else 10
	out["penalty_tile_max"] = int(clamp_arr[1]) if clamp_arr.size() > 1 else 25
	out["skill_insurance_refund"] = float(pen.get("skill_insurance_refund", 0.5))
	var b: Dictionary = biz.get("business", {})
	out["business_loss_cap_share_of_33pct"] = float(b.get("loss_cap_share_of_33pct_value", 0.2))
	out["business_cash_share"] = float(b.get("non_owner_profit_cash_share", float(defaults.get("business_cash_share", 0.60))))
	var div: Dictionary = model.get("shares", {}).get("dividends", {})
	var div_range: Array = div.get("rate_range", [0.10, 0.15])
	out["dividend_rate_min"] = float(div_range[0]); out["dividend_rate_max"] = float(div_range[1])
	out["dividend_majority_bonus"] = float(div.get("majority_bonus_rate", 0.02))
	var tithe: Dictionary = model.get("tithe", {})
	out["tithe_points_gain"] = int(tithe.get("pay_morality", {}).get("base", int(defaults.get("tithe_points_gain", 1))))
	out["tithe_points_loss"] = absi(int(tithe.get("skip_morality", {}).get("base", -int(defaults.get("tithe_points_loss", 1)))))
	out["tithe_next_lap_bonus"] = float(tithe.get("pay_next_lap_profit_bonus", 0.05))
	var contract: Dictionary = model.get("contract", {})
	out["contract_penalty_min"] = int(contract.get("early_exit_penalty", {}).get("min", 60))
	out["contract_penalty_max"] = int(contract.get("early_exit_penalty", {}).get("max", 100))
	out["_game_model"] = model
	return out
