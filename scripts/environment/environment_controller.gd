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

var environment: Environment
var sun: DirectionalLight3D
var moon: DirectionalLight3D
var sky_material: ProceduralSkyMaterial
## 0 = full day, 1 = full night (mirrors the `city_night` shader global).
var night := 0.0


func _ready() -> void:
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

	sky_material = ProceduralSkyMaterial.new()
	sky_material.sky_top_color = Color(0.26, 0.47, 0.78)
	sky_material.sky_horizon_color = Color(0.74, 0.8, 0.87)
	sky_material.ground_bottom_color = Color(0.2, 0.19, 0.18)
	sky_material.ground_horizon_color = Color(0.62, 0.66, 0.7)
	sky_material.sun_angle_max = 20.0
	sky_material.sun_curve = 0.12
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_256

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
	environment.fog_depth_begin = 420.0
	environment.fog_depth_end = 1600.0
	environment.fog_density = 0.22
	environment.fog_aerial_perspective = 0.1
	environment.fog_sky_affect = 0.15
	environment.volumetric_fog_density = 0.004
	environment.volumetric_fog_albedo = Color(0.85, 0.88, 0.92)
	environment.volumetric_fog_length = 120.0
	environment.adjustment_enabled = true
	environment.adjustment_saturation = 1.08
	environment.adjustment_contrast = 1.04

	var we := WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.environment = environment
	add_child(we)

	moon = DirectionalLight3D.new()
	moon.name = "Moon"
	moon.shadow_enabled = false
	moon.light_color = Color(0.62, 0.72, 1.0)
	moon.light_energy = 0.0
	moon.rotation_degrees = Vector3(-38.0, sun_azimuth_degrees + 150.0, 0.0)
	add_child(moon)

	_build_backdrop()
	_apply_sun()
	GameSettings.register_environment(environment, sun)


func _process(delta: float) -> void:
	if cycle_enabled:
		time_of_day = fmod(time_of_day + delta * 24.0 / (day_length_minutes * 60.0), 24.0)


## Ground plane around the playable area so the horizon is never empty.
func _build_backdrop() -> void:
	var mi := MeshInstance3D.new()
	mi.name = "HorizonGround"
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
	sky_material.sky_top_color = night_top.lerp(day_top, daylight)
	sky_material.sky_horizon_color = night_horizon.lerp(day_horizon, daylight).lerp(Color(0.95, 0.55, 0.32), dusk * 0.65)
	sky_material.ground_horizon_color = Color(0.05, 0.05, 0.06).lerp(Color(0.62, 0.66, 0.7), daylight)
	sky_material.ground_bottom_color = Color(0.02, 0.02, 0.02).lerp(Color(0.2, 0.19, 0.18), daylight)
	sky_material.sun_angle_max = 20.0

	environment.ambient_light_energy = lerpf(0.32, 1.1, daylight)
	environment.ambient_light_color = Color(0.36, 0.42, 0.6).lerp(Color(0.78, 0.77, 0.75), daylight)
	environment.tonemap_exposure = lerpf(1.55, 1.12, daylight)
	environment.fog_light_color = Color(0.05, 0.06, 0.1).lerp(Color(0.7, 0.76, 0.84), daylight).lerp(Color(0.85, 0.6, 0.45), dusk * 0.4)
	environment.glow_intensity = lerpf(0.4, 0.95, night)
	environment.glow_hdr_threshold = lerpf(1.2, 0.85, night)
	RenderingServer.global_shader_parameter_set("city_night", night)
	CityLightPool.night_level = night
