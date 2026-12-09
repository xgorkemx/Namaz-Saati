class_name WeaponFX
extends Node3D
## Pooled weapon visual effects: muzzle flash (+ flash light), muzzle smoke,
## ejected casings, tracers and bullet impacts (particles, bullet-hole decals
## and impact sounds).
##
## Usage (once per world):
##   var fx := WeaponFX.new()
##   world.add_child(fx)
##   fx.audio = weapon_audio  # optional, null = silent
##   fx.muzzle_flash(muzzle_xform, 1.0)
##   fx.impact(hit.position, hit.normal, WeaponFX.surface_for(hit.collider, hit.normal, hit.position), hit.collider, dir)
##
## Everything is created once in _ready() (warm-up); afterwards no nodes are
## created per shot: every effect type is a fixed round-robin pool and the
## oldest instance is recycled when a pool is exhausted.
##
## Particles are GPUParticles3D (one-shot, restart() reuse, world space): an
## idle emitter costs nothing, an active one is a single compute dispatch +
## one draw, and the CPU never touches individual particles, which matters
## next to the procedural city. All textures are generated procedurally once
## and cached in static vars (shared by every WeaponFX instance).
##
## Decals only project onto render layer DECAL_CULL_MASK (layer 1, the default
## VisualInstance3D layer). Put character meshes on another render layer
## (e.g. 2) if bullet holes must never paint them; flesh impacts never spawn a
## decal anyway.

const MUZZLE_SHADER := preload("res://assets/materials/shaders/weapon_muzzle_flash.gdshader")
const TRACER_SHADER := preload("res://assets/materials/shaders/weapon_tracer.gdshader")

# --- Pool sizes ---------------------------------------------------------------
const FLASH_RIGS := 4
const FLASH_LIGHTS := 2
const SMOKE_POOL := 6
const CASING_POOL := 24
const TRACER_POOL := 16
const DECAL_POOL := 64
const DUST_POOL := 8
const CHIP_POOL := 8
const SPARK_POOL := 8
const BLOOD_POOL := 6
const SHARD_POOL := 4
const IMPACT_FLASH_POOL := 4

# --- Timing (seconds) ---------------------------------------------------------
const FLASH_TIME := 0.04
const LIGHT_TIME := 0.055
const IMPACT_FLASH_TIME := 0.035
const CASING_LIFE := 6.0
const CASING_SHRINK := 0.5

## Render layers bullet-hole decals project onto (bit 1 = default layer).
const DECAL_CULL_MASK := 1
const DECAL_DEPTH := 0.08
const DECAL_TEX_SIZE := 128

const FLASH_LIGHT_COLOR := Color(1.0, 0.62, 0.3)
const FLASH_LIGHT_ENERGY := 2.0
const FLASH_LIGHT_RANGE := 5.0

const CASING_VOLUME_DB := -18.0
const IMPACT_VOLUME_DB := -8.0

## Casing kind -> [radius, length, mass]. Real dimensions in metres / kg.
const CASING_SPECS := {
	"pistol": [0.00485, 0.019, 0.005],
	"rifle": [0.0055, 0.050, 0.012],
	"shell": [0.0100, 0.070, 0.020],
}

var audio: WeaponAudio

var _rng := RandomNumberGenerator.new()
var _busy := false

# Muzzle flash rigs: each = [star, plume, cone, core] MeshInstance3D.
var _flash_mat: ShaderMaterial
var _rigs: Array[Node3D] = []
var _rig_parts: Array = []
var _rig_on := PackedByteArray()
var _rig_age := PackedFloat32Array()
var _rig_frame := PackedInt64Array()
var _rig_gain := PackedFloat32Array()
var _rig_next := 0

var _lights: Array[OmniLight3D] = []
var _light_on := PackedByteArray()
var _light_age := PackedFloat32Array()
var _light_frame := PackedInt64Array()
var _light_energy := PackedFloat32Array()
var _light_next := 0

var _iflash: Array[MeshInstance3D] = []
var _iflash_on := PackedByteArray()
var _iflash_age := PackedFloat32Array()
var _iflash_frame := PackedInt64Array()
var _iflash_next := 0

# Particle pools: name -> {"nodes": Array[GPUParticles3D], "next": int}.
var _pools: Dictionary = {}

# Casings.
var _casings: Array[RigidBody3D] = []
var _casing_mesh_nodes: Array[MeshInstance3D] = []
var _casing_shapes_nodes: Array[CollisionShape3D] = []
var _casing_on := PackedByteArray()
var _casing_age := PackedFloat32Array()
var _casing_sounded := PackedByteArray()
var _casing_kind: PackedStringArray = PackedStringArray()
var _casing_next := 0

# Tracers.
var _tracers: Array[MeshInstance3D] = []
var _tr_on := PackedByteArray()
var _tr_from := PackedVector3Array()
var _tr_dir := PackedVector3Array()
var _tr_total := PackedFloat32Array()
var _tr_dist := PackedFloat32Array()
var _tr_speed := PackedFloat32Array()
var _tr_len := PackedFloat32Array()
var _tr_frame := PackedInt64Array()
var _tracer_next := 0

# Decals.
var _decals: Array[Decal] = []
var _decal_next := 0

# --- Static caches (procedural resources, built once) ------------------------
static var _soft_tex: Texture2D
static var _decal_tex: Dictionary = {} # variant -> [albedo, normal, orm]
static var _casing_meshes: Dictionary = {} # kind -> ArrayMesh
static var _casing_shapes: Dictionary = {} # kind -> CapsuleShape3D
static var _flash_meshes: Dictionary = {} # "star"/"plume"/"cone"/"core" -> Mesh
static var _tracer_mesh: ArrayMesh
static var _casing_phys: PhysicsMaterial


func _ready() -> void:
	_rng.randomize()
	_build_shared_resources()
	_build_flash_pool()
	_build_particle_pools()
	_build_casing_pool()
	_build_tracer_pool()
	_build_decal_pool()


# =============================================================================
# Public API
# =============================================================================

## Short (~2-3 frames) additive muzzle flash at the barrel tip. `muzzle`: origin
## at the muzzle, -Z basis axis = firing direction. `scale` 1.0 = rifle
## (~25 cm flame), ~0.6 pistol, ~1.3 shotgun. Suppressed: tiny dim glow, no light.
@warning_ignore("shadowed_variable_base_class")
func muzzle_flash(muzzle: Transform3D, scale := 1.0, suppressed := false) -> void:
	if not is_inside_tree():
		return
	var s := maxf(scale, 0.05)
	var b := muzzle.basis.orthonormalized()
	var i := _rig_next
	_rig_next = (i + 1) % FLASH_RIGS
	var rig := _rigs[i]
	rig.global_transform = Transform3D(b, muzzle.origin)
	var parts: Array = _rig_parts[i]
	var star: MeshInstance3D = parts[0]
	var plume: MeshInstance3D = parts[1]
	var cone: MeshInstance3D = parts[2]
	var core: MeshInstance3D = parts[3]
	var flash_seed := _rng.randf() * 97.0
	for p: MeshInstance3D in parts:
		p.set_instance_shader_parameter(&"seed", flash_seed + float(p.get_index()) * 3.1)
	if suppressed:
		star.visible = false
		plume.visible = false
		cone.visible = false
		var cs := 0.05 * s
		core.transform = Transform3D(Basis.from_scale(Vector3(cs, cs, cs)), Vector3(0.0, 0.0, -0.015 * s))
		core.visible = true
		_rig_gain[i] = 0.18
	else:
		var d := 0.3 * s * _rng.randf_range(0.8, 1.2)
		star.transform = Transform3D(Basis(Vector3.BACK, _rng.randf() * TAU) * Basis.from_scale(Vector3(d, d, 1.0)),
				Vector3(0.0, 0.0, -0.05 * s))
		var w := 0.12 * s * _rng.randf_range(0.85, 1.2)
		var l := 0.27 * s * _rng.randf_range(0.75, 1.25)
		plume.transform = Transform3D(Basis(Vector3.BACK, _rng.randf() * TAU) * Basis.from_scale(Vector3(w, w, l)),
				Vector3(0.0, 0.0, -0.005 * s))
		var rc := 0.05 * s * _rng.randf_range(0.85, 1.15)
		var lc := 0.17 * s * _rng.randf_range(0.8, 1.2)
		cone.transform = Transform3D(Basis(Vector3.BACK, _rng.randf() * TAU) * Basis.from_scale(Vector3(rc, rc, lc)),
				Vector3(0.0, 0.0, -0.005 * s))
		var cs2 := 0.1 * s * _rng.randf_range(0.9, 1.1)
		core.transform = Transform3D(Basis.from_scale(Vector3(cs2, cs2, cs2)), Vector3(0.0, 0.0, -0.045 * s))
		star.visible = true
		plume.visible = true
		cone.visible = true
		core.visible = true
		_rig_gain[i] = _rng.randf_range(0.85, 1.1)
		_spawn_flash_light(muzzle.origin - b.z * 0.3 * s, s)
	for p: MeshInstance3D in parts:
		p.set_instance_shader_parameter(&"intensity", _rig_gain[i])
	rig.visible = true
	_rig_on[i] = 1
	_rig_age[i] = 0.0
	_rig_frame[i] = Engine.get_process_frames()
	_busy = true


## Small grey wisp of powder smoke drifting out of the muzzle. `amount` 0..1+.
func muzzle_smoke(muzzle: Transform3D, amount := 1.0) -> void:
	if amount <= 0.0 or not is_inside_tree():
		return
	var e := _take("smoke")
	e.amount_ratio = clampf(amount, 0.2, 1.0)
	var pm := e.process_material as ParticleProcessMaterial
	pm.scale_max = lerpf(0.8, 1.3, clampf(amount - 0.5, 0.0, 1.0))
	_fire(e, Transform3D(muzzle.basis.orthonormalized(), muzzle.origin + (-muzzle.basis.z.normalized()) * 0.03))


## Ejects a pooled physics casing ("pistol" | "rifle" | "shell") to the right
## (+X) of `eject`, slightly up/back, with random tumble.
func eject_casing(eject: Transform3D, kind: String, inherit_velocity := Vector3.ZERO) -> void:
	if not is_inside_tree():
		return
	if not CASING_SPECS.has(kind):
		kind = "pistol"
	var i := _casing_next
	_casing_next = (i + 1) % CASING_POOL
	var c := _casings[i]
	var b := eject.basis.orthonormalized()
	var spec: Array = CASING_SPECS[kind]
	if _casing_kind[i] != kind:
		_casing_kind[i] = kind
		_casing_mesh_nodes[i].mesh = _casing_meshes[kind]
		_casing_shapes_nodes[i].shape = _casing_shapes[kind]
		c.mass = spec[2]
	_casing_mesh_nodes[i].scale = Vector3.ONE
	c.visible = true
	c.process_mode = Node.PROCESS_MODE_INHERIT
	# Casing lies along the barrel (mesh +Y -> -Z of the eject basis, mouth forward).
	var cb := b * Basis(Vector3.RIGHT, -PI * 0.5) * Basis(Vector3.UP, _rng.randf() * TAU)
	c.global_transform = Transform3D(cb, eject.origin)
	var right_speed := _rng.randf_range(2.6, 4.0)
	if kind == "rifle":
		right_speed = _rng.randf_range(3.0, 4.8)
	elif kind == "shell":
		right_speed = _rng.randf_range(1.8, 2.8)
	var v := b.x * right_speed + b.y * _rng.randf_range(1.0, 2.2) + b.z * _rng.randf_range(0.3, 1.1)
	c.linear_velocity = inherit_velocity + v
	var spin_sign := 1.0 if _rng.randf() < 0.5 else -1.0
	c.angular_velocity = b.y * _rng.randf_range(14.0, 32.0) * spin_sign \
			+ b.z * _rng.randf_range(-10.0, 10.0) + b.x * _rng.randf_range(-6.0, 6.0)
	c.sleeping = false
	_casing_on[i] = 1
	_casing_age[i] = 0.0
	_casing_sounded[i] = 0
	_busy = true


## Bright streak travelling from -> to at `speed` m/s, hidden on arrival.
func tracer(from: Vector3, to: Vector3, speed := 500.0) -> void:
	if not is_inside_tree():
		return
	var total := from.distance_to(to)
	if total < 0.5:
		return
	var i := _tracer_next
	_tracer_next = (i + 1) % TRACER_POOL
	var tlen := clampf(speed * 0.006, 1.5, 3.0)
	_tr_on[i] = 1
	_tr_from[i] = from
	_tr_dir[i] = (to - from) / total
	_tr_total[i] = total
	_tr_speed[i] = maxf(speed, 1.0)
	_tr_len[i] = tlen
	_tr_dist[i] = minf(tlen * _rng.randf_range(0.6, 1.0), total)
	_tr_frame[i] = Engine.get_process_frames()
	_update_tracer(i)
	_tracers[i].visible = true
	_busy = true


## Bullet impact effect at `pos` on a surface with `normal`. `surface` is one of
## "concrete", "metal", "flesh", "dirt", "wood", "glass" (see surface_for()).
## `direction` = bullet travel direction (optional, used for sparks / spray).
func impact(pos: Vector3, normal: Vector3, surface: String, collider: Object = null, direction := Vector3.ZERO) -> void:
	if not is_inside_tree():
		return
	var n := normal.normalized() if normal.length_squared() > 1e-8 else Vector3.UP
	var d := direction.normalized() if direction.length_squared() > 1e-8 else -n
	var p := pos + n * 0.01
	match surface:
		"metal":
			var refl := d.bounce(n)
			var spark_dir := (refl + n * 0.6).normalized()
			_fire_dir("sparks", p, spark_dir, Color(1, 1, 1), _rng.randf_range(0.55, 1.0))
			_spawn_impact_flash(p + n * 0.01, 0.09)
			_place_decal(pos, n, "metal", _rng.randf_range(0.05, 0.07), Color(1, 1, 1), collider)
		"flesh":
			var spray := (n * 0.7 - d * 0.3).normalized()
			_fire_dir("blood", pos - d * 0.02, spray, Color(0.32, 0.015, 0.012), 1.0)
		"dirt":
			_fire_dir("dust", p, n, Color(0.45, 0.37, 0.28), 1.0, 1.25)
			_fire_dir("chips", p, n, Color(0.3, 0.26, 0.21), 0.6)
			_place_decal(pos, n, "rough", _rng.randf_range(0.07, 0.1), Color(0.5, 0.46, 0.42), collider)
		"wood":
			_fire_dir("dust", p, n, Color(0.6, 0.5, 0.36), 0.8, 0.9)
			_fire_dir("chips", p, n, Color(0.62, 0.47, 0.3), 1.0)
			_place_decal(pos, n, "rough", _rng.randf_range(0.06, 0.08), Color(0.86, 0.68, 0.46), collider)
		"glass":
			_fire_dir("shards", p, (n - d * 0.5).normalized(), Color(0.85, 0.93, 1.0), 1.0)
			_fire_dir("dust", p, n, Color(0.85, 0.87, 0.9), 0.35, 0.6)
			_place_decal(pos, n, "glass", _rng.randf_range(0.12, 0.18), Color(1, 1, 1), collider)
		_:
			surface = "concrete"
			_fire_dir("dust", p, n, Color(0.62, 0.6, 0.56), 1.0)
			_fire_dir("chips", p, n, Color(0.55, 0.54, 0.51), 0.8)
			_place_decal(pos, n, "rough", _rng.randf_range(0.06, 0.1), Color(0.95, 0.94, 0.92), collider)
	_play_impact_sound(surface, pos)


## Classifies a hit for impact(): "flesh" for hitboxes, "metal" for vehicles
## (or their children), an explicit `surface` meta on the collider wins next,
## then "dirt" for ground-level up-facing hits, otherwise "concrete".
static func surface_for(collider: Object, normal: Vector3, pos: Vector3) -> String:
	if collider != null and is_instance_valid(collider):
		if collider is CollisionObject3D and ((collider as CollisionObject3D).collision_layer & PhysicsLayers.HITBOX) != 0:
			return "flesh"
		if collider is Node:
			var node := collider as Node
			if node.is_in_group(&"hitbox"):
				return "flesh"
			var cur := node
			var depth := 0
			while cur != null and depth < 6:
				if cur.is_in_group(&"vehicles"):
					return "metal"
				cur = cur.get_parent()
				depth += 1
		if collider.has_meta(&"surface"):
			return String(collider.get_meta(&"surface"))
	if normal.y > 0.75 and pos.y < 0.25:
		return "dirt"
	return "concrete"


## Hides every active effect and returns all decals to the pool (level change).
func clear() -> void:
	for i in FLASH_RIGS:
		_rigs[i].visible = false
		_rig_on[i] = 0
	for i in FLASH_LIGHTS:
		_lights[i].visible = false
		_light_on[i] = 0
	for i in IMPACT_FLASH_POOL:
		_iflash[i].visible = false
		_iflash_on[i] = 0
	for i in CASING_POOL:
		_retire_casing(i)
	for i in TRACER_POOL:
		_tracers[i].visible = false
		_tr_on[i] = 0
	for i in DECAL_POOL:
		var dc := _valid_decal(i)
		dc.visible = false
		if dc.get_parent() != self:
			dc.reparent(self, false)
	for key: String in _pools:
		for e: GPUParticles3D in _pools[key]["nodes"]:
			e.emitting = false


# =============================================================================
# Per-frame update
# =============================================================================

func _process(delta: float) -> void:
	if not _busy:
		return
	var busy := false
	var frame := Engine.get_process_frames()

	for i in FLASH_RIGS:
		if _rig_on[i] == 0 or _rig_frame[i] == frame:
			busy = busy or _rig_on[i] != 0
			continue
		_rig_age[i] += delta
		if _rig_age[i] >= FLASH_TIME:
			_rig_on[i] = 0
			_rigs[i].visible = false
			continue
		var k := 1.0 - _rig_age[i] / FLASH_TIME
		var g := _rig_gain[i] * (0.35 + 0.65 * k)
		for p: MeshInstance3D in _rig_parts[i]:
			p.set_instance_shader_parameter(&"intensity", g)
		busy = true

	for i in FLASH_LIGHTS:
		if _light_on[i] == 0 or _light_frame[i] == frame:
			busy = busy or _light_on[i] != 0
			continue
		_light_age[i] += delta
		if _light_age[i] >= LIGHT_TIME:
			_light_on[i] = 0
			_lights[i].visible = false
			continue
		var kl := 1.0 - _light_age[i] / LIGHT_TIME
		_lights[i].light_energy = _light_energy[i] * kl * kl
		busy = true

	for i in IMPACT_FLASH_POOL:
		if _iflash_on[i] == 0 or _iflash_frame[i] == frame:
			busy = busy or _iflash_on[i] != 0
			continue
		_iflash_age[i] += delta
		if _iflash_age[i] >= IMPACT_FLASH_TIME:
			_iflash_on[i] = 0
			_iflash[i].visible = false
			continue
		_iflash[i].set_instance_shader_parameter(&"intensity", 1.0 - 0.6 * _iflash_age[i] / IMPACT_FLASH_TIME)
		busy = true

	for i in TRACER_POOL:
		if _tr_on[i] == 0:
			continue
		busy = true
		if _tr_frame[i] == frame:
			continue
		_tr_dist[i] += _tr_speed[i] * delta
		if _tr_dist[i] - _tr_len[i] >= _tr_total[i]:
			_tr_on[i] = 0
			_tracers[i].visible = false
			continue
		_update_tracer(i)

	for i in CASING_POOL:
		if _casing_on[i] == 0:
			continue
		busy = true
		_casing_age[i] += delta
		var age := _casing_age[i]
		if age >= CASING_LIFE:
			_retire_casing(i)
		elif age > CASING_LIFE - CASING_SHRINK:
			var sc := maxf((CASING_LIFE - age) / CASING_SHRINK, 0.01)
			_casing_mesh_nodes[i].scale = Vector3(sc, sc, sc)

	_busy = busy


# =============================================================================
# Internals: spawning helpers
# =============================================================================

func _spawn_flash_light(pos: Vector3, s: float) -> void:
	var i := _light_next
	_light_next = (i + 1) % FLASH_LIGHTS
	var l := _lights[i]
	l.global_position = pos
	l.omni_range = clampf(FLASH_LIGHT_RANGE * s, 2.5, 8.0)
	_light_energy[i] = FLASH_LIGHT_ENERGY * clampf(s, 0.4, 1.6) * _rng.randf_range(0.85, 1.15)
	l.light_energy = _light_energy[i]
	l.visible = true
	_light_on[i] = 1
	_light_age[i] = 0.0
	_light_frame[i] = Engine.get_process_frames()


func _spawn_impact_flash(pos: Vector3, size: float) -> void:
	var i := _iflash_next
	_iflash_next = (i + 1) % IMPACT_FLASH_POOL
	var m := _iflash[i]
	m.global_transform = Transform3D(Basis.from_scale(Vector3.ONE * size * _rng.randf_range(0.8, 1.25)), pos)
	m.set_instance_shader_parameter(&"intensity", 1.0)
	m.set_instance_shader_parameter(&"seed", _rng.randf() * 50.0)
	m.visible = true
	_iflash_on[i] = 1
	_iflash_age[i] = 0.0
	_iflash_frame[i] = Engine.get_process_frames()
	_busy = true


func _take(pool: String) -> GPUParticles3D:
	var entry: Dictionary = _pools[pool]
	var nodes: Array = entry["nodes"]
	var idx: int = entry["next"]
	entry["next"] = (idx + 1) % nodes.size()
	return nodes[idx]


func _fire(e: GPUParticles3D, xf: Transform3D) -> void:
	e.global_transform = xf
	e.restart()


## Fires an emitter of `pool` at `pos` whose local +Y (emission direction) is `dir`.
func _fire_dir(pool: String, pos: Vector3, dir: Vector3, color: Color, ratio := 1.0, size_mul := 1.0) -> void:
	var e := _take(pool)
	e.amount_ratio = clampf(ratio, 0.05, 1.0)
	var pm := e.process_material as ParticleProcessMaterial
	pm.color = color
	var base: Vector2 = e.get_meta(&"scale_range")
	pm.scale_min = base.x * size_mul
	pm.scale_max = base.y * size_mul
	var b := _basis_from_y(dir) * Basis(Vector3.UP, _rng.randf() * TAU)
	_fire(e, Transform3D(b, pos))


func _place_decal(pos: Vector3, n: Vector3, variant: String, size: float, tint: Color, collider: Object) -> void:
	var i := _decal_next
	_decal_next = (i + 1) % DECAL_POOL
	var dc := _valid_decal(i)
	var tex: Array = _decal_tex[variant]
	dc.texture_albedo = tex[0]
	dc.texture_normal = tex[1]
	dc.texture_orm = tex[2]
	dc.modulate = tint
	dc.size = Vector3(size, DECAL_DEPTH, size)
	var target: Node = self
	if collider != null and is_instance_valid(collider) and _is_moving_body(collider) \
			and (collider as Node).is_inside_tree():
		target = collider as Node
	if dc.get_parent() != target:
		dc.reparent(target, false)
	var b := Basis(n, _rng.randf() * TAU) * _basis_from_y(n)
	dc.global_transform = Transform3D(b, pos)
	dc.visible = true


## Returns pooled decal `i`, recreating it if it was freed together with a
## moving body it had been attached to.
func _valid_decal(i: int) -> Decal:
	var dc := _decals[i]
	if is_instance_valid(dc):
		return dc
	dc = _make_decal()
	_decals[i] = dc
	return dc


func _retire_casing(i: int) -> void:
	_casing_on[i] = 0
	var c := _casings[i]
	c.visible = false
	c.linear_velocity = Vector3.ZERO
	c.angular_velocity = Vector3.ZERO
	c.process_mode = Node.PROCESS_MODE_DISABLED # removes the body from the physics space


func _on_casing_contact(_body: Node, i: int) -> void:
	if _casing_sounded[i] != 0 or _casing_on[i] == 0:
		return
	_casing_sounded[i] = 1
	if audio == null or not is_instance_valid(audio):
		return
	var stream := WeaponAudio.load_stream("shell_casing_%d" % _rng.randi_range(1, 3))
	var pitch := _rng.randf_range(0.92, 1.12)
	if _casing_kind[i] == "shell":
		pitch *= 0.75 # plastic hull: duller, lower
	elif _casing_kind[i] == "rifle":
		pitch *= 0.9
	audio.play_3d(stream, _casings[i].global_position, CASING_VOLUME_DB + _rng.randf_range(-2.0, 1.0),
			pitch, "Weapons", 40.0, 1.5)


func _play_impact_sound(surface: String, pos: Vector3) -> void:
	if audio == null or not is_instance_valid(audio):
		return
	var sname := "impact_concrete"
	var pitch := 1.0
	match surface:
		"metal":
			sname = "impact_metal"
		"flesh":
			sname = "impact_flesh"
		"dirt":
			sname = "impact_dirt"
		"wood":
			pitch = 0.78
		"glass":
			pitch = 1.35
	pitch *= _rng.randf_range(0.92, 1.08)
	audio.play_3d(WeaponAudio.load_stream(sname), pos, IMPACT_VOLUME_DB + _rng.randf_range(-1.5, 1.0),
			pitch, "Weapons", 120.0, 3.0)


func _update_tracer(i: int) -> void:
	var head := minf(_tr_dist[i], _tr_total[i])
	var tail := clampf(_tr_dist[i] - _tr_len[i], 0.0, _tr_total[i])
	var length := maxf(head - tail, 0.001)
	var dir := _tr_dir[i]
	var b := _basis_from_z(-dir)
	b.z *= length
	_tracers[i].global_transform = Transform3D(b, _tr_from[i] + dir * head)


static func _is_moving_body(c: Object) -> bool:
	return c is RigidBody3D or c is CharacterBody3D or c is AnimatableBody3D or c is PhysicalBone3D


## Orthonormal basis whose +Y axis is `y`.
static func _basis_from_y(y: Vector3) -> Basis:
	var yy := y.normalized()
	var ref := Vector3.UP if absf(yy.y) < 0.99 else Vector3.RIGHT
	var x := ref.cross(yy).normalized()
	var z := x.cross(yy)
	return Basis(x, yy, z)


## Orthonormal basis whose +Z axis is `z`.
static func _basis_from_z(z: Vector3) -> Basis:
	var zz := z.normalized()
	var ref := Vector3.UP if absf(zz.y) < 0.99 else Vector3.RIGHT
	var x := ref.cross(zz).normalized()
	var y := zz.cross(x)
	return Basis(x, y, zz)


# =============================================================================
# Internals: pool construction (warm-up)
# =============================================================================

func _build_shared_resources() -> void:
	if _soft_tex == null:
		_soft_tex = _make_soft_texture(64)
	if _decal_tex.is_empty():
		for v: String in ["rough", "metal", "glass"]:
			_decal_tex[v] = _make_decal_textures(v, DECAL_TEX_SIZE)
	if _casing_meshes.is_empty():
		_build_casing_meshes()
	if _flash_meshes.is_empty():
		_flash_meshes["star"] = _make_quad_mesh()
		_flash_meshes["plume"] = _make_plume_mesh()
		_flash_meshes["cone"] = _make_cone_mesh()
		_flash_meshes["core"] = _make_quad_mesh()
	if _tracer_mesh == null:
		_tracer_mesh = _make_tracer_mesh()


func _build_flash_pool() -> void:
	_flash_mat = ShaderMaterial.new()
	_flash_mat.shader = MUZZLE_SHADER
	_rig_on.resize(FLASH_RIGS)
	_rig_age.resize(FLASH_RIGS)
	_rig_frame.resize(FLASH_RIGS)
	_rig_gain.resize(FLASH_RIGS)
	var names := ["star", "plume", "cone", "core"]
	for i in FLASH_RIGS:
		var rig := Node3D.new()
		rig.name = "MuzzleFlash%d" % i
		rig.visible = false
		add_child(rig)
		var parts: Array = []
		for k in names.size():
			var m := MeshInstance3D.new()
			m.name = names[k]
			m.mesh = _flash_meshes[names[k]]
			m.material_override = _flash_mat
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			m.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			m.extra_cull_margin = 0.3
			rig.add_child(m)
			m.set_instance_shader_parameter(&"shape", k)
			parts.append(m)
		_rigs.append(rig)
		_rig_parts.append(parts)
	_light_on.resize(FLASH_LIGHTS)
	_light_age.resize(FLASH_LIGHTS)
	_light_frame.resize(FLASH_LIGHTS)
	_light_energy.resize(FLASH_LIGHTS)
	for i in FLASH_LIGHTS:
		var l := OmniLight3D.new()
		l.name = "FlashLight%d" % i
		l.light_color = FLASH_LIGHT_COLOR
		l.omni_range = FLASH_LIGHT_RANGE
		l.omni_attenuation = 1.4
		l.shadow_enabled = false
		l.light_specular = 0.4
		l.distance_fade_enabled = true
		l.distance_fade_begin = 60.0
		l.distance_fade_length = 20.0
		l.visible = false
		add_child(l)
		_lights.append(l)
	_iflash_on.resize(IMPACT_FLASH_POOL)
	_iflash_age.resize(IMPACT_FLASH_POOL)
	_iflash_frame.resize(IMPACT_FLASH_POOL)
	for i in IMPACT_FLASH_POOL:
		var m := MeshInstance3D.new()
		m.name = "ImpactFlash%d" % i
		m.mesh = _flash_meshes["core"]
		m.material_override = _flash_mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		m.extra_cull_margin = 0.2
		m.visible = false
		add_child(m)
		m.set_instance_shader_parameter(&"shape", 3)
		_iflash.append(m)


func _build_particle_pools() -> void:
	# --- muzzle smoke: lit soft billboards drifting forward then up ---------
	var smoke_mat := _puff_material(Color(0.7, 0.7, 0.7), true)
	_make_pool("smoke", SMOKE_POOL, func() -> GPUParticles3D:
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0, 0, -1)
		pm.spread = 16.0
		pm.initial_velocity_min = 0.35
		pm.initial_velocity_max = 1.1
		pm.damping_min = 1.0
		pm.damping_max = 1.8
		pm.gravity = Vector3(0, 0.3, 0)
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.015
		pm.angle_min = 0.0
		pm.angle_max = 360.0
		pm.angular_velocity_min = -40.0
		pm.angular_velocity_max = 40.0
		pm.scale_min = 0.7
		pm.scale_max = 1.0
		pm.scale_curve = _curve_tex([Vector2(0, 0.22), Vector2(0.35, 0.65), Vector2(1, 1.0)])
		pm.color_ramp = _ramp([0.0, 0.12, 0.5, 1.0], [Color(1, 1, 1, 0), Color(1, 1, 1, 0.55), Color(1, 1, 1, 0.28), Color(1, 1, 1, 0)])
		pm.lifetime_randomness = 0.4
		return _make_emitter(pm, _quad(0.36, smoke_mat), 10, 1.2, 0.85, 2.0, true))

	# --- impact dust puff (colour set per shot) ----------------------------
	var dust_mat := _puff_material(Color(1, 1, 1), true)
	_make_pool("dust", DUST_POOL, func() -> GPUParticles3D:
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0, 1, 0)
		pm.spread = 38.0
		pm.initial_velocity_min = 0.6
		pm.initial_velocity_max = 2.4
		pm.damping_min = 3.0
		pm.damping_max = 5.0
		pm.gravity = Vector3(0, -0.5, 0)
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.02
		pm.angle_min = 0.0
		pm.angle_max = 360.0
		pm.angular_velocity_min = -60.0
		pm.angular_velocity_max = 60.0
		pm.scale_min = 0.6
		pm.scale_max = 1.1
		pm.scale_curve = _curve_tex([Vector2(0, 0.25), Vector2(0.3, 0.7), Vector2(1, 1.0)])
		pm.color_ramp = _ramp([0.0, 0.08, 0.45, 1.0], [Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.75), Color(1, 1, 1, 0.4), Color(1, 1, 1, 0)])
		pm.lifetime_randomness = 0.35
		var e := _make_emitter(pm, _quad(0.3, dust_mat), 10, 1.0, 1.0, 2.0, true)
		e.set_meta(&"scale_range", Vector2(0.6, 1.1))
		return e)

	# --- debris chips: tiny lit boxes with gravity ---------------------------
	var chip_mat := StandardMaterial3D.new()
	chip_mat.vertex_color_use_as_albedo = true
	chip_mat.roughness = 0.9
	_make_pool("chips", CHIP_POOL, func() -> GPUParticles3D:
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0, 1, 0)
		pm.spread = 50.0
		pm.initial_velocity_min = 1.8
		pm.initial_velocity_max = 5.0
		pm.gravity = Vector3(0, -9.8, 0)
		pm.angle_min = 0.0
		pm.angle_max = 360.0
		pm.angular_velocity_min = -720.0
		pm.angular_velocity_max = 720.0
		pm.particle_flag_rotate_y = true
		pm.scale_min = 0.5
		pm.scale_max = 1.5
		pm.scale_curve = _curve_tex([Vector2(0, 1.0), Vector2(0.75, 1.0), Vector2(1, 0.0)])
		pm.lifetime_randomness = 0.5
		var box := BoxMesh.new()
		box.size = Vector3(0.011, 0.007, 0.009)
		box.material = chip_mat
		var e := _make_emitter(pm, box, 8, 0.6, 1.0, 2.5, false)
		e.set_meta(&"scale_range", Vector2(0.5, 1.5))
		return e)

	# --- metal sparks: HDR additive streaks aligned to velocity --------------
	var spark_mat := StandardMaterial3D.new()
	spark_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	spark_mat.vertex_color_use_as_albedo = true
	spark_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	spark_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	spark_mat.disable_fog = true
	_make_pool("sparks", SPARK_POOL, func() -> GPUParticles3D:
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0, 1, 0)
		pm.spread = 55.0
		pm.initial_velocity_min = 3.5
		pm.initial_velocity_max = 9.0
		pm.gravity = Vector3(0, -9.8, 0)
		pm.damping_min = 1.0
		pm.damping_max = 3.0
		pm.particle_flag_align_y = true
		pm.scale_min = 0.6
		pm.scale_max = 1.3
		pm.scale_curve = _curve_tex([Vector2(0, 1.0), Vector2(1, 0.15)])
		var grad := _ramp([0.0, 0.25, 0.7, 1.0], [Color(9.0, 7.5, 4.5, 1), Color(7.0, 3.6, 1.0, 1), Color(3.0, 0.8, 0.12, 0.8), Color(1.0, 0.15, 0.02, 0.0)])
		(grad as GradientTexture1D).use_hdr = true
		pm.color_ramp = grad
		pm.lifetime_randomness = 0.6
		var box := BoxMesh.new()
		box.size = Vector3(0.0035, 0.07, 0.0035)
		box.material = spark_mat
		var e := _make_emitter(pm, box, 16, 0.4, 1.0, 3.0, false)
		e.set_meta(&"scale_range", Vector2(0.6, 1.3))
		return e)

	# --- blood mist: small, dark, quick ---------------------------------------
	var blood_mat := _puff_material(Color(1, 1, 1), false)
	_make_pool("blood", BLOOD_POOL, func() -> GPUParticles3D:
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0, 1, 0)
		pm.spread = 30.0
		pm.initial_velocity_min = 0.4
		pm.initial_velocity_max = 2.2
		pm.damping_min = 4.0
		pm.damping_max = 7.0
		pm.gravity = Vector3(0, -2.0, 0)
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.015
		pm.angle_min = 0.0
		pm.angle_max = 360.0
		pm.scale_min = 0.5
		pm.scale_max = 1.0
		pm.scale_curve = _curve_tex([Vector2(0, 0.3), Vector2(1, 1.0)])
		pm.color_ramp = _ramp([0.0, 0.1, 1.0], [Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.75), Color(1, 1, 1, 0)])
		pm.lifetime_randomness = 0.4
		var e := _make_emitter(pm, _quad(0.16, blood_mat), 10, 0.45, 1.0, 1.5, true)
		e.set_meta(&"scale_range", Vector2(0.5, 1.0))
		return e)

	# --- glass shards: glinting slivers ---------------------------------------
	var shard_mat := StandardMaterial3D.new()
	shard_mat.vertex_color_use_as_albedo = true
	shard_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shard_mat.roughness = 0.05
	shard_mat.metallic_specular = 1.0
	shard_mat.emission_enabled = true
	shard_mat.emission = Color(0.55, 0.65, 0.75)
	shard_mat.emission_energy_multiplier = 0.6
	shard_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_make_pool("shards", SHARD_POOL, func() -> GPUParticles3D:
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0, 1, 0)
		pm.spread = 45.0
		pm.initial_velocity_min = 1.2
		pm.initial_velocity_max = 3.5
		pm.gravity = Vector3(0, -9.8, 0)
		pm.angle_min = 0.0
		pm.angle_max = 360.0
		pm.angular_velocity_min = -900.0
		pm.angular_velocity_max = 900.0
		pm.particle_flag_rotate_y = true
		pm.scale_min = 0.5
		pm.scale_max = 1.4
		pm.scale_curve = _curve_tex([Vector2(0, 1.0), Vector2(0.8, 1.0), Vector2(1, 0.0)])
		pm.lifetime_randomness = 0.4
		var box := BoxMesh.new()
		box.size = Vector3(0.016, 0.0015, 0.011)
		box.material = shard_mat
		var e := _make_emitter(pm, box, 12, 0.75, 1.0, 2.5, false)
		e.set_meta(&"scale_range", Vector2(0.5, 1.4))
		return e)


func _make_pool(pool: String, count: int, factory: Callable) -> void:
	var nodes: Array = []
	for i in count:
		var e: GPUParticles3D = factory.call()
		e.name = "%s%d" % [pool.capitalize(), i]
		add_child(e)
		nodes.append(e)
	_pools[pool] = {"nodes": nodes, "next": 0}


func _make_emitter(pm: ParticleProcessMaterial, draw: Mesh, amount: int, lifetime: float,
		explosiveness: float, extent: float, sort_depth: bool) -> GPUParticles3D:
	var e := GPUParticles3D.new()
	e.process_material = pm
	e.draw_pass_1 = draw
	e.amount = amount
	e.lifetime = lifetime
	e.one_shot = true
	e.explosiveness = explosiveness
	e.randomness = 0.3
	e.fixed_fps = 0
	e.interpolate = false
	e.local_coords = false
	e.emitting = false
	e.visibility_aabb = AABB(Vector3.ONE * -extent, Vector3.ONE * extent * 2.0)
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	if sort_depth:
		e.draw_order = GPUParticles3D.DRAW_ORDER_VIEW_DEPTH
	if not e.has_meta(&"scale_range"):
		e.set_meta(&"scale_range", Vector2(pm.scale_min, pm.scale_max))
	return e


func _puff_material(albedo: Color, lit: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.vertex_color_use_as_albedo = true
	m.albedo_color = albedo
	m.albedo_texture = _soft_tex
	m.roughness = 1.0
	m.metallic_specular = 0.1
	m.proximity_fade_enabled = true
	m.proximity_fade_distance = 0.15
	if not lit:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


static func _quad(size: float, mat: Material) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	q.material = mat
	return q


static func _curve_tex(points: Array) -> CurveTexture:
	var c := Curve.new()
	for p: Vector2 in points:
		c.add_point(p)
	var t := CurveTexture.new()
	t.width = 64
	t.curve = c
	return t


static func _ramp(offsets: Array, colors: Array) -> GradientTexture1D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array(offsets)
	g.colors = PackedColorArray(colors)
	var t := GradientTexture1D.new()
	t.width = 64
	t.gradient = g
	return t


func _build_casing_pool() -> void:
	if _casing_phys == null:
		_casing_phys = PhysicsMaterial.new()
		_casing_phys.bounce = 0.35
		_casing_phys.friction = 0.6
	_casing_on.resize(CASING_POOL)
	_casing_age.resize(CASING_POOL)
	_casing_sounded.resize(CASING_POOL)
	_casing_kind.resize(CASING_POOL)
	for i in CASING_POOL:
		var c := RigidBody3D.new()
		c.name = "Casing%d" % i
		c.collision_layer = 0
		c.collision_mask = PhysicsLayers.WORLD | PhysicsLayers.VEHICLE
		c.continuous_cd = false
		c.mass = CASING_SPECS["pistol"][2]
		c.physics_material_override = _casing_phys
		c.linear_damp = 0.15
		c.angular_damp = 1.2
		c.contact_monitor = true
		c.max_contacts_reported = 1
		c.can_sleep = true
		var shape := CollisionShape3D.new()
		shape.shape = _casing_shapes["pistol"]
		c.add_child(shape)
		var mesh := MeshInstance3D.new()
		mesh.mesh = _casing_meshes["pistol"]
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		mesh.visibility_range_end = 40.0
		c.add_child(mesh)
		c.body_entered.connect(_on_casing_contact.bind(i))
		c.visible = false
		c.process_mode = Node.PROCESS_MODE_DISABLED
		add_child(c)
		_casings.append(c)
		_casing_mesh_nodes.append(mesh)
		_casing_shapes_nodes.append(shape)
		_casing_kind[i] = "pistol"


func _build_tracer_pool() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = TRACER_SHADER
	_tr_on.resize(TRACER_POOL)
	_tr_from.resize(TRACER_POOL)
	_tr_dir.resize(TRACER_POOL)
	_tr_total.resize(TRACER_POOL)
	_tr_dist.resize(TRACER_POOL)
	_tr_speed.resize(TRACER_POOL)
	_tr_len.resize(TRACER_POOL)
	_tr_frame.resize(TRACER_POOL)
	for i in TRACER_POOL:
		var m := MeshInstance3D.new()
		m.name = "Tracer%d" % i
		m.mesh = _tracer_mesh
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		m.extra_cull_margin = 1.0
		m.visible = false
		add_child(m)
		_tracers.append(m)


func _build_decal_pool() -> void:
	for i in DECAL_POOL:
		_decals.append(_make_decal())


func _make_decal() -> Decal:
	var dc := Decal.new()
	dc.name = "BulletHole"
	dc.cull_mask = DECAL_CULL_MASK
	dc.albedo_mix = 1.0
	dc.normal_fade = 0.35
	dc.upper_fade = 0.15
	dc.lower_fade = 0.15
	dc.distance_fade_enabled = true
	dc.distance_fade_begin = 35.0
	dc.distance_fade_length = 10.0
	dc.size = Vector3(0.08, DECAL_DEPTH, 0.08)
	dc.visible = false
	add_child(dc, true)
	return dc


# =============================================================================
# Procedural meshes
# =============================================================================

## Surface of revolution around +Y. `profile` = (radius, y) points; each band
## between consecutive points gets its own normal (smooth around, creased
## along the profile). UV.y runs 0..1 along the profile.
static func _lathe_arrays(profile: PackedVector2Array, segments: int, xf := Transform3D.IDENTITY) -> Array:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	var count := profile.size()
	for k in count - 1:
		var p0 := profile[k]
		var p1 := profile[k + 1]
		var n2 := Vector2(p1.y - p0.y, -(p1.x - p0.x)).normalized()
		var base := verts.size()
		for j in segments + 1:
			var t := TAU * float(j) / float(segments)
			var ct := cos(t)
			var st := sin(t)
			var nrm := xf.basis * Vector3(ct * n2.x, n2.y, st * n2.x)
			verts.append(xf * Vector3(ct * p0.x, p0.y, st * p0.x))
			normals.append(nrm.normalized())
			uvs.append(Vector2(float(j) / segments, float(k) / (count - 1)))
			verts.append(xf * Vector3(ct * p1.x, p1.y, st * p1.x))
			normals.append(nrm.normalized())
			uvs.append(Vector2(float(j) / segments, float(k + 1) / (count - 1)))
		for j in segments:
			var a0 := base + j * 2
			var b0 := a0 + 1
			var a1 := a0 + 2
			var b1 := a0 + 3
			idx.append_array([a0, a1, b0, a1, b1, b0])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	return arrays


static func _build_casing_meshes() -> void:
	var brass := StandardMaterial3D.new()
	brass.albedo_color = Color(0.86, 0.66, 0.3)
	brass.metallic = 1.0
	brass.roughness = 0.3
	var hull := StandardMaterial3D.new()
	hull.albedo_color = Color(0.55, 0.05, 0.04)
	hull.roughness = 0.45
	var seg := 10

	# 9 mm: 9.65 mm x 19.15 mm straight case, extractor groove, open mouth.
	var r := 0.00485
	var h := 0.019 * 0.5
	var pistol := ArrayMesh.new()
	pistol.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _lathe_arrays(PackedVector2Array([
		Vector2(0, -h), Vector2(r, -h), Vector2(r, -h + 0.0011), Vector2(r * 0.84, -h + 0.0014),
		Vector2(r * 0.84, -h + 0.0024), Vector2(r * 0.99, -h + 0.0029), Vector2(r * 0.97, h),
		Vector2(r * 0.84, h), Vector2(r * 0.84, h - 0.004), Vector2(0, h - 0.004)]), seg))
	pistol.surface_set_material(0, brass)
	_casing_meshes["pistol"] = pistol

	# Rifle (5.56-ish bottleneck): 11 mm rim/body, shoulder to a 6.3 mm neck, 50 mm long.
	r = 0.0055
	h = 0.050 * 0.5
	var rifle := ArrayMesh.new()
	rifle.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _lathe_arrays(PackedVector2Array([
		Vector2(0, -h), Vector2(r, -h), Vector2(r, -h + 0.0013), Vector2(r * 0.82, -h + 0.0017),
		Vector2(r * 0.82, -h + 0.003), Vector2(r * 0.99, -h + 0.0036), Vector2(r * 0.9, -h + 0.0375),
		Vector2(0.00315, -h + 0.0415), Vector2(0.00315, h), Vector2(0.0028, h),
		Vector2(0.0028, h - 0.004), Vector2(0, h - 0.004)]), seg))
	rifle.surface_set_material(0, brass)
	_casing_meshes["rifle"] = rifle

	# 12 gauge: 20 mm x 70 mm red plastic hull on a 16 mm brass head with rim.
	r = 0.0100
	h = 0.070 * 0.5
	var shell := ArrayMesh.new()
	shell.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _lathe_arrays(PackedVector2Array([
		Vector2(0, -h), Vector2(r * 1.06, -h), Vector2(r * 1.06, -h + 0.0016), Vector2(r * 0.99, -h + 0.002),
		Vector2(r * 0.99, -h + 0.016), Vector2(r * 0.96, -h + 0.0165)]), seg))
	shell.surface_set_material(0, brass)
	shell.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _lathe_arrays(PackedVector2Array([
		Vector2(r * 0.965, -h + 0.016), Vector2(r * 0.965, h - 0.003), Vector2(r * 0.8, h),
		Vector2(r * 0.25, h - 0.003), Vector2(0, h - 0.004)]), seg))
	shell.surface_set_material(1, hull)
	_casing_meshes["shell"] = shell

	for kind: String in CASING_SPECS:
		var spec: Array = CASING_SPECS[kind]
		var cap := CapsuleShape3D.new()
		cap.radius = spec[0]
		cap.height = spec[1]
		_casing_shapes[kind] = cap


## Unit quad in the XY plane (normal +Z), centred, UV 0..1.
static func _make_quad_mesh() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(-0.5, -0.5, 0), Vector3(0.5, -0.5, 0), Vector3(0.5, 0.5, 0), Vector3(-0.5, 0.5, 0)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 2, 1, 0, 3, 2])
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


## Three quads crossed at 60 degrees around the Z axis, spanning z = 0..-1 and
## x = -0.5..0.5. UV.x = along the barrel (0 at the muzzle), UV.y = across.
static func _make_plume_mesh() -> ArrayMesh:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var idx := PackedInt32Array()
	for q in 3:
		var rot := Basis(Vector3.BACK, PI * float(q) / 3.0)
		var base := verts.size()
		var nrm := rot * Vector3.UP
		verts.append_array([rot * Vector3(-0.5, 0, 0), rot * Vector3(0.5, 0, 0), rot * Vector3(0.5, 0, -1), rot * Vector3(-0.5, 0, -1)])
		normals.append_array([nrm, nrm, nrm, nrm])
		uvs.append_array([Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, 0)])
		idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m


## Open cone along -Z: radius 0.2 at the muzzle (z = 0), 1 at z = -1.
static func _make_cone_mesh() -> ArrayMesh:
	var xf := Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3.ZERO) # +Y -> -Z
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,
			_lathe_arrays(PackedVector2Array([Vector2(0.2, 0.0), Vector2(1.0, 1.0)]), 12, xf))
	return m


## Degenerate quad along +Z (z = 0 head, z = 1 tail); the tracer shader widens it.
static func _make_tracer_mesh() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3(0, 0, 0), Vector3(0, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, 1)])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP, Vector3.UP, Vector3.UP, Vector3.UP])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(0, 1), Vector2(1, 1)])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 1, 3, 2])
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.custom_aabb = AABB(Vector3(-0.5, -0.5, 0.0), Vector3(1.0, 1.0, 1.0))
	return m


# =============================================================================
# Procedural textures
# =============================================================================

## Soft, slightly wispy round particle sprite (white, alpha falloff).
static func _make_soft_texture(size: int) -> ImageTexture:
	var noise := FastNoiseLite.new()
	noise.seed = 1337
	noise.frequency = 0.09
	noise.fractal_octaves = 3
	var data := PackedByteArray()
	data.resize(size * size * 4)
	for y in size:
		for x in size:
			var p := (Vector2(x, y) + Vector2(0.5, 0.5)) / float(size) * 2.0 - Vector2.ONE
			var r := p.length()
			var fall := clampf(1.0 - r, 0.0, 1.0)
			fall = fall * fall * (3.0 - 2.0 * fall)
			var nz := 0.6 + 0.4 * noise.get_noise_2d(x, y)
			var a := clampf(fall * nz * 1.15, 0.0, 1.0)
			var o := (y * size + x) * 4
			data[o] = 255
			data[o + 1] = 255
			data[o + 2] = 255
			data[o + 3] = int(a * 255.0)
	var img := Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, data)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Bullet-hole decal textures for `variant` ("rough" = concrete/wood/dirt,
## "metal" = bare-metal dent through paint, "glass" = crack star).
## Returns [albedo, normal, orm]. Albedo alpha also masks normal + ORM.
static func _make_decal_textures(variant: String, size: int) -> Array:
	var noise := FastNoiseLite.new()
	noise.seed = hash(variant) & 0xffff
	noise.frequency = 0.5
	noise.fractal_octaves = 3
	var fine := FastNoiseLite.new()
	fine.seed = noise.seed + 7
	fine.frequency = 0.35
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(variant)
	var crack_count := 6 if variant == "rough" else (11 if variant == "glass" else 0)
	var crack_ang := PackedFloat32Array()
	var crack_len := PackedFloat32Array()
	for k in crack_count:
		crack_ang.append(TAU * (float(k) + rng.randf_range(-0.3, 0.3)) / float(crack_count))
		crack_len.append(rng.randf_range(0.55, 0.95) if variant == "rough" else rng.randf_range(0.7, 0.98))

	var n_px := size * size
	var heights := PackedFloat32Array()
	heights.resize(n_px)
	var alb := PackedByteArray()
	alb.resize(n_px * 4)
	var orm := PackedByteArray()
	orm.resize(n_px * 4)

	for y in size:
		for x in size:
			var p := (Vector2(x, y) + Vector2(0.5, 0.5)) / float(size) * 2.0 - Vector2.ONE
			var r := p.length()
			var ang := atan2(p.y, p.x)
			var ca := cos(ang)
			var sa := sin(ang)
			var ne := noise.get_noise_2d(ca * 3.0, sa * 3.0) # seamless angular noise
			var ne2 := noise.get_noise_2d(ca * 9.0 + 50.0, sa * 9.0)
			var speck := fine.get_noise_2d(x, y)
			var col := 0.0
			var a := 0.0
			var hgt := 0.0
			var ao := 1.0
			var rough := 0.9
			var metal := 0.0
			var crack := 0.0
			for k in crack_count:
				var da := absf(wrapf(ang - crack_ang[k], -PI, PI))
				var dist := da * r
				var wid := 0.018 * (1.0 - r / crack_len[k]) + 0.004
				if r < crack_len[k] and dist < wid * 2.0:
					crack = maxf(crack, 1.0 - dist / (wid * 2.0))
			match variant:
				"rough":
					var rh := 0.15 * (1.0 + 0.3 * ne2)
					var rc := 0.44 * (1.0 + 0.38 * ne)
					var ro := 0.8 * (1.0 + 0.15 * ne2)
					var t_c := clampf((r - rh) / maxf(rc - rh, 0.01), 0.0, 1.0)
					var in_crater := 1.0 - smoothstep(rc - 0.03, rc + 0.02, r)
					var in_hole := 1.0 - smoothstep(rh - 0.03, rh + 0.02, r)
					var soot := (1.0 - smoothstep(rc, ro, r)) * (0.65 + 0.35 * speck)
					# Outer powder/soot ring.
					col = 0.16
					a = 0.55 * soot * soot
					# Chipped crater: fresh, lighter material, darker towards the hole.
					var crater_col := lerpf(0.28, 0.8, pow(t_c, 0.6)) + 0.12 * speck
					col = lerpf(col, crater_col, in_crater)
					a = lerpf(a, 0.97, in_crater)
					hgt = -0.75 * pow(1.0 - t_c, 1.4) * in_crater + 0.1 * speck * in_crater
					ao = lerpf(1.0, lerpf(0.45, 1.0, t_c), in_crater)
					# Radial hairline cracks into the surrounding surface.
					if r > rc * 0.8:
						col = lerpf(col, 0.08, crack)
						a = maxf(a, 0.75 * crack)
						hgt -= 0.25 * crack
					# The hole itself.
					col = lerpf(col, 0.03, in_hole)
					a = lerpf(a, 1.0, in_hole)
					hgt = lerpf(hgt, -1.0, in_hole)
					ao = lerpf(ao, 0.1, in_hole)
					rough = 0.95
				"metal":
					var rh := 0.11 * (1.0 + 0.15 * ne2)
					var rc := 0.36 * (1.0 + 0.12 * ne)
					var ro := 0.56 * (1.0 + 0.25 * ne2)
					var in_ring := 1.0 - smoothstep(rc - 0.02, rc + 0.02, r)
					var in_hole := 1.0 - smoothstep(rh - 0.025, rh + 0.015, r)
					var t_r := clampf((r - rh) / maxf(rc - rh, 0.01), 0.0, 1.0)
					# Flaked paint / primer patches around the dent.
					var flake := 1.0 - smoothstep(rc, ro, r)
					var flake_mask := smoothstep(-0.15, 0.1, speck + flake - 0.6)
					col = 0.42
					a = flake_mask * flake
					rough = 0.6
					metal = 0.0
					# Bare, polished-by-impact metal ring in a dent with a raised lip.
					col = lerpf(col, 0.72 + 0.1 * speck, in_ring)
					a = lerpf(a, 0.96, in_ring)
					rough = lerpf(rough, 0.2 + 0.08 * speck, in_ring)
					metal = lerpf(metal, 1.0, in_ring)
					hgt = -0.6 * (1.0 - t_r) * in_ring + 0.35 * exp(-pow((r - rc) / 0.05, 2.0))
					ao = lerpf(1.0, lerpf(0.55, 1.0, t_r), in_ring)
					col = lerpf(col, 0.04, in_hole)
					a = lerpf(a, 1.0, in_hole)
					hgt = lerpf(hgt, -1.0, in_hole)
					rough = lerpf(rough, 0.6, in_hole)
					metal = lerpf(metal, 0.2, in_hole)
					ao = lerpf(ao, 0.15, in_hole)
				"glass":
					var rh := 0.05 * (1.0 + 0.2 * ne2)
					var rc := 0.17 * (1.0 + 0.3 * ne)
					var in_crush := 1.0 - smoothstep(rc - 0.02, rc + 0.02, r)
					var in_hole := 1.0 - smoothstep(rh - 0.02, rh + 0.01, r)
					# Concentric fracture arcs, broken up by angular noise.
					var ring := 0.0
					for rr: float in [0.32, 0.55, 0.78]:
						var d := absf(r - rr * (1.0 + 0.08 * ne))
						if d < 0.012 and ne2 > -0.1:
							ring = maxf(ring, 1.0 - d / 0.012)
					var line := maxf(crack, ring * 0.8)
					col = 0.92
					a = 0.7 * line + 0.75 * in_crush * (0.6 + 0.4 * speck)
					hgt = 0.3 * line
					col = lerpf(col, 0.1, in_hole)
					a = lerpf(a, 0.95, in_hole)
					hgt = lerpf(hgt, -0.6, in_hole)
					rough = 0.15
			# Fade the decal fully to transparent at the quad border.
			a *= 1.0 - smoothstep(0.92, 1.0, r)
			var o := (y * size + x) * 4
			var c8 := int(clampf(col, 0.0, 1.0) * 255.0)
			alb[o] = c8
			alb[o + 1] = c8
			alb[o + 2] = c8
			alb[o + 3] = int(clampf(a, 0.0, 1.0) * 255.0)
			orm[o] = int(clampf(ao, 0.0, 1.0) * 255.0)
			orm[o + 1] = int(clampf(rough, 0.0, 1.0) * 255.0)
			orm[o + 2] = int(clampf(metal, 0.0, 1.0) * 255.0)
			orm[o + 3] = 255
			heights[y * size + x] = hgt

	var nrm := PackedByteArray()
	nrm.resize(n_px * 4)
	var strength := 3.5 if variant != "glass" else 1.5
	for y in size:
		for x in size:
			var hl := heights[y * size + maxi(x - 1, 0)]
			var hr := heights[y * size + mini(x + 1, size - 1)]
			var hu := heights[maxi(y - 1, 0) * size + x]
			var hd := heights[mini(y + 1, size - 1) * size + x]
			# OpenGL convention (green = +V up); image rows grow downward.
			var nv := Vector3(-(hr - hl) * 0.5 * strength, (hd - hu) * 0.5 * strength, 1.0).normalized()
			var o := (y * size + x) * 4
			nrm[o] = int((nv.x * 0.5 + 0.5) * 255.0)
			nrm[o + 1] = int((nv.y * 0.5 + 0.5) * 255.0)
			nrm[o + 2] = int((nv.z * 0.5 + 0.5) * 255.0)
			nrm[o + 3] = 255

	var out := []
	for buf: PackedByteArray in [alb, nrm, orm]:
		var img := Image.create_from_data(size, size, false, Image.FORMAT_RGBA8, buf)
		img.generate_mipmaps()
		out.append(ImageTexture.create_from_image(img))
	return out
