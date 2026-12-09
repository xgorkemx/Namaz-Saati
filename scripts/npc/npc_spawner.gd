class_name NpcSpawner
extends RefCounted
## Places groups of pedestrians on free ground.
##
## Candidate spots are picked in a disc around `center`; a ray down from 3 m
## above the centre's height finds walkable floor (so NPCs land on the street,
## not on roofs), then a capsule shape query against WORLD | VEHICLE |
## BOUNDARY rejects spots inside props, buildings or cars. The parent must be
## inside the tree, and freshly created colliders need one physics frame
## before they are visible to queries.

const NPC_SCENE_PATH := "res://scenes/npc/npc.tscn"
const BLOCK_MASK := PhysicsLayers.WORLD | PhysicsLayers.VEHICLE | PhysicsLayers.BOUNDARY
const MIN_SPACING := 0.9


static func spawn_group(parent: Node3D, center: Vector3, count: int, radius: float, rng_seed := 0) -> Array[NpcCharacter]:
	var out: Array[NpcCharacter] = []
	if parent == null or not parent.is_inside_tree() or count <= 0:
		return out
	var rng := RandomNumberGenerator.new()
	if rng_seed != 0:
		rng.seed = rng_seed
	else:
		rng.randomize()
	var spots := find_free_spots(parent.get_world_3d().direct_space_state, center, count, radius, rng)
	var scene := load(NPC_SCENE_PATH) as PackedScene
	for spot in spots:
		var npc := scene.instantiate() as NpcCharacter
		npc.appearance_seed = rng.randi() & 0x7fffffff
		npc.wander_radius = maxf(radius, 4.0)
		npc.set_home(spot)
		parent.add_child(npc)
		npc.global_position = spot
		out.append(npc)
	return out


## Returns up to `count` floor points (character feet positions) that are free
## for a standing character.
static func find_free_spots(space: PhysicsDirectSpaceState3D, center: Vector3, count: int, radius: float, rng: RandomNumberGenerator) -> Array[Vector3]:
	var spots: Array[Vector3] = []
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.32
	capsule.height = 1.7
	var shape_q := PhysicsShapeQueryParameters3D.new()
	shape_q.shape = capsule
	shape_q.collision_mask = BLOCK_MASK
	shape_q.collide_with_areas = false
	var attempts := count * 30
	while spots.size() < count and attempts > 0:
		attempts -= 1
		var ang := rng.randf() * TAU
		var r := sqrt(rng.randf()) * radius
		var p := center + Vector3(cos(ang) * r, 0, sin(ang) * r)
		var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 3.0, p + Vector3.DOWN * 10.0, PhysicsLayers.WORLD)
		var hit := space.intersect_ray(ray)
		if hit.is_empty() or (hit.normal as Vector3).y < 0.75:
			continue
		var floor_pos: Vector3 = hit.position
		var ok := true
		for s in spots:
			if s.distance_to(floor_pos) < MIN_SPACING:
				ok = false
				break
		if not ok:
			continue
		# Capsule lifted 6 cm so the floor itself does not count as an overlap.
		shape_q.transform = Transform3D(Basis(), floor_pos + Vector3.UP * (0.06 + capsule.height * 0.5))
		if not space.intersect_shape(shape_q, 1).is_empty():
			continue
		spots.append(floor_pos)
	return spots
