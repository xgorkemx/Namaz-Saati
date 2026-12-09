class_name RegionDefinition
extends RefCounted
## Static description of one world region, read from data/regions/world.json.
## Regions are independent scenes placed in world space; the WorldManager
## streams them in and out based on distance to the tracked player.

var id := ""
var display_name := ""
var district := ""
## Disabled regions are planned (coordinates reserved) but not built yet.
var enabled := false
var scene_path := ""
var data_path := ""
## Region footprint on the XZ plane, in world meters.
var bounds := Rect2()
var neighbors: PackedStringArray = []
## Road connection points used to stitch neighbouring regions together.
## Each entry: {id, position: Vector2 (x,z), direction: Vector2, road, connects_to}
var connections: Array[Dictionary] = []
var notes := ""


static func from_dict(d: Dictionary) -> RegionDefinition:
	var r := RegionDefinition.new()
	r.id = d.get("id", "")
	r.display_name = d.get("name", r.id)
	r.district = d.get("district", "")
	r.enabled = d.get("enabled", false)
	r.scene_path = d.get("scene", "")
	r.data_path = d.get("data", "")
	var b: Dictionary = d.get("bounds", {"min": [0, 0], "max": [0, 0]})
	var mn := Vector2(b["min"][0], b["min"][1])
	var mx := Vector2(b["max"][0], b["max"][1])
	r.bounds = Rect2(mn, mx - mn)
	r.neighbors = PackedStringArray(d.get("neighbors", []))
	r.notes = d.get("notes", "")
	for c: Dictionary in d.get("connections", []):
		r.connections.append({
			"id": c.get("id", ""),
			"position": Vector2(c["position"][0], c["position"][1]),
			"direction": Vector2(c["direction"][0], c["direction"][1]),
			"road": c.get("road", ""),
			"connects_to": c.get("connects_to", ""),
		})
	return r


## Horizontal distance from a world position to the region footprint (0 inside).
func distance_to(world_pos: Vector3) -> float:
	var p := Vector2(world_pos.x, world_pos.z)
	var closest := Vector2(
		clampf(p.x, bounds.position.x, bounds.end.x),
		clampf(p.y, bounds.position.y, bounds.end.y))
	return p.distance_to(closest)


func contains(world_pos: Vector3) -> bool:
	return bounds.has_point(Vector2(world_pos.x, world_pos.z))
