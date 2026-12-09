class_name Crosshair
extends Control
## Dynamic combat crosshair (GTA-style): a faint dot while armed, a full
## four-line crosshair while aiming / firing whose gap follows the weapon's
## real spread cone, target colouring, an obstruction "X" where the muzzle
## line is blocked, and hit markers.
##
## Reads the duck-typed combat controller every frame (see bind()).

const COLOR_NORMAL := Color(1, 1, 1)
const COLOR_ENEMY := Color(1, 0.24, 0.2)
const COLOR_DEAD := Color(0.62, 0.62, 0.64)
const COLOR_OUTLINE := Color(0, 0, 0, 0.55)
const COLOR_HEADSHOT := Color(1, 0.8, 0.35)

## Design sizes at 1080p (scaled by CombatUIStyle.ui_scale()).
const LINE_LEN := 9.0
const LINE_W := 2.0
const DOT_R := 1.7
const MIN_GAP := 3.0
const MAX_GAP := 220.0
## Alpha of the lone dot while armed but not aiming.
const IDLE_DOT_ALPHA := 0.55
const HIT_TIME := 0.25
const KILL_TIME := 0.4

var combat: Object
var camera: Camera3D

var _alpha := 0.0  # overall visibility
var _lines := 0.0  # 0 = dot only, 1 = full crosshair
var _gap := 12.0
var _offset := Vector2.ZERO
var _color := COLOR_NORMAL
var _fire_boost := 0.0
var _hit_t := 0.0
var _hit_dur := HIT_TIME
var _hit_kill := false
var _hit_head := false
var _obstruction: Variant = null
var _obstruction_a := 0.0
var _shotgun := false


func _ready() -> void:
	CombatUIStyle.fill_parent(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func bind(p_combat: Object, p_camera: Camera3D) -> void:
	combat = p_combat
	camera = p_camera
	if combat == null:
		return
	if combat.has_signal("hit_confirmed") and not combat.is_connected("hit_confirmed", show_hit):
		combat.connect("hit_confirmed", show_hit)
	if combat.has_signal("fired") and not combat.is_connected("fired", _on_fired):
		combat.connect("fired", _on_fired)


## Shows a hit marker (also called automatically from combat.hit_confirmed).
func show_hit(killed: bool, headshot: bool) -> void:
	_hit_kill = killed
	_hit_head = headshot
	_hit_dur = KILL_TIME if killed else HIT_TIME
	_hit_t = _hit_dur
	queue_redraw()


func _on_fired(_id: StringName) -> void:
	_fire_boost = 1.0


## Converts a cone half-angle (degrees) to a pixel radius on screen.
func spread_to_pixels(spread_deg: float) -> float:
	var vp := get_viewport_rect().size
	var fov := 70.0
	var half := vp.y * 0.5
	if camera:
		fov = camera.fov
		if camera.keep_aspect == Camera3D.KEEP_WIDTH:
			half = vp.x * 0.5
	var t := tan(deg_to_rad(clampf(fov, 1.0, 179.0)) * 0.5)
	return tan(deg_to_rad(clampf(spread_deg, 0.0, 89.0))) / t * half


func _process(delta: float) -> void:
	if combat == null:
		if _alpha > 0.0:
			_alpha = 0.0
			queue_redraw()
		return
	var s := CombatUIStyle.ui_scale(self)
	var st: String = combat.state
	var inv: WeaponInventory = combat.inventory
	var data: WeaponData = inv.equipped_data() if inv else null
	var armed := st != "unarmed" and data != null
	var scoped: bool = combat.is_scoped()
	var aim: float = clampf(combat.aim_weight, 0.0, 1.0)
	_shotgun = data != null and data.pellets > 1

	_fire_boost = maxf(0.0, _fire_boost - delta * 2.5)
	if st == "firing":
		_fire_boost = 1.0

	# Visibility: dot while armed, lines with aim / firing, nothing when
	# scoped (scope reticle) or while holstered / switching / sprinting.
	var target_alpha := 0.0
	var target_lines := 0.0
	if armed and not scoped:
		target_lines = maxf(aim, _fire_boost)
		target_alpha = lerpf(IDLE_DOT_ALPHA, 1.0, target_lines)
		if st == "sprinting" or st == "holstering" or st == "switching" or st == "drawing":
			target_lines = 0.0
			target_alpha = IDLE_DOT_ALPHA * 0.6
	var k := 1.0 - exp(-delta * 14.0)
	_alpha = lerpf(_alpha, target_alpha, k)
	_lines = lerpf(_lines, target_lines, k)

	# Gap follows the real spread cone.
	var spread: float = combat.current_spread_deg() if armed else 2.0
	var gap := clampf(spread_to_pixels(spread), MIN_GAP * s, MAX_GAP * s)
	_gap = lerpf(_gap, gap, 1.0 - exp(-delta * 18.0))

	# Recoil-driven aim point (already smoothed by the controller; this only
	# removes per-frame jitter).
	var off: Vector2 = combat.crosshair_offset
	_offset = _offset.lerp(off, 1.0 - exp(-delta * 30.0))

	var kind: String = combat.target_kind
	var want := COLOR_NORMAL
	if kind == "enemy":
		want = COLOR_ENEMY
	elif kind == "dead":
		want = COLOR_DEAD
	_color = _color.lerp(want, 1.0 - exp(-delta * 20.0))

	var ob: Variant = combat.obstruction_point
	if ob is Vector2 and armed and not scoped:
		_obstruction = ob
		_obstruction_a = minf(1.0, _obstruction_a + delta * 10.0)
	else:
		_obstruction_a = maxf(0.0, _obstruction_a - delta * 10.0)

	if _hit_t > 0.0:
		_hit_t = maxf(0.0, _hit_t - delta)
	queue_redraw()


func _draw() -> void:
	var s := CombatUIStyle.ui_scale(self)
	var centre := size * 0.5 + _offset
	if _alpha > 0.01:
		_draw_crosshair(centre, s)
	if _obstruction_a > 0.01 and _obstruction is Vector2 and _alpha > 0.01:
		_draw_x(_obstruction, 6.5 * s, maxf(1.5, 2.0 * s), Color(1, 1, 1, 0.9 * _obstruction_a * _alpha))
	if _hit_t > 0.0:
		_draw_hit(size * 0.5 + _offset, s)


func _draw_crosshair(c: Vector2, s: float) -> void:
	var col := Color(_color, _alpha)
	var out := Color(COLOR_OUTLINE, COLOR_OUTLINE.a * _alpha)
	var w := maxf(1.0, LINE_W * s)
	var ow := w + maxf(1.0, 2.0 * s)
	# Centre dot.
	var r := maxf(1.2, DOT_R * s)
	draw_circle(c, r + maxf(1.0, 1.0 * s), out, true, -1.0, true)
	draw_circle(c, r, col, true, -1.0, true)
	if _lines < 0.02:
		return
	var la := _lines
	col.a *= la
	out.a *= la
	var gap := _gap + (1.0 - la) * 6.0 * s
	if _shotgun:
		# Pellet cone: a ring at the spread radius plus four short ticks.
		var segs := 48
		draw_arc(c, gap, 0.0, TAU, segs, out, ow, true)
		draw_arc(c, gap, 0.0, TAU, segs, Color(col, col.a * 0.8), w * 0.75, true)
	var ln := LINE_LEN * s * (0.6 if _shotgun else 1.0)
	for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		var a := c + d * gap
		var b := c + d * (gap + ln)
		draw_line(a - d * 0.5 * s, b + d * 0.5 * s, out, ow, true)
	for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		draw_line(c + d * gap, c + d * (gap + ln), col, w, true)


func _draw_x(p: Vector2, r: float, w: float, col: Color) -> void:
	var out := Color(0, 0, 0, 0.6 * col.a)
	for pass_i in 2:
		var c := out if pass_i == 0 else col
		var ww := w + 2.0 if pass_i == 0 else w
		draw_line(p + Vector2(-r, -r), p + Vector2(r, r), c, ww, true)
		draw_line(p + Vector2(-r, r), p + Vector2(r, -r), c, ww, true)
	# Small ring makes the marker read as "blocked" rather than a hit.
	draw_arc(p, r * 1.55, 0.0, TAU, 24, Color(col, col.a * 0.55), maxf(1.0, w * 0.6), true)


func _draw_hit(c: Vector2, s: float) -> void:
	var t := 1.0 - _hit_t / _hit_dur  # 0 -> 1
	var a := 1.0 - ease(t, 2.2)
	var pop := 1.0 + 0.45 * (1.0 - ease(minf(t * 3.0, 1.0), 0.4))
	var inner := (7.0 if not _hit_kill else 8.0) * s * pop
	var outer := inner + (7.0 if not _hit_kill else 11.0) * s
	var w := maxf(1.5, (2.0 if not _hit_kill else 2.8) * s)
	var col := COLOR_NORMAL
	if _hit_kill:
		col = COLOR_ENEMY
	elif _hit_head:
		col = COLOR_HEADSHOT
	col.a = a
	var out := Color(0, 0, 0, 0.6 * a)
	var dirs: Array[Vector2] = [Vector2(1, 1).normalized(), Vector2(-1, 1).normalized(),
		Vector2(1, -1).normalized(), Vector2(-1, -1).normalized()]
	for d in dirs:
		draw_line(c + d * inner, c + d * outer, out, w + maxf(1.0, 2.0 * s), true)
	for d in dirs:
		draw_line(c + d * inner, c + d * outer, col, w, true)
	if _hit_head:
		# Headshot: second, outer set of short ticks.
		var i2 := outer + 3.0 * s
		var o2 := i2 + 4.5 * s
		for d in dirs:
			draw_line(c + d * i2, c + d * o2, out, w + maxf(1.0, 2.0 * s), true)
			draw_line(c + d * i2, c + d * o2, col, w, true)
