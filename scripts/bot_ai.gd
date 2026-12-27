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
	if is_businessman and choice_level < 21600:
		return price_pct <= 120 and money - cost >= 3600
	return price_pct <= 108 and money - cost >= 6000


static func needed_percent(base: int, owned: int, target_pct: int = 55) -> int:
	return int(ceil(100.0 * float(maxi(int(round(float(base) * float(target_pct) / 100.0)) - owned, 0)) / float(maxi(base, 1))))


const CASH_RESERVE := 36000  # bots keep this cash buffer in every priority

static func buy_reserve(laps_left: int, ability_match: bool, owned: int, base: int, wants_shares: bool) -> int:
	# Final lap may spend down; otherwise never break the annual reserve.
	if laps_left <= 1:
		return 7200
	var reserve := CASH_RESERVE
	if ability_match or owned * 4 >= base:
		reserve = maxi(reserve - 3000, CASH_RESERVE)
	if wants_shares and owned > 0:
		reserve = maxi(reserve - 1800, CASH_RESERVE)
	return reserve


static func withstand_probability(role: String, loss: int, cheat_points: int) -> float:
	# Праведник почти всегда стоит; Бизнесмен при крупном убытке часто
	# хитрит. Чем больше наказание за обман, тем охотнее бот стоит.
	var prob := 0.80
	if role == "sage":
		prob = 0.85
	elif loss >= 1800:
		prob = 0.50
	elif loss >= 960:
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
		return worker_money > 2400
	return worker_money >= 6000 or contract_laps_left <= 1 or randf() < 0.25


static func post_landing_reason(joy: int, tile_type: String, _spiritual_tile: bool, money: int = 999999999, relax_cost: int = 14400) -> String:
	if tile_type == "loss":
		return "penalty_tile_study_only"
	if joy >= 90:
		return "enterprise_business_bonus" if tile_type == "enterprise" else "spiritual_study_bonus"
	if joy <= -3 and (money >= relax_cost or joy <= -10):
		return "low_joy_relax"
	if joy <= -3:
		return "low_cash_profile_action"
	if tile_type == "enterprise":
		return "enterprise_business_bonus"
	if spiritual_tile:
		return "spiritual_study_bonus"
	return "profile_study"


static func post_landing_choice(joy: int, _role: String, tile_type: String, _spiritual_tile: bool, money: int = 999999999, relax_cost: int = 14400) -> String:
	# Relax is an emergency recovery, not the default: at joy >= -2 bots
	# use the tile profile (business/study). Paid relax also needs cash;
	# only a deep joy hole (<= -10) justifies free basic rest.
	if tile_type == "loss":
		return "study"
	if joy >= 90:
		return "business" if tile_type == "enterprise" else "study"
	if joy <= -3 and (money >= relax_cost or joy <= -10):
		return "relax"
	if tile_type == "enterprise":
		return "business"
	return "study"
