class_name BotAI
extends RefCounted

## Чистые решения ботов, вынесенные из монолита main.gd (PR #5).
## Никакого состояния и доступа к сцене: main.gd собирает входные данные
## из текущего состояния партии, здесь только эвристики и пороги.
## Поведение и баланс при выносе не менялись.


static func accepts_counter(cost: int, price_pct: int, money: int, becomes_owner: bool, is_businessman: bool, choice_level: int) -> bool:
	if cost > money:
		return false
	if becomes_owner:
		return price_pct <= 130
	if is_businessman and choice_level < 1800:
		return price_pct <= 120 and money - cost >= 300
	return price_pct <= 108 and money - cost >= 500


static func needed_percent(base: int, owned: int, target_pct: int = 55) -> int:
	return int(ceil(100.0 * float(maxi(int(round(float(base) * float(target_pct) / 100.0)) - owned, 0)) / float(maxi(base, 1))))


static func buy_reserve(laps_left: int, ability_match: bool, owned: int, base: int, wants_shares: bool) -> int:
	var reserve := 600 if laps_left <= 1 else (900 if laps_left <= 3 else 1300)
	if ability_match or owned * 4 >= base:
		reserve = maxi(reserve - 250, 400)
	if wants_shares and laps_left > 1 and owned > 0:
		reserve = maxi(reserve - 150, 600)
	return reserve


static func withstand_probability(role: String, loss: int, cheat_points: int) -> float:
	# Праведник почти всегда стоит; Бизнесмен при крупном убытке часто
	# хитрит. Чем больше наказание за обман, тем охотнее бот стоит.
	var prob := 0.80
	if role == "sage":
		prob = 0.85
	elif loss >= 150:
		prob = 0.50
	elif loss >= 80:
		prob = 0.65
	return clampf(prob + float(cheat_points - 6) * 0.02, 0.05, 0.97)


static func withstands_trial(role: String, loss: int, cheat_points: int) -> bool:
	return randf() < withstand_probability(role, loss, cheat_points)


static func trade_accepts(received: float, given: float, recipient_majority: bool, gives_majority: bool) -> bool:
	# Оценка обмена по номиналу: обычно от 105% отдаваемого, за свой
	# контрольный пакет — от 95%, отдавать контроль оппоненту — от 115%.
	if recipient_majority:
		return received >= given * 0.95
	if gives_majority:
		return received >= given * 1.15
	return received >= given * 1.05


static func accepts_contract_end(is_worker: bool, worker_money: int, contract_laps_left: int) -> bool:
	if is_worker:
		return worker_money > 200
	return worker_money >= 500 or contract_laps_left <= 1 or randf() < 0.25


static func post_landing_choice(joy: int, _role: String, tile_type: String, spiritual_tile: bool) -> String:
	# Respect the same tile-type availability as the human UI: on a loss
	# tile Business and Pleasure are grayed out, only Study remains (the
	# host resolves loss + burnout without a soft-lock).
	if tile_type == "loss":
		return "study"
	# Burnout prevention first; then matching tile bonus.
	if joy <= 15:
		return "relax"
	if tile_type == "enterprise":
		return "business"
	if spiritual_tile:
		return "study"
	return "relax"
