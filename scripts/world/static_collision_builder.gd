class_name StaticCollisionBuilder
extends RefCounted
## Accumulates collision shapes under one StaticBody3D (cheaper than one body
## per object). Shapes are shared resources where possible.

var body: StaticBody3D
var shape_count := 0
var _box_cache: Dictionary = {}

## Build-time profile shared by all builders (perf benchmark).
static var profile: Dictionary = {}


static func reset_profile() -> void:
	profile = {"collision_ms": 0.0, "collision_trimesh_ms": 0.0}


func _init(parent: Node3D, body_name := "Collision", layer := PhysicsLayers.WORLD) -> void:
	body = StaticBody3D.new()
	body.name = body_name
	body.collision_layer = layer
	body.collision_mask = 0
	parent.add_child(body)


func add_shape(shape: Shape3D, xform: Transform3D) -> void:
	if shape == null:
		return
	var t0 := Time.get_ticks_usec()
	var cs := CollisionShape3D.new()
	cs.shape = shape
	cs.transform = xform
	body.add_child(cs)
	shape_count += 1
	profile["collision_ms"] = profile.get("collision_ms", 0.0) + (Time.get_ticks_usec() - t0) / 1000.0


func add_box(center: Vector3, size: Vector3, basis := Basis.IDENTITY) -> void:
	var key := str(size.snappedf(0.01))
	var shape: BoxShape3D = _box_cache.get(key)
	if shape == null:
		shape = BoxShape3D.new()
		shape.size = size
		_box_cache[key] = shape
	add_shape(shape, Transform3D(basis, center))


## Axis-aligned box from the piece's bounding box (good for small props).
func add_piece_box(piece: KitLibrary.Piece, xform: Transform3D, shrink := 0.0) -> void:
	var box := piece.aabb.grow(-shrink)
	add_box(xform * box.get_center(), box.size, xform.basis)


func add_piece_trimesh(piece: KitLibrary.Piece, xform: Transform3D) -> void:
	var t0 := Time.get_ticks_usec()
	var shape := piece.get_collision_shape()
	profile["collision_trimesh_ms"] = profile.get("collision_trimesh_ms", 0.0) + (Time.get_ticks_usec() - t0) / 1000.0
	add_shape(shape, xform)
