extends Node
## Global graphics / gameplay settings (autoload "GameSettings").
##
## A quality preset fills the individual graphics settings (texture, shadow,
## view distance, anti-aliasing, anisotropy, render scale, ambient light,
## effects); each can then be changed on its own in the pause menu (GRAFİK).
## Every setting is applied to the real Viewport / RenderingServer / light /
## environment / camera / DisplayServer state. Settings are stored in
## user://settings.cfg (ConfigFile) and loaded at start.
##
## The active renderer is detected so Forward+ only effects (SSR, SSIL, TAA,
## volumetric fog) are never enabled on the Mobile / Compatibility renderers.
##
## Safe start: `--safe-graphics` resets to defaults (windowed 1600×900) and
## saves them. Test runs (--autotest, --weapontest, --bridgetest, --menutest)
## ignore the saved file so they always start from the same state.
## Run with the Mobile renderer:  godot --rendering-method mobile

signal quality_changed(preset: int)
signal settings_applied

enum Quality { LOW, MEDIUM, HIGH, ULTRA, MAX }

const QUALITY_NAMES := ["Düşük", "Orta", "Yüksek", "Ultra", "Maksimum"]
const SETTINGS_PATH := "user://settings.cfg"

# Option lists (index = stored value). Names are shown in the menu.
const TEXTURE_NAMES := ["Düşük", "Orta", "Yüksek", "Ultra"]
const TEXTURE_MIP_BIAS := [1.0, 0.5, 0.0, -0.25]
const SHADOW_NAMES := ["Kapalı", "Düşük", "Orta", "Yüksek", "Ultra", "Maksimum"]
const VIEW_NAMES := ["Yakın", "Orta", "Uzak", "Çok uzak"]
const VIEW_FAR := [900.0, 1500.0, 2200.0, 3000.0]
const VIEW_LOD := [4.0, 2.0, 1.5, 0.9]
const VIEW_STREAM := [[700.0, 900.0], [950.0, 1250.0], [1200.0, 1500.0], [1500.0, 1900.0]]
const AA_NAMES := ["Kapalı", "FXAA", "MSAA 2x + FXAA", "MSAA 4x", "TAA", "MSAA 2x + TAA", "MSAA 4x + TAA"]
const ANISO_NAMES := ["Kapalı", "2x", "4x", "8x", "16x"]
const RENDER_SCALES := [0.5, 0.67, 0.75, 0.85, 1.0]
const AMBIENT_NAMES := ["Kapalı", "SSAO", "SSAO + SSIL", "Ultra"]
const EFFECT_NAMES := ["Düşük", "Orta", "Yüksek", "Ultra"]
const WINDOW_NAMES := ["Pencereli", "Kenarlıksız pencere", "Tam ekran"]
const FPS_LIMITS := [30, 60, 90, 120, 0]
const RESOLUTIONS := [Vector2i(1280, 720), Vector2i(1366, 768), Vector2i(1600, 900), Vector2i(1920, 1080),
	Vector2i(2560, 1440), Vector2i(3840, 2160)]
const SAFE_DISPLAY := {"window_mode": 0, "resolution": Vector2i(1600, 900), "vsync": true, "fps_limit": 4}

## Desktop Forward+ starts at the top preset; the in-game key cycles down.
var quality: int = Quality.MAX
## true once a single setting differs from the preset ("Özel").
var custom := false
var mouse_sensitivity := 0.0025
var invert_y := false
var show_fps := true

## Individual graphics settings (indices into the option lists above).
var gfx := {}
## Display settings: window_mode, resolution (Vector2i), vsync, fps_limit.
var display := SAFE_DISPLAY.duplicate()

var _environment: Environment
var _sun: DirectionalLight3D
var _camera_attributes: CameraAttributesPractical
var _camera: Camera3D


func _ready() -> void:
	if is_mobile_renderer() or renderer_name() == "gl_compatibility":
		quality = Quality.MEDIUM
	elif has_cli_flag("--autotest"):
		# The smoke test times movement in real seconds; keep its frame rate
		# usable on software rendering.
		quality = Quality.HIGH
	gfx = preset_values(quality)
	var from_file := false
	var cli_quality := _cli_value("--quality")
	if cli_quality != "":
		quality = clampi(int(cli_quality), 0, Quality.MAX)
		gfx = preset_values(quality)
	elif has_cli_flag("--safe-graphics"):
		reset_defaults()
		save_settings()
		from_file = true
	elif not _is_test_run():
		from_file = load_settings()
	if from_file:
		apply_display()
	else:
		# No saved settings (first start / tests): keep the project's window
		# (and any --resolution) as it is.
		Engine.max_fps = FPS_LIMITS[int(display.fps_limit)]


func _is_test_run() -> bool:
	for f in ["--autotest", "--weapontest", "--bridgetest", "--menutest"]:
		if has_cli_flag(f):
			return true
	return false


func renderer_name() -> String:
	return RenderingServer.get_current_rendering_method()


func is_forward_plus() -> bool:
	return renderer_name() == "forward_plus"


func is_mobile_renderer() -> bool:
	return renderer_name() == "mobile"


## Environment owners call this so presets can be applied to them.
func register_environment(env: Environment, sun: DirectionalLight3D, cam_attr: CameraAttributesPractical = null) -> void:
	_environment = env
	_sun = sun
	_camera_attributes = cam_attr
	apply_quality()


## The gameplay camera (view distance).
func register_camera(cam: Camera3D) -> void:
	_camera = cam
	_apply_view_distance()


func cycle_quality() -> void:
	set_preset((quality + 1) % QUALITY_NAMES.size())
	apply_quality()
	save_settings()


# --- Presets ---------------------------------------------------------------------

## Individual settings of a preset (the original preset table).
func preset_values(q: int) -> Dictionary:
	q = clampi(q, 0, Quality.MAX)
	return {
		"texture": [0, 1, 2, 3, 3][q],
		"shadows": q + 1,
		"view": [0, 1, 2, 3, 3][q],
		"aa": [1, 1, 2, 5, 6][q],
		"aniso": [1, 2, 3, 4, 4][q],
		"render_scale": [2, 4, 4, 4, 4][q],
		"ambient": [0, 1, 2, 3, 3][q],
		"effects": [0, 1, 2, 2, 3][q],
	}


func set_preset(q: int) -> void:
	quality = clampi(q, 0, Quality.MAX)
	gfx = preset_values(quality)
	custom = false


## Changes one graphics setting (not applied until apply_quality()).
func set_value(key: String, value: int) -> void:
	gfx[key] = value
	custom = gfx != preset_values(quality)


func default_quality() -> int:
	if is_mobile_renderer() or renderer_name() == "gl_compatibility":
		return Quality.MEDIUM
	return Quality.MAX


func reset_defaults() -> void:
	set_preset(default_quality())
	display = SAFE_DISPLAY.duplicate()


# --- Persistence -----------------------------------------------------------------

func save_settings() -> bool:
	var cf := ConfigFile.new()
	cf.set_value("graphics", "preset", quality)
	cf.set_value("graphics", "custom", custom)
	for k in gfx:
		cf.set_value("graphics", k, gfx[k])
	for k in display:
		cf.set_value("display", k, display[k])
	cf.set_value("controls", "mouse_sensitivity", mouse_sensitivity)
	cf.set_value("controls", "invert_y", invert_y)
	return cf.save(SETTINGS_PATH) == OK


func load_settings() -> bool:
	var cf := ConfigFile.new()
	if cf.load(SETTINGS_PATH) != OK:
		return false
	set_preset(int(cf.get_value("graphics", "preset", quality)))
	for k in gfx.keys():
		gfx[k] = int(cf.get_value("graphics", k, gfx[k]))
	custom = gfx != preset_values(quality)
	for k in display.keys():
		display[k] = cf.get_value("display", k, display[k])
	mouse_sensitivity = float(cf.get_value("controls", "mouse_sensitivity", mouse_sensitivity))
	invert_y = bool(cf.get_value("controls", "invert_y", invert_y))
	return true


# --- Display ---------------------------------------------------------------------

func apply_display() -> void:
	if DisplayServer.get_name() == "headless":
		Engine.max_fps = FPS_LIMITS[clampi(int(display.fps_limit), 0, FPS_LIMITS.size() - 1)]
		return
	var mode: int = clampi(int(display.window_mode), 0, 2)
	match mode:
		0:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, false)
			var res: Vector2i = display.resolution
			var screen := DisplayServer.screen_get_usable_rect(DisplayServer.window_get_current_screen())
			res = Vector2i(mini(res.x, screen.size.x), mini(res.y, screen.size.y))
			DisplayServer.window_set_size(res)
			DisplayServer.window_set_position(screen.position + (screen.size - res) / 2)
		1:
			# Borderless window covering the screen (no mode switch).
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		2:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if display.vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = FPS_LIMITS[clampi(int(display.fps_limit), 0, FPS_LIMITS.size() - 1)]


# --- Graphics --------------------------------------------------------------------

func apply_quality() -> void:
	var fplus := is_forward_plus()
	var vp := get_viewport()
	var rs := RenderingServer
	var g := gfx

	# Anti-aliasing. TAA is Forward+ only (falls back to FXAA).
	var aa: int = g.aa
	if not fplus and aa >= 4:
		aa = [1, 2, 3][aa - 4]
	vp.msaa_3d = [Viewport.MSAA_DISABLED, Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X,
		Viewport.MSAA_DISABLED, Viewport.MSAA_2X, Viewport.MSAA_4X][aa]
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if aa in [1, 2] else Viewport.SCREEN_SPACE_AA_DISABLED
	vp.use_taa = aa >= 4

	# Render scale (FSR 1.0 upscaling below 100 % where supported).
	var scale: float = RENDER_SCALES[clampi(g.render_scale, 0, RENDER_SCALES.size() - 1)]
	vp.scaling_3d_scale = scale
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if scale < 0.99 and renderer_name() != "gl_compatibility" \
		else Viewport.SCALING_3D_MODE_BILINEAR

	# Textures: mipmap bias (sharpness / bandwidth) and anisotropic filtering.
	vp.texture_mipmap_bias = TEXTURE_MIP_BIAS[clampi(g.texture, 0, 3)]
	vp.anisotropic_filtering_level = [Viewport.ANISOTROPY_DISABLED, Viewport.ANISOTROPY_2X, Viewport.ANISOTROPY_4X,
		Viewport.ANISOTROPY_8X, Viewport.ANISOTROPY_16X][clampi(g.aniso, 0, 4)]
	vp.use_debanding = g.effects >= 2

	_apply_view_distance()

	var amb: int = g.ambient
	var fx: int = g.effects
	if _environment:
		var env := _environment
		env.ssao_enabled = amb >= 1 and fplus
		env.ssil_enabled = amb >= 2 and fplus
		env.ssr_enabled = fx >= 2 and fplus and not has_cli_flag("--no-ssr")
		env.ssr_max_steps = [32, 48, 64, 128][fx]
		# Real-time GI (SDFGI) is opt-in (--sdfgi): on the dense OpenStreetMap
		# streets it mostly adds occlusion and left the alleys far too dark
		# in testing; SSIL + SSAO give the bounce light instead.
		env.sdfgi_enabled = fplus and has_cli_flag("--sdfgi")
		env.glow_enabled = fx >= 1
		env.volumetric_fog_enabled = fx >= 2 and fplus
		if fplus:
			var aq: int = [0, 2, 3, 4][amb]
			rs.environment_set_ssao_quality([rs.ENV_SSAO_QUALITY_VERY_LOW, rs.ENV_SSAO_QUALITY_LOW, rs.ENV_SSAO_QUALITY_MEDIUM,
				rs.ENV_SSAO_QUALITY_HIGH, rs.ENV_SSAO_QUALITY_ULTRA][aq], amb < 3, 0.5, 2, 50.0, 300.0)
			rs.environment_set_ssil_quality([rs.ENV_SSIL_QUALITY_VERY_LOW, rs.ENV_SSIL_QUALITY_LOW, rs.ENV_SSIL_QUALITY_MEDIUM,
				rs.ENV_SSIL_QUALITY_HIGH, rs.ENV_SSIL_QUALITY_ULTRA][aq], amb < 3, 0.5, 4, 50.0, 300.0)
			rs.environment_set_sdfgi_ray_count(rs.ENV_SDFGI_RAY_COUNT_128 if fx == 3 else rs.ENV_SDFGI_RAY_COUNT_64)
			rs.environment_set_sdfgi_frames_to_converge(rs.ENV_SDFGI_CONVERGE_IN_15_FRAMES if fx == 3 else rs.ENV_SDFGI_CONVERGE_IN_25_FRAMES)
			rs.environment_set_volumetric_fog_volume_size(192 if fx == 3 else 128, 128 if fx == 3 else 64)
			rs.environment_set_volumetric_fog_filter_active(true)
			rs.environment_glow_set_use_bicubic_upscale(fx >= 2)
		rs.screen_space_roughness_limiter_set_active(fx >= 2, 0.25, 0.18)
		env.ssao_radius = 1.2
		env.ssao_intensity = 1.6
		quality_changed_environment(env, fx)

	# Shadows: 0 off, 1..5 = the original Low..Max shadow setups.
	var sh: int = clampi(g.shadows, 0, 5)
	if _sun:
		_sun.shadow_enabled = sh > 0
		if sh > 0:
			var s := sh - 1
			_sun.directional_shadow_max_distance = [80.0, 140.0, 220.0, 360.0, 500.0][s]
			_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if s == 0 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
			_sun.directional_shadow_split_1 = 0.06
			_sun.directional_shadow_split_2 = 0.18
			_sun.directional_shadow_split_3 = 0.45
			# Contact-hardening soft shadows (PCSS): sharp at the base of a wall,
			# softer further away, like a real sun disc (~0.5°).
			_sun.light_angular_distance = 0.0 if s <= 1 else 0.55
			rs.directional_shadow_atlas_set_size([2048, 4096, 8192, 8192, 16384][s], s < 4)
			rs.directional_soft_shadow_filter_set_quality([rs.SHADOW_QUALITY_SOFT_VERY_LOW, rs.SHADOW_QUALITY_SOFT_LOW,
				rs.SHADOW_QUALITY_SOFT_MEDIUM, rs.SHADOW_QUALITY_SOFT_HIGH, rs.SHADOW_QUALITY_SOFT_ULTRA][s])
			rs.positional_soft_shadow_filter_set_quality([rs.SHADOW_QUALITY_SOFT_VERY_LOW, rs.SHADOW_QUALITY_SOFT_LOW,
				rs.SHADOW_QUALITY_SOFT_MEDIUM, rs.SHADOW_QUALITY_SOFT_HIGH, rs.SHADOW_QUALITY_SOFT_HIGH][s])
	# Lamp / spot shadows follow the shadow setting (atlas size).
	vp.positional_shadow_atlas_size = [0, 1024, 2048, 4096, 4096, 8192][sh]
	quality_changed.emit(quality)
	settings_applied.emit()


func _apply_view_distance() -> void:
	var v: int = clampi(gfx.get("view", 3), 0, 3)
	get_viewport().mesh_lod_threshold = VIEW_LOD[v]
	if is_instance_valid(_camera):
		_camera.far = VIEW_FAR[v]
	var wm := get_node_or_null("/root/WorldManager")
	if wm:
		wm.load_distance = VIEW_STREAM[v][0]
		wm.unload_distance = VIEW_STREAM[v][1]


## Camera effects that only the top effect level gets (distant depth of field).
func quality_changed_environment(env: Environment, fx: int) -> void:
	if _camera_attributes:
		# Auto exposure washed out the sunny harbour views in testing; it stays
		# available (--auto-exposure) but off by default.
		_camera_attributes.auto_exposure_enabled = fx >= 3 and has_cli_flag("--auto-exposure")
		_camera_attributes.dof_blur_far_enabled = fx == 3
	env.glow_bloom = 0.04


func _cli_value(flag: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(flag + "="):
			return arg.get_slice("=", 1)
	return ""


func has_cli_flag(flag: String) -> bool:
	return flag in OS.get_cmdline_user_args()
