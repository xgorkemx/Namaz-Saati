class_name HUD
extends CanvasLayer
## Turkish in-game HUD: region banner, interaction hint, speedometer,
## notifications, controls help (F1), debug overlay (F3) and pause menu.

var _region_banner: Label
var _region_sub: Label
var _banner_box: VBoxContainer
var _hint: Label
var _toast: Label
var _speedo: PanelContainer
var _speed_label: Label
var _gear_label: Label
var _rpm_bar: ProgressBar
var _health_bar: ProgressBar
var _help: PanelContainer
var _debug: Label
var _pause: Control
var _vehicle: VehicleController
var _tween_banner: Tween
var _tween_toast: Tween


func _ready() -> void:
	layer = 10
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_banner_box = VBoxContainer.new()
	_banner_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner_box.position = Vector2(-300, 60)
	_banner_box.custom_minimum_size = Vector2(600, 0)
	_banner_box.modulate.a = 0.0
	root.add_child(_banner_box)
	_region_banner = _label(40, Color(1, 0.97, 0.9))
	_region_sub = _label(18, Color(0.85, 0.85, 0.85))
	_banner_box.add_child(_region_banner)
	_banner_box.add_child(_region_sub)

	_hint = _label(20, Color.WHITE)
	_hint.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_hint.position = Vector2(-300, -150)
	_hint.custom_minimum_size = Vector2(600, 30)
	root.add_child(_hint)

	_toast = _label(18, Color(0.95, 0.95, 0.75))
	_toast.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_toast.position = Vector2(-460, 24)
	_toast.custom_minimum_size = Vector2(440, 30)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	root.add_child(_toast)

	_build_speedo(root)
	_build_help(root)

	_debug = _label(14, Color(0.7, 1.0, 0.7))
	_debug.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_debug.position = Vector2(16, 16)
	_debug.visible = false
	root.add_child(_debug)

	_build_pause(root)

	var hint_small := _label(14, Color(1, 1, 1, 0.55))
	hint_small.text = "F1: Kontroller"
	hint_small.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hint_small.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hint_small.position = Vector2(16, -32)
	root.add_child(hint_small)


func _label(size: int, color: Color) -> Label:
	var l := Label.new()
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _panel_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.05, 0.07, 0.62)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(14)
	return sb


func _build_speedo(root: Control) -> void:
	_speedo = PanelContainer.new()
	_speedo.add_theme_stylebox_override("panel", _panel_style())
	_speedo.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_speedo.position = Vector2(-260, -170)
	_speedo.custom_minimum_size = Vector2(230, 140)
	_speedo.visible = false
	root.add_child(_speedo)
	var v := VBoxContainer.new()
	_speedo.add_child(v)
	var row := HBoxContainer.new()
	v.add_child(row)
	_speed_label = _label(44, Color.WHITE)
	_speed_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_speed_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_speed_label)
	_gear_label = _label(30, Color(1, 0.8, 0.35))
	row.add_child(_gear_label)
	var unit := _label(14, Color(0.8, 0.8, 0.8))
	unit.text = "km/sa"
	unit.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(unit)
	_rpm_bar = _bar(Color(1, 0.55, 0.15))
	v.add_child(_rpm_bar)
	_health_bar = _bar(Color(0.35, 0.85, 0.45))
	v.add_child(_health_bar)


func _bar(color: Color) -> ProgressBar:
	var b := ProgressBar.new()
	b.show_percentage = false
	b.custom_minimum_size = Vector2(200, 8)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(3)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.12)
	bg.set_corner_radius_all(3)
	b.add_theme_stylebox_override("fill", fill)
	b.add_theme_stylebox_override("background", bg)
	return b


func _build_help(root: Control) -> void:
	_help = PanelContainer.new()
	_help.add_theme_stylebox_override("panel", _panel_style())
	_help.position = Vector2(16, 120)
	_help.visible = false
	root.add_child(_help)
	var l := _label(15, Color(0.95, 0.95, 0.95))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	l.text = """YAYA
  W A S D / Sol çubuk ...... Hareket
  Shift / A ................ Koş (sprint)
  Alt ...................... Yürü
  Space / X ................ Zıpla
  C / Ctrl / B ............. Çömel
  Sol tık / RT ............. Ateş (silahsızken yumruk)
SİLAH
  Sağ tık / LT ............. Nişan al (dürbünlü tüfekte dürbün)
  R / RB ................... Şarjör değiştir
  Tab / LB (basılı) ........ Silah çarkı (fareyle seç, bırak)
  1-5 ...................... Kategori: tabanca, makineli, tüfek, pompalı, keskin
  ` / 0 / D-pad aşağı ...... Silahı kılıfına koy
  X / D-pad sol ............ Omuz değiştir,  B: Atış modu
  Fare / Sağ çubuk ......... Kamera,  Tekerlek: yakınlaştır
  V ........................ Arkaya bak
ARAÇ
  F / Y .................... Araca bin / Araçtan in
  W ........................ Gaz
  S ........................ Fren / Geri vites
  A / D .................... Sola / Sağa dön
  Space .................... El freni
  C ........................ Kamera değiştir (yakın, uzak, kaput)
  E ........................ Farları aç / kapat
  R ........................ Motoru çalıştır / durdur
  Q ........................ Korna
SİSTEM
  Esc: Duraklat   F5: Hızlı kayıt   F9: Hızlı yükle
  F8: Grafik kalitesi   F6: Hava (kuru/yağmur/ıslak)   F7: Ezan   F3: Hata ayıklama   F1: Bu panel
  T: Saati 1 saat ilerlet   N: Gün döngüsünü başlat/durdur"""
	_help.add_child(l)


func _build_pause(root: Control) -> void:
	_pause = ColorRect.new()
	(_pause as ColorRect).color = Color(0, 0, 0, 0.55)
	_pause.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pause.visible = false
	root.add_child(_pause)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.position = Vector2(-160, -120)
	box.custom_minimum_size = Vector2(320, 0)
	box.add_theme_constant_override("separation", 10)
	_pause.add_child(box)
	var title := _label(36, Color.WHITE)
	title.text = "DURAKLATILDI"
	box.add_child(title)
	for item in [["Devam et", "resume"], ["Hızlı kayıt (F5)", "save"], ["Hızlı yükle (F9)", "load"], ["Grafik kalitesi (F8)", "quality"], ["Çıkış", "quit"]]:
		var b := Button.new()
		b.text = item[0]
		b.custom_minimum_size = Vector2(320, 42)
		b.pressed.connect(_on_pause_button.bind(item[1]))
		box.add_child(b)


signal pause_action(action: String)


func _on_pause_button(action: String) -> void:
	pause_action.emit(action)


# --- Public API -------------------------------------------------------------

func show_region(display_name: String, sub: String) -> void:
	_region_banner.text = display_name
	_region_sub.text = sub
	if _tween_banner:
		_tween_banner.kill()
	_tween_banner = create_tween()
	_tween_banner.tween_property(_banner_box, "modulate:a", 1.0, 0.6)
	_tween_banner.tween_interval(3.0)
	_tween_banner.tween_property(_banner_box, "modulate:a", 0.0, 1.0)


func set_hint(text: String) -> void:
	_hint.text = text


func notify(text: String) -> void:
	_toast.text = text
	_toast.modulate.a = 1.0
	if _tween_toast:
		_tween_toast.kill()
	_tween_toast = create_tween()
	_tween_toast.tween_interval(2.5)
	_tween_toast.tween_property(_toast, "modulate:a", 0.0, 0.8)


func set_vehicle(v: VehicleController) -> void:
	_vehicle = v
	_speedo.visible = v != null


func toggle_help() -> void:
	_help.visible = not _help.visible


func toggle_debug() -> void:
	_debug.visible = not _debug.visible


func set_paused(p: bool) -> void:
	_pause.visible = p


func _process(_delta: float) -> void:
	if _vehicle:
		_speed_label.text = "%d" % roundi(_vehicle.get_speed_kmh())
		var g := _vehicle.gear
		_gear_label.text = "R" if g < 0 else ("N" if g == 0 else str(g))
		_rpm_bar.value = inverse_lerp(0.0, _vehicle.spec.redline_rpm, _vehicle.rpm) * 100.0
		_health_bar.value = _vehicle.health / _vehicle.spec.max_health * 100.0
	if _debug.visible:
		var cam := get_viewport().get_camera_3d()
		var pos := cam.global_position if cam else Vector3.ZERO
		_debug.text = "FPS %d | çizim çağrısı %d | primitif %dk\nKamera (%.1f, %.1f, %.1f) | Bölge: %s\nKalite: %s | Renderer: %s" % [
			Engine.get_frames_per_second(),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
			pos.x, pos.y, pos.z, WorldManager.current_region_id,
			GameSettings.QUALITY_NAMES[GameSettings.quality],
			ProjectSettings.get_setting("rendering/renderer/rendering_method")]
