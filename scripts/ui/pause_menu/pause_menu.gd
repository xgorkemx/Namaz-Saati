class_name PauseMenu
extends CanvasLayer
## ESC pause menu: HARİTA (world map + GPS), GRAFİK (graphics / display
## settings) and OYUN (resume, quick save / load, controls, quit). The paused
## world stays visible behind it, blurred and darkened. Opened and closed by
## main.gd through the existing "pause" input action; Q / E switch tabs.
##
## While the menu is closed and a waypoint is set, a small GPS strip shows the
## remaining route distance and the direction to the next turn.

signal action(name: String)

const ACCENT := Color(1.0, 0.43, 0.6)
const ACCENT_2 := Color(1.0, 0.72, 0.38)
const TAB_NAMES := ["HARİTA", "GRAFİK", "OYUN"]
const MAP_DATA_PATH := "res://data/istanbul/map.json"
const WEATHER_NAMES := ["Açık", "Yağmurlu", "Yağmur sonrası"]
const BACKDROP_SHADER := preload("res://assets/materials/shaders/menu_backdrop.gdshader")

static var _font_regular: Font
static var _font_bold: Font

var is_open := false
var current_tab := 0
var player: PlayerController
var environment: Node

var map_view: MapView
var graphics: GraphicsTab
var road_graph := RoadGraph.new()

var _backdrop: ColorRect
## Everything but the backdrop is laid out for 1600×900 and scaled to the
## window height (16:9, 16:10, 4:3, 4K ...).
var _scaler: Control
var _content: Control
var _tab_buttons: Array[Button] = []
var _underline: ColorRect
var _pages: Array[Control] = []
var _clock: Label
var _location: Label
var _status: Label
var _info_target: Label
var _info_route: Label
var _info_env: Label
var _legend_box: VBoxContainer
var _tween: Tween
var _status_tween: Tween
var _gps: PanelContainer
var _gps_label: Label
var _gps_arrow: Control
var _gps_dir := 0.0
var _route_timer := 0.0
var _route_from := Vector2.INF


func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_map()

	_backdrop = ColorRect.new()
	_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var mat := ShaderMaterial.new()
	mat.shader = BACKDROP_SHADER
	_backdrop.material = mat
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)

	_scaler = Control.new()
	_scaler.name = "Scaler"
	_scaler.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_scaler)
	get_viewport().size_changed.connect(_fit_to_window)
	_fit_to_window()

	_content = Control.new()
	_content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scaler.add_child(_content)

	_build_map_page()
	_build_graphics_page()
	_build_game_page()
	_build_header()
	_build_footer()
	_build_gps_strip()

	_backdrop.visible = false
	_content.visible = false
	_select_tab(0, false)


func _fit_to_window() -> void:
	var vp := get_viewport().get_visible_rect().size
	var s := clampf(vp.y / 900.0, 0.6, 2.4)
	if vp.x / s < 1100.0: # narrow windows: keep the side panels on screen
		s = maxf(0.5, vp.x / 1100.0)
	_scaler.scale = Vector2(s, s)
	_scaler.size = vp / s


func _load_map() -> void:
	var f := FileAccess.open(MAP_DATA_PATH, FileAccess.READ)
	if f == null:
		push_warning("PauseMenu: %s missing (run tools/map/build_map.py)" % MAP_DATA_PATH)
		return
	var data: Variant = JSON.parse_string(f.get_as_text())
	if data is Dictionary:
		road_graph.load_from((data as Dictionary).get("graph", {}))
		set_meta("map_data", data)


func bind(p_player: PlayerController, p_environment: Node) -> void:
	player = p_player
	environment = p_environment


# --- Open / close ----------------------------------------------------------------

func open() -> void:
	if is_open:
		return
	is_open = true
	_update_player_on_map()
	map_view.focus_player()
	if map_view.has_waypoint:
		map_view.update_route()
	graphics.refresh()
	_select_tab(0, false)
	_refresh_info()
	_backdrop.visible = true
	_content.visible = true
	_gps.visible = false
	var mat := _backdrop.material as ShaderMaterial
	if _tween:
		_tween.kill()
	_tween = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	mat.set_shader_parameter("amount", 0.0)
	_tween.tween_method(func(v: float) -> void: mat.set_shader_parameter("amount", v), 0.0, 1.0, 0.3)
	_content.modulate.a = 0.0
	_content.position.y = 18.0
	_tween.tween_property(_content, "modulate:a", 1.0, 0.28)
	_tween.tween_property(_content, "position:y", 0.0, 0.32)
	map_view.grab_focus()


func close() -> void:
	if not is_open:
		return
	is_open = false
	var mat := _backdrop.material as ShaderMaterial
	if _tween:
		_tween.kill()
	_tween = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_tween.tween_method(func(v: float) -> void: mat.set_shader_parameter("amount", v), 1.0, 0.0, 0.16)
	_tween.tween_property(_content, "modulate:a", 0.0, 0.14)
	_tween.chain().tween_callback(func() -> void:
		if not is_open:
			_backdrop.visible = false
			_content.visible = false)


func show_status(text: String) -> void:
	_status.text = text
	if _status_tween:
		_status_tween.kill()
	_status.modulate.a = 1.0
	_status_tween = create_tween()
	_status_tween.tween_interval(2.5)
	_status_tween.tween_property(_status, "modulate:a", 0.0, 0.6)


func _unhandled_input(event: InputEvent) -> void:
	if not is_open:
		return
	if event.is_action_pressed("ui_menu_prev_tab"):
		_select_tab(posmod(current_tab - 1, TAB_NAMES.size()))
	elif event.is_action_pressed("ui_menu_next_tab"):
		_select_tab((current_tab + 1) % TAB_NAMES.size())
	elif current_tab == 0 and event.is_action_pressed("ui_map_center"):
		map_view.focus_player()
	elif current_tab == 0 and event.is_action_pressed("ui_map_clear_waypoint"):
		map_view.clear_waypoint()
	else:
		return
	get_viewport().set_input_as_handled()


func select_tab(i: int) -> void:
	_select_tab(i)


func _select_tab(i: int, animate := true) -> void:
	current_tab = i
	for k in _pages.size():
		var page := _pages[k]
		if k == i:
			page.visible = true
			if animate:
				page.modulate.a = 0.0
				create_tween().tween_property(page, "modulate:a", 1.0, 0.2)
		else:
			page.visible = false
	for k in _tab_buttons.size():
		_tab_buttons[k].add_theme_color_override("font_color", Color.WHITE if k == i else Color(1, 1, 1, 0.45))
	# The map covers the screen; the other tabs show the blurred world.
	(_backdrop.material as ShaderMaterial).set_shader_parameter("dim", 0.55 if i != 0 else 0.8)
	if _underline and _tab_buttons.size() > i:
		await get_tree().process_frame
		var b := _tab_buttons[i]
		var target := Vector2(b.position.x + b.get_parent().position.x, _underline.position.y)
		if animate:
			var t := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			t.tween_property(_underline, "position", target, 0.22)
			t.tween_property(_underline, "size:x", b.size.x, 0.22)
		else:
			_underline.position = target
			_underline.size.x = b.size.x


# --- Per frame -------------------------------------------------------------------

func _process(delta: float) -> void:
	if is_open:
		_update_player_on_map()
		_refresh_info()
		return
	_update_gps(delta)


## The player's (or the driven vehicle's) real position and facing.
func player_state() -> Array:
	if player == null:
		return [Vector2.ZERO, Vector2(0, -1), false]
	var node: Node3D = player
	var fwd := player.model.global_basis.z
	var driving := player.is_driving() and player.current_vehicle != null
	if driving:
		node = player.current_vehicle
		fwd = player.current_vehicle.global_basis.z
	var p := node.global_position
	return [Vector2(p.x, p.z), Vector2(fwd.x, fwd.z), driving]


func _update_player_on_map() -> void:
	var s := player_state()
	map_view.player_pos = s[0]
	map_view.player_dir = s[1]
	map_view.player_in_vehicle = s[2]


func _refresh_info() -> void:
	var t := float(environment.get("time_of_day")) if environment else 12.0
	_clock.text = "%02d:%02d" % [int(t), int(fmod(t, 1.0) * 60.0)]
	var def := WorldManager.get_region(WorldManager.current_region_id)
	_location.text = (def.display_name if def else WorldManager.world_name).to_upper()
	var w := int(environment.get("weather")) if environment else 0
	_info_env.text = "Saat %s · %s" % [_clock.text, WEATHER_NAMES[clampi(w, 0, 2)]]
	if map_view.has_waypoint:
		_info_target.text = map_view.waypoint_name if map_view.waypoint_name != "" else "İşaretlenen nokta"
		var length := map_view.route_length()
		if length > 0.0:
			_info_route.text = "Rota: %s\nAraçla ~%d dk · Yürüyerek ~%d dk%s" % [_fmt_dist(length),
				maxi(1, ceili(length / 1000.0 / 35.0 * 60.0)), maxi(1, ceili(length / 1000.0 / 5.0 * 60.0)),
				"\n(son kısım yol ağı dışında)" if not (map_view.route.get("offroad", PackedVector2Array()) as PackedVector2Array).is_empty() else ""]
		else:
			_info_route.text = "Rota bulunamadı"
	else:
		_info_target.text = "Hedef yok"
		_info_route.text = "Haritaya tıklayarak hedef seç.\nİkonlara tıklamak o yeri hedefler."


static func _fmt_dist(m: float) -> String:
	return ("%d m" % (roundi(m / 10.0) * 10)) if m < 1000.0 else "%.1f km" % (m / 1000.0)


# --- GPS strip (menu closed) ------------------------------------------------------

func _update_gps(delta: float) -> void:
	if not map_view.has_waypoint or player == null:
		_gps.visible = false
		return
	_gps.visible = true
	var s := player_state()
	var pos: Vector2 = s[0]
	map_view.player_pos = pos
	if pos.distance_to(map_view.waypoint) < 20.0:
		map_view.clear_waypoint()
		action.emit("arrived")
		_gps.visible = false
		return
	_route_timer -= delta
	if _route_timer <= 0.0 and (_route_from == Vector2.INF or pos.distance_to(_route_from) > 15.0):
		_route_timer = 2.0
		_route_from = pos
		map_view.update_route()
	# Direction to the route point ~30 m ahead, relative to the camera.
	var pts: PackedVector2Array = map_view.route.get("points", PackedVector2Array())
	var target := map_view.waypoint
	var remaining := pos.distance_to(map_view.waypoint)
	if pts.size() >= 2:
		var best := 0
		var best_d := INF
		for k in pts.size():
			var d := pos.distance_squared_to(pts[k])
			if d < best_d:
				best_d = d
				best = k
		target = pts[pts.size() - 1]
		remaining = sqrt(best_d)
		for k in range(best + 1, pts.size()):
			remaining += pts[k - 1].distance_to(pts[k])
		for k in range(best, pts.size()):
			if pos.distance_to(pts[k]) > 30.0:
				target = pts[k]
				break
		var off: PackedVector2Array = map_view.route.get("offroad", PackedVector2Array())
		if off.size() == 2:
			remaining += off[0].distance_to(off[1])
	var cam := get_viewport().get_camera_3d()
	var fwd := Vector2(0, -1)
	if cam:
		var f := -cam.global_basis.z
		fwd = Vector2(f.x, f.z)
	_gps_dir = fwd.angle_to(target - pos)
	_gps_arrow.queue_redraw()
	var target_name := map_view.waypoint_name if map_view.waypoint_name != "" else "Hedef"
	_gps_label.text = "%s  ·  %s" % [target_name, _fmt_dist(remaining)]


# --- Building ----------------------------------------------------------------------

func _build_header() -> void:
	var grad := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.82))
	g.set_color(1, Color(0, 0, 0, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	gt.width = 4
	gt.height = 64
	grad.texture = gt
	grad.stretch_mode = TextureRect.STRETCH_SCALE
	grad.set_anchors_preset(Control.PRESET_TOP_WIDE)
	grad.custom_minimum_size.y = 170
	grad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(grad)

	var brand := label(15, Color(1, 1, 1, 0.55), true)
	brand.text = "PORT SOLANO  ·  İSTANBUL"
	brand.position = Vector2(64, 30)
	_content.add_child(brand)

	var tabs := HBoxContainer.new()
	tabs.position = Vector2(56, 52)
	tabs.add_theme_constant_override("separation", 26)
	tabs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(tabs)
	for i in TAB_NAMES.size():
		var b := Button.new()
		b.name = "Tab_" + TAB_NAMES[i]
		b.text = TAB_NAMES[i]
		b.flat = true
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_override("font", bold_font())
		b.add_theme_font_size_override("font_size", 40)
		b.add_theme_color_override("font_hover_color", Color.WHITE)
		b.add_theme_color_override("font_pressed_color", Color.WHITE)
		for st in ["normal", "hover", "pressed", "focus"]:
			b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		b.pressed.connect(_select_tab.bind(i))
		b.mouse_entered.connect(func() -> void:
			if i != current_tab:
				create_tween().tween_property(b, "scale", Vector2(1.04, 1.04), 0.12))
		b.mouse_exited.connect(func() -> void: create_tween().tween_property(b, "scale", Vector2.ONE, 0.12))
		tabs.add_child(b)
		_tab_buttons.append(b)
	_underline = ColorRect.new()
	_underline.color = ACCENT
	_underline.position = Vector2(56, 112)
	_underline.size = Vector2(120, 4)
	_underline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(_underline)
	var line := ColorRect.new()
	line.color = Color(1, 1, 1, 0.14)
	line.set_anchors_preset(Control.PRESET_TOP_WIDE)
	line.offset_left = 64
	line.offset_right = -64
	line.offset_top = 116
	line.offset_bottom = 117
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(line)

	var right := VBoxContainer.new()
	right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	right.offset_left = -520
	right.offset_right = -64
	right.offset_top = 30
	right.alignment = BoxContainer.ALIGNMENT_END
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(right)
	_clock = label(34, Color.WHITE, true)
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(_clock)
	_location = label(15, ACCENT_2, true)
	_location.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right.add_child(_location)


func _build_footer() -> void:
	var shade := TextureRect.new()
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0.0))
	g.set_color(1, Color(0, 0, 0, 0.75))
	var gt := GradientTexture2D.new()
	gt.gradient = g
	gt.fill_from = Vector2(0, 0)
	gt.fill_to = Vector2(0, 1)
	gt.width = 4
	gt.height = 64
	shade.texture = gt
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	shade.offset_top = -90
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(shade)
	var bar := HBoxContainer.new()
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_left = 64
	bar.offset_right = -64
	bar.offset_top = -50
	bar.offset_bottom = -20
	bar.add_theme_constant_override("separation", 26)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(bar)
	for pair in [["ESC", "Devam et"], ["Q / E", "Sekme"], ["Sol tık", "Hedef seç"], ["Sağ tık", "Hedefi kaldır"],
			["Sürükle", "Kaydır"], ["Tekerlek", "Yakınlaştır"], ["C", "Konumum"]]:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 8)
		var key := label(13, Color.BLACK, true)
		key.text = " %s " % pair[0]
		var ks := StyleBoxFlat.new()
		ks.bg_color = Color(1, 1, 1, 0.85)
		ks.set_corner_radius_all(3)
		ks.content_margin_left = 4
		ks.content_margin_right = 4
		key.add_theme_stylebox_override("normal", ks)
		h.add_child(key)
		var t := label(14, Color(1, 1, 1, 0.75))
		t.text = pair[1]
		h.add_child(t)
		bar.add_child(h)
	_status = label(16, ACCENT_2, true)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bar.add_child(_status)


func _build_map_page() -> void:
	var page := Control.new()
	page.name = "MapPage"
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(page)
	_pages.append(page)

	map_view = MapView.new()
	map_view.name = "MapView"
	map_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	map_view.setup(get_meta("map_data", {}), road_graph)
	page.add_child(map_view)

	# Legend: toggles each point-of-interest category.
	var legend := PanelContainer.new()
	legend.add_theme_stylebox_override("panel", panel_style(Color(0.03, 0.035, 0.05, 0.78), 20))
	legend.position = Vector2(64, 150)
	legend.custom_minimum_size = Vector2(270, 0)
	page.add_child(legend)
	_legend_box = VBoxContainer.new()
	_legend_box.add_theme_constant_override("separation", 4)
	legend.add_child(_legend_box)
	var lt := label(14, Color(1, 1, 1, 0.5), true)
	lt.text = "LEJANT"
	_legend_box.add_child(lt)
	_legend_box.add_child(divider())
	var counts := {}
	for p: Dictionary in map_view.pois:
		counts[p.c] = int(counts.get(p.c, 0)) + 1
	for cat: String in MapView.CATEGORIES:
		_legend_box.add_child(_legend_row(cat, int(counts.get(cat, 0))))
	_legend_box.add_child(divider())
	var you := _legend_static("player", "Konumun ve yönün")
	_legend_box.add_child(you)
	_legend_box.add_child(_legend_static("route", "GPS rotası"))
	var note := label(12, Color(1, 1, 1, 0.45))
	note.text = "Görev noktaları: görev sistemi henüz yok"
	_legend_box.add_child(note)

	# Info: location, time, weather, target and route.
	var info := PanelContainer.new()
	info.add_theme_stylebox_override("panel", panel_style(Color(0.03, 0.035, 0.05, 0.78), 22))
	info.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	info.offset_left = -64 - 330
	info.offset_right = -64
	info.offset_top = 150
	page.add_child(info)
	var iv := VBoxContainer.new()
	iv.add_theme_constant_override("separation", 8)
	info.add_child(iv)
	_info_env = label(15, Color(1, 1, 1, 0.7))
	iv.add_child(_info_env)
	iv.add_child(divider())
	var tt := label(13, Color(1, 1, 1, 0.5), true)
	tt.text = "HEDEF"
	iv.add_child(tt)
	_info_target = label(20, Color.WHITE, true)
	_info_target.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	iv.add_child(_info_target)
	_info_route = label(15, Color(1, 1, 1, 0.8))
	_info_route.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	iv.add_child(_info_route)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	iv.add_child(hb)
	var me := action_button("Konumum", false)
	me.pressed.connect(func() -> void: map_view.focus_player())
	hb.add_child(me)
	var clr := action_button("Hedefi kaldır", false)
	clr.pressed.connect(func() -> void: map_view.clear_waypoint())
	hb.add_child(clr)


func _legend_row(cat: String, count: int) -> Control:
	var b := Button.new()
	b.name = "Legend_" + cat
	b.toggle_mode = true
	b.button_pressed = true
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.text = "        %s  (%d)" % [MapView.CATEGORIES[cat].name, count]
	b.add_theme_font_override("font", regular_font())
	b.add_theme_font_size_override("font_size", 15)
	b.add_theme_color_override("font_color", Color(1, 1, 1, 0.4))
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	var empty := StyleBoxEmpty.new()
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(1, 1, 1, 0.07)
	for st in ["normal", "pressed", "focus"]:
		b.add_theme_stylebox_override(st, empty)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("hover_pressed", hover)
	b.custom_minimum_size.y = 28
	var icon := Control.new()
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.position = Vector2(14, 14)
	icon.draw.connect(func() -> void:
		icon.modulate.a = 1.0 if b.button_pressed else 0.35
		MapView.draw_icon(icon, cat, Vector2.ZERO, 9.0))
	b.add_child(icon)
	b.toggled.connect(func(on: bool) -> void:
		map_view.category_visible[cat] = on
		icon.queue_redraw())
	return b


func _legend_static(kind: String, text: String) -> Control:
	var h := HBoxContainer.new()
	h.custom_minimum_size.y = 26
	var icon := Control.new()
	icon.custom_minimum_size = Vector2(28, 26)
	icon.draw.connect(func() -> void:
		var c := Vector2(14, 13)
		if kind == "player":
			icon.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -9), c + Vector2(7, 7), c + Vector2(0, 3), c + Vector2(-7, 7)]), Color.WHITE)
		else:
			icon.draw_line(c - Vector2(10, 0), c + Vector2(10, 0), MapView.ROUTE_COLOR, 5.0))
	h.add_child(icon)
	var l := label(15, Color(1, 1, 1, 0.85))
	l.text = text
	h.add_child(l)
	return h


func _build_graphics_page() -> void:
	graphics = GraphicsTab.new()
	graphics.name = "GraphicsPage"
	graphics.status.connect(show_status)
	_content.add_child(graphics)
	_pages.append(graphics)


func _build_game_page() -> void:
	var page := Control.new()
	page.name = "GamePage"
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(page)
	_pages.append(page)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", panel_style(Color(0.03, 0.035, 0.05, 0.62), 26))
	panel.position = Vector2(64, 150)
	panel.custom_minimum_size = Vector2(420, 0)
	page.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	for item in [["Devam et", "resume"], ["Hızlı kayıt", "save"], ["Hızlı yükle", "load"],
			["Kontroller (F1)", "help"], ["Oyundan çık", "quit"]]:
		var b := menu_item(item[0])
		b.name = "Game_" + item[1]
		b.pressed.connect(func() -> void: action.emit(item[1]))
		v.add_child(b)


func _build_gps_strip() -> void:
	_gps = PanelContainer.new()
	_gps.add_theme_stylebox_override("panel", panel_style(Color(0.03, 0.035, 0.05, 0.7), 12))
	_gps.position = Vector2(20, 20)
	_gps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gps.visible = false
	_scaler.add_child(_gps)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	_gps.add_child(h)
	_gps_arrow = Control.new()
	_gps_arrow.custom_minimum_size = Vector2(30, 30)
	_gps_arrow.draw.connect(func() -> void:
		var c := Vector2(15, 15)
		var d := Vector2(0, -1).rotated(_gps_dir)
		var s := Vector2(-d.y, d.x)
		_gps_arrow.draw_colored_polygon(PackedVector2Array([c + d * 12, c - d * 8 + s * 9, c - d * 3, c - d * 8 - s * 9]), MapView.ROUTE_COLOR))
	h.add_child(_gps_arrow)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	h.add_child(v)
	var t := label(11, Color(1, 1, 1, 0.5), true)
	t.text = "GPS"
	v.add_child(t)
	_gps_label = label(16, Color.WHITE, true)
	v.add_child(_gps_label)


# --- Shared style helpers (also used by GraphicsTab) ---------------------------------

static func regular_font() -> Font:
	if _font_regular == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Segoe UI", "Helvetica Neue", "Noto Sans", "DejaVu Sans", "Arial", "Sans-Serif"])
		f.font_weight = 400
		_font_regular = f
	return _font_regular


static func bold_font() -> Font:
	if _font_bold == null:
		var f := SystemFont.new()
		f.font_names = PackedStringArray(["Segoe UI", "Helvetica Neue", "Noto Sans", "DejaVu Sans", "Arial", "Sans-Serif"])
		f.font_weight = 750
		_font_bold = f
	return _font_bold


static func label(size: int, color: Color, bold := false) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", bold_font() if bold else regular_font())
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func panel_style(bg: Color, margin := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.set_corner_radius_all(4)
	s.border_color = Color(1, 1, 1, 0.08)
	s.set_border_width_all(1)
	s.set_content_margin_all(margin)
	return s


static func row_style(hot: bool) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(1, 1, 1, 0.09) if hot else Color(0, 0, 0, 0)
	s.border_color = ACCENT
	s.border_width_left = 4 if hot else 0
	s.border_width_bottom = 0
	s.content_margin_left = 22
	s.content_margin_right = 14
	s.content_margin_top = 6
	s.content_margin_bottom = 6
	return s


static func divider() -> ColorRect:
	var d := ColorRect.new()
	d.color = Color(1, 1, 1, 0.12)
	d.custom_minimum_size.y = 1
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return d


static func action_button(text: String, primary: bool) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_ALL
	b.add_theme_font_override("font", bold_font())
	b.add_theme_font_size_override("font_size", 16)
	var normal := StyleBoxFlat.new()
	normal.bg_color = ACCENT if primary else Color(1, 1, 1, 0.08)
	normal.set_corner_radius_all(3)
	normal.content_margin_left = 20
	normal.content_margin_right = 20
	normal.content_margin_top = 9
	normal.content_margin_bottom = 9
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = ACCENT.lightened(0.15) if primary else Color(1, 1, 1, 0.18)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = ACCENT.darkened(0.15) if primary else Color(1, 1, 1, 0.25)
	b.add_theme_stylebox_override("normal", normal)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", pressed)
	b.add_theme_stylebox_override("focus", hover)
	var fc := Color(0.08, 0.03, 0.06) if primary else Color.WHITE
	for k in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(k, fc)
	return b


static func arrow_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(34, 34)
	b.add_theme_font_override("font", bold_font())
	b.add_theme_font_size_override("font_size", 26)
	b.add_theme_color_override("font_color", Color(1, 1, 1, 0.55))
	b.add_theme_color_override("font_hover_color", ACCENT)
	b.add_theme_color_override("font_pressed_color", ACCENT_2)
	b.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.15))
	return b


static func menu_item(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_ALL
	b.custom_minimum_size.y = 48
	b.add_theme_font_override("font", bold_font())
	b.add_theme_font_size_override("font_size", 22)
	b.add_theme_color_override("font_color", Color(1, 1, 1, 0.8))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_focus_color", Color.WHITE)
	b.add_theme_stylebox_override("normal", row_style(false))
	b.add_theme_stylebox_override("hover", row_style(true))
	b.add_theme_stylebox_override("focus", row_style(true))
	b.add_theme_stylebox_override("pressed", row_style(true))
	return b
