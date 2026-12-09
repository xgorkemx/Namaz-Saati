class_name BlockPlanner
extends RefCounted
## Splits the space between streets into city blocks ("cells") and the cells
## into building lots. Lots always front at least one street; back-to-back lots
## leave a service alley. All sizes stay multiples of 2 m so the 2 m / 4 m
## facade modules tile exactly.

enum Side { NORTH, SOUTH, WEST, EAST } # NORTH = -Z, SOUTH = +Z, WEST = -X, EAST = +X

const SIDE_NORMALS := {
	Side.NORTH: Vector3(0, 0, -1),
	Side.SOUTH: Vector3(0, 0, 1),
	Side.WEST: Vector3(-1, 0, 0),
	Side.EAST: Vector3(1, 0, 0),
}


class Cell:
	var index := Vector2i.ZERO
	var rect := Rect2() # XZ plane: position = (x0, z0)
	var street_sides: Array[int] = []
	var is_core := false
	## Land use: "buildings" (default) or a special zone such as "park",
	## "plaza", "parking" — special zones get no building lots.
	var zone := "buildings"


class Lot:
	var id := ""
	var rect := Rect2() # building footprint on XZ plane
	var front: int = Side.SOUTH
	var street_sides: Array[int] = []
	var cell: Cell


var cells: Array[Cell] = []
var lots: Array[Lot] = []


func plan(data: Dictionary, rng: RandomNumberGenerator) -> void:
	var grid: Dictionary = data["grid"]
	var street_half: float = data.get("street", {}).get("half_width", 9.0)
	var b: Dictionary = data["bounds"]
	var blocks: Dictionary = data.get("blocks", {})
	var core: Array = blocks.get("core_cells", [])
	var edges_x := _edges(grid["lines_x"], b["min"][0], b["max"][0])
	var edges_z := _edges(grid["lines_z"], b["min"][1], b["max"][1])
	for ix in edges_x.size() - 1:
		for iz in edges_z.size() - 1:
			var west_street := ix > 0
			var east_street := ix + 1 < edges_x.size() - 1
			var north_street := iz > 0
			var south_street := iz + 1 < edges_z.size() - 1
			var x0: float = edges_x[ix] + (street_half if west_street else 0.0)
			var x1: float = edges_x[ix + 1] - (street_half if east_street else 0.0)
			var z0: float = edges_z[iz] + (street_half if north_street else 0.0)
			var z1: float = edges_z[iz + 1] - (street_half if south_street else 0.0)
			var cell := Cell.new()
			cell.index = Vector2i(ix, iz)
			cell.rect = Rect2(x0, z0, x1 - x0, z1 - z0)
			if north_street: cell.street_sides.append(Side.NORTH)
			if south_street: cell.street_sides.append(Side.SOUTH)
			if west_street: cell.street_sides.append(Side.WEST)
			if east_street: cell.street_sides.append(Side.EAST)
			for c: Array in core:
				if c[0] == ix and c[1] == iz:
					cell.is_core = true
			cell.zone = String(data.get("zoning", {}).get("%d,%d" % [ix, iz], "buildings"))
			cells.append(cell)
			if cell.zone == "buildings":
				_split_cell(cell, blocks, rng)


func _split_cell(cell: Cell, blocks: Dictionary, rng: RandomNumberGenerator) -> void:
	var alley: float = blocks.get("alley_width", 2.0)
	var back_margin: float = blocks.get("back_margin", 2.0)
	var r := cell.rect
	var s := cell.street_sides
	if s.has(Side.NORTH) and s.has(Side.SOUTH) and r.size.y >= 40.0:
		var depth := snappedf((r.size.y - alley) * 0.5, 2.0)
		_make_strip(cell, Rect2(r.position, Vector2(r.size.x, depth)), Side.NORTH, true, blocks, rng)
		_make_strip(cell, Rect2(r.position.x, r.end.y - depth, r.size.x, depth), Side.SOUTH, true, blocks, rng)
	elif s.has(Side.WEST) and s.has(Side.EAST) and r.size.x >= 40.0:
		var depth := snappedf((r.size.x - alley) * 0.5, 2.0)
		_make_strip(cell, Rect2(r.position, Vector2(depth, r.size.y)), Side.WEST, false, blocks, rng)
		_make_strip(cell, Rect2(r.end.x - depth, r.position.y, depth, r.size.y), Side.EAST, false, blocks, rng)
	else:
		var front: int = Side.SOUTH
		for candidate: int in [Side.NORTH, Side.SOUTH, Side.WEST, Side.EAST]:
			if s.has(candidate):
				front = candidate
				break
		var strip := r
		var horizontal := front == Side.NORTH or front == Side.SOUTH
		var back := _opposite(front)
		if not s.has(back):
			if horizontal:
				strip.size.y -= back_margin
				if back == Side.NORTH:
					strip.position.y += back_margin
			else:
				strip.size.x -= back_margin
				if back == Side.WEST:
					strip.position.x += back_margin
		_make_strip(cell, strip, front, horizontal, blocks, rng)


## A strip of lots along one street. `horizontal` = the strip runs along X.
func _make_strip(cell: Cell, strip: Rect2, front: int, horizontal: bool, blocks: Dictionary, rng: RandomNumberGenerator) -> void:
	var length := strip.size.x if horizontal else strip.size.y
	var widths := _partition(int(round(length)), int(blocks.get("min_lot", 10)), int(blocks.get("max_lot", 24)), rng)
	var offset := 0.0
	for i in widths.size():
		var w: float = widths[i]
		var lot := Lot.new()
		lot.cell = cell
		lot.front = front
		lot.id = "c%d_%d_%s_%d" % [cell.index.x, cell.index.y, Side.keys()[front].to_lower(), i]
		if horizontal:
			lot.rect = Rect2(strip.position.x + offset, strip.position.y, w, strip.size.y)
		else:
			lot.rect = Rect2(strip.position.x, strip.position.y + offset, strip.size.x, w)
		lot.street_sides.append(front)
		# Lots at the strip ends also face the cross streets.
		var start_side: int = Side.WEST if horizontal else Side.NORTH
		var end_side: int = Side.EAST if horizontal else Side.SOUTH
		if i == 0 and cell.street_sides.has(start_side):
			lot.street_sides.append(start_side)
		if i == widths.size() - 1 and cell.street_sides.has(end_side):
			lot.street_sides.append(end_side)
		lots.append(lot)
		offset += w


## Random partition of `total` metres into even widths within [lo, hi].
static func _partition(total: int, lo: int, hi: int, rng: RandomNumberGenerator) -> Array[int]:
	var out: Array[int] = []
	var remaining := total
	while remaining > 0:
		if remaining <= hi:
			out.append(remaining)
			break
		var max_w := mini(hi, remaining - lo)
		var w := rng.randi_range(lo / 2, max_w / 2) * 2
		out.append(w)
		remaining -= w
	return out


static func _edges(lines: Array, lo: float, hi: float) -> Array[float]:
	var out: Array[float] = [lo]
	for v: float in lines:
		out.append(v)
	out.append(hi)
	return out


static func _opposite(side: int) -> int:
	match side:
		Side.NORTH: return Side.SOUTH
		Side.SOUTH: return Side.NORTH
		Side.WEST: return Side.EAST
		_: return Side.WEST
