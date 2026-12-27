class_name CharacterProfiles
extends RefCounted

## Salary-8500 rebalance: three archetypes, ten deliberately
## unbalanced starting profiles, two inclinations each (30% learning
## discount + faster learning). Lubavitch son is the cap exception:
## wisdom 120 with wisdom_cap 120 and huge cash/assets.
## asset_income is paid once per completed lap; asset_value is the
## capital value used in standings (roughly one average enterprise).
const PROFILES := [
	{"id": "lubavitch_son", "archetype": "sage", "wisdom": 120, "wisdom_cap": 120, "cash": 150000, "path": "judaism", "inclinations": ["цадик", "учитель"], "assets": [{"income": 6000, "value": 18000}, {"income": 5500, "value": 18000}, {"income": 5500, "value": 18000}]},
	{"id": "athos_novice", "archetype": "sage", "wisdom": 45, "cash": 500, "path": "christianity", "inclinations": ["священник", "кантор"], "assets": []},
	{"id": "sufi_dervish", "archetype": "sage", "wisdom": 40, "cash": 500, "path": "islam", "inclinations": ["имам", "учитель"], "assets": [{"income": 2000, "value": 7000}]},
	{"id": "philosophy_professor", "archetype": "sage", "wisdom": 38, "cash": 15000, "path": "science", "inclinations": ["учёный", "учитель"], "assets": [{"income": 3000, "value": 10000}]},
	{"id": "ramat_gan_ordinary", "archetype": "ordinary", "wisdom": 15, "cash": 10000, "path": "judaism", "inclinations": ["учитель", "кантор"], "assets": [{"income": 5500, "value": 18000}]},
	{"id": "podil_burgher", "archetype": "ordinary", "wisdom": 10, "cash": 20000, "path": "christianity", "inclinations": ["софер", "учитель"], "assets": [{"income": 8000, "value": 26000}]},
	{"id": "physics_teacher", "archetype": "ordinary", "wisdom": 24, "cash": 4000, "path": "science", "inclinations": ["учёный", "учитель"], "assets": [{"income": 3000, "value": 10000}]},
	{"id": "rockefeller_son", "archetype": "businessman", "wisdom": 0, "cash": 5000, "path": "christianity", "inclinations": ["банкир", "CEO"], "assets": [{"income": 6000, "value": 18000}, {"income": 5500, "value": 18000}, {"income": 5500, "value": 18000}]},
	{"id": "rothschild_heir", "archetype": "businessman", "wisdom": 5, "cash": 80000, "path": "judaism", "inclinations": ["банкир", "адвокат"], "assets": [{"income": 8000, "value": 26000}, {"income": 7000, "value": 23000}, {"income": 7000, "value": 23000}]},
	{"id": "tel_aviv_startuper", "archetype": "businessman", "wisdom": 8, "cash": 1000, "path": "science", "inclinations": ["CEO", "торговец"], "assets": [{"income": 7000, "value": 20000}, {"income": 5000, "value": 14000}]},
]

static func count() -> int:
	return PROFILES.size()

static func by_index(index: int) -> Dictionary:
	return (PROFILES[clampi(index, 0, PROFILES.size() - 1)] as Dictionary).duplicate(true)

static func by_id(profile_id: String) -> Dictionary:
	for profile_variant in PROFILES:
		var profile: Dictionary = profile_variant
		if str(profile.get("id", "")) == profile_id:
			return profile.duplicate(true)
	return by_index(0)

static func index_of(profile_id: String) -> int:
	for i in PROFILES.size():
		if str((PROFILES[i] as Dictionary).get("id", "")) == profile_id:
			return i
	return 0

static func random_index(exclude_index: int = -1) -> int:
	var index := randi_range(0, PROFILES.size() - 1)
	if exclude_index >= 0 and PROFILES.size() > 1:
		while index == exclude_index:
			index = randi_range(0, PROFILES.size() - 1)
	return index

static func asset_income(profile: Dictionary) -> int:
	var total := 0
	for asset_variant in profile.get("assets", []):
		total += int((asset_variant as Dictionary).get("income", 0))
	return total

static func asset_value(profile: Dictionary) -> int:
	var total := 0
	for asset_variant in profile.get("assets", []):
		total += int((asset_variant as Dictionary).get("value", 0))
	return total

static func lap_income(profile: Dictionary, base_salary: int) -> int:
	return base_salary + asset_income(profile)

static func inclinations(profile: Dictionary) -> Array:
	return (profile.get("inclinations", []) as Array).duplicate()


static func wisdom_cap(profile: Dictionary, default_cap: int) -> int:
	return maxi(default_cap, int(profile.get("wisdom_cap", default_cap)))
