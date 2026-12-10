extends Node
## Global graphics / gameplay settings (autoload "GameSettings").
##
## Quality presets toggle the expensive environment and shadow features. The
## active renderer is detected so Forward+ only effects (SSR, SSIL, SDFGI,
## volumetric fog) are never enabled on the Mobile / Compatibility renderers.
##
## Run with the Mobile renderer:  godot --rendering-method mobile

signal quality_changed(preset: int)

enum Quality { LOW, MEDIUM, HIGH, ULTRA, MAX }

const QUALITY_NAMES := ["Düşük", "Orta", "Yüksek", "Ultra", "Maksimum"]

## Desktop Forward+ starts at the top preset; the in-game key cycles down.
var quality: int = Quality.MAX
var mouse_sensitivity := 0.0025
var invert_y := false
var show_fps := true

var _environment: Environment
var _sun: DirectionalLight3D
var _camera_attributes: CameraAttributesPractical


func _ready() -> void:
	if is_mobile_renderer() or renderer_name() == "gl_compatibility":
		quality = Quality.MEDIUM
	elif has_cli_flag("--autotest"):
		# The smoke test times movement in real seconds; keep its frame rate
		# usable on software rendering.
		quality = Quality.HIGH
	var cli_quality := _cli_value("--quality")
	if cli_quality != "":
		quality = clampi(int(cli_quality), 0, Quality.MAX)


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


func cycle_quality() -> void:
	quality = (quality + 1) % QUALITY_NAMES.size()
	apply_quality()


func apply_quality() -> void:
	var fplus := is_forward_plus()
	var vp := get_viewport()
	var q := quality
	var rs := RenderingServer
	match q:
		Quality.LOW:
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			vp.scaling_3d_scale = 0.75
			vp.use_taa = false
		Quality.MEDIUM:
			vp.msaa_3d = Viewport.MSAA_DISABLED
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			vp.scaling_3d_scale = 1.0
			vp.use_taa = false
		Quality.HIGH:
			vp.msaa_3d = Viewport.MSAA_2X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			vp.scaling_3d_scale = 1.0
			vp.use_taa = false
		_:
			# Temporal AA resolves the fine facade / tile detail and shader
			# specular without shimmer; MSAA keeps geometry edges crisp.
			vp.msaa_3d = Viewport.MSAA_4X if q == Quality.MAX else Viewport.MSAA_2X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			vp.scaling_3d_scale = 1.0
			vp.use_taa = fplus
	vp.use_debanding = q >= Quality.HIGH
	vp.anisotropic_filtering_level = [Viewport.ANISOTROPY_2X, Viewport.ANISOTROPY_4X, Viewport.ANISOTROPY_8X,
		Viewport.ANISOTROPY_16X, Viewport.ANISOTROPY_16X][q]
	vp.mesh_lod_threshold = [4.0, 2.0, 1.5, 1.0, 0.75][q]

	if _environment:
		var env := _environment
		var rid := env.get_rid()
		env.ssao_enabled = q >= Quality.MEDIUM and fplus
		env.ssil_enabled = q >= Quality.HIGH and fplus
		env.ssr_enabled = q >= Quality.HIGH and fplus and not has_cli_flag("--no-ssr")
		env.ssr_max_steps = [32, 48, 64, 96, 128][q]
		# Real-time GI (SDFGI) is opt-in (--sdfgi): on the dense OpenStreetMap
		# streets it mostly adds occlusion and left the alleys far too dark
		# in testing; SSIL + SSAO give the bounce light instead.
		env.sdfgi_enabled = fplus and has_cli_flag("--sdfgi")
		env.glow_enabled = q >= Quality.MEDIUM
		env.volumetric_fog_enabled = q >= Quality.HIGH and fplus
		if fplus:
			rs.environment_set_ssao_quality([rs.ENV_SSAO_QUALITY_VERY_LOW, rs.ENV_SSAO_QUALITY_LOW, rs.ENV_SSAO_QUALITY_MEDIUM,
				rs.ENV_SSAO_QUALITY_HIGH, rs.ENV_SSAO_QUALITY_ULTRA][q], q < Quality.ULTRA, 0.5, 2, 50.0, 300.0)
			rs.environment_set_ssil_quality([rs.ENV_SSIL_QUALITY_VERY_LOW, rs.ENV_SSIL_QUALITY_LOW, rs.ENV_SSIL_QUALITY_MEDIUM,
				rs.ENV_SSIL_QUALITY_HIGH, rs.ENV_SSIL_QUALITY_ULTRA][q], q < Quality.ULTRA, 0.5, 4, 50.0, 300.0)
			rs.environment_set_sdfgi_ray_count(rs.ENV_SDFGI_RAY_COUNT_128 if q == Quality.MAX else rs.ENV_SDFGI_RAY_COUNT_64)
			rs.environment_set_sdfgi_frames_to_converge(rs.ENV_SDFGI_CONVERGE_IN_15_FRAMES if q == Quality.MAX else rs.ENV_SDFGI_CONVERGE_IN_25_FRAMES)
			rs.environment_set_volumetric_fog_volume_size(192 if q == Quality.MAX else 128, 128 if q == Quality.MAX else 64)
			rs.environment_set_volumetric_fog_filter_active(true)
			rs.environment_glow_set_use_bicubic_upscale(q >= Quality.HIGH)
		rs.screen_space_roughness_limiter_set_active(q >= Quality.HIGH, 0.25, 0.18)
		env.ssao_radius = 1.2
		env.ssao_intensity = 1.6
		quality_changed_environment(env, q)
	if _sun:
		_sun.shadow_enabled = true
		_sun.directional_shadow_max_distance = [80.0, 140.0, 220.0, 360.0, 500.0][q]
		_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if q == Quality.LOW else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		_sun.directional_shadow_split_1 = 0.06
		_sun.directional_shadow_split_2 = 0.18
		_sun.directional_shadow_split_3 = 0.45
		# Contact-hardening soft shadows (PCSS): sharp at the base of a wall,
		# softer further away, like a real sun disc (~0.5°).
		_sun.light_angular_distance = 0.0 if q <= Quality.MEDIUM else 0.55
		rs.directional_shadow_atlas_set_size([2048, 4096, 8192, 8192, 16384][q], q < Quality.MAX)
		rs.directional_soft_shadow_filter_set_quality([rs.SHADOW_QUALITY_SOFT_VERY_LOW, rs.SHADOW_QUALITY_SOFT_LOW,
			rs.SHADOW_QUALITY_SOFT_MEDIUM, rs.SHADOW_QUALITY_SOFT_HIGH, rs.SHADOW_QUALITY_SOFT_ULTRA][q])
		rs.positional_soft_shadow_filter_set_quality([rs.SHADOW_QUALITY_SOFT_VERY_LOW, rs.SHADOW_QUALITY_SOFT_LOW,
			rs.SHADOW_QUALITY_SOFT_MEDIUM, rs.SHADOW_QUALITY_SOFT_HIGH, rs.SHADOW_QUALITY_SOFT_HIGH][q])
	quality_changed.emit(quality)


## Camera effects that only the top presets get (auto exposure, distant
## depth of field) live on the environment owner's CameraAttributes.
func quality_changed_environment(env: Environment, q: int) -> void:
	if _camera_attributes:
		# Auto exposure washed out the sunny harbour views in testing; it stays
		# available (--auto-exposure) but off by default.
		_camera_attributes.auto_exposure_enabled = q >= Quality.ULTRA and has_cli_flag("--auto-exposure")
		_camera_attributes.dof_blur_far_enabled = q == Quality.MAX
	env.glow_bloom = 0.04


func _cli_value(flag: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(flag + "="):
			return arg.get_slice("=", 1)
	return ""


func has_cli_flag(flag: String) -> bool:
	return flag in OS.get_cmdline_user_args()
