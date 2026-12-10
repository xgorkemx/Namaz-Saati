class_name GraphicsTab
extends Control
## GRAFİK tab of the pause menu. Edits a pending copy of GameSettings; "Uygula"
## applies it to the real Viewport / RenderingServer / DisplayServer state and
## saves user://settings.cfg. Display changes (window mode, resolution, V-Sync,
## FPS) must be confirmed within 15 s or they are reverted automatically.

signal status(text: String)

const CONFIRM_SECONDS := 15.0
const DESCRIPTIONS := {
	"window_mode": "Pencereli: seçilen çözünürlükte pencere. Kenarlıksız: masaüstü çözünürlüğünde, alt-tab dostu tam ekran. Tam ekran: özel (exclusive) tam ekran, en düşük gecikme.",
	"resolution": "Pencere boyutu. Kenarlıksız ve tam ekran modlarında masaüstü çözünürlüğü kullanılır.",
	"vsync": "Dikey eşitleme: ekran yırtılmasını önler, kare hızını monitörün yenileme hızına bağlar.",
	"fps_limit": "Saniyedeki kare sayısı üst sınırı (Engine.max_fps). Isınmayı ve güç tüketimini azaltır.",
	"preset": "Aşağıdaki tüm grafik ayarlarını tek seferde ayarlar. Tek bir ayar değişirse 'Özel' olur.",
	"texture": "Doku keskinliği (mipmap sapması). Düşükte uzak dokular daha bulanık ama daha hızlıdır.",
	"shadows": "Güneş ve lamba gölgelerinin çözünürlüğü, mesafesi ve yumuşaklığı. Kapalı en hızlısıdır.",
	"view": "Kameranın görebildiği uzaklık, model detay (LOD) mesafesi ve bölgelerin yüklenme mesafesi.",
	"aa": "Kenar yumuşatma. FXAA ucuz, MSAA keskin, TAA (yalnızca Forward+) en pürüzsüzdür.",
	"aniso": "Eğik açıdan bakılan yol ve kaldırım dokularının netliği.",
	"render_scale": "3B sahnenin çizildiği çözünürlük oranı. %100 altında FSR ile ölçeklenir; büyük performans kazancı.",
	"ambient": "Ortam ışığı ve gölgelemesi: SSAO köşe gölgeleri, SSIL sekme ışığı. Ultra en kaliteli örneklemeyi kullanır.",
	"effects": "Parlama (glow), hacimsel sis, ekran-alanı yansımalar (SSR), renk bantlaşması giderme ve uzak alan bulanıklığı.",
}

var _q := 0
var _gfx := {}
var _display := {}
var _rows := {} # key -> {value: Label, row: PanelContainer, title: Label}
var _desc_title: Label
var _desc_text: Label
var _info: Label
var _pending_label: Label
var _confirm: Control
var _confirm_label: Label
var _confirm_left := 0.0
var _prev_display := {}
var _focus_key := "preset"


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 64)
	margin.add_theme_constant_override("margin_top", 150)
	margin.add_theme_constant_override("margin_bottom", 70)
	add_child(margin)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 32)
	margin.add_child(cols)

	# Left: the settings list.
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.6
	left.add_theme_constant_override("separation", 10)
	cols.add_child(left)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.add_theme_stylebox_override("panel", PauseMenu.panel_style(Color(0.03, 0.035, 0.05, 0.62)))
	left.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 2)
	scroll.add_child(list)

	_section(list, "EKRAN")
	_row(list, "window_mode", "Ekran modu")
	_row(list, "resolution", "Çözünürlük")
	_row(list, "vsync", "Dikey eşitleme (V-Sync)")
	_row(list, "fps_limit", "FPS sınırı")
	_section(list, "GRAFİK")
	_row(list, "preset", "Genel kalite")
	_row(list, "texture", "Doku kalitesi")
	_row(list, "shadows", "Gölge kalitesi")
	_row(list, "view", "Görüş mesafesi")
	_row(list, "aa", "Kenar yumuşatma")
	_row(list, "aniso", "Anizotropik filtreleme")
	_row(list, "render_scale", "Render ölçeği")
	_row(list, "ambient", "Ortam ışığı")
	_row(list, "effects", "Efekt kalitesi")

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	left.add_child(buttons)
	var apply := PauseMenu.action_button("Uygula", true)
	apply.name = "ApplyButton"
	apply.pressed.connect(apply_pending)
	buttons.add_child(apply)
	var revert := PauseMenu.action_button("Değişiklikleri geri al", false)
	revert.pressed.connect(refresh)
	buttons.add_child(revert)
	var defaults := PauseMenu.action_button("Varsayılanlara dön", false)
	defaults.name = "DefaultsButton"
	defaults.pressed.connect(reset_to_defaults)
	buttons.add_child(defaults)
	_pending_label = PauseMenu.label(15, PauseMenu.ACCENT)
	_pending_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pending_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_pending_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	buttons.add_child(_pending_label)

	# Right: description of the focused setting + live renderer info.
	var right := PanelContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_stylebox_override("panel", PauseMenu.panel_style(Color(0.03, 0.035, 0.05, 0.62), 28))
	cols.add_child(right)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 14)
	right.add_child(rv)
	_desc_title = PauseMenu.label(26, Color.WHITE, true)
	rv.add_child(_desc_title)
	rv.add_child(PauseMenu.divider())
	_desc_text = PauseMenu.label(17, Color(1, 1, 1, 0.78))
	_desc_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(_desc_text)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(spacer)
	rv.add_child(PauseMenu.divider())
	_info = PauseMenu.label(15, Color(1, 1, 1, 0.6))
	_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rv.add_child(_info)

	_build_confirm()
	refresh()
	_show_desc("preset")


func _section(parent: Control, title: String) -> void:
	var l := PauseMenu.label(14, Color(1, 1, 1, 0.45), true)
	l.text = title
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 22)
	m.add_theme_constant_override("margin_top", 14)
	m.add_theme_constant_override("margin_bottom", 4)
	m.add_child(l)
	parent.add_child(m)


func _row(parent: Control, key: String, title: String) -> void:
	var row := PanelContainer.new()
	row.name = "Row_" + key
	row.focus_mode = Control.FOCUS_ALL
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.custom_minimum_size.y = 46
	var normal := PauseMenu.row_style(false)
	var hot := PauseMenu.row_style(true)
	row.add_theme_stylebox_override("panel", normal)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	row.add_child(h)
	var t := PauseMenu.label(18, Color(1, 1, 1, 0.9))
	t.text = title
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(t)
	var prev := PauseMenu.arrow_button("‹")
	prev.pressed.connect(_step.bind(key, -1))
	h.add_child(prev)
	var v := PauseMenu.label(18, Color.WHITE, true)
	v.custom_minimum_size.x = 250
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	h.add_child(v)
	var next := PauseMenu.arrow_button("›")
	next.pressed.connect(_step.bind(key, 1))
	h.add_child(next)
	parent.add_child(row)
	_rows[key] = {"row": row, "value": v, "title": t, "prev": prev, "next": next}

	var set_hot := func(on: bool) -> void:
		row.add_theme_stylebox_override("panel", hot if on else normal)
		if on:
			_show_desc(key)
	row.mouse_entered.connect(set_hot.bind(true))
	row.mouse_exited.connect(func() -> void:
		if not row.has_focus():
			set_hot.call(false))
	row.focus_entered.connect(set_hot.bind(true))
	row.focus_exited.connect(set_hot.bind(false))
	row.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			row.grab_focus()
		elif e.is_action_pressed("ui_left"):
			_step(key, -1)
			row.accept_event()
		elif e.is_action_pressed("ui_right") or e.is_action_pressed("ui_accept"):
			_step(key, 1)
			row.accept_event())


# --- Values ----------------------------------------------------------------------

## Option names of a setting.
func _names(key: String) -> Array:
	match key:
		"window_mode": return GameSettings.WINDOW_NAMES
		"resolution":
			var out := []
			for r: Vector2i in _resolutions():
				out.append("%d × %d" % [r.x, r.y])
			return out
		"vsync": return ["Kapalı", "Açık"]
		"fps_limit": return ["30", "60", "90", "120", "Sınırsız"]
		"preset": return GameSettings.QUALITY_NAMES
		"texture": return GameSettings.TEXTURE_NAMES
		"shadows": return GameSettings.SHADOW_NAMES
		"view": return GameSettings.VIEW_NAMES
		"aa": return GameSettings.AA_NAMES
		"aniso": return GameSettings.ANISO_NAMES
		"render_scale":
			var out := []
			for s: float in GameSettings.RENDER_SCALES:
				out.append("%d%%" % roundi(s * 100.0))
			return out
		"ambient": return GameSettings.AMBIENT_NAMES
		"effects": return GameSettings.EFFECT_NAMES
	return []


func _resolutions() -> Array:
	var screen := DisplayServer.screen_get_size() if DisplayServer.get_name() != "headless" else Vector2i(3840, 2160)
	var out := []
	for r: Vector2i in GameSettings.RESOLUTIONS:
		if r.x <= screen.x and r.y <= screen.y:
			out.append(r)
	var cur: Vector2i = _display.get("resolution", Vector2i(1600, 900))
	if not cur in out:
		out.append(cur)
	if out.is_empty():
		out.append(Vector2i(1280, 720))
	return out


func value_of(key: String) -> int:
	match key:
		"window_mode": return int(_display.window_mode)
		"resolution": return _resolutions().find(_display.resolution)
		"vsync": return 1 if _display.vsync else 0
		"fps_limit": return int(_display.fps_limit)
		"preset": return _q
	return int(_gfx.get(key, 0))


## Sets a pending value (also used by the menu test).
func set_pending(key: String, v: int) -> void:
	var n := _names(key).size()
	v = posmod(v, n)
	match key:
		"window_mode": _display.window_mode = v
		"resolution": _display.resolution = _resolutions()[v]
		"vsync": _display.vsync = v == 1
		"fps_limit": _display.fps_limit = v
		"preset":
			_q = v
			_gfx = GameSettings.preset_values(v)
		_:
			# TAA is Forward+ only: skip those entries on other renderers.
			if key == "aa" and v >= 4 and not GameSettings.is_forward_plus():
				v = 0 if v > value_of("aa") else 3
			_gfx[key] = v
	_update_values()


func _step(key: String, dir: int) -> void:
	if key == "resolution" and int(_display.window_mode) != 0:
		return
	set_pending(key, value_of(key) + dir)
	_show_desc(key)


func is_pending() -> bool:
	return _q != GameSettings.quality or _gfx != GameSettings.gfx or _display != GameSettings.display


func _update_values() -> void:
	var custom := _gfx != GameSettings.preset_values(_q)
	for key: String in _rows:
		var r: Dictionary = _rows[key]
		var names := _names(key)
		var i := value_of(key)
		var text: String = names[i] if i >= 0 and i < names.size() else "?"
		if key == "preset" and custom:
			text = "Özel"
		var disabled := key == "resolution" and int(_display.window_mode) != 0
		if disabled:
			var s := DisplayServer.screen_get_size() if DisplayServer.get_name() != "headless" else Vector2i.ZERO
			text = "Masaüstü (%d × %d)" % [s.x, s.y]
		if key == "aa" and not GameSettings.is_forward_plus() and i >= 4:
			text += " (FXAA)"
		(r.value as Label).text = text
		(r.value as Label).modulate.a = 0.45 if disabled else 1.0
		(r.prev as Button).disabled = disabled
		(r.next as Button).disabled = disabled
	_pending_label.text = "● Uygulanmamış değişiklikler" if is_pending() else ""


## Reloads the pending copy from GameSettings (discarding edits).
func refresh() -> void:
	_q = GameSettings.quality
	_gfx = GameSettings.gfx.duplicate()
	_display = GameSettings.display.duplicate()
	_update_values()


func _show_desc(key: String) -> void:
	_focus_key = key
	var r: Dictionary = _rows.get(key, {})
	_desc_title.text = (r.title as Label).text if r else ""
	_desc_text.text = DESCRIPTIONS.get(key, "")


func _process(delta: float) -> void:
	if not is_visible_in_tree() and _confirm_left <= 0.0:
		return
	if _confirm_left > 0.0:
		_confirm_left -= delta
		_confirm_label.text = "Yeni ekran ayarları korunsun mu?\n%d saniye içinde onaylanmazsa eski ayarlara dönülecek." % ceili(_confirm_left)
		if _confirm_left <= 0.0:
			_revert_display()
	var vp := get_viewport()
	var win := DisplayServer.window_get_size() if DisplayServer.get_name() != "headless" else Vector2i(vp.get_visible_rect().size)
	var scale3d := vp.scaling_3d_scale
	_info.text = "Renderer: %s\nPencere: %d × %d · 3B çözünürlük: %d × %d\nFPS: %d · V-Sync: %s" % [
		_renderer_label(), win.x, win.y, int(win.x * scale3d), int(win.y * scale3d),
		Engine.get_frames_per_second(), "açık" if DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED else "kapalı"]


func _renderer_label() -> String:
	match GameSettings.renderer_name():
		"forward_plus": return "Forward+ (Vulkan/D3D12)"
		"mobile": return "Mobile"
		_: return "Compatibility (OpenGL)"


# --- Apply / defaults / confirm ----------------------------------------------------

func apply_pending() -> void:
	var display_changed: bool = _display != GameSettings.display
	# Only a window mode / resolution change can leave an unusable screen;
	# V-Sync and the FPS limit apply at once without a confirmation.
	var risky: bool = _display.window_mode != GameSettings.display.window_mode \
		or _display.resolution != GameSettings.display.resolution
	if risky:
		_prev_display = GameSettings.display.duplicate()
		_prev_display.vsync = _display.vsync
		_prev_display.fps_limit = _display.fps_limit
	GameSettings.quality = _q
	GameSettings.gfx = _gfx.duplicate()
	GameSettings.custom = _gfx != GameSettings.preset_values(_q)
	GameSettings.display = _display.duplicate()
	GameSettings.apply_quality()
	if display_changed:
		GameSettings.apply_display()
	if risky:
		_start_confirm()
		# Until "Koru" is pressed the file keeps the old display settings, so a
		# mode the monitor cannot show is not restored on the next start.
		GameSettings.display = _prev_display.duplicate()
		GameSettings.save_settings()
		GameSettings.display = _display.duplicate()
	else:
		GameSettings.save_settings()
	_update_values()
	status.emit("Grafik ayarları uygulandı ve kaydedildi")


func reset_to_defaults() -> void:
	_q = GameSettings.default_quality()
	_gfx = GameSettings.preset_values(_q)
	_display = GameSettings.SAFE_DISPLAY.duplicate()
	apply_pending()
	status.emit("Varsayılan ayarlara dönüldü")


func _build_confirm() -> void:
	_confirm = ColorRect.new()
	(_confirm as ColorRect).color = Color(0, 0, 0, 0.55)
	_confirm.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_confirm.visible = false
	add_child(_confirm)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", PauseMenu.panel_style(Color(0.05, 0.06, 0.08, 0.96), 30))
	p.set_anchors_preset(Control.PRESET_CENTER)
	p.offset_left = -280
	p.offset_right = 280
	p.offset_top = -110
	p.offset_bottom = 110
	p.grow_horizontal = Control.GROW_DIRECTION_BOTH
	p.grow_vertical = Control.GROW_DIRECTION_BOTH
	_confirm.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 18)
	p.add_child(v)
	_confirm_label = PauseMenu.label(19, Color.WHITE)
	_confirm_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_confirm_label)
	var h := HBoxContainer.new()
	h.alignment = BoxContainer.ALIGNMENT_CENTER
	h.add_theme_constant_override("separation", 14)
	v.add_child(h)
	var keep := PauseMenu.action_button("Koru", true)
	keep.pressed.connect(func() -> void:
		_confirm_left = 0.0
		_confirm.visible = false
		GameSettings.save_settings()
		status.emit("Ekran ayarları kaydedildi"))
	h.add_child(keep)
	var back := PauseMenu.action_button("Geri dön", false)
	back.pressed.connect(_revert_display)
	h.add_child(back)


func _start_confirm() -> void:
	_confirm_left = CONFIRM_SECONDS
	_confirm.visible = true


func confirm_pending() -> bool:
	return _confirm_left > 0.0


func _revert_display() -> void:
	_confirm_left = 0.0
	_confirm.visible = false
	if _prev_display.is_empty():
		return
	GameSettings.display = _prev_display.duplicate()
	GameSettings.apply_display()
	GameSettings.save_settings()
	_display = GameSettings.display.duplicate()
	_update_values()
	status.emit("Ekran ayarları geri alındı")
