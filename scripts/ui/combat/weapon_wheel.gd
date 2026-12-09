class_name WeaponWheel
extends Control
## GTA-style radial weapon wheel with six sectors (unarmed + the five
## weapon categories) and a stats card for the highlighted weapon.
##
## The integrator opens it while the "weapon_wheel" action is held and
## closes it on release: open() / close() / is_open(). Input is only handled
## while open:
##   * mouse motion (mouse stays captured) or the right stick steer a
##     virtual cursor; its direction picks the sector;
##   * mouse wheel, Q / E or D-pad left / right cycle the weapons inside the
##     highlighted category.
## While open the game runs in slow motion (Engine.time_scale = 0.3) and the
## view behind is blurred and darkened. On close the chosen weapon is
## requested through `combat.request_equip(id)` if it differs from the
## equipped one. No sounds are played here: hook the signals instead.
##
## Note for the integrator: consumed events are marked handled, but code
## that *polls* Input (e.g. Input.is_action_pressed("attack")) should check
## is_open() itself.

## Emitted on close when the selection differs from the equipped weapon
## ("" = unarmed). request_equip() has already been called.
signal weapon_selected(id: StringName)
## Highlighted sector changed (0 = unarmed, 1..5 = WeaponData.Category + 1).
signal highlight_changed(sector: int)
## Weapon under the cursor changed (sector change or cycling in a category).
signal selection_changed(id: StringName)
signal opened
signal closed

const BACKDROP_SHADER := preload("res://assets/materials/shaders/ui_wheel_backdrop.gdshader")

const SECTORS := 6
const SECTOR_NAMES := ["Silahsız", "Tabanca", "Hafif Makineli", "Saldırı Tüfeği", "Pompalı", "Keskin Nişancı"]
const SLOW_MOTION := 0.3
const OPEN_TIME := 0.14

## Design sizes (1080p).
const R_OUT := 290.0
const R_IN := 118.0
const SECTOR_GAP_DEG := 1.6
const CARD_W := 410.0
const CARD_GAP := 46.0
## Virtual cursor: radius and the distance needed to pick a sector.
const CURSOR_R := 140.0
const CURSOR_DEADZONE := 38.0
const STICK_DEADZONE := 0.45

const UNARMED_DESC := "Yumruklarınla dövüşürsün. Silahını kılıfına koyar, elleri serbest bırakır; koşmak ve tırmanmak için en hızlısı."

var combat: Object
var icons: WeaponIcons

var _open := false
var _anim := 0.0
var _last_us := 0
var _prev_time_scale := 1.0
var _cursor := Vector2.ZERO
var _highlight := 0
## category (int) -> StringName chosen inside that category.
var _choice: Dictionary = {}
var _stats_max: Dictionary = {}
var _stick_cycle_lock := false

var _backdrop: ColorRect
var _backdrop_mat: ShaderMaterial
var _canvas: _WheelCanvas


class _WheelCanvas:
	extends Control
	var wheel: WeaponWheel

	func _draw() -> void:
		wheel._draw_wheel(self)


func _ready() -> void:
	CombatUIStyle.fill_parent(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop_mat = ShaderMaterial.new()
	_backdrop_mat.shader = BACKDROP_SHADER
	_backdrop = ColorRect.new()
	CombatUIStyle.fill_parent(_backdrop)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop.material = _backdrop_mat
	add_child(_backdrop)
	_canvas = _WheelCanvas.new()
	_canvas.wheel = self
	CombatUIStyle.fill_parent(_canvas)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)
	visible = false
	_compute_stats_max()


func bind(p_combat: Object, p_icons: WeaponIcons) -> void:
	combat = p_combat
	icons = p_icons


# --- Public API ---------------------------------------------------------

func open() -> void:
	if _open or combat == null:
		return
	_open = true
	_refresh_choices()
	_highlight = _sector_of(_equipped())
	# Start the virtual cursor inside the current sector so tiny mouse
	# jitter does not change the selection.
	_cursor = _sector_dir(_highlight) * CURSOR_R * 0.55
	_prev_time_scale = Engine.time_scale
	Engine.time_scale = SLOW_MOTION
	_last_us = Time.get_ticks_usec()
	visible = true
	opened.emit()


## Closes the wheel; with `apply` the highlighted weapon is equipped.
func close(apply := true) -> void:
	if not _open:
		return
	_open = false
	Engine.time_scale = _prev_time_scale
	if apply and combat != null:
		var id := selected_id()
		if id != _equipped():
			combat.request_equip(id)
			weapon_selected.emit(id)
	closed.emit()


## Closes without changing weapon.
func cancel() -> void:
	close(false)


func is_open() -> bool:
	return _open


## Weapon id under the cursor ("" = unarmed or empty category).
func selected_id() -> StringName:
	if _highlight == 0:
		return &""
	return _choice.get(_highlight - 1, &"")


func highlighted_sector() -> int:
	return _highlight


## Highlights a sector directly (0 = unarmed, 1..5 = category + 1).
func set_highlight(sector: int) -> void:
	sector = posmod(sector, SECTORS)
	_cursor = _sector_dir(sector) * CURSOR_R
	_set_highlight(sector)


## Cycles the weapon inside the highlighted category (+1 / -1).
func cycle(step: int) -> void:
	if _highlight == 0 or combat == null:
		return
	var cat := _highlight - 1
	var owned: Array[WeaponData] = combat.inventory.owned_in_category(cat)
	if owned.size() < 2:
		return
	var idx := 0
	for i in owned.size():
		if owned[i].id == _choice.get(cat, &""):
			idx = i
	_choice[cat] = owned[posmod(idx + step, owned.size())].id
	selection_changed.emit(selected_id())
	_canvas.queue_redraw()


# --- Input --------------------------------------------------------------

func _input(event: InputEvent) -> void:
	if not _open:
		return
	var s := CombatUIStyle.ui_scale(self)
	if event is InputEventMouseMotion:
		_cursor += (event as InputEventMouseMotion).relative / s
		_cursor = _cursor.limit_length(CURSOR_R)
		_update_highlight_from_cursor()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			cycle(-1)
		elif mb.pressed and mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cycle(1)
		get_viewport().set_input_as_handled()
	elif event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo:
			if k.physical_keycode == KEY_Q:
				cycle(-1)
				get_viewport().set_input_as_handled()
			elif k.physical_keycode == KEY_E:
				cycle(1)
				get_viewport().set_input_as_handled()
	elif event is InputEventJoypadButton:
		var jb := event as InputEventJoypadButton
		if jb.pressed and jb.button_index == JOY_BUTTON_DPAD_LEFT:
			cycle(-1)
			get_viewport().set_input_as_handled()
		elif jb.pressed and jb.button_index == JOY_BUTTON_DPAD_RIGHT:
			cycle(1)
			get_viewport().set_input_as_handled()
	elif event is InputEventJoypadMotion:
		var jm := event as InputEventJoypadMotion
		if jm.axis == JOY_AXIS_RIGHT_X or jm.axis == JOY_AXIS_RIGHT_Y:
			get_viewport().set_input_as_handled()


func _update_highlight_from_cursor() -> void:
	if _cursor.length() < CURSOR_DEADZONE:
		return
	# Sector 0 is centred straight up; sectors run clockwise.
	var a := fposmod(_cursor.angle() + PI * 0.5, TAU)
	var sector := int(round(a / (TAU / SECTORS))) % SECTORS
	_set_highlight(sector)


func _set_highlight(sector: int) -> void:
	if sector == _highlight:
		return
	_highlight = sector
	highlight_changed.emit(sector)
	selection_changed.emit(selected_id())
	_canvas.queue_redraw()


# --- Update -------------------------------------------------------------

func _process(_delta: float) -> void:
	# Real-time delta: the wheel runs in slow motion.
	var now := Time.get_ticks_usec()
	var dt := clampf((now - _last_us) / 1_000_000.0, 0.0, 0.1)
	_last_us = now
	if _open:
		_anim = minf(1.0, _anim + dt / OPEN_TIME)
		var stick := Vector2(Input.get_joy_axis(0, JOY_AXIS_RIGHT_X), Input.get_joy_axis(0, JOY_AXIS_RIGHT_Y))
		if stick.length() > STICK_DEADZONE:
			_cursor = stick.normalized() * CURSOR_R
			_update_highlight_from_cursor()
	else:
		_anim = maxf(0.0, _anim - dt / (OPEN_TIME * 0.8))
	visible = _anim > 0.0
	if not visible:
		return
	var k := ease(_anim, 0.5)
	modulate.a = k
	_backdrop_mat.set_shader_parameter("fade", k)
	var g := _geometry()
	_backdrop_mat.set_shader_parameter("focus", g.centre / size)
	_canvas.queue_redraw()


# --- Data helpers -------------------------------------------------------

func _equipped() -> StringName:
	if combat == null or combat.inventory == null:
		return &""
	return combat.inventory.equipped


func _sector_of(id: StringName) -> int:
	if id == &"":
		return 0
	var d := WeaponRegistry.get_weapon(id)
	return d.category + 1 if d else 0


func _sector_dir(sector: int) -> Vector2:
	return Vector2.from_angle(-PI * 0.5 + sector * TAU / SECTORS)


func _refresh_choices() -> void:
	var inv: WeaponInventory = combat.inventory
	for cat in WeaponData.Category.values():
		var owned := inv.owned_in_category(cat)
		var keep: StringName = _choice.get(cat, &"")
		var valid := false
		for d in owned:
			if d.id == keep:
				valid = true
		if not valid:
			_choice[cat] = owned[0].id if not owned.is_empty() else &""
	var eq := inv.equipped_data()
	if eq:
		_choice[eq.category] = eq.id


func _compute_stats_max() -> void:
	_stats_max = {"damage": 1.0, "rpm": 1.0, "range": 1.0, "recoil": 10.0, "precision": 10.0}
	for d in WeaponRegistry.all():
		_stats_max.damage = maxf(_stats_max.damage, d.damage * d.pellets)
		_stats_max.rpm = maxf(_stats_max.rpm, d.rpm)
		_stats_max.range = maxf(_stats_max.range, d.range_effective)
		_stats_max.recoil = maxf(_stats_max.recoil, d.recoil_rating)
		_stats_max.precision = maxf(_stats_max.precision, d.precision_rating)


## [label, normalised value 0..1, colour] for the bar graphs.
func _stat_bars(d: WeaponData) -> Array:
	return [
		["Hasar", d.damage * d.pellets / _stats_max.damage, CombatUIStyle.ACCENT],
		["Ateş hızı", d.rpm / _stats_max.rpm, CombatUIStyle.ACCENT],
		["Menzil", d.range_effective / _stats_max.range, CombatUIStyle.ACCENT],
		["Geri tepme", d.recoil_rating / _stats_max.recoil, CombatUIStyle.ACCENT_HOT],
		["Nişan hassasiyeti", d.precision_rating / _stats_max.precision, CombatUIStyle.GOOD],
	]


func _geometry() -> Dictionary:
	var s := CombatUIStyle.ui_scale(self)
	var r_out := R_OUT * s
	var total := 2.0 * r_out + (CARD_GAP + CARD_W) * s
	var left := (size.x - total) * 0.5
	return {
		"s": s,
		"centre": Vector2(left + r_out, size.y * 0.5),
		"r_out": r_out,
		"r_in": R_IN * s,
		"card_x": left + 2.0 * r_out + CARD_GAP * s,
	}


# --- Drawing ------------------------------------------------------------

func _draw_wheel(ci: Control) -> void:
	if combat == null:
		return
	var g := _geometry()
	var s: float = g.s
	var c: Vector2 = g.centre
	var k := ease(_anim, 0.5)
	var zoom := lerpf(0.92, 1.0, k)
	ci.draw_set_transform(c * (1.0 - zoom), 0.0, Vector2(zoom, zoom))
	var inv: WeaponInventory = combat.inventory
	var f := CombatUIStyle.font()
	var fb := CombatUIStyle.bold()

	# Soft shadow disc behind the wheel.
	ci.draw_circle(c, g.r_out + 18.0 * s, Color(0, 0, 0, 0.25), true, -1.0, true)
	for i in SECTORS:
		_draw_sector(ci, i, g, inv, f, fb)

	# Centre disc.
	ci.draw_circle(c, g.r_in - 8.0 * s, CombatUIStyle.PANEL_BG_STRONG, true, -1.0, true)
	ci.draw_arc(c, g.r_in - 8.0 * s, 0.0, TAU, 64, Color(1, 1, 1, 0.1), maxf(1.0, s), true)
	# Cursor direction marker on the centre ring.
	if _cursor.length() >= CURSOR_DEADZONE:
		var a := _cursor.angle()
		ci.draw_arc(c, g.r_in - 8.0 * s, a - 0.32, a + 0.32, 16, CombatUIStyle.ACCENT, 3.0 * s, true)
	_draw_centre_text(ci, c, g, inv, f, fb)

	# Controls hint under the wheel.
	var hint := "Fare / sağ çubuk: seç    Tekerlek / Q - E: silah değiştir"
	var hs := CombatUIStyle.font_px(14, s)
	CombatUIStyle.text(ci, f, Vector2(c.x - g.r_out, c.y + g.r_out + 46.0 * s), hint, hs,
		CombatUIStyle.TEXT_FAINT, HORIZONTAL_ALIGNMENT_CENTER, g.r_out * 2.0, s)

	_draw_card(ci, g, inv, f, fb)
	ci.draw_set_transform(Vector2.ZERO)


func _wedge(c: Vector2, r0: float, r1: float, a0: float, a1: float, steps: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for j in steps + 1:
		pts.append(c + Vector2.from_angle(lerpf(a0, a1, float(j) / steps)) * r1)
	for j in steps + 1:
		pts.append(c + Vector2.from_angle(lerpf(a1, a0, float(j) / steps)) * r0)
	return pts


func _draw_sector(ci: Control, i: int, g: Dictionary, inv: WeaponInventory, f: Font, fb: Font) -> void:
	var s: float = g.s
	var c: Vector2 = g.centre
	var hl := i == _highlight
	var step := TAU / SECTORS
	var mid := -PI * 0.5 + i * step
	var gap := deg_to_rad(SECTOR_GAP_DEG)
	var a0 := mid - step * 0.5 + gap
	var a1 := mid + step * 0.5 - gap
	var pop := 10.0 * s if hl else 0.0
	var dir := Vector2.from_angle(mid)
	var cc := c + dir * pop
	var r0: float = g.r_in
	var r1: float = g.r_out
	var poly := _wedge(cc, r0, r1, a0, a1, 24)

	var cat := i - 1
	var id: StringName = &"" if i == 0 else _choice.get(cat, &"")
	var empty := i > 0 and id == &""
	var bg := Color(0.05, 0.06, 0.08, 0.78)
	if hl:
		bg = Color(0.16, 0.17, 0.2, 0.92)
	elif empty:
		bg = Color(0.04, 0.045, 0.055, 0.6)
	ci.draw_colored_polygon(poly, bg)
	var outline := poly.duplicate()
	outline.append(poly[0])
	ci.draw_polyline(outline, Color(1, 1, 1, 0.16 if hl else 0.07), maxf(1.0, s), true)
	if hl:
		# Accent rim on the outer edge + inner glow line.
		ci.draw_arc(cc, r1 - 2.5 * s, a0, a1, 24, CombatUIStyle.ACCENT, 5.0 * s, true)
		ci.draw_arc(cc, r0 + 1.5 * s, a0, a1, 24, Color(CombatUIStyle.ACCENT, 0.35), 2.0 * s, true)

	# Content centred at the middle radius.
	var rm := (r0 + r1) * 0.5 + 4.0 * s
	var p := cc + dir * rm
	var title_col := CombatUIStyle.ACCENT if hl else CombatUIStyle.TEXT_DIM
	if empty:
		title_col = CombatUIStyle.DISABLED
	var ts := CombatUIStyle.font_px(13, s)
	var tw := 170.0 * s
	CombatUIStyle.text(ci, f, Vector2(p.x - tw * 0.5, p.y - 40.0 * s), SECTOR_NAMES[i].to_upper(), ts,
		title_col, HORIZONTAL_ALIGNMENT_CENTER, tw, s)

	var icon_r := Rect2(p - Vector2(78, 30) * s, Vector2(156, 54) * s)
	if i == 0:
		_draw_fist(ci, p + Vector2(0, -4) * s, s, hl)
		CombatUIStyle.text(ci, f, Vector2(p.x - tw * 0.5, p.y + 42.0 * s), "Yumruk", CombatUIStyle.font_px(14, s),
			CombatUIStyle.TEXT if hl else CombatUIStyle.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER, tw, s)
		return
	if empty:
		CombatUIStyle.text(ci, fb, Vector2(p.x - tw * 0.5, p.y + 8.0 * s), "Yok", CombatUIStyle.font_px(20, s),
			CombatUIStyle.DISABLED, HORIZONTAL_ALIGNMENT_CENTER, tw, 0.0)
		return
	if icons:
		CombatUIStyle.draw_fit(ci, icons.get_icon(id), icon_r, Color(1, 1, 1, 1.0 if hl else 0.82))
	var mag := inv.mag(id)
	var res := inv.reserve(id)
	var ammo := "%d / %d" % [mag, res]
	var acol := CombatUIStyle.TEXT if hl else CombatUIStyle.TEXT_DIM
	if mag == 0 and res == 0:
		acol = CombatUIStyle.DANGER
	CombatUIStyle.text(ci, fb, Vector2(p.x - tw * 0.5, p.y + 42.0 * s), ammo, CombatUIStyle.font_px(15, s),
		acol, HORIZONTAL_ALIGNMENT_CENTER, tw, s)

	# Several weapons in this category: index dots (+ arrows when highlighted).
	var owned := inv.owned_in_category(cat)
	if owned.size() > 1:
		var n := owned.size()
		var dot_gap := 11.0 * s
		var y := p.y + 56.0 * s
		var x0 := p.x - (n - 1) * dot_gap * 0.5
		for j in n:
			var on := owned[j].id == id
			ci.draw_circle(Vector2(x0 + j * dot_gap, y), (3.0 if on else 2.3) * s,
				CombatUIStyle.ACCENT if on and hl else Color(1, 1, 1, 0.75 if on else 0.28), true, -1.0, true)
		if hl:
			var ax := 92.0 * s
			_draw_arrow(ci, Vector2(p.x - ax, p.y - 3.0 * s), -1.0, s)
			_draw_arrow(ci, Vector2(p.x + ax, p.y - 3.0 * s), 1.0, s)


func _draw_arrow(ci: Control, p: Vector2, side: float, s: float) -> void:
	var w := 6.0 * s
	var h := 8.0 * s
	var pts := PackedVector2Array([p + Vector2(side * w, 0), p + Vector2(-side * w * 0.4, -h), p + Vector2(-side * w * 0.4, h)])
	ci.draw_colored_polygon(pts, Color(CombatUIStyle.ACCENT, 0.9))


## Simple stylised fist for the unarmed sector.
func _draw_fist(ci: Control, p: Vector2, s: float, hl: bool) -> void:
	var col := Color(0.92, 0.92, 0.94) if hl else Color(0.72, 0.74, 0.78)
	var dark := Color(0.05, 0.06, 0.08, 0.9)
	var u := 1.6 * s
	# Fingers: four rounded knuckle segments.
	for j in 4:
		var fx := p.x - 13.5 * u + j * 7.0 * u
		var sb := StyleBoxFlat.new()
		sb.bg_color = col
		sb.set_corner_radius_all(roundi(3.2 * u))
		sb.anti_aliasing = true
		ci.draw_style_box(sb, Rect2(fx, p.y - 10.0 * u, 6.4 * u, 13.0 * u))
	# Palm / back of the hand.
	var palm := StyleBoxFlat.new()
	palm.bg_color = col
	palm.corner_radius_top_left = roundi(2.0 * u)
	palm.corner_radius_top_right = roundi(2.0 * u)
	palm.corner_radius_bottom_left = roundi(6.0 * u)
	palm.corner_radius_bottom_right = roundi(4.0 * u)
	palm.anti_aliasing = true
	ci.draw_style_box(palm, Rect2(p.x - 13.5 * u, p.y - 1.0 * u, 27.4 * u, 13.0 * u))
	# Thumb across the fingers.
	var thumb := StyleBoxFlat.new()
	thumb.bg_color = col
	thumb.set_corner_radius_all(roundi(3.0 * u))
	thumb.border_color = dark
	thumb.set_border_width_all(maxi(1, roundi(0.8 * u)))
	thumb.anti_aliasing = true
	ci.draw_style_box(thumb, Rect2(p.x - 15.0 * u, p.y - 0.5 * u, 17.0 * u, 6.5 * u))
	# Knuckle separation lines.
	for j in 3:
		var lx := p.x - 13.5 * u + (j + 1) * 7.0 * u - 0.3 * u
		ci.draw_line(Vector2(lx, p.y - 8.0 * u), Vector2(lx, p.y - 1.0 * u), dark, maxf(1.0, 0.8 * u), true)
	# Wrist.
	ci.draw_rect(Rect2(p.x - 9.0 * u, p.y + 12.0 * u, 20.0 * u, 5.0 * u), Color(col, 0.75))


func _draw_centre_text(ci: Control, c: Vector2, g: Dictionary, inv: WeaponInventory, f: Font, fb: Font) -> void:
	var s: float = g.s
	var w: float = (g.r_in - 22.0 * s) * 2.0
	var x := c.x - w * 0.5
	var id := selected_id()
	var title := ""
	var sub := ""
	var line3 := ""
	if _highlight == 0:
		title = "Silahsız"
		sub = "Yakın dövüş"
	elif id == &"":
		title = SECTOR_NAMES[_highlight]
		sub = "Silah yok"
	else:
		var d := WeaponRegistry.get_weapon(id)
		title = d.display_name
		sub = d.category_name()
		line3 = "%d / %d" % [inv.mag(id), inv.reserve(id)]
	var tsz := CombatUIStyle.font_px(17, s)
	var lines := _wrap(fb, title, tsz, w, 3)
	var lh := tsz * 1.2
	var block := lines.size() * lh + 22.0 * s + (22.0 * s if line3 != "" else 0.0)
	var y := c.y - block * 0.5 + tsz
	for l in lines:
		CombatUIStyle.text(ci, fb, Vector2(x, y), l, tsz, CombatUIStyle.TEXT, HORIZONTAL_ALIGNMENT_CENTER, w, s)
		y += lh
	y += 2.0 * s
	CombatUIStyle.text(ci, f, Vector2(x, y), sub.to_upper(), CombatUIStyle.font_px(12, s, 10),
		CombatUIStyle.ACCENT, HORIZONTAL_ALIGNMENT_CENTER, w, 0.0)
	if line3 != "":
		y += 22.0 * s
		CombatUIStyle.text(ci, f, Vector2(x, y), line3, CombatUIStyle.font_px(14, s),
			CombatUIStyle.TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER, w, s)


## Greedy word wrap into at most `max_lines` lines (last one shrinks to fit).
func _wrap(font: Font, t: String, size_px: int, width: float, max_lines: int) -> PackedStringArray:
	var out := PackedStringArray()
	var cur := ""
	for word in t.split(" ", false):
		var trial := word if cur == "" else cur + " " + word
		if font.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x <= width or cur == "":
			cur = trial
		else:
			out.append(cur)
			cur = word
	if cur != "":
		out.append(cur)
	while out.size() > max_lines:
		out[max_lines - 1] = out[max_lines - 1] + " " + out[max_lines]
		out.remove_at(max_lines)
	return out


func _draw_card(ci: Control, g: Dictionary, inv: WeaponInventory, f: Font, fb: Font) -> void:
	var s: float = g.s
	var pad := 20.0 * s
	var w := CARD_W * s
	var inner := w - pad * 2.0
	var id := selected_id()
	var d: WeaponData = WeaponRegistry.get_weapon(id) if id != &"" else null

	var header := ""
	var subtitle := ""
	var desc := ""
	if _highlight == 0:
		header = "Silahsız"
		subtitle = "Yakın dövüş"
		desc = UNARMED_DESC
	elif d == null:
		header = SECTOR_NAMES[_highlight]
		subtitle = "Envanterde yok"
		desc = "Bu kategoride henüz bir silahın yok."
	else:
		header = d.display_name
		subtitle = "%s  ·  %s" % [d.category_name(), d.fire_mode_name()]
		desc = d.description

	var hsz := CombatUIStyle.fit_size(fb, header, CombatUIStyle.font_px(23, s), inner)
	var row_sz := CombatUIStyle.font_px(15, s)
	var row_h := 26.0 * s
	var bar_h := 25.0 * s
	var desc_sz := CombatUIStyle.font_px(14, s)
	var desc_size := f.get_multiline_string_size(desc, HORIZONTAL_ALIGNMENT_LEFT, inner, desc_sz)
	var rows: Array[Array] = []
	if d:
		rows = d.tooltip_rows()
	var bars: Array = _stat_bars(d) if d else []

	var h := pad + hsz + 8.0 * s + 18.0 * s + 14.0 * s
	if d:
		h += rows.size() * row_h + 14.0 * s + 22.0 * s + bars.size() * bar_h + 12.0 * s
	h += desc_size.y + pad
	var top := clampf(g.centre.y - h * 0.5, 12.0 * s, size.y - h - 12.0 * s)
	var x: float = g.card_x
	var card := Rect2(x, top, w, h)
	var sb := CombatUIStyle.panel_style(s, CombatUIStyle.PANEL_BG_STRONG, 12.0)
	ci.draw_style_box(sb, card)
	# Accent strip on the left edge.
	var strip := StyleBoxFlat.new()
	strip.bg_color = CombatUIStyle.ACCENT
	strip.corner_radius_top_left = roundi(12.0 * s)
	strip.corner_radius_bottom_left = roundi(12.0 * s)
	strip.anti_aliasing = true
	ci.draw_style_box(strip, Rect2(x, top, 4.0 * s, h))

	var y := top + pad + hsz * 0.85
	CombatUIStyle.text(ci, fb, Vector2(x + pad, y), header, hsz, CombatUIStyle.TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, 1.5 * s)
	y += 8.0 * s + 14.0 * s
	CombatUIStyle.text(ci, f, Vector2(x + pad, y), subtitle.to_upper(), CombatUIStyle.font_px(13, s),
		CombatUIStyle.ACCENT, HORIZONTAL_ALIGNMENT_LEFT, -1, 0.0)
	y += 4.0 * s + 14.0 * s
	ci.draw_line(Vector2(x + pad, y - 6.0 * s), Vector2(x + w - pad, y - 6.0 * s), Color(1, 1, 1, 0.1), maxf(1.0, s))

	if d:
		var eq := inv.equipped_data()
		var cmp: WeaponData = eq if eq != null and eq.id != d.id else null
		for i in rows.size():
			var r: Array = rows[i]
			var ry := y + i * row_h
			if i % 2 == 0:
				ci.draw_rect(Rect2(x + pad - 6.0 * s, ry, inner + 12.0 * s, row_h), Color(1, 1, 1, 0.035))
			var base := ry + row_h * 0.5 + row_sz * 0.36
			CombatUIStyle.text(ci, f, Vector2(x + pad, base), String(r[0]), row_sz, CombatUIStyle.TEXT_DIM,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 0.0)
			CombatUIStyle.text(ci, fb, Vector2(x + pad, base), String(r[1]), row_sz, CombatUIStyle.TEXT,
				HORIZONTAL_ALIGNMENT_RIGHT, inner, 0.0)
		y += rows.size() * row_h + 14.0 * s
		ci.draw_line(Vector2(x + pad, y - 6.0 * s), Vector2(x + w - pad, y - 6.0 * s), Color(1, 1, 1, 0.1), maxf(1.0, s))
		y += 16.0 * s
		CombatUIStyle.text(ci, f, Vector2(x + pad, y), "PERFORMANS", CombatUIStyle.font_px(12, s, 10),
			CombatUIStyle.TEXT_FAINT, HORIZONTAL_ALIGNMENT_LEFT, -1, 0.0)
		if cmp:
			# Legend for the comparison tick drawn on each bar.
			var lsz := CombatUIStyle.font_px(12, s, 10)
			var legend := "elindeki silah"
			var lw := f.get_string_size(legend, HORIZONTAL_ALIGNMENT_LEFT, -1, lsz).x
			var lx := x + w - pad - lw
			ci.draw_line(Vector2(lx - 9.0 * s, y - lsz * 0.85), Vector2(lx - 9.0 * s, y + 2.0 * s),
				Color(1, 1, 1, 0.85), maxf(1.0, 2.0 * s), true)
			CombatUIStyle.text(ci, f, Vector2(lx, y), legend, lsz, CombatUIStyle.TEXT_FAINT,
				HORIZONTAL_ALIGNMENT_LEFT, -1, 0.0)
		y += 6.0 * s
		var label_w := 150.0 * s
		var cmp_bars: Array = _stat_bars(cmp) if cmp else []
		for i in bars.size():
			var b: Array = bars[i]
			var by := y + i * bar_h
			var base := by + bar_h * 0.5 + row_sz * 0.33
			CombatUIStyle.text(ci, f, Vector2(x + pad, base), String(b[0]), CombatUIStyle.font_px(14, s),
				CombatUIStyle.TEXT_DIM, HORIZONTAL_ALIGNMENT_LEFT, -1, 0.0)
			var br := Rect2(x + pad + label_w, by + bar_h * 0.5 - 3.0 * s, inner - label_w, maxf(4.0, 6.0 * s))
			CombatUIStyle.bar(ci, br, float(b[1]), b[2])
			if cmp:
				var cx := br.position.x + br.size.x * clampf(float(cmp_bars[i][1]), 0.0, 1.0)
				ci.draw_line(Vector2(cx, br.position.y - 3.0 * s), Vector2(cx, br.end.y + 3.0 * s),
					Color(1, 1, 1, 0.85), maxf(1.0, 2.0 * s), true)
		y += bars.size() * bar_h + 12.0 * s

	ci.draw_multiline_string(f, Vector2(x + pad, y + desc_sz), desc, HORIZONTAL_ALIGNMENT_LEFT, inner, desc_sz,
		-1, Color(CombatUIStyle.TEXT_DIM, 0.9))
