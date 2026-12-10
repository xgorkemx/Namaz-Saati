class_name MapView
extends Control
## World map of the pause menu. Draws the map tiles rendered from the region
## data (tools/map/build_map.py, 1 px = 1 m, world X right / Z down = north up),
## the points of interest, the player's real position and facing, and the GPS
## route. Wheel zooms around the cursor, left drag pans, a left click sets the
## waypoint (snapping to a nearby point of interest), right click clears it.

signal waypoint_changed

const CATEGORIES := {
	"police": {"name": "Polis", "color": Color(0.27, 0.5, 0.95)},
	"hospital": {"name": "Hastane", "color": Color(0.9, 0.24, 0.27)},
	"fuel": {"name": "Benzin istasyonu", "color": Color(0.98, 0.6, 0.15)},
	"garage": {"name": "Garaj / otopark", "color": Color(0.62, 0.42, 0.95)},
	"shop": {"name": "Mağaza / market", "color": Color(0.25, 0.75, 0.45)},
	"ferry": {"name": "İskele", "color": Color(0.2, 0.75, 0.85)},
	"landmark": {"name": "Önemli yer", "color": Color(0.93, 0.78, 0.36)},
}
const ROUTE_COLOR := Color(0.78, 0.35, 1.0)
const WAYPOINT_COLOR := Color(0.85, 0.4, 1.0)
const MIN_ZOOM := 0.06
const MAX_ZOOM := 4.0

var map_data: Dictionary
var graph: RoadGraph
var tiles: Array = [] # [Rect2 world, Texture2D, name]
var pois: Array = []
var category_visible := {}

var center := Vector2.ZERO
var zoom := 0.6
var player_pos := Vector2.ZERO
var player_dir := Vector2(0, -1)
var player_in_vehicle := false

var has_waypoint := false
var waypoint := Vector2.ZERO
var waypoint_name := ""
var route: Dictionary = {}

var _bounds := Rect2()
var _sea := Color(0.086, 0.188, 0.247)
var _dragging := false
var _press_pos := Vector2.ZERO
var _moved := false
var _hover_poi := -1
var _font: Font
var _time := 0.0


func _init() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	for c in CATEGORIES:
		category_visible[c] = true


func setup(data: Dictionary, road_graph: RoadGraph) -> void:
	map_data = data
	graph = road_graph
	_font = ThemeDB.fallback_font
	var b: Array = data.get("bounds", [0, 0, 1, 1])
	_bounds = Rect2(b[0], b[1], b[2] - b[0], b[3] - b[1])
	_sea = Color.html(data.get("sea_color", "#16303f"))
	pois = data.get("pois", [])
	for t: Dictionary in data.get("tiles", []):
		var tex: Texture2D = load(t.texture) if ResourceLoader.exists(t.texture) else null
		if tex == null:
			push_warning("MapView: missing map tile %s" % t.texture)
			continue
		tiles.append([Rect2(t.x0, t.z0, t.w, t.h), tex, t.name])


func _process(delta: float) -> void:
	if is_visible_in_tree():
		_time += delta
		queue_redraw()


# --- Coordinates -------------------------------------------------------------------

func world_to_screen(w: Vector2) -> Vector2:
	return (w - center) * zoom + size * 0.5


func screen_to_world(s: Vector2) -> Vector2:
	return (s - size * 0.5) / zoom + center


func focus_player() -> void:
	center = player_pos


func set_zoom_at(new_zoom: float, screen_point: Vector2) -> void:
	var before := screen_to_world(screen_point)
	zoom = clampf(new_zoom, MIN_ZOOM, MAX_ZOOM)
	center += before - screen_to_world(screen_point)
	_clamp_center()


func _clamp_center() -> void:
	center = center.clamp(_bounds.position, _bounds.end)


# --- Waypoint / GPS ---------------------------------------------------------------

func set_waypoint(w: Vector2, label_text := "") -> void:
	has_waypoint = true
	waypoint = w
	waypoint_name = label_text
	update_route()
	waypoint_changed.emit()


func clear_waypoint() -> void:
	has_waypoint = false
	route = {}
	waypoint_name = ""
	waypoint_changed.emit()


func update_route() -> void:
	route = graph.find_route(player_pos, waypoint) if graph and has_waypoint else {}


func route_length() -> float:
	return float(route.get("length", 0.0))


# --- Input ------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					set_zoom_at(zoom * 1.18, mb.position)
				accept_event()
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					set_zoom_at(zoom / 1.18, mb.position)
				accept_event()
			MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_dragging = true
					_moved = false
					_press_pos = mb.position
					grab_focus()
				else:
					_dragging = false
					if not _moved:
						_click(mb.position)
				accept_event()
			MOUSE_BUTTON_RIGHT:
				if mb.pressed and has_waypoint:
					clear_waypoint()
				accept_event()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging:
			if mm.position.distance_to(_press_pos) > 4.0:
				_moved = true
			if _moved:
				center -= mm.relative / zoom
				_clamp_center()
		_hover_poi = _poi_at(mm.position)
		tooltip_text = ""
		accept_event()
	elif event is InputEventPanGesture:
		center += (event as InputEventPanGesture).delta * 12.0 / zoom
		_clamp_center()
	elif event is InputEventMagnifyGesture:
		set_zoom_at(zoom * (event as InputEventMagnifyGesture).factor, (event as InputEventMagnifyGesture).position)


func _click(pos: Vector2) -> void:
	var i := _poi_at(pos)
	if i >= 0:
		var p: Dictionary = pois[i]
		set_waypoint(Vector2(p.x, p.z), String(p.get("n", CATEGORIES[p.c].name)))
	else:
		var w := screen_to_world(pos)
		if _bounds.has_point(w):
			set_waypoint(w, "")


func _poi_at(pos: Vector2) -> int:
	var best := -1
	var best_d := 14.0 * 14.0
	for i in pois.size():
		var p: Dictionary = pois[i]
		if not category_visible.get(p.c, true) or not _poi_shown_at_zoom(p):
			continue
		var d := world_to_screen(Vector2(p.x, p.z)).distance_squared_to(pos)
		if d < best_d:
			best_d = d
			best = i
	return best


func _poi_shown_at_zoom(p: Dictionary) -> bool:
	# Shops and landmarks are dense; show them once zoomed in a little.
	if p.c in ["shop", "landmark"]:
		return zoom >= 0.22
	return true


# --- Drawing ----------------------------------------------------------------------

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), _sea)
	var view := Rect2(screen_to_world(Vector2.ZERO), size / zoom)
	draw_set_transform(size * 0.5 - center * zoom, 0.0, Vector2(zoom, zoom))
	for t: Array in tiles:
		if (t[0] as Rect2).intersects(view):
			draw_texture_rect(t[1], t[0], false)
	draw_set_transform_matrix(Transform2D.IDENTITY)

	# Region names when zoomed out.
	if zoom < 0.3 and _font:
		for t: Array in tiles:
			var c := world_to_screen((t[0] as Rect2).get_center())
			_text_centered(String(t[2]).get_slice(" — ", 0).to_upper(), c, 15, Color(1, 1, 1, 0.55))

	_draw_route()
	_draw_pois()
	if has_waypoint:
		_draw_pin(world_to_screen(waypoint))
	_draw_player()
	_draw_compass_and_scale()
	if _hover_poi >= 0 and _hover_poi < pois.size():
		var p: Dictionary = pois[_hover_poi]
		var label := "%s · %s" % [p.get("n", ""), CATEGORIES[p.c].name] if p.get("n", "") != "" else String(CATEGORIES[p.c].name)
		_tag(world_to_screen(Vector2(p.x, p.z)) + Vector2(16, -30), label)


func _draw_route() -> void:
	if route.is_empty():
		return
	var pts: PackedVector2Array = route.get("points", PackedVector2Array())
	if pts.size() >= 2:
		var sp := PackedVector2Array()
		for p in pts:
			sp.append(world_to_screen(p))
		var w := clampf(7.0 * sqrt(zoom), 3.0, 10.0)
		draw_polyline(sp, Color(0.1, 0.02, 0.15, 0.6), w + 3.0, true)
		draw_polyline(sp, ROUTE_COLOR, w, true)
	var off: PackedVector2Array = route.get("offroad", PackedVector2Array())
	if off.size() == 2:
		draw_dashed_line(world_to_screen(off[0]), world_to_screen(off[1]), ROUTE_COLOR, 3.0, 10.0, true, true)


func _draw_pois() -> void:
	var r := clampf(7.0 + zoom * 4.0, 7.0, 12.0)
	for i in pois.size():
		var p: Dictionary = pois[i]
		if not category_visible.get(p.c, true) or not _poi_shown_at_zoom(p):
			continue
		var s := world_to_screen(Vector2(p.x, p.z))
		if s.x < -20 or s.y < -20 or s.x > size.x + 20 or s.y > size.y + 20:
			continue
		draw_icon(self, p.c, s, r * (1.25 if i == _hover_poi else 1.0))


## Consistent vector icons (also used by the legend): coloured disc + glyph.
static func draw_icon(ci: CanvasItem, cat: String, c: Vector2, r: float) -> void:
	var col: Color = CATEGORIES[cat].color if CATEGORIES.has(cat) else Color.WHITE
	ci.draw_circle(c, r + 1.5, Color(0, 0, 0, 0.55))
	ci.draw_circle(c, r, col)
	var w := Color(1, 1, 1, 0.95)
	var g := r * 0.55
	match cat:
		"hospital":
			ci.draw_rect(Rect2(c - Vector2(g * 0.25, g), Vector2(g * 0.5, g * 2)), w)
			ci.draw_rect(Rect2(c - Vector2(g, g * 0.25), Vector2(g * 2, g * 0.5)), w)
		"police":
			var star := PackedVector2Array()
			for k in 10:
				var a := -PI / 2 + k * PI / 5
				star.append(c + Vector2(cos(a), sin(a)) * (g * 1.05 if k % 2 == 0 else g * 0.45))
			ci.draw_colored_polygon(star, w)
		"fuel":
			ci.draw_rect(Rect2(c + Vector2(-g * 0.7, -g * 0.8), Vector2(g * 0.95, g * 1.6)), w)
			ci.draw_line(c + Vector2(g * 0.25, -g * 0.4), c + Vector2(g * 0.75, -g * 0.1), w, maxf(1.5, g * 0.22))
			ci.draw_line(c + Vector2(g * 0.75, -g * 0.1), c + Vector2(g * 0.75, g * 0.6), w, maxf(1.5, g * 0.22))
			ci.draw_rect(Rect2(c + Vector2(-g * 0.5, -g * 0.6), Vector2(g * 0.55, g * 0.45)), col)
		"garage":
			# "P" for parking: stem + bowl.
			var t := maxf(1.6, g * 0.32)
			ci.draw_line(c + Vector2(-g * 0.45, g * 0.85), c + Vector2(-g * 0.45, -g * 0.85), w, t)
			ci.draw_arc(c + Vector2(-g * 0.05, -g * 0.38), g * 0.45, -PI / 2, PI / 2, 10, w, t)
			ci.draw_line(c + Vector2(-g * 0.45, -g * 0.83), c + Vector2(-g * 0.05, -g * 0.83), w, t)
			ci.draw_line(c + Vector2(-g * 0.45, g * 0.07), c + Vector2(-g * 0.05, g * 0.07), w, t)
		"shop":
			ci.draw_rect(Rect2(c + Vector2(-g * 0.75, -g * 0.3), Vector2(g * 1.5, g * 1.15)), w)
			ci.draw_arc(c + Vector2(0, -g * 0.3), g * 0.42, PI, TAU, 10, w, maxf(1.4, g * 0.2))
		"ferry":
			var hull := PackedVector2Array([c + Vector2(-g, g * 0.1), c + Vector2(g, g * 0.1),
				c + Vector2(g * 0.6, g * 0.75), c + Vector2(-g * 0.6, g * 0.75)])
			ci.draw_colored_polygon(hull, w)
			ci.draw_rect(Rect2(c + Vector2(-g * 0.45, -g * 0.55), Vector2(g * 0.9, g * 0.55)), w)
			ci.draw_rect(Rect2(c + Vector2(-g * 0.12, -g * 0.95), Vector2(g * 0.24, g * 0.4)), w)
		_:
			ci.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -g), c + Vector2(g * 0.8, 0),
				c + Vector2(0, g), c + Vector2(-g * 0.8, 0)]), w)


func _draw_player() -> void:
	var s := world_to_screen(player_pos)
	var d := player_dir.normalized() if player_dir.length() > 0.01 else Vector2(0, -1)
	var side := Vector2(-d.y, d.x)
	var pulse := 0.5 + 0.5 * sin(_time * 4.0)
	draw_circle(s, 16.0 + pulse * 6.0, Color(1, 1, 1, 0.12 * (1.0 - pulse) + 0.05))
	var r := 13.0
	var tip := s + d * r
	var poly := PackedVector2Array([tip, s - d * r * 0.7 + side * r * 0.75, s - d * r * 0.3, s - d * r * 0.7 - side * r * 0.75])
	var outline := PackedVector2Array()
	for p in poly:
		outline.append(s + (p - s) * 1.22)
	draw_colored_polygon(outline, Color(0, 0, 0, 0.7))
	draw_colored_polygon(poly, Color(1, 1, 1) if not player_in_vehicle else Color(1.0, 0.9, 0.55))


func _draw_pin(s: Vector2) -> void:
	var top := s + Vector2(0, -26)
	draw_colored_polygon(PackedVector2Array([s, top + Vector2(-9, 6), top + Vector2(9, 6)]), Color(0, 0, 0, 0.5))
	draw_circle(top, 11.0, Color(0, 0, 0, 0.55))
	draw_colored_polygon(PackedVector2Array([s, top + Vector2(-8, 5), top + Vector2(8, 5)]), WAYPOINT_COLOR)
	draw_circle(top, 9.5, WAYPOINT_COLOR)
	draw_circle(top, 3.5, Color.WHITE)


func _draw_compass_and_scale() -> void:
	# North marker (the map is always north-up).
	var c := Vector2(size.x - 42, size.y - 88)
	draw_circle(c, 18, Color(0, 0, 0, 0.45))
	draw_colored_polygon(PackedVector2Array([c + Vector2(0, -13), c + Vector2(6, 4), c + Vector2(-6, 4)]), Color(0.95, 0.35, 0.35))
	_text_centered("K", c + Vector2(0, 11), 11, Color.WHITE)
	# Scale bar: pick a round length of ~120 px.
	var metres := 120.0 / zoom
	var nice := 10.0
	for v in [10.0, 20.0, 50.0, 100.0, 200.0, 250.0, 500.0, 1000.0, 2000.0]:
		if v <= metres:
			nice = v
	var px := nice * zoom
	var o := Vector2(size.x - 30 - px, size.y - 30)
	draw_line(o, o + Vector2(px, 0), Color.WHITE, 2.0)
	draw_line(o, o + Vector2(0, -6), Color.WHITE, 2.0)
	draw_line(o + Vector2(px, 0), o + Vector2(px, -6), Color.WHITE, 2.0)
	_text_centered(("%d m" % nice) if nice < 1000 else ("%d km" % int(nice / 1000)), o + Vector2(px * 0.5, -10), 12, Color.WHITE)


func _text_centered(t: String, c: Vector2, fs: int, col: Color) -> void:
	if _font == null:
		return
	var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(_font, c + Vector2(-w * 0.5 + 1, fs * 0.35 + 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0, 0, 0, col.a * 0.8))
	draw_string(_font, c + Vector2(-w * 0.5, fs * 0.35), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _tag(pos: Vector2, t: String) -> void:
	if _font == null:
		return
	var fs := 14
	var w := _font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	pos.x = minf(pos.x, size.x - w - 20)
	draw_rect(Rect2(pos - Vector2(8, 16), Vector2(w + 16, 24)), Color(0.05, 0.06, 0.08, 0.88))
	draw_rect(Rect2(pos - Vector2(8, 16), Vector2(3, 24)), ROUTE_COLOR)
	draw_string(_font, pos, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
