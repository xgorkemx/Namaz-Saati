extends RegionRoot
## Grid-city region (Downtown and later city regions). Everything is generated
## from the region's data JSON with a fixed seed, so the layout is stable
## between runs. The build is a pipeline of independent builders that share a
## RegionBuildContext:
##   streets → blocks/zoning → buildings → parking / parks / plazas
##   → road furniture → street props → boundary → batching → lighting.

var network := StreetNetworkBuilder.new()
var planner := BlockPlanner.new()
var buildings: Array[Dictionary] = []
var stats := {}
var ctx: RegionBuildContext


func _build() -> void:
	ctx = RegionBuildContext.new()
	ctx.region = self
	ctx.data = data
	ctx.rng = RandomNumberGenerator.new()
	ctx.rng.seed = int(data.get("seed", 1))
	if definition == null:
		definition = WorldManager.get_region(data.get("id", ""))
	ctx.definition = definition

	ctx.streets_root = _child("Streets")
	ctx.buildings_root = _child("Buildings")
	ctx.props_root = _child("Props")
	ctx.vegetation_root = _child("Vegetation")
	ctx.lights_root = _child("Lights")
	ctx.occluders_root = _child("Occluders")
	ctx.ground_root = _child("Ground")
	ctx.collision = StaticCollisionBuilder.new(self, "WorldCollision")
	ctx.street_batch = MeshBatcher.new()
	ctx.building_batch = MeshBatcher.new()
	ctx.prop_batch = MeshBatcher.new()
	ctx.vegetation_batch = MeshBatcher.new()
	ctx.network = network
	ctx.planner = planner

	# 1) Streets, intersections, connection arms (open towards enabled neighbours).
	network.build(data, _connections_with_state(), ctx.street_batch, ctx.collision)

	# 2) Blocks, zoning and lots.
	planner.plan(data, ctx.rng)
	var ground_mat := KitLibrary.make_triplanar_material("Concrete", 0.3, Color(0.86, 0.85, 0.83))
	for cell: BlockPlanner.Cell in planner.cells:
		if cell.zone == "buildings":
			_add_cell_ground(cell, ctx.ground_root, ground_mat, ctx.collision)

	# 3) Buildings.
	var factory := BuildingFactory.new(ctx)
	for lot: BlockPlanner.Lot in planner.lots:
		buildings.append(factory.build_lot(ctx, lot))

	# 4) Special zones.
	var parking := ParkingLotBuilder.new()
	var parks := ParkBuilder.new()
	var plazas := PlazaBuilder.new()
	for cell: BlockPlanner.Cell in planner.cells:
		match cell.zone:
			"parking":
				parking.build(ctx, cell)
			"park":
				parks.build(ctx, cell)
			"plaza":
				plazas.build(ctx, cell)

	# 5) Road furniture (signals, signs) and street props.
	RoadFurnitureBuilder.new().build(ctx)
	var scatter := StreetPropScatterer.new()
	scatter.scatter(network, data.get("props", {}), ctx.rng, ctx.props_root, ctx.prop_batch, ctx.collision, ctx.vegetation_batch)

	var lamp := KitLibrary.polyhaven("street_lamp_01")
	var bulb := CityLightingBuilder.bulb_offset(lamp)
	for xf: Transform3D in scatter.lamp_xforms:
		ctx.add_light(xf * bulb, "street_lamp")

	# 6) Map edge.
	var bdata: Dictionary = data.get("boundary", {})
	var bounds := definition.bounds if definition else Rect2(-111, -111, 222, 222)
	BoundaryBuilder.build(self, bounds, bdata.get("wall_height", 60.0), bdata.get("wall_thickness", 2.0), BoundaryBuilder.open_edges_for(definition))

	# 7) Batching.
	var detail_range: float = data.get("props", {}).get("detail_visibility_range", 140.0)
	# Flat road / sidewalk / paint geometry casts no useful shadow.
	ctx.street_batch.build(ctx.streets_root, {"streets_markings": 220.0}, false)
	# Facades cast no shadows themselves; one shadow-only box per building
	# volume (a single MultiMesh) replaces thousands of shadow draw calls.
	ctx.building_batch.build(ctx.buildings_root, {}, false)
	_build_shadow_proxies(factory.gen.shadow_boxes)
	ctx.prop_batch.build(ctx.props_root, {"props_": detail_range, "props_bollards": detail_range, "props_barriers": 400.0,
		"props_signals": 260.0, "props_cars": 220.0, "props_lamps": 250.0, "props_lot": 220.0})
	ctx.vegetation_batch.build(ctx.vegetation_root, {"veg_": 280.0, "park_": 320.0, "plaza_": 320.0})

	# 8) Lighting (consumes ctx.light_points registered by the builders above).
	CityLightingBuilder.new().build(ctx)

	stats = {
		"street_runs": network.runs.size(),
		"intersections": network.intersections.size(),
		"cells": planner.cells.size(),
		"lots": planner.lots.size(),
		"props": scatter.stats,
		"collision_shapes": ctx.collision.shape_count,
		"light_points": ctx.light_points.size(),
	}
	stats.merge(factory.get_stats())
	stats.merge(ctx.stats)


## Connection list from the region definition, each flagged "open" when the
## region it leads to is enabled (then no barrier / preview stub is built).
func _connections_with_state() -> Array:
	var out: Array = []
	if definition == null:
		return out
	for c: Dictionary in definition.connections:
		var copy := c.duplicate()
		var target: String = c.get("connects_to", "")
		var neighbour := WorldManager.get_region(target) if target != "" else null
		copy["open"] = neighbour != null and neighbour.enabled
		out.append(copy)
	return out


func _add_cell_ground(cell: BlockPlanner.Cell, parent: Node3D, mat: Material, collision: StaticCollisionBuilder) -> void:
	var mi := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = cell.rect.size
	plane.material = mat
	mi.mesh = plane
	mi.name = "Cell_%d_%d" % [cell.index.x, cell.index.y]
	mi.position = Vector3(cell.rect.get_center().x, -0.002, cell.rect.get_center().y)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	collision.add_box(Vector3(mi.position.x, -0.5, mi.position.z), Vector3(cell.rect.size.x, 1.0, cell.rect.size.y))


func _build_shadow_proxies(boxes: Array[Transform3D]) -> void:
	if boxes.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = BoxMesh.new()
	mm.instance_count = boxes.size()
	for i in boxes.size():
		mm.set_instance_transform(i, boxes[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "BuildingShadowProxies"
	mmi.multimesh = mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	ctx.buildings_root.add_child(mmi)


func _child(n: String) -> Node3D:
	var node := Node3D.new()
	node.name = n
	add_child(node)
	return node
