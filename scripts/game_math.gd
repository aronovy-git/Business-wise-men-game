class_name GameMath
extends RefCounted

## Чистые формулы: испытание, относительный коэффициент, статистика кубика.
## Вынесено из main.gd без изменения поведения.


static func business_pct_text(pct: int) -> String:
	return "%s%d%%" % ["+" if pct > 0 else ("−" if pct < 0 else ""), absi(pct)]


static func trial_cheat_boundary(rating: int) -> int:
	var t := clampf(float(rating + 100) / 200.0, 0.0, 1.0)
	return int(round(lerpf(2.0, 16.0, t)))


static func trial_withstand_boundary(rating: int) -> int:
	var t := clampf(float(rating + 100) / 200.0, 0.0, 1.0)
	return int(round(lerpf(6.0, 2.0, t)))


static func coefficient_from_z(z: float) -> float:
	return clampf(1.0 + 0.10 * z, 0.7, 1.3)  # calibrated: 0.25/2.0 gave sage capital snowball  # наклон калиброван симуляциями п.49: 0.4 давал петлю лидерства


static func dice_stats(counts: Array) -> Dictionary:
	var total := 0
	for c in counts:
		total += int(c)
	var expected := float(total) / 6.0
	var chi := 0.0
	var pcts: Array = []
	for c in counts:
		if expected > 0.0:
			chi += pow(float(c) - expected, 2.0) / expected
		pcts.append(snappedf(100.0 * float(c) / float(maxi(total, 1)), 0.001))
	# df=5: хи-квадрат < 11.07 — p>0.05, < 15.09 — p>0.01.
	return {"counts": counts.duplicate(), "total": total, "pct": pcts, "chi_square": snappedf(chi, 0.001)}
