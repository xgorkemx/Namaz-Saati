class_name AmmoPanel
extends Control
## Bottom-right weapon / ammo readout: weapon icon and name, fire mode, big
## magazine count with the reserve beside it, bullet pips (magazines of 10 or
## fewer) or a thin magazine bar, reload progress, low-ammo / empty warnings.
## Slides in when a weapon is equipped, pulses on every shot, hides while
## unarmed. Everything is drawn in _draw() at the current UI scale.

const MARGIN := Vector2(32, 32)
const PANEL_W := 344.0
const PAD := 14.0
const ICON_SIZE := Vector2(150, 58)
const PIP_MAX := 10
const LOW_FRACTION := 0.25
const SLIDE_TIME := 0.28

var combat: Object
var icons: WeaponIcons

var _id: StringName = &""
var _data: WeaponData
var _mag := 0
var _reserve := 0
var _shown := 0.0  # 0 hidden .. 1 fully slid in
var _pulse := 0.0
var _dry := 0.0
var _swap := 0.0  # brief highlight after a weapon change
var _time := 0.0
var _reloading := false
var _reload_p := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 1.0
	anchor_right = 1.0
	anchor_top = 1.0
	anchor_bottom = 1.0
	_layout()


func bind(p_combat: Object, p_icons: WeaponIcons) -> void:
	combat = p_combat
	icons = p_icons
	if combat == null:
		return
	if combat.has_signal("fired") and not combat.is_connected("fired", _on_fired):
		combat.connect("fired", _on_fired)
	if combat.has_signal("dry_fire") and not combat.is_connected("dry_fire", _on_dry_fire):
		combat.connect("dry_fire", _on_dry_fire)
	var inv: WeaponInventory = combat.inventory
	if inv:
		if not inv.equipped_changed.is_connected(_on_equipped):
			inv.equipped_changed.connect(_on_equipped)
		if not inv.ammo_changed.is_connected(_on_ammo):
			inv.ammo_changed.connect(_on_ammo)


## Panel height at design scale (1080p).
func design_height() -> float:
	return PAD + 24.0 + 6.0 + ICON_SIZE.y + 10.0 + 26.0 + PAD


func _layout() -> void:
	var s := CombatUIStyle.ui_scale(self)
	var w := PANEL_W * s
	var h := design_height() * s
	offset_right = -MARGIN.x * s
	offset_left = offset_right - w
	offset_bottom = -MARGIN.y * s
	offset_top = offset_bottom - h


func _on_fired(_wid: StringName) -> void:
	_pulse = 1.0


func _on_dry_fire(_wid: StringName) -> void:
	_dry = 1.0


func _on_equipped(id: StringName) -> void:
	if id != &"" and id != _id:
		_shown = 0.0
		_swap = 1.0


func _on_ammo(id: StringName, mag: int, reserve: int) -> void:
	if id == _id and mag < _mag:
		_pulse = 1.0
	if id == _id:
		_mag = mag
		_reserve = reserve


func _process(delta: float) -> void:
	_layout()
	_time += delta
	var armed := false
	if combat != null:
		var inv: WeaponInventory = combat.inventory
		var st: String = combat.state
		var data: WeaponData = inv.equipped_data() if inv else null
		armed = data != null and st != "unarmed"
		if data != null:
			if data.id != _id:
				_id = data.id
				_data = data
				_shown = 0.0
				_swap = 1.0
			_mag = inv.mag(_id)
			_reserve = inv.reserve(_id)
		_reloading = st == "reloading"
		_reload_p = clampf(float(combat.reload_progress), 0.0, 1.0) if _reloading else 0.0
	if armed:
		_shown = minf(1.0, _shown + delta / SLIDE_TIME)
	else:
		_shown = maxf(0.0, _shown - delta / (SLIDE_TIME * 0.7))
	_pulse = maxf(0.0, _pulse - delta * 6.0)
	_dry = maxf(0.0, _dry - delta * 3.0)
	_swap = maxf(0.0, _swap - delta * 1.5)
	visible = _shown > 0.0 and _data != null
	if visible:
		queue_redraw()


func _draw() -> void:
	if _data == null:
		return
	var s := CombatUIStyle.ui_scale(self)
	var t := ease(_shown, -2.4)  # ease-in-out
	var slide := (1.0 - t) * (size.x * 0.5 + MARGIN.x * s)
	draw_set_transform(Vector2(slide, 0))
	var alpha := t
	var f := CombatUIStyle.font()
	var fb := CombatUIStyle.bold()
	var pad := PAD * s

	# Panel.
	var sb := CombatUIStyle.panel_style(s)
	sb.bg_color.a *= alpha
	sb.border_color = Color(CombatUIStyle.ACCENT, 0.5 * _swap * alpha) if _swap > 0.0 else Color(sb.border_color, sb.border_color.a * alpha)
	draw_style_box(sb, Rect2(Vector2.ZERO, size))

	var empty_all := _mag == 0 and _reserve == 0
	var low := _mag <= int(ceil(_data.magazine_size * LOW_FRACTION))

	# Row 1: name (left) + fire mode (right).
	var mode := _data.fire_mode_name()
	var mode_sz := CombatUIStyle.font_px(13, s)
	var mode_w := f.get_string_size(mode, HORIZONTAL_ALIGNMENT_LEFT, -1, mode_sz).x
	var y1 := pad + 18.0 * s
	CombatUIStyle.text(self, f, Vector2(size.x - pad - mode_w, y1), mode, mode_sz,
		Color(CombatUIStyle.ACCENT, 0.95 * alpha), HORIZONTAL_ALIGNMENT_LEFT, -1, s)
	var name_max := size.x - pad * 2.0 - mode_w - 12.0 * s
	var name_sz := CombatUIStyle.fit_size(fb, _data.display_name, CombatUIStyle.font_px(18, s), name_max)
	CombatUIStyle.text(self, fb, Vector2(pad, y1), _data.display_name, name_sz,
		Color(CombatUIStyle.TEXT, alpha), HORIZONTAL_ALIGNMENT_LEFT, -1, 1.5 * s)
	# Category, small, under the name.
	var cat_sz := CombatUIStyle.font_px(12, s, 10)
	var y_cat := y1 + 17.0 * s
	CombatUIStyle.text(self, f, Vector2(pad, y_cat), _data.category_name().to_upper(), cat_sz,
		Color(CombatUIStyle.TEXT_DIM, 0.7 * alpha), HORIZONTAL_ALIGNMENT_LEFT, -1, 0.0)

	# Row 2: icon (left) + ammo numbers (right).
	var row2 := pad + 30.0 * s
	var icon_r := Rect2(Vector2(pad - 4.0 * s, row2), ICON_SIZE * s)
	if icons:
		var tex := icons.get_icon(_id)
		CombatUIStyle.draw_fit(self, tex, icon_r, Color(1, 1, 1, alpha * (0.55 if empty_all else 1.0)))

	var mag_col := CombatUIStyle.TEXT
	if empty_all:
		mag_col = CombatUIStyle.DANGER
	elif low:
		mag_col = CombatUIStyle.ACCENT_HOT
	if _dry > 0.0:
		mag_col = mag_col.lerp(CombatUIStyle.DANGER, _dry)
	if _pulse > 0.0:
		mag_col = mag_col.lerp(Color(1, 1, 0.9), _pulse * 0.5)
	if _reloading:
		mag_col = Color(mag_col, 0.45)
	mag_col.a *= alpha

	var big_sz := CombatUIStyle.font_px(50, s)
	var res_sz := CombatUIStyle.font_px(22, s)
	var res_txt := "/ %d" % _reserve
	var res_w := f.get_string_size(res_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, res_sz).x
	var mag_txt := "%d" % _mag
	var mag_w := fb.get_string_size(mag_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, big_sz).x
	var base_y := row2 + ICON_SIZE.y * s - 6.0 * s
	var res_x := size.x - pad - res_w
	var res_col := CombatUIStyle.TEXT_DIM if _reserve > 0 else CombatUIStyle.DANGER
	CombatUIStyle.text(self, f, Vector2(res_x, base_y), res_txt, res_sz, Color(res_col, 0.9 * alpha),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 1.5 * s)
	# Magazine count pulses around its baseline-right corner.
	var shake := sin(_time * 70.0) * 4.0 * s * _dry
	var anchor := Vector2(res_x - 8.0 * s + shake, base_y)
	var k := 1.0 + 0.14 * ease(_pulse, 0.5)
	draw_set_transform(Vector2(slide, 0) + anchor * (1.0 - k), 0.0, Vector2(k, k))
	CombatUIStyle.text(self, fb, anchor - Vector2(mag_w, 0), mag_txt, big_sz, mag_col,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 2.0 * s)
	draw_set_transform(Vector2(slide, 0))

	# Row 3: status / pips / magazine bar.
	var row3 := row2 + ICON_SIZE.y * s + 10.0 * s
	var bar_w := size.x - pad * 2.0
	var small := CombatUIStyle.font_px(13, s)
	if _reloading:
		var label := "Dolduruluyor…"
		CombatUIStyle.text(self, f, Vector2(pad, row3 + 12.0 * s), label, small,
			Color(CombatUIStyle.ACCENT, alpha), HORIZONTAL_ALIGNMENT_LEFT, -1, s)
		var pct := "%d%%" % roundi(_reload_p * 100.0)
		CombatUIStyle.text(self, f, Vector2(pad, row3 + 12.0 * s), pct, small,
			Color(CombatUIStyle.TEXT_DIM, alpha), HORIZONTAL_ALIGNMENT_RIGHT, bar_w, s)
		CombatUIStyle.bar(self, Rect2(pad, row3 + 18.0 * s, bar_w, maxf(3.0, 5.0 * s)), _reload_p,
			Color(CombatUIStyle.ACCENT, alpha), Color(CombatUIStyle.BAR_BG, CombatUIStyle.BAR_BG.a * alpha))
	elif empty_all:
		var blink := 0.65 + 0.35 * sin(_time * 6.0)
		CombatUIStyle.text(self, fb, Vector2(pad, row3 + 18.0 * s), "Mühimmat yok", CombatUIStyle.font_px(16, s),
			Color(CombatUIStyle.DANGER, alpha * blink), HORIZONTAL_ALIGNMENT_CENTER, bar_w, s)
	else:
		if _mag == 0:
			CombatUIStyle.text(self, f, Vector2(pad, row3 + 9.0 * s), "Şarjör boş", small,
				Color(CombatUIStyle.ACCENT_HOT, alpha), HORIZONTAL_ALIGNMENT_RIGHT, bar_w, s)
		if _data.magazine_size <= PIP_MAX:
			_draw_pips(Rect2(pad, row3 + 4.0 * s, bar_w, 18.0 * s), s, alpha, low)
		else:
			var fill := CombatUIStyle.ACCENT_HOT if low else Color(0.92, 0.93, 0.95)
			CombatUIStyle.bar(self, Rect2(pad, row3 + 16.0 * s, bar_w, maxf(3.0, 4.0 * s)),
				float(_mag) / float(_data.magazine_size), Color(fill, 0.9 * alpha),
				Color(CombatUIStyle.BAR_BG, CombatUIStyle.BAR_BG.a * alpha))
	draw_set_transform(Vector2.ZERO)


## One small "cartridge" per round, loaded rounds bright, spent ones hollow.
func _draw_pips(r: Rect2, s: float, alpha: float, low: bool) -> void:
	var n := _data.magazine_size
	var pw := 8.0 * s
	var gap := 5.0 * s
	var x0 := r.position.x
	var ph := r.size.y
	var fill := CombatUIStyle.ACCENT_HOT if low else Color(0.95, 0.9, 0.75)
	for i in n:
		var pr := Rect2(x0 + i * (pw + gap), r.position.y, pw, ph)
		var sb := StyleBoxFlat.new()
		sb.anti_aliasing = true
		sb.corner_radius_top_left = roundi(pw * 0.5)
		sb.corner_radius_top_right = roundi(pw * 0.5)
		sb.corner_radius_bottom_left = roundi(1.5 * s)
		sb.corner_radius_bottom_right = roundi(1.5 * s)
		if i < _mag:
			sb.bg_color = Color(fill, alpha)
		else:
			sb.bg_color = Color(1, 1, 1, 0.06 * alpha)
			sb.border_color = Color(1, 1, 1, 0.3 * alpha)
			sb.set_border_width_all(maxi(1, roundi(s)))
		draw_style_box(sb, pr)
