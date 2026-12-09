class_name WeaponAudio
extends Node
## Weapon sound playback: pooled 3D one-shots, near/distant gunshot layering,
## and a cheap environment probe that drives reverb + slap-back echo.
##
## Usage:
##   WeaponAudio.ensure_buses()
##   var wa := WeaponAudio.new(); add_child(wa)
##   wa.update_environment(listener_pos, get_world_3d().direct_space_state, [])  # throttled to 4 Hz
##   wa.play_gunshot(WeaponAudio.load_stream("shot_rifle_std"),
##           WeaponAudio.load_stream("dist_rifle"), muzzle_pos, listener_pos)

const BUS_WEAPONS := &"Weapons"
const BUS_ECHO := &"WeaponsEcho"
const BUS_MASTER := &"Master"
const STREAM_DIR := "res://assets/audio/weapons/"

const POOL_SIZE := 24
const GUNSHOT_UNIT_SIZE := 6.0
const DISTANT_UNIT_SIZE := 30.0
const DISTANT_MAX_DISTANCE := 1500.0

## Environment probe settings.
const PROBE_INTERVAL_MSEC := 250
const PROBE_RAY_COUNT := 12
const PROBE_RADIUS := 60.0
const PROBE_UP_DISTANCE := 40.0
const PROBE_COVERED_HEIGHT := 6.0
const PROBE_MASK := 1 # PhysicsLayers.WORLD
const SPEED_OF_SOUND := 343.0

## Near/distant crossfade: equal-power blend between these listener distances (metres).
## At 60 m both layers are equally loud; beyond that the distant layer dominates.
const CROSSFADE_START := 20.0
const CROSSFADE_END := 100.0

## Fraction of the way each probe moves the live effect parameters toward their target.
const ENV_SMOOTHING := 0.35

## Effect indices inside their buses, filled by ensure_buses().
static var reverb_effect_index := -1
static var limiter_effect_index := -1
static var delay_effect_index := -1

static var _stream_cache: Dictionary = {}

## Probe results (read-only for other systems, e.g. footstep or ambience mixers).
var enclosure := 0.0 # 0 = open plaza, 1 = narrow street canyon / indoors
var mean_wall_distance := PROBE_RADIUS
var nearest_wall_distance := PROBE_RADIUS
var covered := false # roof hit within PROBE_COVERED_HEIGHT (indoors, underpass)

var _pool: Array[AudioStreamPlayer3D] = []
var _next_player := 0
var _last_probe_msec := -100000
var _rng := RandomNumberGenerator.new()

# Smoothed live values of the effect parameters.
var _wet := 0.08
var _room := 0.3
var _damping := 0.3
var _predelay := 60.0
var _echo_delay_ms := 150.0
var _echo_level_db := -30.0


func _ready() -> void:
	ensure_buses()
	_rng.randomize()
	_build_pool()
	_apply_environment()


# --- Buses -------------------------------------------------------------------

## Creates the "Weapons" (reverb + hard limiter) and "WeaponsEcho" (delay) buses
## at runtime if they do not exist yet. Safe to call repeatedly.
static func ensure_buses() -> void:
	var weapons := _ensure_bus(BUS_WEAPONS)
	reverb_effect_index = _find_effect(weapons, "AudioEffectReverb")
	if reverb_effect_index < 0:
		var reverb := AudioEffectReverb.new()
		reverb.room_size = 0.3
		reverb.damping = 0.3
		reverb.spread = 1.0
		reverb.hipass = 0.1
		reverb.dry = 1.0
		reverb.wet = 0.08
		reverb.predelay_msec = 60.0
		reverb.predelay_feedback = 0.3
		AudioServer.add_bus_effect(weapons, reverb, 0)
		reverb_effect_index = 0
	limiter_effect_index = _find_effect(weapons, "AudioEffectHardLimiter")
	if limiter_effect_index < 0:
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -0.5
		limiter.pre_gain_db = 0.0
		limiter.release = 0.1
		AudioServer.add_bus_effect(weapons, limiter)
		limiter_effect_index = AudioServer.get_bus_effect_count(weapons) - 1

	var echo := _ensure_bus(BUS_ECHO)
	delay_effect_index = _find_effect(echo, "AudioEffectDelay")
	if delay_effect_index < 0:
		var delay := AudioEffectDelay.new()
		delay.dry = 0.0 # the bus only carries the reflection
		delay.tap1_active = true
		delay.tap1_delay_ms = 150.0
		delay.tap1_level_db = -30.0
		delay.tap1_pan = 0.2
		delay.tap2_active = true # second, weaker reflection off the opposite wall
		delay.tap2_delay_ms = 255.0
		delay.tap2_level_db = -36.0
		delay.tap2_pan = -0.2
		delay.feedback_active = false
		AudioServer.add_bus_effect(echo, delay, 0)
		delay_effect_index = 0


static func _ensure_bus(bus_name: StringName) -> int:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		AudioServer.add_bus()
		idx = AudioServer.bus_count - 1
		AudioServer.set_bus_name(idx, bus_name)
		AudioServer.set_bus_send(idx, BUS_MASTER)
	return idx


static func _find_effect(bus_idx: int, effect_class: String) -> int:
	for i in AudioServer.get_bus_effect_count(bus_idx):
		var fx := AudioServer.get_bus_effect(bus_idx, i)
		if fx != null and fx.is_class(effect_class):
			return i
	return -1


# --- Streams -----------------------------------------------------------------

## Loads res://assets/audio/weapons/<name>.ogg once and caches it.
## Returns null (never errors) when the file does not exist.
static func load_stream(name: String) -> AudioStream:
	if _stream_cache.has(name):
		return _stream_cache[name]
	var path := STREAM_DIR + name + ".ogg"
	var stream: AudioStream = null
	if ResourceLoader.exists(path):
		stream = load(path) as AudioStream
	_stream_cache[name] = stream
	return stream


## Drops all cached streams (e.g. on level unload or before quitting).
static func clear_cache() -> void:
	_stream_cache.clear()


# --- Environment probe -------------------------------------------------------

## Casts PROBE_RAY_COUNT horizontal rays plus one upward ray from `origin`
## (normally the listener / camera) against the WORLD layer and moves the reverb
## and echo parameters toward the matching acoustic preset. Self-throttled to
## one probe every PROBE_INTERVAL_MSEC, so it can be called every frame.
func update_environment(origin: Vector3, space: PhysicsDirectSpaceState3D, exclude: Array[RID]) -> void:
	if space == null:
		return
	var now := Time.get_ticks_msec()
	if now - _last_probe_msec < PROBE_INTERVAL_MSEC:
		return
	_last_probe_msec = now

	var hits := 0
	var dist_sum := 0.0
	var nearest := PROBE_RADIUS
	var query := PhysicsRayQueryParameters3D.create(origin, origin, PROBE_MASK, exclude)
	for i in PROBE_RAY_COUNT:
		var angle := TAU * float(i) / float(PROBE_RAY_COUNT)
		query.to = origin + Vector3(cos(angle), 0.0, sin(angle)) * PROBE_RADIUS
		var hit := space.intersect_ray(query)
		if not hit.is_empty():
			var d := origin.distance_to(hit.position)
			hits += 1
			dist_sum += d
			nearest = minf(nearest, d)

	query.to = origin + Vector3.UP * PROBE_UP_DISTANCE
	var roof := space.intersect_ray(query)
	var roof_distance := PROBE_UP_DISTANCE
	if not roof.is_empty():
		roof_distance = origin.distance_to(roof.position)

	var hit_ratio := float(hits) / float(PROBE_RAY_COUNT)
	mean_wall_distance = dist_sum / float(hits) if hits > 0 else PROBE_RADIUS
	nearest_wall_distance = nearest
	covered = roof_distance <= PROBE_COVERED_HEIGHT
	# Close walls count fully, walls near the probe radius count ~40 %.
	var closeness := 1.0 - 0.6 * clampf((mean_wall_distance - 8.0) / (PROBE_RADIUS - 8.0), 0.0, 1.0)
	var target_enclosure := hit_ratio * closeness
	if covered:
		target_enclosure = maxf(target_enclosure, 0.75)
	elif roof_distance < PROBE_UP_DISTANCE:
		target_enclosure = maxf(target_enclosure, 0.4) # high overpass / arcade
	enclosure = target_enclosure

	# Open plaza -> street canyon presets, blended by enclosure.
	var wet_t := lerpf(0.08, 0.25, enclosure)
	var room_t := lerpf(0.3, 0.6, enclosure)
	var damp_t := lerpf(0.3, 0.5, enclosure)
	var pre_t := clampf(lerpf(60.0, 2000.0 * mean_wall_distance / SPEED_OF_SOUND, enclosure), 20.0, 120.0)
	if covered:
		# Indoors / underpass: denser, longer, earlier reflections.
		wet_t = 0.4
		room_t = 0.8
		damp_t = 0.55
		pre_t = clampf(2000.0 * roof_distance / SPEED_OF_SOUND, 8.0, 25.0)

	var echo_delay_t := clampf(2000.0 * nearest_wall_distance / SPEED_OF_SOUND, 30.0, 400.0)
	var echo_level_t := lerpf(-30.0, -8.0, enclosure) if hits > 0 else -40.0

	_wet = lerpf(_wet, wet_t, ENV_SMOOTHING)
	_room = lerpf(_room, room_t, ENV_SMOOTHING)
	_damping = lerpf(_damping, damp_t, ENV_SMOOTHING)
	_predelay = lerpf(_predelay, pre_t, ENV_SMOOTHING)
	_echo_delay_ms = lerpf(_echo_delay_ms, echo_delay_t, ENV_SMOOTHING)
	_echo_level_db = lerpf(_echo_level_db, echo_level_t, ENV_SMOOTHING)
	_apply_environment()


func _apply_environment() -> void:
	var weapons := AudioServer.get_bus_index(BUS_WEAPONS)
	if weapons >= 0 and reverb_effect_index >= 0 \
			and reverb_effect_index < AudioServer.get_bus_effect_count(weapons):
		var reverb := AudioServer.get_bus_effect(weapons, reverb_effect_index) as AudioEffectReverb
		if reverb != null:
			reverb.wet = _wet
			reverb.room_size = _room
			reverb.damping = _damping
			reverb.predelay_msec = _predelay
	var echo := AudioServer.get_bus_index(BUS_ECHO)
	if echo >= 0 and delay_effect_index >= 0 \
			and delay_effect_index < AudioServer.get_bus_effect_count(echo):
		var delay := AudioServer.get_bus_effect(echo, delay_effect_index) as AudioEffectDelay
		if delay != null:
			delay.tap1_delay_ms = _echo_delay_ms
			delay.tap1_level_db = _echo_level_db
			delay.tap2_delay_ms = minf(_echo_delay_ms * 1.7, 1400.0)
			delay.tap2_level_db = _echo_level_db - 6.0


# --- Playback ----------------------------------------------------------------

## Plays `stream` once at world position `pos` on a pooled AudioStreamPlayer3D
## (round-robin; the oldest voice is stolen when all are busy).
## `unit_size` is an optional extra: ~6 for gunshots, ~1-2 for mechanical sounds.
func play_3d(stream: AudioStream, pos: Vector3, volume_db := 0.0, pitch := 1.0, bus := "Weapons", max_distance := 400.0, unit_size := GUNSHOT_UNIT_SIZE) -> void:
	if stream == null or not is_inside_tree():
		return
	if _pool.is_empty():
		_build_pool()
	var player := _take_player()
	player.stop()
	player.stream = stream
	player.global_position = pos
	player.volume_db = volume_db
	player.pitch_scale = maxf(pitch, 0.01)
	player.bus = bus
	player.max_distance = max_distance
	player.unit_size = unit_size
	player.play()


## Layered gunshot: `near` on the Weapons bus, `distant` (may be null) crossfaded
## in with listener distance (dominant beyond ~60 m), plus a quieter copy on the
## WeaponsEcho bus for slap-back when the probe says we are enclosed.
func play_gunshot(near: AudioStream, distant: AudioStream, pos: Vector3, listener_pos: Vector3, pitch_jitter := 0.04) -> void:
	if near == null and distant == null:
		return
	var pitch := 1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter)
	var distance := pos.distance_to(listener_pos)
	var x := 0.0
	if distant != null and near != null:
		x = clampf((distance - CROSSFADE_START) / (CROSSFADE_END - CROSSFADE_START), 0.0, 1.0)
	elif near == null:
		x = 1.0
	var near_gain := cos(x * PI * 0.5)
	var dist_gain := sin(x * PI * 0.5)

	if near != null and near_gain > 0.05:
		play_3d(near, pos, linear_to_db(near_gain), pitch, BUS_WEAPONS, 400.0, GUNSHOT_UNIT_SIZE)
	if distant != null and dist_gain > 0.05:
		play_3d(distant, pos, linear_to_db(dist_gain), pitch, BUS_WEAPONS,
				DISTANT_MAX_DISTANCE, DISTANT_UNIT_SIZE)
	if enclosure > 0.15 and AudioServer.get_bus_index(BUS_ECHO) >= 0:
		var echo_src := near if x < 0.5 or distant == null else distant
		var echo_db := lerpf(-12.0, -4.0, enclosure)
		play_3d(echo_src, pos, echo_db, pitch, BUS_ECHO, DISTANT_MAX_DISTANCE, DISTANT_UNIT_SIZE)


func _build_pool() -> void:
	for i in POOL_SIZE:
		var p := AudioStreamPlayer3D.new()
		p.name = "WeaponVoice%d" % i
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.unit_size = GUNSHOT_UNIT_SIZE
		p.max_distance = 400.0
		p.bus = BUS_WEAPONS
		p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(p)
		_pool.append(p)


func _take_player() -> AudioStreamPlayer3D:
	# Prefer an idle voice; otherwise steal the next one in round-robin order (the oldest).
	for i in POOL_SIZE:
		var idx := (_next_player + i) % _pool.size()
		if not _pool[idx].playing:
			_next_player = (idx + 1) % _pool.size()
			return _pool[idx]
	var stolen := _pool[_next_player]
	_next_player = (_next_player + 1) % _pool.size()
	return stolen
