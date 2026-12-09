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

var environment: Environment
var sun: DirectionalLight3D
var sky_material: ProceduralSkyMaterial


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

	_build_backdrop()
	_apply_sun()
	GameSettings.register_environment(environment, sun)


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
	# 6:00 sunrise, 12:00 zenith-ish (max 62 deg elevation), 18:00 sunset.
	var day_t := clampf((time_of_day - 6.0) / 12.0, 0.0, 1.0)
	var elevation := sin(day_t * PI) * 62.0
	sun.rotation_degrees = Vector3(-maxf(elevation, 4.0), sun_azimuth_degrees, 0.0)
	var low := clampf(elevation / 25.0, 0.0, 1.0)
	sun.light_color = Color(1.0, 0.72, 0.5).lerp(Color(1.0, 0.95, 0.86), low)
	sun.light_energy = lerpf(0.5, 1.5, low)
