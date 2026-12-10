extends Node
## WorldManager (autoload)
##
## * Reads the world layout (data/regions/world.json).
## * Streams region scenes in/out around the tracked target (threaded loads).
## * Keeps nearby regions active, frees distant ones.
## * Tracks which region the player is in and emits transitions.
## * Enforces the playable world bounds (fail-safe on top of the physical
##   boundary walls each region builds).
## * Persists per-region state through the SaveSystem.

signal region_loaded(region_id: String, root: Node3D)
signal region_unloaded(region_id: String)
signal region_entered(region_id: String, display_name: String)
signal target_returned_to_bounds(target: Node3D)

const WORLD_FILE := "res://data/regions/world.json"
const FALL_LIMIT_Y := -40.0

var world_name := ""
## Region the game starts in (world.json "start_region"; first enabled region otherwise).
var start_region := ""
var regions: Dictionary = {} # id -> RegionDefinition
var loaded_regions: Dictionary = {} # id -> Node3D
var current_region_id := ""
## Union of every enabled region footprint (XZ plane).
var world_bounds := Rect2()
var load_distance := 300.0
var unload_distance := 450.0
var update_interval := 0.5

var _region_state: Dictionary = {} # id -> Dictionary (persisted)
var _pending: Dictionary = {} # id -> scene path being loaded on a thread
var _world_root: Node3D
var _target: Node3D
var _accum := 0.0
var _last_safe_position := Vector3.ZERO


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_PAUSABLE
	_load_world_definition()


func _load_world_definition() -> void:
	var text := FileAccess.get_file_as_string(WORLD_FILE)
	var data: Variant = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY:
		push_error("WorldManager: cannot parse %s" % WORLD_FILE)
		return
	world_name = data.get("world_name", "")
	start_region = data.get("start_region", "")
	var streaming: Dictionary = data.get("streaming", {})
	load_distance = streaming.get("load_distance", load_distance)
	unload_distance = maxf(streaming.get("unload_distance", unload_distance), load_distance + 50.0)
	update_interval = streaming.get("update_interval", update_interval)
	var first := true
	for rd: Dictionary in data.get("regions", []):
		var def := RegionDefinition.from_dict(rd)
		regions[def.id] = def
		if def.enabled:
			world_bounds = def.bounds if first else world_bounds.merge(def.bounds)
			first = false
			if start_region.is_empty():
				start_region = def.id


## Called by the main scene once the world root and player exist.
## Regions in range of the target are loaded synchronously so the game starts
## with ground under the player.
func attach(world_root: Node3D, target: Node3D) -> void:
	_world_root = world_root
	_target = target
	_last_safe_position = target.global_position
	_update_streaming(true)
	_update_current_region()


func set_tracked_target(target: Node3D) -> void:
	_target = target


func get_tracked_target() -> Node3D:
	return _target


func get_region(id: String) -> RegionDefinition:
	return regions.get(id)


func get_region_at(world_pos: Vector3) -> RegionDefinition:
	for def: RegionDefinition in regions.values():
		if def.enabled and def.contains(world_pos):
			return def
	return null


func is_inside_world(world_pos: Vector3, margin := 0.0) -> bool:
	return world_bounds.grow(-margin).has_point(Vector2(world_pos.x, world_pos.z))


func clamp_to_world(world_pos: Vector3, margin := 2.0) -> Vector3:
	var r := world_bounds.grow(-margin)
	return Vector3(clampf(world_pos.x, r.position.x, r.end.x), world_pos.y,
		clampf(world_pos.z, r.position.y, r.end.y))


func get_region_state(id: String) -> Dictionary:
	if not _region_state.has(id):
		_region_state[id] = {}
	return _region_state[id]


func _physics_process(delta: float) -> void:
	if not is_instance_valid(_target) or _world_root == null:
		return
	_enforce_bounds()
	_poll_pending()
	_accum += delta
	if _accum >= update_interval:
		_accum = 0.0
		_update_streaming(false)
		_update_current_region()


func _update_streaming(synchronous: bool) -> void:
	var pos := _target.global_position
	for def: RegionDefinition in regions.values():
		if not def.enabled or def.scene_path.is_empty():
			continue
		var dist := def.distance_to(pos)
		var is_loaded := loaded_regions.has(def.id)
		if dist <= load_distance and not is_loaded and not _pending.has(def.id):
			_request_load(def, synchronous)
		elif dist > unload_distance and is_loaded:
			_unload(def.id)


func _request_load(def: RegionDefinition, synchronous: bool) -> void:
	if synchronous:
		var scene: PackedScene = load(def.scene_path)
		_instantiate_region(def, scene)
		return
	var err := ResourceLoader.load_threaded_request(def.scene_path, "PackedScene", true)
	if err == OK:
		_pending[def.id] = def.scene_path
	else:
		push_error("WorldManager: threaded load failed for %s (%d)" % [def.scene_path, err])


func _poll_pending() -> void:
	for id: String in _pending.keys():
		var path: String = _pending[id]
		var status := ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			_pending.erase(id)
			_instantiate_region(regions[id], ResourceLoader.load_threaded_get(path))
		elif status == ResourceLoader.THREAD_LOAD_FAILED or status == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			_pending.erase(id)
			push_error("WorldManager: failed to load region %s" % id)


func _instantiate_region(def: RegionDefinition, scene: PackedScene) -> void:
	var root: Node3D = scene.instantiate()
	root.name = "Region_%s" % def.id
	if root.has_method("setup"):
		root.setup(def, get_region_state(def.id))
	_world_root.add_child(root)
	loaded_regions[def.id] = root
	region_loaded.emit(def.id, root)


func _unload(id: String) -> void:
	var root: Node3D = loaded_regions[id]
	if root.has_method("save_state"):
		_region_state[id] = root.save_state()
	root.queue_free()
	loaded_regions.erase(id)
	region_unloaded.emit(id)


func _update_current_region() -> void:
	var def := get_region_at(_target.global_position)
	var new_id := def.id if def else ""
	if new_id != current_region_id:
		current_region_id = new_id
		if def:
			region_entered.emit(def.id, def.display_name)


## Physical walls stop the player at the map edge; this is the fail-safe for
## tunnelling at high speed or falling out of the world.
func _enforce_bounds() -> void:
	var pos := _target.global_position
	var out_of_bounds := not is_inside_world(pos, -4.0)
	var fell := pos.y < FALL_LIMIT_Y
	if out_of_bounds or fell:
		var safe := _last_safe_position if fell else clamp_to_world(pos, 3.0)
		if not fell:
			safe.y = maxf(pos.y, _last_safe_position.y)
		_teleport_target(safe + Vector3.UP * 0.5)
		target_returned_to_bounds.emit(_target)
	elif is_inside_world(pos, 3.0) and _is_grounded(_target):
		_last_safe_position = pos


func _is_grounded(node: Node3D) -> bool:
	if node is CharacterBody3D:
		return (node as CharacterBody3D).is_on_floor()
	return true


func _teleport_target(pos: Vector3) -> void:
	if _target.has_method("teleport_to"):
		_target.teleport_to(pos)
	else:
		_target.global_position = pos


func serialize() -> Dictionary:
	for id: String in loaded_regions:
		var root: Node = loaded_regions[id]
		if root.has_method("save_state"):
			_region_state[id] = root.save_state()
	return {"current_region": current_region_id, "region_state": _region_state.duplicate(true)}


func deserialize(data: Dictionary) -> void:
	_region_state = data.get("region_state", {})
