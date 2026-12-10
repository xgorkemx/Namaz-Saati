class_name RainEffect
extends Node3D
## Rain around the active camera: GPU particle streaks that stop on roofs,
## awnings, cars and the street (a height field follows the camera) and burst
## into small splashes there (collision sub-emitter); plus a synthesised rain
## hiss. `intensity` 0..1 is set by EnvironmentController.
##
## Puddle ripples and wet surfaces are in the ground shader (`city_rain`,
## `city_wetness` globals).

const AREA := 36.0 # half-width of the rain box around the camera (m)
const TOP := 26.0 # drops spawn this far above the camera
const DROPS_MAX := 9000
const NEAR_AREA := 9.0 # dense layer around the camera, which splashes
const NEAR_TOP := 12.0
const NEAR_MAX := 7000
const FIELD_REFRESH := 1.0 # s
const FIELD_SNAP := 4.0 # m
const FALL_SPEED := 17.0
const DROP_SHADER := preload("res://assets/materials/shaders/rain_drops.gdshader")

var intensity := 0.0:
	set(v):
		intensity = clampf(v, 0.0, 1.0)
		_apply()
## Night level 0..1: drops are lit by the street, so they get dimmer and warmer.
var night := 0.0:
	set(v):
		night = v
		_apply_tint()

var _drops: GPUParticles3D
var _near: GPUParticles3D
var _splash: GPUParticles3D
var _field: GPUParticlesCollisionHeightField3D
var _drop_mat: StandardMaterial3D
var _splash_mat: StandardMaterial3D
var _audio: AudioStreamPlayer
var _playback: AudioStreamGeneratorPlayback
var _noise_state := PackedFloat32Array([0.0, 0.0, 0.0])
var _rng := RandomNumberGenerator.new()
var _last_cam := Vector3(INF, INF, INF)
var _field_timer := 0.0


func _ready() -> void:
	_rng.seed = 911
	# Splash sub-emitter: droplets thrown up where a near drop lands.
	_splash = GPUParticles3D.new()
	_splash.name = "Splashes"
	_splash.amount = 9000
	_splash.lifetime = 0.35
	_splash.local_coords = false
	_splash.visibility_aabb = AABB(Vector3(-AREA, -60, -AREA), Vector3(AREA * 2, 120, AREA * 2))
	var sp := ParticleProcessMaterial.new()
	sp.direction = Vector3.UP
	sp.spread = 60.0
	sp.initial_velocity_min = 1.0
	sp.initial_velocity_max = 2.4
	sp.gravity = Vector3(0, -9.8, 0)
	sp.scale_min = 0.6
	sp.scale_max = 1.2
	_splash.process_material = sp
	var sq := QuadMesh.new()
	sq.size = Vector2(0.032, 0.05)
	_splash_mat = StandardMaterial3D.new()
	_splash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_splash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_splash_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_splash_mat.albedo_texture = _dot_texture()
	sq.material = _splash_mat
	_splash.draw_pass_1 = sq
	_splash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_splash)

	# Falling drops: thin vertical streaks (motion-blurred drops). Two
	# layers: a wide sparse one for depth and a dense one around the camera
	# that also splashes (far splashes would be sub-pixel anyway).
	_drop_mat = StandardMaterial3D.new()
	_drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_drop_mat.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
	_drop_mat.albedo_texture = _streak_texture()
	# Streaks right in front of the lens would be huge: fade them out.
	_drop_mat.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	_drop_mat.distance_fade_min_distance = 0.5
	_drop_mat.distance_fade_max_distance = 2.0
	_drops = _make_drops("Drops", DROPS_MAX, AREA, TOP, Vector2(0.022, 0.75), false)
	_near = _make_drops("DropsNear", NEAR_MAX, NEAR_AREA, NEAR_TOP, Vector2(0.014, 0.5), true)
	_near.sub_emitter = _near.get_path_to(_splash)

	# Roofs, awnings, cars and the street under the camera stop the drops.
	_field = GPUParticlesCollisionHeightField3D.new()
	_field.name = "RainCollision"
	_field.size = Vector3(AREA * 2.0 + 8.0, 80.0, AREA * 2.0 + 8.0)
	_field.resolution = GPUParticlesCollisionHeightField3D.RESOLUTION_512
	_field.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED
	add_child(_field)

	# Rain hiss: filtered noise from a generator (no audio asset needed).
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = 22050.0
	gen.buffer_length = 0.25
	_audio = AudioStreamPlayer.new()
	_audio.name = "RainSound"
	_audio.stream = gen
	_audio.volume_db = -80.0
	add_child(_audio)
	_apply()
	_apply_tint()


func _make_drops(n: String, amount: int, area: float, top: float, size: Vector2, splash: bool) -> GPUParticles3D:
	var d := GPUParticles3D.new()
	d.name = n
	d.amount = amount
	d.lifetime = (top + 12.0) / FALL_SPEED
	d.preprocess = d.lifetime
	d.local_coords = false
	d.visibility_aabb = AABB(Vector3(-area - 4, -top - 30, -area - 4), Vector3(area * 2 + 8, top + 40, area * 2 + 8))
	d.collision_base_size = 0.02
	# Custom process shader: splash first, then hide (see rain_drops.gdshader).
	var dp := ShaderMaterial.new()
	dp.shader = DROP_SHADER
	dp.set_shader_parameter("box_extents", Vector3(area, 0.5, area))
	dp.set_shader_parameter("speed", FALL_SPEED)
	dp.set_shader_parameter("splash_count", 3 if splash else 0)
	d.process_material = dp
	var q := QuadMesh.new()
	q.size = size
	q.material = _drop_mat
	d.draw_pass_1 = q
	d.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(d)
	return d


func _apply() -> void:
	if _drops == null:
		return
	var on := intensity > 0.01
	visible = on
	for d: GPUParticles3D in [_drops, _near]:
		d.emitting = on
		d.amount_ratio = maxf(intensity, 0.01)
	_field.update_mode = GPUParticlesCollisionHeightField3D.UPDATE_MODE_WHEN_MOVED
	if on and not _audio.playing:
		_audio.play()
		_playback = _audio.get_stream_playback()
	elif not on and _audio.playing:
		_audio.stop()
		_playback = null
	_audio.volume_db = linear_to_db(maxf(intensity, 0.0001)) - 8.0


func _apply_tint() -> void:
	if _drop_mat == null:
		return
	var day := Color(0.8, 0.84, 0.9, 0.42)
	var dark := Color(0.66, 0.63, 0.57, 0.3)
	_drop_mat.albedo_color = day.lerp(dark, night)
	_splash_mat.albedo_color = Color(0.86, 0.89, 0.94, 0.45).lerp(Color(0.74, 0.7, 0.64, 0.38), night)


func _process(delta: float) -> void:
	if intensity <= 0.01:
		return
	# The field re-renders when the camera moves; also refresh it now and then
	# so tiles that streamed in (or a parked car) while standing still count.
	_field_timer -= delta
	if _field_timer <= 0.0:
		_field_timer = FIELD_REFRESH
		RenderingServer.particles_collision_height_field_update(_field.get_base())
	var cam := get_viewport().get_camera_3d()
	if cam:
		# Move the emitter with the camera; drops already falling stay put
		# (world-space particles), so turning or driving looks right.
		var p := cam.global_position
		_drops.global_position = Vector3(p.x, p.y + TOP, p.z)
		# Splashes are world-space too; the node only has to follow so its
		# visibility box (culling) stays around the camera.
		_splash.global_position = p
		# Collision field: moved here, not with follow_camera (that only
		# follows X/Z, and Istanbul's streets sit 0-100 m up the DEM). Snapped
		# so it re-renders every few metres instead of every frame.
		var snapped := Vector3(snappedf(p.x, FIELD_SNAP), snappedf(p.y, FIELD_SNAP), snappedf(p.z, FIELD_SNAP))
		if not _field.global_position.is_equal_approx(snapped):
			_field.global_position = snapped
		# The near layer sits a little ahead of the lens, where it is seen.
		var f := -cam.global_basis.z
		f.y = 0.0
		f = f.normalized() * NEAR_AREA * 0.6 if f.length() > 0.01 else Vector3.ZERO
		_near.global_position = Vector3(p.x + f.x, p.y + NEAR_TOP, p.z + f.z)
		# First frame or a teleport: refill the column at the new place
		# (preprocess) instead of waiting for drops to fall from the top.
		if _last_cam.distance_to(p) > NEAR_AREA * 2.0:
			_drops.restart()
			_near.restart()
		_last_cam = p
	_fill_audio()


## Rain hiss: white noise through two one-pole low-passes (soft roar) plus
## sparse clicks (near drops on hard surfaces).
func _fill_audio() -> void:
	if _playback == null:
		return
	var frames := _playback.get_frames_available()
	var lp1 := _noise_state[0]
	var lp2 := _noise_state[1]
	for i in frames:
		var w := _rng.randf() * 2.0 - 1.0
		lp1 += (w - lp1) * 0.35
		lp2 += (lp1 - lp2) * 0.12
		var s := lp1 * 0.35 + lp2 * 0.9
		if _rng.randf() < 0.0012 * intensity:
			s += (_rng.randf() - 0.5) * 0.9
		s *= 0.5
		_playback.push_frame(Vector2(s, s * 0.97 + (_rng.randf() - 0.5) * 0.02))
	_noise_state[0] = lp1
	_noise_state[1] = lp2


static func _streak_texture() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.35, 0.8, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, 0.9), Color(1, 1, 1, 0.6), Color(1, 1, 1, 0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 4
	t.height = 64
	t.fill_from = Vector2(0.5, 0.0)
	t.fill_to = Vector2(0.5, 1.0)
	return t


static func _dot_texture() -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.5), Color(1, 1, 1, 0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 16
	t.height = 16
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t
