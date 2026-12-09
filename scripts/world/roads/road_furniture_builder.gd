class_name RoadFurnitureBuilder
extends RefCounted
## Road furniture on the street network (Road Engineer):
## * lane markings by street class — avenues: double yellow centre line and
##   dashed lane dividers (2 lanes per direction); streets: dashed centre line,
##   one travel lane per direction and a kerbside parking lane;
## * stop bars and lane arrows on every approach to an intersection;
## * mast-arm traffic signals on all four corners of every intersection,
##   east-west and north-south approaches in opposite phase (shader-driven);
## * parked cars in the parking lanes of side streets.
##
## Right-hand traffic: a run's lanes on its +side_vector() carry traffic in
## +axis direction (towards the run's end).

const ROAD_Y := -0.15
const STOP_FROM_CENTER := 13.2 # crosswalk stripes reach 12.33 m
const SIGNAL_CORNER := 7.6

var stats := {"signals": 0, "stop_bars": 0, "arrows": 0, "marking_segments": 0, "parked_cars": 0}

var _double_yellow: KitLibrary.Piece
var _dashed: KitLibrary.Piece
var _arrow_straight: KitLibrary.Piece
var _arrow_left: KitLibrary.Piece
var _stop_bar_avenue: KitLibrary.Piece
var _stop_bar_street: KitLibrary.Piece
var _car_variants: Array[KitLibrary.Piece] = []


func build(ctx: RegionBuildContext) -> void:
	var cfg := RegionBuildContext.load_config("roads")
	_double_yellow = KitLibrary.city("Decal_DoubleYellow_Straight")
	_dashed = KitLibrary.city("Decal_BrokenLine_Straight")
	_arrow_straight = KitLibrary.city("Decal_ArrowStraight")
	_arrow_left = KitLibrary.city("Decal_ArrowTurnLeft")
	_stop_bar_avenue = ProcPieces.paint_bar(5.75, 0.45)
	_stop_bar_street = ProcPieces.paint_bar(2.8, 0.45)
	_build_car_variants(cfg)
	var network := ctx.network
	var seg: float = network.segment_length
	for run: StreetNetworkBuilder.StreetRun in network.runs:
		_mark_run(ctx, run, seg)
		if run.line_class == "street":
			_park_cars(ctx, run, cfg)
	for c: Vector3 in network.intersections:
		_add_signals(ctx, c)
	ctx.stats["road_furniture"] = stats


func _mark_run(ctx: RegionBuildContext, run: StreetNetworkBuilder.StreetRun, seg: float) -> void:
	var chunk := "streets_markings_%s" % StreetNetworkBuilder._chunk(run.point_at(run.length * 0.5)).trim_prefix("streets_")
	var along := Basis(Vector3.UP, atan2(-run.axis.z, run.axis.x))
	var s := run.side_vector()
	var count := int(round(run.length / seg))
	var avenue := run.line_class == "avenue"
	for k in count:
		var c := run.point_at(seg * (k + 0.5))
		if avenue:
			ctx.street_batch.add_piece(_double_yellow, Transform3D(along, c), chunk)
			ctx.street_batch.add_piece(_dashed, Transform3D(along, c + s * 3.0), chunk)
			ctx.street_batch.add_piece(_dashed, Transform3D(along, c - s * 3.0), chunk)
		else:
			ctx.street_batch.add_piece(_dashed, Transform3D(along, c), chunk)
		stats["marking_segments"] += 1
	# Approaches: +s lanes drive towards the run's end, -s lanes towards its start.
	if run.end_at_intersection:
		_approach(ctx, run, run.length - (STOP_FROM_CENTER - 9.0), run.axis, s, avenue, chunk)
	if run.start_at_intersection:
		_approach(ctx, run, STOP_FROM_CENTER - 9.0, -run.axis, -s, avenue, chunk)


## Stop bar across the approach lanes plus lane arrows behind it.
## `dir` = travel direction, `right` = side of the road those lanes are on.
func _approach(ctx: RegionBuildContext, run: StreetNetworkBuilder.StreetRun, t: float, dir: Vector3, right: Vector3, avenue: bool, chunk: String) -> void:
	if t < 3.0 or t > run.length - 3.0:
		return
	var bar_basis := Basis(right, Vector3.UP, right.cross(Vector3.UP))
	var p := run.point_at(t)
	p.y = ROAD_Y + 0.012
	if avenue:
		ctx.street_batch.add_piece(_stop_bar_avenue, Transform3D(bar_basis, p + right * 3.05), chunk)
	else:
		ctx.street_batch.add_piece(_stop_bar_street, Transform3D(bar_basis, p + right * 1.55), chunk)
	stats["stop_bars"] += 1
	# Arrows 6 m behind the bar; their local -Z points in travel direction.
	var arrow_basis := Basis(Vector3.UP, atan2(-dir.x, -dir.z))
	var ap := run.point_at(t) - dir * 6.0
	ap.y = 0.0
	if avenue:
		ctx.street_batch.add_piece(_arrow_left, Transform3D(arrow_basis, ap + right * 1.5), chunk)
		ctx.street_batch.add_piece(_arrow_straight, Transform3D(arrow_basis, ap + right * 4.5), chunk)
		stats["arrows"] += 2
	else:
		ctx.street_batch.add_piece(_arrow_straight, Transform3D(arrow_basis, ap + right * 1.5), chunk)
		stats["arrows"] += 1


## One mast-arm signal per approach, at the far-right corner.
func _add_signals(ctx: RegionBuildContext, c: Vector3) -> void:
	for d: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD]:
		var right := d.cross(Vector3.UP) # right-hand side of travel
		var phase := 0 if absf(d.x) > 0.5 else 1
		var basis := Basis(right, (-d).cross(right), -d)
		var pos := c + d * SIGNAL_CORNER + right * SIGNAL_CORNER
		var xf := Transform3D(basis, pos)
		ctx.prop_batch.add_piece(ProcPieces.traffic_signal(phase, SIGNAL_CORNER), xf, "props_signals")
		ctx.collision.add_box(pos + Vector3.UP * 3.1, Vector3(0.3, 6.2, 0.3))
		ctx.reserve(Rect2(pos.x - 0.6, pos.z - 0.6, 1.2, 1.2), "traffic_signal")
		stats["signals"] += 1


## Parked cars -----------------------------------------------------------------

const CAR_MODELS := ["NormalCar1", "NormalCar2", "SUV", "Taxi", "SportsCar"]
const CAR_PAINTS := [Color(0.62, 0.63, 0.64), Color(0.08, 0.09, 0.1), Color(0.55, 0.08, 0.07),
	Color(0.85, 0.85, 0.83), Color(0.1, 0.18, 0.32), Color(0.2, 0.26, 0.22)]


func _build_car_variants(cfg: Dictionary) -> void:
	for model: String in cfg.get("parked_car_models", CAR_MODELS):
		var base := KitLibrary.get_piece("res://assets/vehicles/quaternius_cars/%s.fbx" % model)
		if base == null:
			continue
		var paints: Array = [null] if model == "Taxi" else CAR_PAINTS.slice(0, 3 if model == "SportsCar" else CAR_PAINTS.size())
		for paint: Variant in paints:
			_car_variants.append(_paint_car(base, paint))


static func _paint_car(base: KitLibrary.Piece, paint: Variant) -> KitLibrary.Piece:
	var out := KitLibrary.Piece.new()
	out.name = base.name
	out.aabb = base.aabb
	for part: Array in base.parts:
		var src_mesh: Mesh = part[0]
		var mesh := src_mesh.duplicate() as Mesh
		for s in mesh.get_surface_count():
			var src := src_mesh.surface_get_material(s) as StandardMaterial3D
			if src == null:
				continue
			var mat := src.duplicate() as StandardMaterial3D
			mat.vertex_color_use_as_albedo = false
			match src.resource_name:
				"Windows":
					mat.albedo_color = Color(0.05, 0.07, 0.09)
					mat.metallic = 0.6
					mat.roughness = 0.06
				"Headlights", "TailLights", "Black":
					mat.roughness = 0.6
				"Grey":
					mat.metallic = 0.8
					mat.roughness = 0.3
				_:
					if s == 0:
						if paint != null and not base.name.contains("Wheel"):
							mat.albedo_color = paint
						mat.metallic = 0.45
						mat.roughness = 0.25
			(mesh as ArrayMesh).surface_set_material(s, mat)
		out.parts.append([mesh, part[1]])
	return out


## Cars along both kerbs of a side street, leaving gaps at hydrants and near
## intersections; one collision box per car.
func _park_cars(ctx: RegionBuildContext, run: StreetNetworkBuilder.StreetRun, cfg: Dictionary) -> void:
	if _car_variants.is_empty():
		return
	var density: float = cfg.get("parked_car_density", 0.55)
	var spacing := 6.2
	for side_sign: float in [-1.0, 1.0]:
		var s := run.side_vector() * side_sign
		var travel := run.axis * side_sign # parked in the direction of traffic
		var basis := Basis(Vector3.UP, atan2(travel.x, travel.z)) # car front = +Z
		var t := 8.0
		while t < run.length - 6.0:
			if ctx.rng.randf() < density:
				var p := run.point_at(t + ctx.rng.randf_range(-0.4, 0.4)) + s * 4.55
				p.y = ROAD_Y
				if not ctx.is_reserved(p, 1.0):
					var car: KitLibrary.Piece = _car_variants[ctx.rng.randi() % _car_variants.size()]
					var xf := Transform3D(basis, p)
					ctx.prop_batch.add_piece(car, xf, "props_cars_" + StreetNetworkBuilder._chunk(p).trim_prefix("streets_"))
					var box := car.aabb
					ctx.collision.add_box(xf * box.get_center(), box.size * Vector3(0.95, 0.9, 0.97), basis)
					ctx.reserve(Rect2(p.x - 2.4, p.z - 2.4, 4.8, 4.8), "parked_car")
					stats["parked_cars"] += 1
			t += spacing
