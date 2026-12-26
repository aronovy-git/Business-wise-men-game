class_name SaveRefs
extends RefCounted

## Переписывание ссылок на игроков в сохранённом состоянии.
## Вынесено из main.gd без изменения поведения.


static func remap_refs_in_value(value: Variant, id_map: Dictionary) -> Variant:
	# Переписывает ссылки на игроков {player/employer: id} в журнале,
	# карточках ходов и озвучке после замены id при загрузке.
	if value is Dictionary:
		var out := {}
		for key in value.keys():
			var v: Variant = value[key]
			if str(key) in ["player", "employer"] and (v is int or v is float) and id_map.has(int(v)):
				out[key] = int(id_map[int(v)])
			else:
				out[key] = remap_refs_in_value(v, id_map)
		return out
	if value is Array:
		var out_arr: Array = []
		for item in value:
			out_arr.append(remap_refs_in_value(item, id_map))
		return out_arr
	return value
