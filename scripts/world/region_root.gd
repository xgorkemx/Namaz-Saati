class_name RegionRoot
extends Node3D
## Base class for every streamable world region scene.
##
## A region is placed in world space (its origin is the world origin; all
## region coordinates are world coordinates) so neighbouring regions line up
## without offsets. Subclasses implement `_build()`.

signal build_finished(region: RegionRoot)

## Region data package (layout parameters, spawns). Used when the scene is run
## on its own; the WorldManager passes the definition in `setup()` otherwise.
@export_file("*.json") var data_path := ""

var definition: RegionDefinition
var data: Dictionary = {}
var state: Dictionary = {}
var build_time_ms := 0.0


func setup(def: RegionDefinition, saved_state: Dictionary) -> void:
	definition = def
	state = saved_state
	if not def.data_path.is_empty():
		data_path = def.data_path


func _ready() -> void:
	if not data_path.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(data_path))
		if typeof(parsed) == TYPE_DICTIONARY:
			data = parsed
		else:
			push_error("RegionRoot: invalid data package %s" % data_path)
	var t0 := Time.get_ticks_usec()
	_build()
	build_time_ms = (Time.get_ticks_usec() - t0) / 1000.0
	print_verbose("Region %s built in %.1f ms" % [name, build_time_ms])
	build_finished.emit(self)


func _build() -> void:
	pass


func save_state() -> Dictionary:
	return state


func get_player_spawn() -> Transform3D:
	var s: Dictionary = data.get("player_spawn", {})
	return _spawn_transform(s)


func get_vehicle_spawns() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s: Dictionary in data.get("vehicle_spawns", []):
		out.append({"vehicle": s.get("vehicle", ""), "transform": _spawn_transform(s)})
	return out


static func _spawn_transform(s: Dictionary) -> Transform3D:
	var p: Array = s.get("position", [0, 0, 0])
	var yaw := deg_to_rad(float(s.get("yaw_degrees", 0.0)))
	return Transform3D(Basis(Vector3.UP, yaw), Vector3(p[0], p[1], p[2]))
