class_name VehicleController
extends VehicleBody3D
## Drivable car built at runtime from a VehicleSpec:
## * Imports the model, re-parents wheel meshes onto VehicleWheel3D nodes
##   (front wheels steer, rear axle mesh follows the rear wheels).
## * Throttle / brake / reverse, speed-sensitive steering, handbrake slide,
##   automatic gearbox with a torque curve, aero drag.
## * Head / tail / brake lights, procedural engine + tyre + horn audio.
## * Impact damage with smoke and engine failure.
## * Save/load and WorldManager teleport support.

signal health_changed(health: float, max_health: float)
signal destroyed
## Emitted when the driver toggles the engine (R) or headlights (E).
signal engine_changed(on: bool)
signal headlights_toggled(on: bool)
## Emitted when R is pressed but the engine is too damaged to start.
signal engine_start_failed

@export var spec: VehicleSpec
@export var save_id := "vehicle_0"

const MIX_RATE := 22050.0

var display_name := "Araç"
var driver: Node3D
var health := 100.0
var gear := 1 # -1 reverse, 0 neutral, 1..n
var rpm := 850.0
var headlights_on := false
## Starts automatically when a driver gets in, R toggles it, stops on exit.
var engine_on := false
var _crank_t := 0.0
var throttle := 0.0
var brake_input := 0.0
var steer_input := 0.0
var handbrake_on := false

var _model: Node3D
var _wheels: Array[VehicleWheel3D] = []
var _front: Array[VehicleWheel3D] = []
var _rear: Array[VehicleWheel3D] = []
var _rear_axle_visual: Node3D
## [caliper Node3D, VehicleWheel3D, base Basis] for non-spinning calipers.
var _calipers: Array = []
var _head_lights: Array[SpotLight3D] = []
var _brake_light: OmniLight3D
var _headlight_mat: StandardMaterial3D
var _taillight_mat: StandardMaterial3D
var _smoke: GPUParticles3D
var _audio: AudioStreamPlayer3D
var _playback: AudioStreamGeneratorPlayback
var _phase := 0.0
var _noise_lp := 0.0
var _impact_env := 0.0
var _horn := false
var _horn_phase := 0.0
var _skid := 0.0
var _prev_velocity := Vector3.ZERO
var _shift_cooldown := 0.0


func _ready() -> void:
	add_to_group("vehicles")
	add_to_group("persist")
	if spec == null:
		spec = load("res://data/vehicles/sedan.tres")
	display_name = spec.display_name
	collision_layer = PhysicsLayers.VEHICLE
	collision_mask = PhysicsLayers.VEHICLE_MASK
	mass = spec.mass
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = spec.center_of_mass
	# Drag is modelled explicitly in _physics_process; the project-wide default
	# linear damping (0.1/s) would otherwise eat ~3 kN at 80 km/h.
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	contact_monitor = true
	max_contacts_reported = 4
	can_sleep = true
	health = spec.max_health
	_build_collision()
	_build_model()
	_build_lights()
	_build_smoke()
	_build_audio()
	_apply_handbrake(true)


# --- Construction -----------------------------------------------------------

func _build_collision() -> void:
	for pair in [[spec.body_size, spec.body_offset], [spec.cabin_size, spec.cabin_offset]]:
		var cs := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = pair[0]
		cs.shape = box
		cs.position = pair[1]
		add_child(cs)


func _build_model() -> void:
	_model = (load(spec.model_path) as PackedScene).instantiate()
	_model.name = "Model"
	add_child(_model)
	var meshes: Dictionary = {}
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		meshes[String(mi.name)] = mi
		_setup_materials(mi)
	var four := spec.rear_left_wheel != "" and spec.rear_right_wheel != ""
	for key: String in meshes:
		var mi: MeshInstance3D = meshes[key]
		var rel := _rel_xform(mi)
		if key.ends_with(spec.front_left_wheel):
			_front.append(_make_wheel("FL", rel, true, mi, four))
		elif key.ends_with(spec.front_right_wheel):
			_front.append(_make_wheel("FR", rel, true, mi, four))
		elif four and key.ends_with(spec.rear_left_wheel):
			_rear.append(_make_wheel("RL", rel, false, mi, four))
		elif four and key.ends_with(spec.rear_right_wheel):
			_rear.append(_make_wheel("RR", rel, false, mi, four))
		elif not four and spec.rear_axle != "" and key.ends_with(spec.rear_axle):
			var half := absf(meshes.values().filter(func(m: MeshInstance3D) -> bool:
				return String(m.name).ends_with(spec.front_left_wheel))[0].position.x)
			_rear.append(_make_wheel("RL", Transform3D(Basis.IDENTITY, mi.position + Vector3(half, 0, 0)), false, null, false))
			_rear.append(_make_wheel("RR", Transform3D(Basis.IDENTITY, mi.position - Vector3(half, 0, 0)), false, null, false))
			_rear_axle_visual = Node3D.new()
			_rear_axle_visual.name = "RearAxleVisual"
			add_child(_rear_axle_visual)
			_rear_axle_visual.position = mi.position
			mi.reparent(_rear_axle_visual, false)
			mi.transform = Transform3D.IDENTITY
	_wheels.assign(_front + _rear)
	if spec.caliper_prefix != "":
		for w in _wheels:
			var key := spec.caliper_prefix + String(w.name).trim_prefix("Wheel_")
			if meshes.has(key):
				var c: MeshInstance3D = meshes[key]
				var basis := _rel_xform(c).basis
				c.reparent(self, false)
				c.transform = Transform3D(basis, w.position)
				_calipers.append([c, w, basis])


## Transform of a model node relative to this vehicle body.
func _rel_xform(n: Node3D) -> Transform3D:
	var t := n.transform
	var p := n.get_parent()
	while p != null and p != self:
		if p is Node3D:
			t = (p as Node3D).transform * t
		p = p.get_parent()
	return t


func _make_wheel(wheel_name: String, rel: Transform3D, front: bool, mesh: MeshInstance3D,
		keep_basis := false) -> VehicleWheel3D:
	var w := VehicleWheel3D.new()
	w.name = "Wheel_" + wheel_name
	w.position = rel.origin + Vector3.UP * (spec.suspension_rest - spec.static_sag)
	w.wheel_radius = spec.wheel_radius
	w.wheel_rest_length = spec.suspension_rest
	w.suspension_travel = spec.suspension_travel
	w.suspension_stiffness = spec.suspension_stiffness
	w.suspension_max_force = spec.suspension_max_force
	w.damping_compression = spec.damping_compression
	w.damping_relaxation = spec.damping_relaxation
	w.wheel_friction_slip = spec.friction_slip
	w.wheel_roll_influence = spec.roll_influence
	w.use_as_steering = front
	w.use_as_traction = (front and spec.drive_front) or (not front and spec.drive_rear)
	add_child(w)
	if mesh:
		mesh.reparent(w, false)
		# Detailed models keep the mesh orientation (right-side wheels are
		# turned 180° so their face points outward).
		mesh.transform = Transform3D(rel.basis if keep_basis else Basis.IDENTITY, Vector3.ZERO)
	return w


## Calipers ride with the hub (suspension + steering) without spinning.
func _update_calipers() -> void:
	for entry: Array in _calipers:
		var c: Node3D = entry[0]
		var w: VehicleWheel3D = entry[1]
		var yaw := steering if w.use_as_steering else 0.0
		c.transform = Transform3D(Basis(Vector3.UP, yaw) * (entry[2] as Basis), w.transform.origin)


func _setup_materials(mi: MeshInstance3D) -> void:
	if spec.detailed_materials:
		_setup_detailed_materials(mi)
		return
	for s in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(s) as StandardMaterial3D
		if src == null:
			continue
		var mat := src.duplicate() as StandardMaterial3D
		mat.vertex_color_use_as_albedo = false
		match src.resource_name:
			"Windows":
				mat.albedo_color = Color(0.05, 0.07, 0.09)
				mat.metallic = 0.6
				mat.roughness = 0.06
				mat.metallic_specular = 0.9
			"Headlights":
				mat.emission_enabled = true
				mat.emission = Color(1.0, 0.93, 0.8)
				mat.emission_energy_multiplier = 0.2
				_headlight_mat = mat
			"TailLights":
				mat.emission_enabled = true
				mat.emission = Color(1.0, 0.08, 0.05)
				mat.emission_energy_multiplier = 0.3
				_taillight_mat = mat
			"Black":
				mat.roughness = 0.85
			"Grey":
				mat.metallic = 0.8
				mat.roughness = 0.3
			_:
				# Car paint: clear-coat look.
				if not String(mi.name).contains("Wheel") and spec.paint.a > 0.0 and s == 0:
					mat.albedo_color = spec.paint
				if s == 0:
					mat.metallic = 0.45
					mat.roughness = 0.22
					mat.clearcoat_enabled = true
					mat.clearcoat = 0.8
					mat.clearcoat_roughness = 0.08
		mi.set_surface_override_material(s, mat)


## Blender car generator materials. glTF brings base colour, metal,
## roughness and emission; glass transmission and clear coat are rebuilt here.
func _setup_detailed_materials(mi: MeshInstance3D) -> void:
	for s in mi.mesh.get_surface_count():
		var src := mi.mesh.surface_get_material(s) as StandardMaterial3D
		if src == null:
			continue
		var mat := src.duplicate() as StandardMaterial3D
		match src.resource_name:
			"Paint":
				if spec.paint.a > 0.0:
					mat.albedo_color = spec.paint
				mat.clearcoat_enabled = true
				mat.clearcoat = 1.0
				mat.clearcoat_roughness = 0.04
			"Glass":
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.albedo_color = Color(src.albedo_color.r * 0.18, src.albedo_color.g * 0.2, src.albedo_color.b * 0.22, 0.42)
				mat.metallic = 0.1
				mat.roughness = 0.03
				mat.metallic_specular = 0.9
				mat.cull_mode = BaseMaterial3D.CULL_BACK
			"LightLens":
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.albedo_color = Color(0.9, 0.93, 0.96, 0.16)
				mat.roughness = 0.03
				mat.metallic_specular = 0.9
			"TailLens":
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.albedo_color = Color(0.55, 0.02, 0.02, 0.55)
				mat.roughness = 0.05
				mat.emission_enabled = false
			"Headlight":
				mat.emission_enabled = true
				mat.emission = Color(1.0, 0.96, 0.9)
				mat.emission_energy_multiplier = 0.6
				_headlight_mat = mat
			"TailLight":
				mat.emission_enabled = true
				mat.emission = Color(1.0, 0.06, 0.03)
				mat.emission_energy_multiplier = 0.3
				_taillight_mat = mat
			"Indicator":
				mat.emission_energy_multiplier = 0.4
			"Screen":
				mat.emission_energy_multiplier = 0.8
			"Chrome", "Mirror":
				mat.metallic = 1.0
				mat.roughness = 0.06
			# Fully metallic alloy only mirrors the dark street (there are no
			# reflection probes): keep part of the base colour as diffuse.
			"Rim":
				mat.albedo_color = src.albedo_color.lightened(0.25)
				mat.metallic = 0.7
				mat.roughness = 0.3
			"RimAccent", "BrakeDisc":
				mat.metallic = 0.8
				mat.roughness = maxf(src.roughness, 0.22)
		mi.set_surface_override_material(s, mat)


func _build_lights() -> void:
	var aabb := _model_aabb()
	for side in [-1.0, 1.0]:
		var l := SpotLight3D.new()
		l.name = "Headlight"
		l.position = Vector3(side * aabb.size.x * spec.headlight_spread, spec.headlight_height, aabb.end.z - 0.05)
		l.rotation = Vector3(deg_to_rad(-4.0), PI, 0)
		l.spot_range = 45.0
		l.spot_angle = 28.0
		l.spot_attenuation = 0.6
		l.light_energy = 6.0
		l.light_color = Color(1.0, 0.95, 0.85)
		l.shadow_enabled = side > 0.0
		l.visible = false
		add_child(l)
		_head_lights.append(l)
	_brake_light = OmniLight3D.new()
	_brake_light.position = Vector3(0, 0.75, aabb.position.z - 0.3)
	_brake_light.light_color = Color(1, 0.1, 0.05)
	_brake_light.omni_range = 3.5
	_brake_light.light_energy = 0.0
	add_child(_brake_light)


func _model_aabb() -> AABB:
	var result := AABB()
	var first := true
	for mi: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		if mi.get_parent() != _model and not spec.detailed_materials:
			continue
		var box := _rel_xform(mi) * mi.mesh.get_aabb()
		result = box if first else result.merge(box)
		first = false
	return result


func _build_smoke() -> void:
	_smoke = GPUParticles3D.new()
	_smoke.name = "DamageSmoke"
	_smoke.amount = 48
	_smoke.lifetime = 2.2
	_smoke.emitting = false
	_smoke.position = Vector3(0, 0.95, _model_aabb().end.z - 0.7)
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 18.0
	pm.initial_velocity_min = 0.8
	pm.initial_velocity_max = 1.6
	pm.gravity = Vector3(0, 0.6, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.4
	var curve := CurveTexture.new()
	curve.curve = Curve.new()
	curve.curve.add_point(Vector2(0, 0.3))
	curve.curve.add_point(Vector2(1, 1.6))
	pm.scale_curve = curve
	pm.color = Color(0.25, 0.25, 0.25, 0.55)
	_smoke.process_material = pm
	var quad := QuadMesh.new()
	quad.size = Vector2(0.7, 0.7)
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.vertex_color_use_as_albedo = true
	var g := GradientTexture2D.new()
	g.fill = GradientTexture2D.FILL_RADIAL
	g.fill_from = Vector2(0.5, 0.5)
	g.fill_to = Vector2(1.0, 0.5)
	g.gradient = Gradient.new()
	g.gradient.set_color(0, Color(1, 1, 1, 1))
	g.gradient.set_color(1, Color(1, 1, 1, 0))
	mat.albedo_texture = g
	quad.material = mat
	_smoke.draw_pass_1 = quad
	add_child(_smoke)


func _build_audio() -> void:
	_audio = AudioStreamPlayer3D.new()
	_audio.name = "EngineAudio"
	var gen := AudioStreamGenerator.new()
	gen.mix_rate = MIX_RATE
	gen.buffer_length = 0.12
	_audio.stream = gen
	_audio.unit_size = 8.0
	_audio.max_distance = 90.0
	_audio.volume_db = -6.0
	add_child(_audio)
	_audio.play()
	_playback = _audio.get_stream_playback()


# --- Driving ----------------------------------------------------------------

func _physics_process(delta: float) -> void:
	_read_input(delta)
	var speed := linear_velocity.dot(global_basis.z) # signed, m/s forward
	var abs_speed := absf(speed)
	var kmh := abs_speed * 3.6
	var alive := health > 0.0
	_shift_cooldown -= delta

	# Throttle / brake / reverse logic.
	var drive_force := 0.0
	var braking := 0.0
	if driver and alive:
		# Engine off: the brakes still work, but there is no drive or reverse.
		if throttle > 0.05:
			if speed < -1.0:
				braking = throttle
			elif engine_on:
				if gear <= 0:
					gear = 1
				drive_force = throttle
		if brake_input > 0.05:
			if speed > 1.0:
				braking = maxf(braking, brake_input)
			elif engine_on:
				gear = -1
				drive_force = -brake_input
	elif not driver:
		braking = 0.3 if abs_speed > 0.5 else 0.0

	_update_gearbox(speed)
	var force := 0.0
	if drive_force > 0.0 and gear > 0:
		var ratio: float = spec.gear_ratios[gear - 1]
		force = spec.max_engine_force * _torque_curve(rpm) * ratio / spec.gear_ratios[0] * drive_force
		if kmh > spec.max_speed_kmh:
			force = 0.0
	elif drive_force < 0.0:
		force = -spec.max_engine_force * 0.55 * -drive_force
		if kmh > spec.reverse_speed_kmh:
			force = 0.0
	var driven := _rear.size() * int(spec.drive_rear) + _front.size() * int(spec.drive_front)
	engine_force = force / maxi(driven, 1)
	brake = braking * spec.brake_force

	# Speed-sensitive steering.
	var max_steer := lerpf(spec.max_steer_deg, spec.high_speed_steer_deg, clampf(kmh / 140.0, 0.0, 1.0))
	steering = move_toward(steering, deg_to_rad(max_steer) * steer_input, spec.steer_speed * delta)

	_apply_handbrake(handbrake_on or not driver)

	# Aerodynamic drag + rolling resistance, light downforce.
	var v := linear_velocity
	apply_central_force(-v * v.length() * 0.42 - v * 8.0)
	apply_central_force(-global_basis.y * abs_speed * abs_speed * 0.9)

	_update_damage()
	_update_lights(braking > 0.05 or (handbrake_on and driver != null))
	_update_rear_axle_visual()
	_update_calipers()
	_prev_velocity = linear_velocity


func _read_input(delta: float) -> void:
	if driver == null:
		throttle = 0.0
		brake_input = 0.0
		steer_input = move_toward(steer_input, 0.0, delta * 4.0)
		handbrake_on = true
		_horn = false
		return
	throttle = Input.get_action_strength("vehicle_throttle")
	brake_input = Input.get_action_strength("vehicle_brake")
	var target_steer := Input.get_action_strength("vehicle_steer_left") - Input.get_action_strength("vehicle_steer_right")
	steer_input = move_toward(steer_input, target_steer, delta * (6.0 if absf(target_steer) > 0.01 else 8.0))
	handbrake_on = Input.is_action_pressed("vehicle_handbrake")
	_horn = Input.is_action_pressed("vehicle_horn")


func _unhandled_input(event: InputEvent) -> void:
	if not driver:
		return
	if event.is_action_pressed("vehicle_headlights"):
		set_headlights(not headlights_on)
		headlights_toggled.emit(headlights_on)
	elif event.is_action_pressed("vehicle_engine"):
		if not set_engine(not engine_on):
			engine_start_failed.emit()


## Starts / stops the engine. Returns false if it cannot start (wrecked).
func set_engine(on: bool) -> bool:
	if on and health <= 0.0:
		return false
	if on == engine_on:
		return true
	engine_on = on
	if on:
		_crank_t = 0.55
	else:
		gear = 0
		engine_force = 0.0
	engine_changed.emit(on)
	return true


func _torque_curve(r: float) -> float:
	# Normalised torque: builds from idle, peaks ~4200 rpm, falls to redline.
	var x := (r - spec.idle_rpm) / (spec.redline_rpm - spec.idle_rpm)
	return clampf(0.62 + 0.75 * x - 0.55 * x * x, 0.35, 1.0)


func _update_gearbox(speed: float) -> void:
	if not engine_on:
		rpm = lerpf(rpm, 0.0, 0.08)
		return
	var wheel_rpm := absf(speed) / spec.wheel_radius * 60.0 / TAU
	if gear > 0:
		var ratio: float = spec.gear_ratios[gear - 1] * spec.final_drive
		var engine := wheel_rpm * ratio
		if _shift_cooldown <= 0.0:
			if engine > spec.redline_rpm * 0.9 and gear < spec.gear_ratios.size():
				gear += 1
				_shift_cooldown = 0.45
			elif engine < spec.redline_rpm * 0.36 and gear > 1:
				gear -= 1
				_shift_cooldown = 0.45
		ratio = spec.gear_ratios[gear - 1] * spec.final_drive
		engine = wheel_rpm * ratio
		var free_rev := spec.idle_rpm + throttle * (spec.redline_rpm - spec.idle_rpm) * 0.5
		var target := maxf(engine, spec.idle_rpm) if _wheels_grounded() else free_rev
		if throttle > 0.05 and absf(speed) < 3.0:
			target = maxf(target, spec.idle_rpm + 1400.0 * throttle) # clutch slip launch
		rpm = lerpf(rpm, clampf(target, spec.idle_rpm, spec.redline_rpm), 0.25)
	else:
		var target := spec.idle_rpm + wheel_rpm * spec.gear_ratios[0] * spec.final_drive * 0.8
		rpm = lerpf(rpm, clampf(target, spec.idle_rpm, spec.redline_rpm * 0.6), 0.2)


func _wheels_grounded() -> bool:
	for w in _wheels:
		if w.is_in_contact():
			return true
	return false


func _apply_handbrake(on: bool) -> void:
	for w in _rear:
		w.wheel_friction_slip = spec.rear_handbrake_slip if on and driver else spec.friction_slip
		w.brake = spec.handbrake_force if on else 0.0


func _update_rear_axle_visual() -> void:
	if _rear_axle_visual == null or _rear.size() < 2:
		return
	var a := _rear[0].transform
	var b := _rear[1].transform
	_rear_axle_visual.transform = Transform3D(a.basis, Vector3((a.origin.x + b.origin.x) * 0.5,
		(a.origin.y + b.origin.y) * 0.5, a.origin.z))


# --- Lights / damage ----------------------------------------------------------

func set_headlights(on: bool) -> void:
	headlights_on = on
	for l in _head_lights:
		l.visible = on
	if _headlight_mat:
		_headlight_mat.emission_energy_multiplier = 3.5 if on else (0.6 if spec.detailed_materials else 0.2)


func _update_lights(braking: bool) -> void:
	var tail := 0.3
	if headlights_on:
		tail = 1.4
	if braking:
		tail = 4.0
	if _taillight_mat:
		_taillight_mat.emission_energy_multiplier = tail
	_brake_light.light_energy = 1.2 if braking else 0.0


func _update_damage() -> void:
	if get_contact_count() == 0:
		return
	var dv := (linear_velocity - _prev_velocity).length()
	if dv > spec.damage_threshold_ms:
		take_hit((dv - spec.damage_threshold_ms) * spec.damage_per_ms, global_position, Vector3.ZERO)
		_impact_env = clampf(dv / 12.0, 0.25, 1.0)


func take_hit(amount: float, _at: Vector3, _dir: Vector3) -> void:
	if health <= 0.0:
		return
	health = maxf(health - amount, 0.0)
	health_changed.emit(health, spec.max_health)
	_smoke.emitting = health < spec.max_health * 0.4
	if health <= 0.0:
		var pm := _smoke.process_material as ParticleProcessMaterial
		pm.color = Color(0.08, 0.08, 0.08, 0.7)
		_smoke.amount = 96
		set_engine(false)
		destroyed.emit()


func repair() -> void:
	health = spec.max_health
	_smoke.emitting = false
	health_changed.emit(health, spec.max_health)
	if driver:
		set_engine(true)


# --- Audio ------------------------------------------------------------------

func _process(delta: float) -> void:
	_skid = 0.0
	for w in _wheels:
		if w.is_in_contact():
			_skid = maxf(_skid, 1.0 - w.get_skidinfo())
	_fill_audio(delta)


func _fill_audio(delta: float) -> void:
	if _playback == null:
		return
	var frames := _playback.get_frames_available()
	if frames <= 0:
		return
	var running := health > 0.0 and engine_on and _crank_t <= 0.0
	_crank_t = maxf(_crank_t - delta, 0.0)
	var fire_hz := rpm / 60.0 * 2.0 # 4-cylinder: 2 firing pulses per revolution
	var load_amt := clampf(throttle, 0.15, 1.0)
	var engine_amp := (0.16 + 0.22 * load_amt) if running else 0.0
	var skid_amp := clampf((_skid - 0.35) * 1.4, 0.0, 0.5) * clampf(linear_velocity.length() / 6.0, 0.0, 1.0)
	var inc := fire_hz / MIX_RATE
	for i in frames:
		_phase = fmod(_phase + inc, 1.0)
		var p := _phase * TAU
		var s := sin(p) * 0.6 + sin(p * 2.0) * 0.25 + sin(p * 0.5) * 0.3 + sin(p * 3.0) * 0.08 * load_amt
		var n := randf() * 2.0 - 1.0
		_noise_lp = lerpf(_noise_lp, n, 0.18)
		var sample := s * engine_amp + _noise_lp * engine_amp * 0.35 * load_amt
		sample += (n - _noise_lp) * skid_amp * 0.5 # high-passed hiss = tyre squeal body
		if _impact_env > 0.001:
			sample += _noise_lp * _impact_env * 1.6
			_impact_env *= 0.9993
		if _crank_t > 0.0:
			# Starter motor: a fast, rough whirr under the first combustion.
			var whirr := sin(_phase * TAU * 6.0) * 0.5 + 0.5
			sample += _noise_lp * 0.5 * whirr
		if _horn:
			_horn_phase = fmod(_horn_phase + 1.0 / MIX_RATE, 1.0)
			sample += (sign(sin(_horn_phase * TAU * 392.0)) * 0.12 + sign(sin(_horn_phase * TAU * 494.0)) * 0.1)
		sample = clampf(sample, -1.0, 1.0)
		_playback.push_frame(Vector2(sample, sample))


# --- Player interface ---------------------------------------------------------

func can_enter() -> bool:
	return driver == null


func can_exit() -> bool:
	return linear_velocity.length() < 4.0


func set_driver(d: Node3D) -> void:
	driver = d
	sleeping = false
	if d == null:
		throttle = 0.0
		brake_input = 0.0
		set_engine(false)
	else:
		set_engine(true) # GTA-style: the engine starts as you get in


func get_driver_door_position() -> Vector3:
	return global_transform * spec.driver_door_offset


func get_seat_transform() -> Transform3D:
	return global_transform * Transform3D(Basis.IDENTITY, spec.seat_offset)


## Find a free spot next to the car: driver side, passenger side, then roof.
func get_exit_position(who: CollisionObject3D) -> Vector3:
	var space := get_world_3d().direct_space_state
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.32
	capsule.height = 1.8
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = capsule
	q.collision_mask = PhysicsLayers.CHARACTER_MASK
	q.exclude = [who.get_rid()]
	for local in [Vector3(1.55, 0.95, 0.1), Vector3(-1.55, 0.95, 0.1), Vector3(0, 0.95, -3.0), Vector3(0, 2.4, 0)]:
		var p: Vector3 = global_transform * local
		p.y = maxf(p.y, global_position.y + 0.95)
		q.transform = Transform3D(Basis.IDENTITY, p)
		if space.intersect_shape(q, 1).is_empty():
			return p - Vector3.UP * 0.9
	return global_position + Vector3.UP * 2.0


func teleport_to(pos: Vector3) -> void:
	var yaw := global_rotation.y
	global_transform = Transform3D(Basis(Vector3.UP, yaw), pos + Vector3.UP * 0.4)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO


func get_speed_kmh() -> float:
	return linear_velocity.length() * 3.6


# --- Persistence ------------------------------------------------------------

func get_save_id() -> String:
	return save_id


func save_state() -> Dictionary:
	return {
		"transform": SaveSystem.pack_transform(global_transform),
		"health": health,
		"headlights": headlights_on,
		"engine": engine_on,
	}


func load_state(data: Dictionary) -> void:
	var t: Array = data.get("transform", [])
	if t.size() == 7:
		global_transform = SaveSystem.unpack_transform(t)
		linear_velocity = Vector3.ZERO
		angular_velocity = Vector3.ZERO
	health = float(data.get("health", spec.max_health))
	take_hit(0.0, global_position, Vector3.ZERO)
	set_headlights(bool(data.get("headlights", false)))
	engine_on = bool(data.get("engine", false)) and health > 0.0
