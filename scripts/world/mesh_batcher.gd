class_name MeshBatcher
extends RefCounted
## Collects transforms of repeated kit pieces and turns them into
## MultiMeshInstance3D nodes, one per (chunk, mesh). Chunks keep frustum /
## occlusion culling effective (e.g. one chunk per building or street tile).
## Heavy unique props should instead use `spawn_instance` (per-instance LOD
## and visibility range).

var _groups: Dictionary = {} # key -> {mesh, chunk, transforms}
var instance_count := 0

## Build-time profile shared by all batchers (perf benchmark).
static var profile: Dictionary = {}


static func reset_profile() -> void:
	profile = {"batch_add_ms": 0.0, "batch_build_ms": 0.0, "batch_pieces": 0}


static func _prof(key: String, usec: int) -> void:
	profile[key] = profile.get(key, 0.0) + usec / 1000.0


func add_piece(piece: KitLibrary.Piece, xform: Transform3D, chunk := "default") -> void:
	if piece == null:
		return
	var t0 := Time.get_ticks_usec()
	for part: Array in piece.parts:
		var mesh: Mesh = part[0]
		var key := "%s#%d" % [chunk, mesh.get_rid().get_id()]
		if not _groups.has(key):
			_groups[key] = {"mesh": mesh, "chunk": chunk, "transforms": []}
		_groups[key]["transforms"].append(xform * (part[1] as Transform3D))
		instance_count += 1
	_prof("batch_add_ms", Time.get_ticks_usec() - t0)
	profile["batch_pieces"] = profile.get("batch_pieces", 0) + 1


## Builds the nodes under `parent`. Chunks with a matching prefix in
## `visibility_ranges` get that visibility_range_end (distance culling).
func build(parent: Node3D, visibility_ranges := {}, shadow_casting := true) -> void:
	var t0 := Time.get_ticks_usec()
	var chunk_nodes: Dictionary = {}
	for key: String in _groups:
		var g: Dictionary = _groups[key]
		var chunk: String = g["chunk"]
		if not chunk_nodes.has(chunk):
			var n := Node3D.new()
			n.name = chunk.validate_node_name()
			parent.add_child(n)
			chunk_nodes[chunk] = n
		var transforms: Array = g["transforms"]
		var gi: GeometryInstance3D
		if transforms.size() == 1:
			var mi := MeshInstance3D.new()
			mi.mesh = g["mesh"]
			mi.transform = transforms[0]
			gi = mi
		else:
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = g["mesh"]
			mm.instance_count = transforms.size()
			for i in transforms.size():
				mm.set_instance_transform(i, transforms[i])
			var mmi := MultiMeshInstance3D.new()
			mmi.multimesh = mm
			gi = mmi
		gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow_casting else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for prefix: String in visibility_ranges:
			if chunk.begins_with(prefix):
				gi.visibility_range_end = visibility_ranges[prefix]
				gi.visibility_range_end_margin = 10.0
				gi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		(chunk_nodes[chunk] as Node3D).add_child(gi)
	_groups.clear()
	_prof("batch_build_ms", Time.get_ticks_usec() - t0)


## Individual node instance of a piece (keeps per-instance LOD / culling).
static func spawn_instance(piece: KitLibrary.Piece, xform: Transform3D, parent: Node3D, visibility_end := 0.0) -> Node3D:
	var root := Node3D.new()
	root.name = piece.name.validate_node_name()
	root.transform = xform
	for part: Array in piece.parts:
		var mi := MeshInstance3D.new()
		mi.mesh = part[0]
		mi.transform = part[1]
		if visibility_end > 0.0:
			mi.visibility_range_end = visibility_end
			mi.visibility_range_end_margin = 8.0
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
		root.add_child(mi)
	parent.add_child(root)
	return root
