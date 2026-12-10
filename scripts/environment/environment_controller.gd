extends Node3D
## Sky, sun and post-processing for the whole world. Builds its Environment in
## code so the quality presets in GameSettings can toggle features safely on
## every renderer. Time of day is a single parameter here; the full
## day/night + weather cycle belongs to the graphics phase (Phase 7) and will
## drive `time_of_day` from systems/weather/.

@export_range(0.0, 24.0, 0.05) var time_of_day := 15.5:
	set(v):
		time_of_day = v
		if is_node_ready():
			_apply_sun()
@export var sun_azimuth_degrees := 210.0
@export var backdrop_size := 4000.0
## Day/night cycle (N key): real minutes per in-game day.
@export var cycle_enabled := false
@export var day_length_minutes := 24.0
## Ground wetness after rain, 0 dry .. 1 just rained (`city_wetness` global:
## darker, glossier asphalt and pavers, puddles). F6 toggles the target; the
## streets wet in ~4 s and dry out over ~40 s.
@export_range(0.0, 1.0, 0.01) var wetness := 0.0:
	set(v):
		wetness = clampf(v, 0.0, 1.0)
		RenderingServer.global_shader_parameter_set("city_wetness", wetness)
var wetness_target := 0.0
## Rain 0..1 (`city_rain` global: drops, splashes, puddle ripples, overcast
## sky, haze, rain sound). Weather cycles with F6: dry -> rain -> after rain.
enum Weather { DRY, RAIN, AFTER_RAIN }
var weather := Weather.DRY
var rain := 0.0
var rain_target := 0.0
var rain_fx: RainEffect
## Call to prayer at the prayer times (F7 plays it now).
var ezan: EzanSystem

var environment: Environment
var sun: DirectionalLight3D
var moon: DirectionalLight3D
var sky_material: ShaderMaterial
var camera_attributes: CameraAttributesPractical
## 0 = full day, 1 = full night (mirrors the `city_night` shader global).
var night := 0.0


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--wet="):
			wetness_target = clampf(float(a.get_slice("=", 1)), 0.0, 1.0)
			wetness = wetness_target
		elif a.begins_with("--rain="):
			rain_target = clampf(float(a.get_slice("=", 1)), 0.0, 1.0)
			rain = rain_target
			if rain > 0.0:
				weather = Weather.RAIN
				wetness_target = 1.0
				wetness = 1.0
	RenderingServer.global_shader_parameter_set("city_rain", rain)
	RenderingServer.global_shader_parameter_set("city_wetness", wetness)
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.shadow_enabled = true
	sun.light_energy = 1.5
	sun.light_color = Color(1.0, 0.95, 0.86)
	sun.shadow_bias = 0.03
	sun.shadow_normal_bias = 1.2
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.85
	sun.light_angular_distance = 0.5
	add_child(sun)

	# Gradient sky + sun + procedural cloud layer + night stars.
	sky_material = ShaderMaterial.new()
	sky_material.shader = load("res://assets/materials/shaders/city_sky.gdshader")
	var sky := Sky.new()
	sky.sky_material = sky_material
	# 512: sharp enough for mirror-like glass and the calm sea.
	sky.radiance_size = Sky.RADIANCE_SIZE_512
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL

	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.ambient_light_color = Color(0.78, 0.77, 0.75)
	environment.ambient_light_sky_contribution = 0.45
	environment.ambient_light_energy = 1.1
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = 1.12
	environment.tonemap_white = 6.0
	environment.ssao_radius = 1.2
	environment.ssao_intensity = 1.6
	environment.ssao_detail = 0.6
	environment.glow_intensity = 0.4
	environment.glow_bloom = 0.04
	environment.glow_hdr_threshold = 1.2
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = Color(0.7, 0.76, 0.84)
	# Atmospheric haze: distant blocks fade toward the sky colour (aerial
	# perspective) so the skyline gets depth instead of a hard horizon.
	environment.fog_depth_begin = 220.0
	environment.fog_depth_end = 2600.0
	environment.fog_depth_curve = 1.6
	environment.fog_density = 0.3
	environment.fog_aerial_perspective = 0.45
	environment.fog_sky_affect = 0.2
	environment.volumetric_fog_density = 0.0022
	environment.volumetric_fog_albedo = Color(0.85, 0.88, 0.92)
	environment.volumetric_fog_length = 160.0
	# Forward scattering: haze brightens towards the sun and sunlit air
	# between the buildings shows shadow shafts.
	environment.volumetric_fog_anisotropy = 0.25
	environment.volumetric_fog_detail_spread = 1.6
	# Wide, soft bloom (lamps, sun glints, lit windows at night).
	environment.glow_normalized = true
	for lv in 7:
		environment.set_glow_level(lv, [0.0, 0.25, 0.8, 1.0, 0.75, 0.45, 0.25][lv])
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	environment.adjustment_enabled = true
	environment.adjustment_saturation = 1.14
	environment.adjustment_contrast = 1.1
	# Screen-space reflections (cars, glass, wet-looking asphalt) and indirect
	# light; GameSettings decides which of these are switched on.
	environment.ssr_max_steps = 72
	environment.ssr_fade_in = 0.12
	environment.ssr_fade_out = 2.2
	environment.ssr_depth_tolerance = 0.25
	environment.ssil_radius = 4.0
	environment.ssil_intensity = 0.9
	environment.ssil_sharpness = 0.9
	environment.sdfgi_cascades = 4
	environment.sdfgi_min_cell_size = 0.25
	environment.sdfgi_use_occlusion = true
	environment.sdfgi_y_scale = Environment.SDFGI_Y_SCALE_75_PERCENT
	environment.sdfgi_bounce_feedback = 0.6
	environment.sdfgi_energy = 1.2

	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = environment
	# Eye adaptation (dark streets vs. open sea) and a faint distant blur;
	# GameSettings switches them on for the top presets.
	camera_attributes = CameraAttributesPractical.new()
	camera_attributes.auto_exposure_enabled = false
	camera_attributes.auto_exposure_min_sensitivity = 60.0
	camera_attributes.auto_exposure_max_sensitivity = 220.0
	camera_attributes.auto_exposure_speed = 0.7
	camera_attributes.auto_exposure_scale = 0.4
	camera_attributes.dof_blur_far_distance = 750.0
	camera_attributes.dof_blur_far_transition = 600.0
	camera_attributes.dof_blur_amount = 0.05
	we.camera_attributes = camera_attributes
	add_child(we)

	moon = DirectionalLight3D.new()
	moon.name = "Moon"
	moon.shadow_enabled = false
	moon.light_color = Color(0.62, 0.72, 1.0)
	moon.light_energy = 0.0
	moon.rotation_degrees = Vector3(-38.0, sun_azimuth_degrees + 150.0, 0.0)
	add_child(moon)

	rain_fx = RainEffect.new()
	rain_fx.name = "Rain"
	add_child(rain_fx)
	ezan = EzanSystem.new()
	ezan.name = "Ezan"
	ezan.environment = self
	add_child(ezan)
	_build_backdrop()
	_apply_sun()
	GameSettings.register_environment(environment, sun, camera_attributes)


## F6: dry -> rain -> after rain (wet, no rain) -> dry. Returns a label.
func cycle_weather() -> String:
	weather = ((weather + 1) % 3) as Weather
	match weather:
		Weather.RAIN:
			rain_target = 1.0
			wetness_target = 1.0
			return "Yağmur"
		Weather.AFTER_RAIN:
			rain_target = 0.0
			wetness_target = 1.0
			return "Yağmur sonrası (ıslak zemin)"
		_:
			rain_target = 0.0
			wetness_target = 0.0
			return "Kuru (zemin kuruyor)"


func _process(delta: float) -> void:
	if not is_equal_approx(rain, rain_target):
		rain = move_toward(rain, rain_target, 0.2 * delta)
		RenderingServer.global_shader_parameter_set("city_rain", rain)
		_apply_sun()
	if not is_equal_approx(wetness, wetness_target):
		var rate := 0.25 if wetness_target > wetness else 0.025
		wetness = move_toward(wetness, wetness_target, rate * delta)
	if cycle_enabled:
		time_of_day = fmod(time_of_day + delta * 24.0 / (day_length_minutes * 60.0), 24.0)


## Ground plane around the playable area so the horizon is never empty.
func _build_backdrop() -> void:
	var mi := MeshInstance3D.new()
	mi.name = "HorizonGround"
	# Regions with their own surroundings (the OpenStreetMap city has the sea)
	# hide this through the group.
	mi.add_to_group("horizon_backdrop")
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * backdrop_size
	plane.material = KitLibrary.make_polyhaven_triplanar("aerial_grass_rock", "2k", 0.025, Color(0.9, 0.92, 0.86))
	mi.mesh = plane
	mi.position.y = -0.3
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _apply_sun() -> void:
	# Sun altitude over the whole day: 0 deg at 6:00 / 18:00, 62 deg at noon,
	# -62 deg at midnight.
	var alt := sin((time_of_day - 6.0) / 24.0 * TAU) * 62.0
	var daylight := smoothstep(-8.0, 12.0, alt)
	night = 1.0 - smoothstep(-5.0, 7.0, alt)
	var low := clampf(alt / 25.0, 0.0, 1.0)
	var dusk := clampf(1.0 - absf(alt - 2.0) / 12.0, 0.0, 1.0) # golden / blue hour

	sun.rotation_degrees = Vector3(-maxf(alt, 3.0), sun_azimuth_degrees, 0.0)
	sun.light_color = Color(1.0, 0.62, 0.38).lerp(Color(1.0, 0.95, 0.86), low)
	sun.light_energy = 1.5 * smoothstep(-2.0, 22.0, alt)
	sun.visible = sun.light_energy > 0.01
	sun.shadow_enabled = sun.light_energy > 0.08
	moon.light_energy = 0.16 * night
	moon.visible = night > 0.01

	var day_top := Color(0.26, 0.47, 0.78)
	var night_top := Color(0.012, 0.018, 0.045)
	var day_horizon := Color(0.74, 0.8, 0.87)
	var night_horizon := Color(0.05, 0.065, 0.11)
	sky_material.set_shader_parameter("sky_top_color", night_top.lerp(day_top, daylight))
	sky_material.set_shader_parameter("sky_horizon_color",
		night_horizon.lerp(day_horizon, daylight).lerp(Color(0.95, 0.55, 0.32), dusk * 0.65))
	sky_material.set_shader_parameter("ground_horizon_color", Color(0.04, 0.05, 0.07).lerp(Color(0.52, 0.58, 0.64), daylight))
	sky_material.set_shader_parameter("ground_bottom_color", Color(0.02, 0.025, 0.03).lerp(Color(0.2, 0.25, 0.29), daylight))
	# Clouds: white/grey by day, warm at dusk, dark blue-grey at night; they
	# drift slowly with the time of day.
	var lit := Color(0.12, 0.13, 0.17).lerp(Color(1.0, 0.98, 0.95), daylight).lerp(Color(1.0, 0.72, 0.5), dusk * 0.6)
	var shade := Color(0.05, 0.055, 0.08).lerp(Color(0.56, 0.6, 0.68), daylight).lerp(Color(0.55, 0.42, 0.45), dusk * 0.5)
	sky_material.set_shader_parameter("cloud_lit", lit)
	sky_material.set_shader_parameter("cloud_shade", shade)
	sky_material.set_shader_parameter("cloud_offset", Vector2(time_of_day * 0.35, time_of_day * 0.12))
	sky_material.set_shader_parameter("night", night)

	environment.ambient_light_energy = lerpf(0.32, 1.1, daylight)
	environment.ambient_light_color = Color(0.36, 0.42, 0.6).lerp(Color(0.78, 0.77, 0.75), daylight)
	environment.tonemap_exposure = lerpf(1.55, 1.12, daylight)
	environment.fog_light_color = Color(0.05, 0.06, 0.1).lerp(Color(0.7, 0.76, 0.84), daylight).lerp(Color(0.85, 0.6, 0.45), dusk * 0.4)
	# Rain: overcast grey sky, dim sun, low haze, flatter colour.
	var r := rain
	if r > 0.0:
		var over_top := Color(0.015, 0.018, 0.03).lerp(Color(0.4, 0.43, 0.47), daylight)
		var over_hor := Color(0.04, 0.045, 0.06).lerp(Color(0.56, 0.58, 0.61), daylight)
		sky_material.set_shader_parameter("sky_top_color", night_top.lerp(day_top, daylight).lerp(over_top, r * 0.9))
		sky_material.set_shader_parameter("sky_horizon_color", night_horizon.lerp(day_horizon, daylight).lerp(over_hor, r * 0.9))
		sky_material.set_shader_parameter("cloud_lit", lit.lerp(lit * 0.62, r))
		sky_material.set_shader_parameter("cloud_shade", shade.lerp(shade * 0.55, r))
		sun.light_energy *= 1.0 - 0.8 * r
		environment.ambient_light_energy *= 1.0 - 0.2 * r * daylight
	sky_material.set_shader_parameter("cloud_coverage", lerpf(0.56, 0.95, r))
	environment.fog_depth_begin = lerpf(220.0, 45.0, r)
	environment.fog_density = lerpf(0.3, 0.8, r)
	environment.volumetric_fog_density = lerpf(0.0022, 0.0075, r)
	environment.adjustment_saturation = lerpf(1.14, 0.96, r)
	if rain_fx:
		rain_fx.night = night
		rain_fx.intensity = r
	environment.glow_intensity = lerpf(0.4, 0.95, night)
	environment.glow_hdr_threshold = lerpf(1.2, 0.85, night)
	RenderingServer.global_shader_parameter_set("city_night", night)
	CityLightPool.night_level = night
