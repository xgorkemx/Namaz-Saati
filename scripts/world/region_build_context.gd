class_name RegionBuildContext
extends RefCounted
## Everything a region build step needs, passed to every builder so systems
## (buildings, roads, vegetation, lighting, materials, performance) stay
## decoupled. Builders ADD to the batchers / collision / registries here and
## never reach into each other's internals.
##
## Ownership (Phase 2): see documentation/development_log/phase2_plan.md.

var region: Node3D
var data: Dictionary = {}
var rng: RandomNumberGenerator
var definition: RegionDefinition

## Scene-tree roots created by the region orchestrator.
var streets_root: Node3D
var buildings_root: Node3D
var props_root: Node3D
var vegetation_root: Node3D
var lights_root: Node3D
var occluders_root: Node3D
var ground_root: Node3D

## Batched geometry (MultiMesh per chunk) and the single static collider.
var street_batch: MeshBatcher
var building_batch: MeshBatcher
var prop_batch: MeshBatcher
var vegetation_batch: MeshBatcher
var collision: StaticCollisionBuilder

## Layout results.
var network: StreetNetworkBuilder
var planner: BlockPlanner

## Registries filled by builders, consumed by other builders:
## light_points: {position: Vector3, kind: "street_lamp"|"traffic_light"|
##   "sign"|"window"|..., color: Color, energy: float, range: float,
##   direction: Vector3 (optional, for spot lights)}
var light_points: Array[Dictionary] = []
## Areas a builder has claimed on the ground (XZ Rect2) — props and
## vegetation avoid them: {rect: Rect2, owner: String}
var reserved_areas: Array[Dictionary] = []
## Free-form per-system data shared across builders (key = system name).
var extras: Dictionary = {}
## Build statistics per system for the debug report.
var stats: Dictionary = {}


func reserve(rect: Rect2, owner: String) -> void:
	reserved_areas.append({"rect": rect, "owner": owner})


func is_reserved(point: Vector3, margin := 0.0) -> bool:
	var p := Vector2(point.x, point.z)
	for r: Dictionary in reserved_areas:
		if (r["rect"] as Rect2).grow(margin).has_point(p):
			return true
	return false


func add_light(position: Vector3, kind: String, color := Color(1.0, 0.85, 0.62), energy := 1.0, light_range := 12.0, direction := Vector3.DOWN) -> void:
	light_points.append({"position": position, "kind": kind, "color": color, "energy": energy, "range": light_range, "direction": direction})


## Flat walkable ground (visual plane + collision box) — the shared fallback
## for zone builders. Top surface at `y`.
func add_flat_ground(rect: Rect2, material: Material, y := 0.0, node_name := "Ground") -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = rect.size
	plane.material = material
	mi.mesh = plane
	mi.name = node_name
	mi.position = Vector3(rect.get_center().x, y - 0.002, rect.get_center().y)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground_root.add_child(mi)
	collision.add_box(Vector3(mi.position.x, y - 0.5, mi.position.z), Vector3(rect.size.x, 1.0, rect.size.y))
	return mi


## Loads data/city/<name>.json (per-system tuning files) — returns {} if absent.
static func load_config(file_name: String) -> Dictionary:
	var path := "res://data/city/%s.json" % file_name
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}
