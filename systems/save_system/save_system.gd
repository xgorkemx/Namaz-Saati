extends Node
## SaveSystem (autoload)
##
## Collects state from every node in the "persist" group (each implements
## `get_save_id() -> String`, `save_state() -> Dictionary` and
## `load_state(Dictionary)`), plus WorldManager region state, and writes JSON
## save slots to user://saves/. Later phases (economy, inventory, missions)
## plug in by joining the "persist" group — no changes needed here.

signal saved(slot: String)
signal loaded(slot: String)

const SAVE_DIR := "user://saves/"
const FORMAT_VERSION := 1


func save_game(slot := "quick") -> bool:
	DirAccess.make_dir_recursive_absolute(SAVE_DIR)
	var data := {
		"format": FORMAT_VERSION,
		"timestamp": Time.get_datetime_string_from_system(),
		"world": WorldManager.serialize(),
		"entities": {},
	}
	for node in get_tree().get_nodes_in_group("persist"):
		if node.has_method("save_state") and node.has_method("get_save_id"):
			data["entities"][node.get_save_id()] = node.save_state()
	var f := FileAccess.open(SAVE_DIR + slot + ".json", FileAccess.WRITE)
	if f == null:
		push_error("SaveSystem: cannot write slot %s" % slot)
		return false
	f.store_string(JSON.stringify(data, "\t"))
	saved.emit(slot)
	return true


func has_save(slot := "quick") -> bool:
	return FileAccess.file_exists(SAVE_DIR + slot + ".json")


func load_game(slot := "quick") -> bool:
	if not has_save(slot):
		return false
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_DIR + slot + ".json"))
	if typeof(data) != TYPE_DICTIONARY or int(data.get("format", 0)) != FORMAT_VERSION:
		push_error("SaveSystem: incompatible save %s" % slot)
		return false
	WorldManager.deserialize(data.get("world", {}))
	var entities: Dictionary = data.get("entities", {})
	for node in get_tree().get_nodes_in_group("persist"):
		if node.has_method("load_state") and node.has_method("get_save_id"):
			var id: String = node.get_save_id()
			if entities.has(id):
				node.load_state(entities[id])
	loaded.emit(slot)
	return true


## Helpers for (de)serialising transforms in JSON-friendly form.
static func pack_transform(t: Transform3D) -> Array:
	var q := t.basis.get_rotation_quaternion()
	return [t.origin.x, t.origin.y, t.origin.z, q.x, q.y, q.z, q.w]


static func unpack_transform(a: Array) -> Transform3D:
	var q := Quaternion(a[3], a[4], a[5], a[6])
	return Transform3D(Basis(q), Vector3(a[0], a[1], a[2]))
