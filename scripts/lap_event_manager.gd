class_name LapEventManager
extends RefCounted

## Lap-start life events (data/lap_events.json): weighted pick with
## anti-repeat and pity weights, pure effect application with bounds.

static func load_events() -> Dictionary:
	var f := FileAccess.open("res://data/lap_events.json", FileAccess.READ)
	if f == null:
		return {"trigger_probability": 0.70, "events": []}
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if parsed is Dictionary else {"trigger_probability": 0.70, "events": []}


static func pick_event(events: Array, used_ids: Array, money: int, joy: int) -> Dictionary:
	var pool: Array = []
	for event_variant in events:
		var event: Dictionary = event_variant
		if str(event.get("id", "")) not in used_ids:
			pool.append(event)
	if pool.is_empty():
		pool = events.duplicate()
	if pool.is_empty():
		return {}
	var total := 0.0
	var weights: Array = []
	for event_variant in pool:
		var event: Dictionary = event_variant
		var weight := float(event.get("weight", 1.0))
		if str(event.get("polarity", "")) == "negative":
			if str(event.get("category", "")) == "money" and money < 36000:
				weight *= 0.5
			if str(event.get("category", "")) == "joy" and joy < 0:
				weight *= 0.5
		weights.append(weight)
		total += weight
	var roll := randf() * total
	for i in pool.size():
		roll -= float(weights[i])
		if roll <= 0.0:
			return (pool[i] as Dictionary).duplicate(true)
	return (pool[pool.size() - 1] as Dictionary).duplicate(true)


static func bot_accepts(event: Dictionary, role: String, money: int, morality: int) -> bool:
	var choice: Dictionary = event.get("choice", {})
	if choice.is_empty():
		return true
	var accept: Dictionary = choice.get("accept", {}).get("effects", {})
	var decline: Dictionary = choice.get("decline", {}).get("effects", {})
	if role == "sage":
		if money + int(accept.get("money", 0)) < 0:
			return false
		return int(accept.get("morality", 0)) >= int(decline.get("morality", 0))
	if morality >= 15:
		return int(accept.get("money", 0)) >= int(decline.get("money", 0))
	return int(accept.get("morality", 0)) >= int(decline.get("morality", 0))


static func apply_effects(money: int, morality: int, joy: int, effects: Dictionary, morality_cap: int = 60) -> Dictionary:
	var d_money := int(effects.get("money", 0))
	var new_money := money + d_money
	var shortfall_joy := 0
	if new_money < 0:
		shortfall_joy = -1
		new_money = 0
	var new_morality := clampi(morality + int(effects.get("morality", 0)), 0, morality_cap)
	var new_joy := clampi(joy + int(effects.get("joy", 0)) + shortfall_joy, -50, 100)
	return {
		"money": new_money, "morality": new_morality, "joy": new_joy,
		"d_money": new_money - money, "d_morality": new_morality - morality,
		"d_joy": new_joy - joy,
	}
