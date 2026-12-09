class_name WeaponInventory
extends Node
## Weapons the player owns and their ammunition. Pure data + signals: the
## CombatController decides *when* a weapon is drawn; the HUD / weapon wheel
## only read from here and request selections through CombatController.
##
## Ammo model: each owned weapon keeps its own loaded magazine and reserve
## (`mag`, `reserve`), so switching weapons never loses rounds.

signal inventory_changed
signal ammo_changed(id: StringName, mag: int, reserve: int)
## Emitted when the *equipped* weapon changes (id "" = unarmed).
signal equipped_changed(id: StringName)

## id -> {"mag": int, "reserve": int}
var _owned: Dictionary = {}
var equipped: StringName = &""


func _ready() -> void:
	add_to_group("persist")


func get_save_id() -> String:
	return "weapon_inventory"


func give(id: StringName, reserve := -1, full_mag := true) -> bool:
	var d := WeaponRegistry.get_weapon(id)
	if d == null:
		push_error("WeaponInventory: unknown weapon %s" % id)
		return false
	if _owned.has(id):
		add_ammo(id, d.start_reserve if reserve < 0 else reserve)
		return true
	_owned[id] = {
		"mag": d.magazine_size if full_mag else 0,
		"reserve": clampi(d.start_reserve if reserve < 0 else reserve, 0, d.max_reserve),
	}
	inventory_changed.emit()
	ammo_changed.emit(id, _owned[id].mag, _owned[id].reserve)
	return true


## Starting loadout: every weapon in the registry (debug / sandbox phase).
func give_all() -> void:
	for d in WeaponRegistry.all():
		give(d.id)


func has(id: StringName) -> bool:
	return _owned.has(id)


func owned_ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for d in WeaponRegistry.all():
		if _owned.has(d.id):
			out.append(d.id)
	return out


func owned_in_category(category: int) -> Array[WeaponData]:
	var out: Array[WeaponData] = []
	for d in WeaponRegistry.in_category(category):
		if _owned.has(d.id):
			out.append(d)
	return out


func mag(id: StringName) -> int:
	return int(_owned[id].mag) if _owned.has(id) else 0


func reserve(id: StringName) -> int:
	return int(_owned[id].reserve) if _owned.has(id) else 0


func set_equipped(id: StringName) -> void:
	if id != &"" and not _owned.has(id):
		return
	if equipped == id:
		return
	equipped = id
	equipped_changed.emit(id)


func equipped_data() -> WeaponData:
	return WeaponRegistry.get_weapon(equipped) if equipped != &"" else null


## Removes one round from the magazine; false when empty.
func consume_round(id: StringName) -> bool:
	if not _owned.has(id) or _owned[id].mag <= 0:
		return false
	_owned[id].mag -= 1
	ammo_changed.emit(id, _owned[id].mag, _owned[id].reserve)
	return true


## Moves up to `count` rounds (default: fill) from reserve into the magazine.
## Returns how many were loaded.
func load_rounds(id: StringName, count := -1) -> int:
	var d := WeaponRegistry.get_weapon(id)
	if d == null or not _owned.has(id):
		return 0
	var space: int = d.magazine_size - int(_owned[id].mag)
	var n := mini(space, int(_owned[id].reserve))
	if count >= 0:
		n = mini(n, count)
	if n <= 0:
		return 0
	_owned[id].mag += n
	_owned[id].reserve -= n
	ammo_changed.emit(id, _owned[id].mag, _owned[id].reserve)
	return n


func can_reload(id: StringName) -> bool:
	var d := WeaponRegistry.get_weapon(id)
	return d != null and _owned.has(id) and _owned[id].mag < d.magazine_size and _owned[id].reserve > 0


func add_ammo(id: StringName, amount: int) -> void:
	var d := WeaponRegistry.get_weapon(id)
	if d == null or not _owned.has(id):
		return
	_owned[id].reserve = clampi(int(_owned[id].reserve) + amount, 0, d.max_reserve)
	ammo_changed.emit(id, _owned[id].mag, _owned[id].reserve)


func save_state() -> Dictionary:
	var owned := {}
	for id: StringName in _owned:
		owned[String(id)] = [_owned[id].mag, _owned[id].reserve]
	return {"owned": owned, "equipped": String(equipped)}


func load_state(data: Dictionary) -> void:
	var owned: Dictionary = data.get("owned", {})
	if owned.is_empty():
		return
	_owned.clear()
	for k: String in owned:
		var v: Array = owned[k]
		if WeaponRegistry.get_weapon(StringName(k)):
			_owned[StringName(k)] = {"mag": int(v[0]), "reserve": int(v[1])}
	inventory_changed.emit()
	for id: StringName in _owned:
		ammo_changed.emit(id, _owned[id].mag, _owned[id].reserve)
