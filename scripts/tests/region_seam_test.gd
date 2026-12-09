## Loads every region near the origin and checks the road surface is continuous
## across the downtown / commercial_east seam (x = 70..160 on the E-W avenues).
##   godot --headless --path . res://scenes/tests/region_seam_test.tscn
extends Node
func _ready() -> void:
	await get_tree().process_frame
	var root := Node3D.new()
	add_child(root)
	var target := Node3D.new()
	root.add_child(target)
	var t0 := Time.get_ticks_msec()
	WorldManager.attach(root, target)
	print("REGTEST loaded=", WorldManager.loaded_regions.keys(), " in ", Time.get_ticks_msec() - t0, " ms bounds=", WorldManager.world_bounds)
	for id in WorldManager.loaded_regions:
		var r = WorldManager.loaded_regions[id]
		print("REGTEST ", id, " build_ms=", r.build_time_ms, " stats=", r.stats)
	var space := root.get_world_3d().direct_space_state
	# Probe the seam between regions along the three east-west avenues.
	for z in [-72.0, 0.0, 72.0]:
		var holes := []
		for x in range(70, 160):
			var q := PhysicsRayQueryParameters3D.create(Vector3(x + 0.5, 5, z + 3.0), Vector3(x + 0.5, -5, z + 3.0))
			var hit := space.intersect_ray(q)
			if hit.is_empty() or absf(hit.position.y + 0.15) > 0.05:
				holes.append([x, hit.get("position", null)])
		print("REGTEST seam z=", z, " problems=", holes.slice(0, 6), " count=", holes.size())
	get_tree().quit()
