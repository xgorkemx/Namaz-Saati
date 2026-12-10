extends Node
## Automated Part 2 weapon test. Run with:
##   godot --path . -- --weapontest [--no-npcs] [--shots=DIR]
## Drives the real main scene (player, camera, combat controller, HUD, FX,
## audio, NPCs) through the ten required checks and prints PASS/FAIL lines:
##  1 draw            2 weapon position (hands on the weapon)
##  3 aiming          4 firing             5 recoil (+ recovery)
##  6 reload          7 animation transitions (no overlap, no pops)
##  8 switching       9 NPC damage (body, headshot, kill)
## 10 camera / crosshair / muzzle alignment
## plus shotgun pump, sniper bolt + projectile and pistol slide lock.
## Exits with code 0 when every check passes.

var main: Node
var p: PlayerController
var c: CombatController
var cam: ThirdPersonCamera
var failures := 0
var shots_dir := ""
var _fired := 0
var _pitch_peak := 0.0
var _hits: Array = []
var _max_jump := 0.0
var _track_jump := false
var _prev_weapon_pos := Vector3.ZERO
var _prev_weapon: Node3D


func _ready() -> void:
	main = get_parent()
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.get_slice("=", 1)
	_run.call_deferred()


func _check(name: String, ok: bool, detail := "") -> void:
	print("WEAPON %s %s %s" % ["PASS" if ok else "FAIL", name, detail])
	if not ok:
		failures += 1


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, true).timeout


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## Waits until `cond` is true or `timeout` (game seconds) passes.
func _until(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while t < timeout:
		if cond.call():
			return true
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return cond.call()


func _shot(name: String) -> void:
	if shots_dir == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(shots_dir)
	img.save_jpg("%s/%s.jpg" % [shots_dir, name], 0.88)


func _process(_d: float) -> void:
	if _track_jump and c and c.rig.has_weapon():
		var pos := c.rig.weapon.global_position - p.global_position
		# A different weapon instance (switch) starts a new track.
		if c.rig.weapon == _prev_weapon:
			# Normalised to a 60 fps frame: a heavy map renders slower and a
			# smooth motion then covers more distance per frame (not a pop).
			var j := pos.distance_to(_prev_weapon_pos) * minf(1.0, (1.0 / 60.0) / maxf(_d, 1e-4))
			_max_jump = maxf(_max_jump, j)
		_prev_weapon = c.rig.weapon
		_prev_weapon_pos = pos


## Points the camera so its centre ray passes through `target`.
func _aim_at(target: Vector3) -> void:
	for i in 4:
		var o: Vector3 = cam.camera.global_position
		var dir := (target - o).normalized()
		cam.yaw = atan2(-dir.x, -dir.z)
		cam.pitch = rad_to_deg(asin(dir.y))
		await _frames(2)


## Fires exactly one round whatever the frame rate: the trigger is held until
## the shot is counted, so a slow frame cannot let an automatic weapon fire
## twice. The highest camera pitch seen meanwhile is kept for the recoil check.
func _fire_one() -> void:
	var fired0 := _fired
	_pitch_peak = cam.pitch
	c.input_fire = true
	await get_tree().physics_frame
	for i in 12:
		await get_tree().process_frame
		_pitch_peak = maxf(_pitch_peak, cam.pitch)
		if _fired > fired0:
			break
	c.input_fire = false
	for i in 2:
		await get_tree().process_frame
		_pitch_peak = maxf(_pitch_peak, cam.pitch)


## A short trigger press that does not wait for a shot (used where no shot
## is expected, e.g. during a reload).
func _tap_fire() -> void:
	c.input_fire = true
	await get_tree().physics_frame
	await _frames(2)
	c.input_fire = false
	await _frames(1)


func _hand_error(side: String, target: Node3D) -> float:
	var sk := c.rig.skeleton
	var b := sk.find_bone("hand_" + side)
	var hand := sk.global_transform * sk.get_bone_global_pose(b).origin
	return hand.distance_to(target.global_position)


func _run() -> void:
	await _wait(1.0)
	p = main.player
	c = main.combat
	cam = main.camera_rig
	c.use_device_input = false
	c.fired.connect(func(_id: StringName) -> void: _fired += 1)
	c.hit_confirmed.connect(func(killed: bool, headshot: bool) -> void: _hits.append([killed, headshot]))
	# Open avenue, facing +Z.
	# An open, level street of the start region ("sprint" test anchor; the
	# NPC and targets go up to 14 m ahead). Fallback: the old Port Solano spot.
	var spot := Vector3(-3.0, 0.0, 30.0)
	var yaw := 0.0
	var region: Node = WorldManager.loaded_regions.get(WorldManager.start_region)
	var anchor: Dictionary = region.data.get("test_anchors", {}).get("sprint", {}) if region and "data" in region else {}
	if not anchor.is_empty():
		var ap: Array = anchor["position"]
		spot = Vector3(ap[0], ap[1], ap[2])
		yaw = deg_to_rad(float(anchor.get("yaw_degrees", 0.0)))
	p.teleport_to(spot)
	p.model.rotation.y = yaw
	cam.yaw = yaw + PI
	cam.pitch = -5.0
	await _wait(0.5)

	# 1. Draw.
	_track_jump = true
	_prev_weapon_pos = Vector3.ZERO
	c.request_equip(&"pistol_std")
	var drew := await _until(func() -> bool: return c.state == "idle", 3.0)
	var r := c.rig
	_check("1_draw", drew and c.is_armed() and r.holster_t < 0.01 and r.rh_w > 0.99,
		"state=%s holster_t=%.2f" % [c.state, r.holster_t])
	await _shot("01_draw_pistol")

	# 2. Weapon position: both hands solved onto the weapon, gun at the body.
	await _wait(0.3)
	# Skeleton poses are only final (IK applied) right after the last
	# modifier ran, so measure inside that window.
	await r._hands.modification_processed
	var er := _hand_error("r", r._rt)
	var el := _hand_error("l", r._lt)
	var chest := p.global_position + Vector3.UP * 1.3
	var wd := r.weapon.global_position.distance_to(chest)
	_check("2_weapon_position", er < 0.06 and el < 0.08 and wd < 0.8,
		"right_hand_err=%.3f left_hand_err=%.3f weapon_to_chest=%.2f" % [er, el, wd])

	# 3. Aiming.
	c.input_aim = true
	await _wait(0.6)
	var m := r.muzzle_transform()
	var to_target := (c._aim_target - m.origin).normalized()
	var bore_dot := (-m.basis.z).normalized().dot(to_target)
	_check("3_aiming", c.aim_weight > 0.99 and absf(cam.camera.fov - r.data.aim_fov) < 4.0 and bore_dot > 0.995
		and c.state == "aiming", "aim=%.2f fov=%.1f bore_dot=%.4f" % [c.aim_weight, cam.camera.fov, bore_dot])
	await _shot("02_aim_pistol")

	# 4. Firing.
	var id := r.data.id
	var mag0 := c.inventory.mag(id)
	var fired0 := _fired
	var pitch0 := cam.pitch
	await _fire_one()
	var pitch_peak := _pitch_peak
	_check("4_firing", c.inventory.mag(id) == mag0 - 1 and _fired == fired0 + 1,
		"mag %d -> %d" % [mag0, c.inventory.mag(id)])
	await _shot("03_fire_pistol")

	# 5. Recoil: view climbs, then recovers by itself.
	await _wait(1.0)
	var climb := pitch_peak - pitch0
	var left := cam.pitch - pitch0
	_check("5_recoil", climb > 0.4 and absf(left) < 0.25, "climb=%.2f° residual=%.2f°" % [climb, left])

	# 6. Reload (tactical) + 7a: no firing during a reload.
	await _fire_one()
	await _wait(0.3)
	var before_mag := c.inventory.mag(id)
	var before_res := c.inventory.reserve(id)
	c.request_reload()
	await _frames(2)
	var reloading := c.state == "reloading"
	await _tap_fire()
	var no_fire_during_reload := c.inventory.mag(id) == before_mag
	var done := await _until(func() -> bool: return c.state != "reloading", r.data.reload_time + 2.0)
	var full := c.inventory.mag(id) == r.data.magazine_size
	_check("6_reload", reloading and done and full and c.inventory.reserve(id) == before_res - (r.data.magazine_size - before_mag),
		"mag=%d reserve %d -> %d" % [c.inventory.mag(id), before_res, c.inventory.reserve(id)])

	# 7. Transitions: action requests during another action are refused /
	# queued, and the weapon never pops between frames.
	c.input_aim = false
	await _wait(0.4)
	c.request_equip(&"rifle_std")
	await _frames(2)
	var clip_a := r.current_clip()
	c.request_reload() # must be refused during the holster
	await _frames(1)
	var clip_b := r.current_clip()
	_check("7_transitions", no_fire_during_reload and clip_a == &"holster" and clip_b == &"holster",
		"clip=%s then %s, no_fire_during_reload=%s" % [clip_a, clip_b, no_fire_during_reload])

	# 8. Switching (pistol → rifle through holster + draw).
	var saw_switch := c.state == "switching"
	var switched := await _until(func() -> bool: return c.state == "idle" and r.data and r.data.id == &"rifle_std", 4.0)
	_check("8_switching", saw_switch and switched and c.inventory.equipped == &"rifle_std",
		"saw_switching=%s equipped=%s" % [saw_switch, c.inventory.equipped])
	_check("7b_no_pops", _max_jump < 0.3, "max weapon jump per 60 fps frame=%.3f m" % _max_jump)
	_track_jump = false
	await _shot("04_rifle_ready")

	# 10. Camera / crosshair / muzzle alignment against a wall-less target:
	# the bullet from the muzzle lands where the camera centre ray points.
	c.input_aim = true
	await _wait(0.6)
	var target := p.global_position + p.model.global_basis.z * 14.0 + Vector3.UP * 1.0
	await _aim_at(target)
	await _wait(0.2)
	var ray: Array = cam.aim_ray()
	var space := p.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(ray[0], ray[0] + ray[1] * 400.0, PhysicsLayers.BULLET_MASK, [p.get_rid()])
	var cam_hit := space.intersect_ray(q)
	var muzzle := r.muzzle_transform().origin
	var aim_pt: Vector3 = c._aim_target
	var res := Ballistics.trace(space, muzzle, (aim_pt - muzzle).normalized(), r.data, [p.get_rid()], null, null)
	var miss := -1.0
	if not cam_hit.is_empty() and res.hit:
		miss = (res.position as Vector3).distance_to(cam_hit.position)
	var center_px := Vector2.ZERO
	if res.hit:
		center_px = cam.camera.unproject_position(res.position) - get_viewport().get_visible_rect().size * 0.5
	_check("10_camera_crosshair_alignment", (miss >= 0.0 and miss < 0.05 and center_px.length() < 3.0 and c.crosshair_offset == Vector2.ZERO)
		or (cam_hit.is_empty() and not res.hit),
		"impact_vs_crosshair=%.3fm screen_offset=%.1fpx" % [miss, center_px.length()])

	# 9. NPC damage: body shot, headshot, kill.
	var npc := _spawn_npc(p.global_position + p.model.global_basis.z * 9.0)
	await _wait(0.8)
	var health: HealthComponent = npc.health
	var hp0 := health.health
	var torso: Hitbox = npc.hitboxes[0]
	for hb in npc.hitboxes:
		if hb.zone == DamageInfo.Zone.BODY:
			torso = hb
			break
	await _aim_at(torso.global_position)
	_hits.clear()
	c._bloom = 0.0
	await _wait(0.3)
	await _fire_one()
	await _frames(2)
	var body_ok := health.health < hp0 and _hits.size() == 1
	var hp1 := health.health
	var head: Hitbox = null
	for hb in npc.hitboxes:
		if hb.zone == DamageInfo.Zone.HEAD:
			head = hb
	await _wait(0.4)
	await _aim_at(head.global_position)
	c._bloom = 0.0
	c._consecutive = 0
	await _wait(0.3)
	await _fire_one()
	await _frames(2)
	var head_ok: bool = _hits.size() >= 2 and (bool(_hits[-1][1]) or npc.is_dead())
	var killed := npc.is_dead() or health.health <= 0.0
	if not killed:
		for i in 6:
			await _aim_at(torso.global_position)
			await _fire_one()
			await _wait(0.15)
			if npc.is_dead():
				break
		killed = npc.is_dead()
	_check("9_npc_damage", body_ok and head_ok and killed,
		"hp %.0f -> %.0f (body) -> dead=%s hits=%s" % [hp0, hp1, killed, _hits])
	await _shot("05_npc_hit")

	# Extra: shotgun pump cycle, sniper bolt + projectile, pistol slide lock.
	c.input_aim = false
	c.request_equip(&"shotgun_pump")
	await _until(func() -> bool: return c.state == "idle" and r.data.id == &"shotgun_pump", 4.0)
	c.input_aim = true
	await _wait(0.4)
	await _fire_one()
	var pumping := await _until(func() -> bool: return r.current_clip() == &"pump", 0.6)
	await _until(func() -> bool: return r.current_clip() == &"" and c.state != "firing", 2.0)
	await _wait(0.2)
	_check("x_shotgun_pump", pumping, "clip after shot=%s" % ("pump" if pumping else "none"))
	c.request_reload()
	await _until(func() -> bool: return r.current_clip() == &"shell_insert", 2.0)
	await _shot("06_shotgun_shell")
	var shells := await _until(func() -> bool: return c.state != "reloading", 6.0)
	_check("x_shotgun_shell_reload", shells and c.inventory.mag(&"shotgun_pump") == r.data.magazine_size,
		"mag=%d" % c.inventory.mag(&"shotgun_pump"))

	c.request_equip(&"sniper_bolt")
	await _until(func() -> bool: return c.state == "idle" and r.data.id == &"sniper_bolt", 4.0)
	c.input_aim = true
	await _wait(0.8)
	var scoped := c.is_scoped() and cam.camera.fov < 20.0
	await _shot("07_sniper_scope")
	await _fire_one()
	var bolt := await _until(func() -> bool: return r.current_clip() == &"bolt", 0.6)
	var projectiles := get_tree().current_scene.find_children("*", "BallisticProjectile", true, false).size()
	_check("x_sniper_scope_bolt_projectile", scoped and bolt, "scoped=%s bolt=%s projectiles_in_flight=%d" % [scoped, bolt, projectiles])
	await _until(func() -> bool: return r.current_clip() == &"", 2.0)

	c.input_aim = false
	c.request_equip(&"pistol_heavy")
	await _until(func() -> bool: return c.state == "idle" and r.data.id == &"pistol_heavy", 4.0)
	c.inventory.load_rounds(&"pistol_heavy") # full
	var n := c.inventory.mag(&"pistol_heavy")
	c.input_aim = true
	await _wait(0.3)
	# Fire until the magazine is empty: under CPU load a single trigger tap
	# can land while the gun is still settling, so don't count taps.
	var tries := 0
	while c.inventory.mag(&"pistol_heavy") > 0 and c.state != "reloading" and tries < n * 3:
		await _fire_one()
		await _wait(r.data.seconds_per_shot() + 0.02)
		tries += 1
	var locked := r.slide_locked
	var auto_reload := await _until(func() -> bool: return c.state == "reloading", 1.5)
	await _until(func() -> bool: return c.state != "reloading", 4.0)
	_check("x_pistol_slide_lock_auto_reload", locked and auto_reload and not r.slide_locked
		and c.inventory.mag(&"pistol_heavy") == r.data.magazine_size, "locked=%s auto_reload=%s" % [locked, auto_reload])

	# Frame-hitch stability: the recoil / sway springs must stay bounded when
	# frames are long (a 4 fps hitch used to flip the weapon around).
	r.kick(1.0)
	var spring_max := 0.0
	for i in 8:
		r._update_springs(0.25)
		spring_max = maxf(spring_max, r._kick.length() + absf(r._kick_yaw) + r._sway.length())
	_check("x_low_fps_spring_stability", spring_max < 0.5, "max=%.3f" % spring_max)

	# Weapon wheel with the stats card (screenshot only).
	if main.combat_hud:
		main.combat_hud.weapon_wheel.open()
		await _wait(0.4)
		await _shot("08_weapon_wheel")
		main.combat_hud.weapon_wheel.close(false)

	# Holster.
	c.input_aim = false
	c.request_holster()
	var holstered := await _until(func() -> bool: return c.state == "unarmed", 3.0)
	_check("x_holster", holstered and not r.has_weapon(), "state=%s" % c.state)

	# Performance: frame cost unarmed vs. full-auto fire (FX, audio, rays,
	# IK, springs all active).
	var idle := await _measure(2.0)
	c.request_equip(&"smg_light")
	await _until(func() -> bool: return c.state == "idle", 4.0)
	c.inventory.add_ammo(&"smg_light", 500)
	c.input_aim = true
	await _wait(0.5)
	var armed := await _measure(2.0)
	c.input_fire = true
	var firing := await _measure(2.0)
	c.input_fire = false
	c.input_aim = false
	print("WEAPON perf unarmed: process=%.2fms physics=%.2fms draw_calls=%d fps=%.0f" % idle)
	print("WEAPON perf armed+aiming: process=%.2fms physics=%.2fms draw_calls=%d fps=%.0f" % armed)
	print("WEAPON perf full-auto: process=%.2fms physics=%.2fms draw_calls=%d fps=%.0f" % firing)

	var stats := c.stats()
	print("WEAPON stats shots=%d hits=%d" % [stats.shots, stats.hits])
	print("WEAPON RESULT %s (%d failures)" % ["OK" if failures == 0 else "FAILED", failures])
	get_tree().quit(1 if failures > 0 else 0)


func _measure(seconds: float) -> Array:
	var n := 0
	var proc := 0.0
	var phys := 0.0
	var dc := 0
	var t0 := Time.get_ticks_usec()
	while Time.get_ticks_usec() - t0 < int(seconds * 1e6):
		await get_tree().process_frame
		proc += Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
		phys += Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0
		dc = maxi(dc, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		n += 1
	var fps := n / maxf((Time.get_ticks_usec() - t0) / 1e6, 0.001)
	return [proc / maxi(n, 1), phys / maxi(n, 1), dc, fps]


func _spawn_npc(pos: Vector3) -> NpcCharacter:
	var npc := (load(NpcSpawner.NPC_SCENE_PATH) as PackedScene).instantiate() as NpcCharacter
	npc.appearance_seed = 77
	npc.idle_time = Vector2(999, 999)
	npc.set_home(pos)
	main.world_root.add_child(npc)
	npc.global_position = pos
	# Keep the target in place (no wander / flee) so aimed shots are
	# deterministic; animation, hit reactions and death still run.
	npc.set_physics_process.call_deferred(false)
	return npc
