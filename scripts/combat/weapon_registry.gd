class_name WeaponRegistry
extends RefCounted
## Loads every WeaponData in data/weapons/ once and serves them by id or
## category (sorted by slot_order).

const DIR := "res://data/weapons/"

static var _by_id: Dictionary = {}
static var _loaded := false


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	for f in ResourceLoader.list_directory(DIR):
		if not (f.ends_with(".tres") or f.ends_with(".res")):
			continue
		var d := load(DIR + f) as WeaponData
		if d == null:
			push_error("WeaponRegistry: %s is not a WeaponData" % f)
			continue
		_by_id[d.id] = d


static func get_weapon(id: StringName) -> WeaponData:
	_load()
	return _by_id.get(id)


static func all() -> Array[WeaponData]:
	_load()
	var out: Array[WeaponData] = []
	for d: WeaponData in _by_id.values():
		out.append(d)
	out.sort_custom(func(a: WeaponData, b: WeaponData) -> bool:
		return a.category < b.category or (a.category == b.category and a.slot_order < b.slot_order))
	return out


static func in_category(category: int) -> Array[WeaponData]:
	var out: Array[WeaponData] = []
	for d in all():
		if d.category == category:
			out.append(d)
	return out
