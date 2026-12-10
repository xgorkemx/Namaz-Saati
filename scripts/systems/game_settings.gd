extends Node
## Global graphics / gameplay settings (autoload "GameSettings").
##
## Quality presets toggle the expensive environment and shadow features. The
## active renderer is detected so Forward+ only effects (SSR, SSIL, SDFGI,
## volumetric fog) are never enabled on the Mobile / Compatibility renderers.
##
## Run with the Mobile renderer:  godot --rendering-method mobile

signal quality_changed(preset: int)

enum Quality { LOW, MEDIUM, HIGH, ULTRA }

const QUALITY_NAMES := ["Düşük", "Orta", "Yüksek", "Ultra"]

var quality: int = Quality.HIGH
var mouse_sensitivity := 0.0025
var invert_y := false
var show_fps := true

var _environment: Environment
var _sun: DirectionalLight3D


func _ready() -> void:
	if is_mobile_renderer():
		quality = Quality.MEDIUM
	var cli_quality := _cli_value("--quality")
	if cli_quality != "":
		quality = clampi(int(cli_quality), 0, 3)


func renderer_name() -> String:
	return RenderingServer.get_current_rendering_method()


func is_forward_plus() -> bool:
	return renderer_name() == "forward_plus"


func is_mobile_renderer() -> bool:
	return renderer_name() == "mobile"


## Environment owners call this so presets can be applied to them.
func register_environment(env: Environment, sun: DirectionalLight3D) -> void:
	_environment = env
	_sun = sun
	apply_quality()


func cycle_quality() -> void:
	quality = (quality + 1) % 4
	apply_quality()


func apply_quality() -> void:
	var fplus := is_forward_plus()
	var vp := get_viewport()
	match quality:
		Quality.LOW:
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			vp.scaling_3d_scale = 0.75
		Quality.MEDIUM:
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			vp.scaling_3d_scale = 1.0
		_:
			vp.msaa_3d = Viewport.MSAA_2X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			vp.scaling_3d_scale = 1.0
	vp.mesh_lod_threshold = [4.0, 2.0, 1.5, 1.0][quality]

	if _environment:
		var env := _environment
		env.ssao_enabled = quality >= Quality.MEDIUM and fplus
		env.ssao_radius = 1.2
		env.ssao_intensity = 1.6
		env.ssil_enabled = quality >= Quality.HIGH and fplus
		env.ssr_enabled = quality >= Quality.HIGH and fplus
		# Real-time global illumination: costly, Ultra only.
		env.sdfgi_enabled = quality >= Quality.ULTRA and fplus
		env.glow_enabled = quality >= Quality.MEDIUM
		env.volumetric_fog_enabled = quality >= Quality.HIGH and fplus
	if _sun:
		_sun.shadow_enabled = true
		_sun.directional_shadow_max_distance = [80.0, 140.0, 220.0, 320.0][quality]
		_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if quality == Quality.LOW else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		RenderingServer.directional_shadow_atlas_set_size([2048, 4096, 8192, 8192][quality], true)
	quality_changed.emit(quality)


func _cli_value(flag: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(flag + "="):
			return arg.get_slice("=", 1)
	return ""


func has_cli_flag(flag: String) -> bool:
	return flag in OS.get_cmdline_user_args()
