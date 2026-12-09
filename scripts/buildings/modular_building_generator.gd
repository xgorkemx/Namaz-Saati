class_name ModularBuildingGenerator
extends RefCounted
## Assembles buildings from 2 m / 4 m facade modules of the downtown kit.
##
## Per building: storefront ground floor with an entrance on the front street,
## a consistent window rhythm per facade on the upper floors, corner pilasters,
## an ornament band, a cornice, a tiled roof with AC units and occasional
## window AC units. Geometry goes into a MeshBatcher chunk per building (one
## MultiMesh per module type), collision is one box, plus an occluder box.

const STOREY := 3.0

var batcher: MeshBatcher
var collision: StaticCollisionBuilder
var occluder_parent: Node3D
var stats := {"buildings": 0, "modules": 0, "prebuilt": 0}
## Solid volumes of every building [Transform3D of a unit box] — used as
## shadow-only proxies (facade modules themselves cast no shadows).
var shadow_boxes: Array[Transform3D] = []

var _ac: KitLibrary.Piece
var _roof: KitLibrary.Piece
## Per-building state while generating.
var _palette := ""
var _base := 0

const AWNING_COLORS := [Color(0.13, 0.27, 0.18), Color(0.4, 0.07, 0.08), Color(0.1, 0.14, 0.3), Color(0.08, 0.08, 0.08), Color(0.55, 0.42, 0.25)]


func _init(p_batcher: MeshBatcher, p_collision: StaticCollisionBuilder, p_occluders: Node3D) -> void:
	batcher = p_batcher
	collision = p_collision
	occluder_parent = p_occluders
	_ac = KitLibrary.city("Prop_ACUnit")
	_roof = KitLibrary.city("Roof_2x2")


## rect: footprint on XZ (multiples of 2 m). street_sides: BlockPlanner.Side values.
## base_floor > 0 stacks the volume on top of a podium (setback towers);
## palette re-tints the kit materials (BuildingPalette).
func generate(id: String, rect: Rect2, front: int, street_sides: Array[int], floors: int, style_id: String, rng: RandomNumberGenerator, base_floor := 0, palette := "") -> Dictionary:
	var style: Dictionary = BuildingStyles.STYLES[style_id]
	var chunk := chunk_for(id)
	_palette = palette
	_base = base_floor
	var height := (floors + base_floor) * STOREY
	for side: int in [BlockPlanner.Side.NORTH, BlockPlanner.Side.SOUTH, BlockPlanner.Side.WEST, BlockPlanner.Side.EAST]:
		_build_facade(chunk, rect, side, side == front, street_sides.has(side), floors, style, rng)
	_build_corners(chunk, rect, floors, style)
	_build_roof(chunk, rect, height, rng)
	_build_rooftop_extras(chunk, rect, height, floors + base_floor, style, rng)
	_add_solid(rect, height, base_floor * STOREY)
	stats["buildings"] += 1
	_base = 0
	_palette = ""
	return {"id": id, "style": style_id, "floors": floors + base_floor, "height": height, "rect": rect, "palette": palette}


## Buildings batch per city block (lot ids start with "c<ix>_<iz>_"): one
## MultiMesh per module type per block instead of per building — far fewer
## draw calls; culling granularity stays at block size (~54 m).
static func chunk_for(id: String) -> String:
	if id.begins_with("c") and id.get_slice_count("_") >= 3:
		return "bld_%s_%s" % [id.get_slice("_", 0), id.get_slice("_", 1)]
	return "bld_" + id


func _p(piece_name: String) -> KitLibrary.Piece:
	return BuildingPalette.piece(piece_name, _palette)


## Places one of the pre-assembled kit buildings on the lot (front aligned to
## the street, centred along the frontage).
func place_prebuilt(id: String, piece_name: String, rect: Rect2, front: int) -> Dictionary:
	var info: Dictionary = BuildingStyles.PREBUILT[piece_name]
	var piece := KitLibrary.city(piece_name)
	var n: Vector3 = BlockPlanner.SIDE_NORMALS[front]
	var basis := Basis(Vector3.UP, atan2(n.x, n.z))
	var front_center := _side_center(rect, front)
	var origin := front_center - basis.x * float(info["center_x"]) - n * float(info["front_z"])
	var xf := Transform3D(basis, origin)
	batcher.add_piece(piece, xf, chunk_for(id))
	# Solid volume behind the facade line (stoop stays walkable).
	var box := piece.aabb
	var depth := -box.position.z
	var local_center := Vector3(box.get_center().x, box.size.y * 0.5, -depth * 0.5)
	collision.add_box(xf * local_center, Vector3(box.size.x, box.size.y, depth), basis)
	shadow_boxes.append(Transform3D(basis.scaled(Vector3(box.size.x, box.size.y, depth)), xf * local_center))
	_add_occluder(xf * local_center, Vector3(box.size.x - 1.0, box.size.y - 1.0, depth - 1.0), basis)
	stats["prebuilt"] += 1
	return {"id": id, "style": piece_name, "height": box.size.y, "rect": rect}


func _build_facade(chunk: String, rect: Rect2, side: int, is_front: bool, on_street: bool, floors: int, style: Dictionary, rng: RandomNumberGenerator) -> void:
	var n: Vector3 = BlockPlanner.SIDE_NORMALS[side]
	var basis := Basis(Vector3.UP, atan2(n.x, n.z))
	var tangent := basis.x
	var center := _side_center(rect, side)
	var length := rect.size.x if side in [BlockPlanner.Side.NORTH, BlockPlanner.Side.SOUTH] else rect.size.y
	var slots := int(round(length / 2.0))
	var upper := _upper_rhythm(slots, on_street, style, rng)
	var ground := _ground_rhythm(slots, is_front, on_street, style, rng)
	var band := str(style.get("band", ""))
	var ac_chance: float = style.get("window_ac_chance", 0.0) * (1.0 if on_street else 0.5)
	var awning_color: Variant = null
	if _base == 0 and on_street and rng.randf() < float(style.get("awning_chance", 0.0)):
		awning_color = AWNING_COLORS[rng.randi() % AWNING_COLORS.size()]
	var balconies := on_street and rng.randf() < float(style.get("balcony_chance", 0.0))

	for f in floors:
		var level := f + _base
		var row: Array = ground if level == 0 else upper
		var offset := -length * 0.5
		for module: Array in row:
			var name: String = module[0]
			var w: float = module[1]
			var pos := center + tangent * (offset + w * 0.5) + Vector3.UP * (level * STOREY)
			var xf := Transform3D(basis, pos)
			batcher.add_piece(_p(name), xf, chunk)
			stats["modules"] += 1
			if level == 0 and module.size() > 2:
				# Door leaf hinged inside the frame.
				var door_xf := Transform3D(basis, pos + tangent * 0.5 - n * 0.12)
				batcher.add_piece(_p(module[2]), door_xf, chunk)
			if level == 0 and awning_color != null and module.size() == 2 and "Window" in name:
				batcher.add_piece(ProcPieces.awning(w, awning_color), xf, chunk)
				stats["awnings"] = stats.get("awnings", 0) + 1
			if balconies and level > 0 and "Window" in name:
				batcher.add_piece(ProcPieces.balcony(w - 0.3), Transform3D(basis, pos + n * 0.02), chunk)
				stats["balconies"] = stats.get("balconies", 0) + 1
			elif level > 0 and f < floors - 1 and "Window" in name and rng.randf() < ac_chance:
				var ac_pos := pos + tangent * rng.randf_range(-w * 0.25, w * 0.25) + Vector3.UP * 0.35
				batcher.add_piece(_ac, Transform3D(basis, ac_pos), chunk)
			offset += w
	if band != "" and on_street and floors > 1 and _base == 0:
		var band_piece := _p(band)
		for i in slots:
			var p := center + tangent * (-length * 0.5 + 1.0 + i * 2.0) + Vector3.UP * STOREY
			batcher.add_piece(band_piece, Transform3D(basis, p), chunk)
	var cornice := _p(style["cornice"])
	for i in slots:
		var p := center + tangent * (-length * 0.5 + 1.0 + i * 2.0) + Vector3.UP * ((floors + _base) * STOREY)
		batcher.add_piece(cornice, Transform3D(basis, p), chunk)


## Upper floors: [piece, width] list exactly filling `slots` * 2 m.
func _upper_rhythm(slots: int, on_street: bool, style: Dictionary, rng: RandomNumberGenerator) -> Array:
	var plain: String = style["plain2"]
	var w2: Array = style["window2"]
	var w4: Array = style["window4"]
	var out: Array = []
	if not on_street and rng.randf() < 0.4:
		for i in slots:
			out.append([plain, 2.0])
		return out
	if not w4.is_empty() and rng.randf() < 0.75:
		var wide: String = w4[rng.randi() % w4.size()]
		var pairs := slots / 2
		for i in pairs:
			out.append([wide, 4.0])
		if slots % 2 == 1:
			out.insert(pairs / 2, [plain, 2.0]) # odd slot goes in the middle
		return out
	var win: String = w2[rng.randi() % w2.size()]
	var pattern := rng.randi() % 3 if on_street else 1
	for i in slots:
		match pattern:
			0: out.append([win, 2.0]) # continuous windows
			1: out.append([win if i % 2 == 1 or slots <= 2 else plain, 2.0]) # alternating
			_: out.append([plain if i == 0 or i == slots - 1 else win, 2.0]) # framed ends
	return out


func _ground_rhythm(slots: int, is_front: bool, on_street: bool, style: Dictionary, rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	var door_slot := slots / 2 if is_front else -1
	var shop := _pick(style["ground_street"], rng)
	for i in slots:
		if i == door_slot:
			out.append([style["door_frame"], 2.0, style["door"]])
		elif on_street:
			# Mostly continuous shop windows, an occasional solid pier.
			out.append([shop if rng.randf() < 0.85 else _pick(style["ground_plain"], rng), 2.0])
		else:
			out.append([_pick(style["ground_plain"], rng), 2.0])
	return out


func _build_corners(chunk: String, rect: Rect2, floors: int, style: Dictionary) -> void:
	var corner: Array = style["corner"]
	var points := [rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)]
	for p: Vector2 in points:
		for f in floors:
			var level := f + _base
			var name: String = corner[0] if level == 0 else (corner[2] if f == floors - 1 else corner[1])
			batcher.add_piece(_p(name), Transform3D(Basis.IDENTITY, Vector3(p.x, level * STOREY, p.y)), chunk)


func _build_roof(chunk: String, rect: Rect2, height: float, rng: RandomNumberGenerator) -> void:
	var nx := int(round(rect.size.x / 2.0))
	var nz := int(round(rect.size.y / 2.0))
	for ix in nx:
		for iz in nz:
			var p := Vector3(rect.position.x + 1.0 + ix * 2.0, height, rect.position.y + 1.0 + iz * 2.0)
			batcher.add_piece(_roof, Transform3D(Basis.IDENTITY, p), chunk)
	var units := rng.randi_range(1, clampi(int(rect.get_area() / 120.0), 1, 6))
	for i in units:
		var p := Vector3(
			rng.randf_range(rect.position.x + 2.0, rect.end.x - 2.0), height - 0.2,
			rng.randf_range(rect.position.y + 2.0, rect.end.y - 2.0))
		batcher.add_piece(_ac, Transform3D(Basis(Vector3.UP, rng.randi_range(0, 3) * PI * 0.5), p), chunk)


func _add_solid(rect: Rect2, height: float, base_y := 0.0) -> void:
	var h := height - base_y
	var c := Vector3(rect.get_center().x, base_y + h * 0.5, rect.get_center().y)
	collision.add_box(c, Vector3(rect.size.x + 0.1, h, rect.size.y + 0.1))
	shadow_boxes.append(Transform3D(Basis.IDENTITY.scaled(Vector3(rect.size.x, h + 0.4, rect.size.y)), c + Vector3.UP * 0.2))
	_add_occluder(c, Vector3(rect.size.x - 1.2, h - 0.6, rect.size.y - 1.2), Basis.IDENTITY)


## Skyline details: water tanks on older mid-rise roofs, a mechanical
## penthouse and antenna mast on towers.
func _build_rooftop_extras(chunk: String, rect: Rect2, height: float, total_floors: int, style: Dictionary, rng: RandomNumberGenerator) -> void:
	var tall := total_floors >= 12
	if not tall and rect.size.x >= 8.0 and rect.size.y >= 8.0 and rng.randf() < float(style.get("water_tank_chance", 0.0)):
		var p := Vector3(rng.randf_range(rect.position.x + 2.5, rect.end.x - 2.5), height, rng.randf_range(rect.position.y + 2.5, rect.end.y - 2.5))
		batcher.add_piece(ProcPieces.water_tank(), Transform3D(Basis(Vector3.UP, rng.randf() * TAU), p), chunk)
		stats["water_tanks"] = stats.get("water_tanks", 0) + 1
	if tall:
		var size := Vector3(snappedf(rect.size.x * 0.45, 0.5), rng.randf_range(3.0, 4.5), snappedf(rect.size.y * 0.45, 0.5))
		var c := Vector3(rect.get_center().x, height + size.y * 0.5, rect.get_center().y)
		batcher.add_piece(ProcPieces.box_piece(size, "concrete_cast"), Transform3D(Basis.IDENTITY, c), chunk)
		if rng.randf() < 0.6:
			var mast_h := rng.randf_range(6.0, 14.0)
			batcher.add_piece(ProcPieces.mast(mast_h), Transform3D(Basis.IDENTITY, c + Vector3.UP * size.y * 0.5), chunk)
		stats["penthouses"] = stats.get("penthouses", 0) + 1


func _add_occluder(center: Vector3, size: Vector3, basis: Basis) -> void:
	if occluder_parent == null or size.y < 5.0 or size.x < 2.0 or size.z < 2.0:
		return
	var occ := OccluderInstance3D.new()
	var box := BoxOccluder3D.new()
	box.size = size
	occ.occluder = box
	occ.transform = Transform3D(basis, center)
	occluder_parent.add_child(occ)


static func _side_center(rect: Rect2, side: int) -> Vector3:
	var c := rect.get_center()
	match side:
		BlockPlanner.Side.NORTH: return Vector3(c.x, 0, rect.position.y)
		BlockPlanner.Side.SOUTH: return Vector3(c.x, 0, rect.end.y)
		BlockPlanner.Side.WEST: return Vector3(rect.position.x, 0, c.y)
		_: return Vector3(rect.end.x, 0, c.y)


static func _pick(v: Variant, rng: RandomNumberGenerator) -> String:
	if v is Array:
		return (v as Array)[rng.randi() % (v as Array).size()]
	return str(v)
