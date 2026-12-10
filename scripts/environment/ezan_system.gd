class_name EzanSystem
extends Node
## The call to prayer at the five prayer times of the game clock. It is heard
## from the nearest mosques' minarets (markers in the "ezan_speaker" group,
## placed by the region builder), each one starting a few seconds after the
## other as across a real Istanbul neighbourhood, with distance fade, air
## absorption and a wide reverb.
##
## Recording: "Beautiful adhan.ogg" by Adam-synagda, Wikimedia Commons, CC0
## (see ASSETS.md).

signal started(prayer: String)

const STREAM := preload("res://assets/audio/ambient/ezan_cc0.ogg")
## Prayer times for the game's sun (sunrise 6:00, sunset 18:00 — an equinox
## day in Istanbul, shifted to that clock). Hours.
const TIMES := [[5.4, "Sabah"], [12.2, "Öğle"], [15.5, "İkindi"], [18.1, "Akşam"], [19.45, "Yatsı"]]
const VOICES := 3
const DELAYS := [0.0, 3.5, 8.0] # s
const MIN_SPACING := 80.0 # m between the minarets chosen
const MAX_RANGE := 1600.0 # m
const BUS := "Ezan"

## Node with `time_of_day` (EnvironmentController).
var environment: Node
var _last_time := -1.0
var _players: Array[AudioStreamPlayer3D] = []


func _ready() -> void:
	if AudioServer.get_bus_index(BUS) < 0:
		AudioServer.add_bus()
		var i := AudioServer.bus_count - 1
		AudioServer.set_bus_name(i, BUS)
		AudioServer.set_bus_send(i, "Master")
		var reverb := AudioEffectReverb.new()
		reverb.room_size = 0.92
		reverb.damping = 0.45
		reverb.spread = 1.0
		reverb.predelay_msec = 90.0
		reverb.wet = 0.32
		reverb.dry = 0.85
		AudioServer.add_bus_effect(i, reverb)


func _process(_delta: float) -> void:
	if environment == null:
		return
	var t: float = environment.get("time_of_day")
	if _last_time >= 0.0:
		var step := fposmod(t - _last_time, 24.0)
		# Only when the clock runs forward (not on a jump from the menu).
		if step > 0.0 and step < 0.5:
			for e: Array in TIMES:
				var ahead := fposmod(float(e[0]) - _last_time, 24.0)
				if ahead > 0.0 and ahead <= step:
					play(e[1])
	_last_time = t


## Starts the ezan from the nearest minarets. Returns false when there is no
## mosque in range (e.g. outside Istanbul).
func play(prayer := "") -> bool:
	stop()
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return false
	var here := cam.global_position
	var speakers: Array[Vector3] = []
	for n in get_tree().get_nodes_in_group("ezan_speaker"):
		var p: Vector3 = (n as Node3D).global_position
		if p.distance_to(here) < MAX_RANGE:
			speakers.append(p)
	speakers.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_squared_to(here) < b.distance_squared_to(here))
	var chosen: Array[Vector3] = []
	for p in speakers:
		var ok := true
		for c in chosen:
			if c.distance_to(p) < MIN_SPACING:
				ok = false
				break
		if ok:
			chosen.append(p)
			if chosen.size() >= VOICES:
				break
	if chosen.is_empty():
		return false
	for i in chosen.size():
		var pl := AudioStreamPlayer3D.new()
		pl.name = "Ezan%d" % i
		pl.stream = STREAM
		pl.bus = BUS
		pl.unit_size = 45.0
		pl.max_db = 4.0
		pl.volume_db = 0.0 if i == 0 else -3.0
		pl.max_distance = MAX_RANGE
		pl.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		pl.attenuation_filter_cutoff_hz = 3500.0
		pl.attenuation_filter_db = -16.0
		pl.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_DISABLED
		add_child(pl)
		pl.global_position = chosen[i]
		_players.append(pl)
		pl.finished.connect(pl.queue_free)
		get_tree().create_timer(DELAYS[i]).timeout.connect(func() -> void:
			if is_instance_valid(pl):
				pl.play())
	started.emit(prayer)
	return true


func stop() -> void:
	for pl in _players:
		if is_instance_valid(pl):
			pl.queue_free()
	_players.clear()


func is_playing() -> bool:
	for pl in _players:
		if is_instance_valid(pl) and pl.playing:
			return true
	return false


## Name of the next prayer and hours until it, for the HUD.
func next_prayer() -> Array:
	var t: float = environment.get("time_of_day") if environment else 0.0
	var best: Array = TIMES[0]
	var best_dt := 99.0
	for e: Array in TIMES:
		var dt := fposmod(float(e[0]) - t, 24.0)
		if dt < best_dt:
			best_dt = dt
			best = e
	return [best[1], best_dt]
