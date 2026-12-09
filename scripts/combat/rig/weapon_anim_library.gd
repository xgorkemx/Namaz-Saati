class_name WeaponAnimLibrary
extends RefCounted
## Builds the weapon action clips (AnimationPlayer resources) that drive
## WeaponRig properties: draw, holster, per-category reload / empty reload,
## shotgun shell loading, pump and bolt cycling.
##
## Every clip is authored over a normalised length of 1 s and played back
## with speed = 1 / duration, so the weapon's data (`reload_time`,
## `draw_time`, ...) sets the real timing. Clips start and end at the rig's
## rest values, so switching between them never pops.
##
## Animated rig properties (see WeaponRig):
##   holster_t   0 = weapon held, 1 = weapon in its holster socket
##   rh_w, lh_w  right / left hand IK weight
##   lh_mag, lh_pouch, lh_action   left-hand target blends
##   rh_action   right hand to the bolt handle
##   mag_off     magazine offset (weapon space), mag_hand 1 = mag in left hand
##   mag_vis     magazine visible (> 0.5)
##   action_t    slide / pump / bolt / charging handle travel 0..1
##   clip_pos, clip_rot   extra weapon offset (weapon space, rot in degrees)
## Method keys call `_anim_event(name)` → WeaponRig.anim_event signal; the
## combat controller uses them for sounds and the actual ammo transfer.

const REST := {
	"holster_t": 0.0, "rh_w": 1.0, "lh_w": 1.0, "lh_mag": 0.0, "lh_pouch": 0.0,
	"lh_action": 0.0, "rh_action": 0.0, "mag_off": Vector3.ZERO, "mag_hand": 0.0,
	"mag_vis": 1.0, "action_t": 0.0, "clip_pos": Vector3.ZERO, "clip_rot": Vector3.ZERO,
}


static func build() -> AnimationLibrary:
	var lib := AnimationLibrary.new()
	lib.add_animation(&"draw", _draw())
	lib.add_animation(&"holster", _holster())
	lib.add_animation(&"reload_pistol", _reload_pistol(false))
	lib.add_animation(&"reload_pistol_empty", _reload_pistol(true))
	lib.add_animation(&"reload_rifle", _reload_rifle(false))
	lib.add_animation(&"reload_rifle_empty", _reload_rifle(true))
	lib.add_animation(&"shell_start", _shell_start())
	lib.add_animation(&"shell_insert", _shell_insert())
	lib.add_animation(&"shell_end", _shell_end())
	lib.add_animation(&"pump", _pump())
	lib.add_animation(&"bolt", _bolt())
	lib.add_animation(&"charge", _charge())
	return lib


# --- Helpers -----------------------------------------------------------------

## keys: Array of [time, value] pairs.
static func _track(a: Animation, prop: String, keys: Array, cubic := true) -> void:
	var t := a.add_track(Animation.TYPE_VALUE)
	a.track_set_path(t, NodePath(".:" + prop))
	a.value_track_set_update_mode(t, Animation.UPDATE_CONTINUOUS)
	a.track_set_interpolation_type(t, Animation.INTERPOLATION_CUBIC if cubic else Animation.INTERPOLATION_LINEAR)
	for k: Array in keys:
		a.track_insert_key(t, k[0], k[1])


## Discrete (step) track, e.g. visibility / attachment switches.
static func _step(a: Animation, prop: String, keys: Array) -> void:
	var t := a.add_track(Animation.TYPE_VALUE)
	a.track_set_path(t, NodePath(".:" + prop))
	a.value_track_set_update_mode(t, Animation.UPDATE_CONTINUOUS)
	a.track_set_interpolation_type(t, Animation.INTERPOLATION_NEAREST)
	for k: Array in keys:
		a.track_insert_key(t, k[0], k[1])


static func _events(a: Animation, keys: Array) -> void:
	var t := a.add_track(Animation.TYPE_METHOD)
	a.track_set_path(t, NodePath("."))
	for k: Array in keys:
		a.track_insert_key(t, k[0], {"method": &"_anim_event", "args": [k[1]]})


static func _new() -> Animation:
	var a := Animation.new()
	a.length = 1.0
	a.loop_mode = Animation.LOOP_NONE
	return a


# --- Draw / holster ------------------------------------------------------------

static func _draw() -> Animation:
	var a := _new()
	# Hand reaches the holstered weapon, pulls it out along an arc (the rig
	# adds the socket-specific arc), support hand joins at the end.
	_track(a, "rh_w", [[0.0, 0.0], [0.3, 1.0], [1.0, 1.0]])
	_track(a, "holster_t", [[0.0, 1.0], [0.3, 1.0], [0.85, 0.0], [1.0, 0.0]])
	_track(a, "lh_w", [[0.0, 0.0], [0.65, 0.0], [1.0, 1.0]])
	_track(a, "clip_rot", [[0.0, Vector3.ZERO], [0.85, Vector3(6, 0, 0)], [1.0, Vector3.ZERO]])
	_events(a, [[0.28, "grab"], [0.9, "ready"]])
	return a


static func _holster() -> Animation:
	var a := _new()
	_track(a, "lh_w", [[0.0, 1.0], [0.3, 0.0], [1.0, 0.0]])
	_track(a, "holster_t", [[0.0, 0.0], [0.15, 0.0], [0.72, 1.0], [1.0, 1.0]])
	_track(a, "rh_w", [[0.0, 1.0], [0.72, 1.0], [1.0, 0.0]])
	_events(a, [[0.7, "stowed"]])
	return a


# --- Reloads ---------------------------------------------------------------------

## Pistol: thumb the release, old magazine drops free, support hand fetches a
## new one from the belt, seats it with a push; from empty the support hand
## then racks / releases the locked slide.
static func _reload_pistol(empty: bool) -> Animation:
	var a := _new()
	var end := 0.78 if empty else 1.0
	_track(a, "clip_rot", [[0.0, Vector3.ZERO], [0.12, Vector3(18, 0, 22)], [end - 0.12, Vector3(14, 0, 18)],
		[end, Vector3(4, 0, 4)], [1.0, Vector3.ZERO]])
	_track(a, "clip_pos", [[0.0, Vector3.ZERO], [0.12, Vector3(0.03, -0.04, 0.07)], [end - 0.1, Vector3(0.03, -0.04, 0.06)],
		[1.0, Vector3.ZERO]])
	# Old magazine slides out and is dropped (rig spawns a falling copy).
	_track(a, "mag_off", [[0.0, Vector3.ZERO], [0.1, Vector3.ZERO], [0.2, Vector3(0, -0.07, 0.01)],
		[0.21, Vector3(0, -0.1, 0.0)], [0.52, Vector3(0, -0.1, 0.0)], [0.64, Vector3.ZERO], [1.0, Vector3.ZERO]], false)
	_step(a, "mag_vis", [[0.0, 1.0], [0.21, 0.0], [0.36, 1.0]])
	_step(a, "mag_hand", [[0.0, 0.0], [0.36, 1.0], [0.53, 0.0]])
	# Support hand: off the grip → pouch → magazine well → back.
	_track(a, "lh_pouch", [[0.0, 0.0], [0.08, 0.0], [0.3, 1.0], [0.38, 1.0], [0.5, 0.0], [1.0, 0.0]])
	_track(a, "lh_mag", [[0.0, 0.0], [0.3, 0.0], [0.36, 1.0], [0.66, 1.0], [0.76, 0.0] if not empty else [0.7, 0.0], [1.0, 0.0]])
	var ev := [[0.1, "mag_out"], [0.21, "mag_drop"], [0.36, "mag_grab"], [0.64, "mag_in"]]
	if empty:
		_track(a, "lh_action", [[0.0, 0.0], [0.7, 0.0], [0.78, 1.0], [0.9, 1.0], [1.0, 0.0]])
		_track(a, "action_t", [[0.0, 1.0], [0.8, 1.0], [0.84, 1.0], [0.87, 0.0], [1.0, 0.0]], false)
		ev.append([0.85, "slide_release"])
	_events(a, ev)
	return a


## Rifle / SMG / magazine-fed long guns: support hand strips the old
## magazine, stows it at the belt, brings a fresh one, rocks it in; from
## empty it also works the charging handle / bolt.
static func _reload_rifle(empty: bool) -> Animation:
	var a := _new()
	var end := 0.76 if empty else 1.0
	_track(a, "clip_rot", [[0.0, Vector3.ZERO], [0.14, Vector3(8, -6, -24)], [end - 0.1, Vector3(6, -4, -20)],
		[end, Vector3(2, 0, -6)], [1.0, Vector3.ZERO]])
	_track(a, "clip_pos", [[0.0, Vector3.ZERO], [0.14, Vector3(0.02, -0.05, 0.05)], [end - 0.1, Vector3(0.02, -0.04, 0.05)],
		[1.0, Vector3.ZERO]])
	_track(a, "lh_mag", [[0.0, 0.0], [0.16, 1.0], [0.72, 1.0], [0.8 if not empty else 0.72, 0.0], [1.0, 0.0]])
	_track(a, "lh_pouch", [[0.0, 0.0], [0.28, 0.0], [0.42, 1.0], [0.5, 1.0], [0.62, 0.0], [1.0, 0.0]])
	_track(a, "mag_off", [[0.0, Vector3.ZERO], [0.18, Vector3.ZERO], [0.27, Vector3(0, -0.16, 0.04)],
		[0.6, Vector3(0, -0.16, 0.04)], [0.64, Vector3(0, -0.07, 0.02)], [0.7, Vector3.ZERO], [1.0, Vector3.ZERO]])
	_step(a, "mag_hand", [[0.0, 0.0], [0.2, 1.0], [0.64, 0.0]])
	# Old magazine swapped for a new one inside the pouch.
	_events(a, [[0.2, "mag_out"], [0.46, "mag_swap"], [0.7, "mag_in"]] + ([[0.86, "charge"]] if empty else []))
	if empty:
		_track(a, "lh_action", [[0.0, 0.0], [0.72, 0.0], [0.8, 1.0], [0.92, 1.0], [1.0, 0.0]])
		_track(a, "action_t", [[0.0, 0.0], [0.82, 0.0], [0.87, 1.0], [0.91, 0.0], [1.0, 0.0]], false)
	return a


## Shotgun tube loading: weapon rolls to expose the loading port.
static func _shell_start() -> Animation:
	var a := _new()
	_track(a, "clip_rot", [[0.0, Vector3.ZERO], [1.0, Vector3(10, 0, -55)]])
	_track(a, "clip_pos", [[0.0, Vector3.ZERO], [1.0, Vector3(0.03, -0.06, 0.08)]])
	_track(a, "lh_pouch", [[0.0, 0.0], [1.0, 1.0]])
	return a


static func _shell_insert() -> Animation:
	var a := _new()
	_step(a, "clip_rot", [[0.0, Vector3(10, 0, -55)]])
	_step(a, "clip_pos", [[0.0, Vector3(0.03, -0.06, 0.08)]])
	# Pouch → loading port (the "action" anchor while loading) → pouch.
	_track(a, "lh_pouch", [[0.0, 1.0], [0.4, 0.0], [0.7, 0.0], [1.0, 1.0]])
	_track(a, "lh_action", [[0.0, 0.0], [0.4, 1.0], [0.7, 1.0], [1.0, 0.0]])
	_events(a, [[0.6, "shell"]])
	return a


static func _shell_end() -> Animation:
	var a := _new()
	_track(a, "clip_rot", [[0.0, Vector3(10, 0, -55)], [1.0, Vector3.ZERO]])
	_track(a, "clip_pos", [[0.0, Vector3(0.03, -0.06, 0.08)], [1.0, Vector3.ZERO]])
	_track(a, "lh_pouch", [[0.0, 1.0], [0.8, 0.0], [1.0, 0.0]])
	return a


## Pump cycle: the support hand rides the fore-end back and forward.
static func _pump() -> Animation:
	var a := _new()
	_track(a, "action_t", [[0.0, 0.0], [0.35, 1.0], [0.45, 1.0], [0.8, 0.0], [1.0, 0.0]])
	_track(a, "clip_rot", [[0.0, Vector3.ZERO], [0.4, Vector3(3, 0, 3)], [1.0, Vector3.ZERO]])
	_events(a, [[0.05, "pump"]])
	return a


## Bolt-action cycle: firing hand lifts and draws the bolt, weapon cants.
static func _bolt() -> Animation:
	var a := _new()
	_track(a, "rh_action", [[0.0, 0.0], [0.2, 1.0], [0.8, 1.0], [1.0, 0.0]])
	_track(a, "action_t", [[0.0, 0.0], [0.25, 0.0], [0.45, 1.0], [0.55, 1.0], [0.75, 0.0], [1.0, 0.0]])
	_track(a, "clip_rot", [[0.0, Vector3.ZERO], [0.3, Vector3(4, 0, 14)], [0.75, Vector3(4, 0, 14)], [1.0, Vector3.ZERO]])
	_events(a, [[0.22, "bolt"]])
	return a


## Charging handle / slide rack on its own (e.g. after drawing an empty gun).
static func _charge() -> Animation:
	var a := _new()
	_track(a, "lh_action", [[0.0, 0.0], [0.35, 1.0], [0.75, 1.0], [1.0, 0.0]])
	_track(a, "action_t", [[0.0, 0.0], [0.4, 0.0], [0.55, 1.0], [0.62, 0.0], [1.0, 0.0]], false)
	_track(a, "clip_rot", [[0.0, Vector3.ZERO], [0.35, Vector3(6, 0, -10)], [0.8, Vector3(6, 0, -10)], [1.0, Vector3.ZERO]])
	_events(a, [[0.5, "charge"]])
	return a
