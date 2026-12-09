extends Node
## Stages and captures Part 2 screenshots in the real game:
##   godot --path . -- --weaponshots=DIR --no-mouse-capture --no-npcs
## Fire / impact frames are captured in slow motion so the 2–3 frame muzzle
## flash and the impact particles are visible regardless of frame rate.

var main: Node
var p: PlayerController
var c: CombatController
var cam: ThirdPersonCamera
var dir := ""


func _ready() -> void:
	main = get_parent()
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--weaponshots="):
			dir = a.get_slice("=", 1)
	DirAccess.make_dir_recursive_absolute(dir)
	_run.call_deferred()


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, true).timeout


func _until(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while t < timeout:
		if cond.call():
			return true
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return cond.call()


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_jpg("%s/%s.jpg" % [dir, name], 0.9)
	print("SHOT ", name)


func _equip(id: StringName) -> void:
	c.request_equip(id)
	await _until(func() -> bool: return c.state == "idle" and c.rig.data and c.rig.data.id == id, 6.0)


## Fires one round and grabs a frame while the flash is up (slow motion).
func _fire_capture(name: String, slow := 0.02) -> void:
	var fired := [false]
	var cb := func(_id: StringName) -> void: fired[0] = true
	c.fired.connect(cb)
	c.input_fire = true
	await _until(func() -> bool: return fired[0], 2.0)
	c.input_fire = false
	c.fired.disconnect(cb)
	Engine.time_scale = slow
	for i in 2:
		await get_tree().process_frame
	await _shot(name)
	Engine.time_scale = 1.0


func _aim_at(target: Vector3) -> void:
	for i in 4:
		var o: Vector3 = cam.camera.global_position
		var d := (target - o).normalized()
		cam.yaw = atan2(-d.x, -d.z)
		cam.pitch = rad_to_deg(asin(d.y))
		await get_tree().process_frame


func _run() -> void:
	await _wait(1.5)
	p = main.player
	c = main.combat
	cam = main.camera_rig
	c.use_device_input = false
	main.hud.process_mode = Node.PROCESS_MODE_ALWAYS
	p.teleport_to(Vector3(-3.0, 0.0, 30.0))
	p.model.rotation.y = 0.0
	cam.yaw = PI
	cam.pitch = -6.0
	await _wait(4.0) # let the region banner fade

	# --shots-tail: only the sniper / wheel / sprint shots (quick re-shoot).
	if not "--shots-tail" in OS.get_cmdline_user_args():
		# Draw (mid-clip) and pistol aim / fire.
		c.request_equip(&"pistol_std")
		await _until(func() -> bool: return c.state == "idle", 3.0)
		c.input_aim = true
		await _wait(0.8)
		await _shot("p2_02_tabanca_nisan")
		await _fire_capture("p2_03_tabanca_ates")
		await _wait(0.6)

		# Rifle: aim + automatic fire at a wall (impacts, tracers, casings).
		c.input_aim = false
		await _equip(&"rifle_std")
		c.input_aim = true
		await _wait(0.8)
		await _shot("p2_04_tufek_nisan")
		var wall := p.global_position + Vector3(9.0, 1.4, 12.0)
		await _aim_at(wall)
		await _wait(0.3)
		c.input_fire = true
		await _wait(0.35)
		Engine.time_scale = 0.02
		for i in 2:
			await get_tree().process_frame
		await _shot("p2_05_tufek_otomatik_ates")
		Engine.time_scale = 1.0
		c.input_fire = false
		await _wait(0.4)
		await _shot("p2_06_isabet_izleri")

		# Rifle reload mid-clip (magazine in the support hand).
		c.input_aim = false
		cam.yaw = PI
		cam.pitch = -8.0
		await _wait(0.5)
		c.request_reload()
		await _until(func() -> bool: return c.rig.clip_progress() > 0.3, 3.0)
		Engine.time_scale = 0.01
		await get_tree().process_frame
		await _shot("p2_07_tufek_sarjor_degistirme")
		Engine.time_scale = 1.0
		await _until(func() -> bool: return c.state != "reloading", 4.0)

		# Crouch aim.
		p._set_crouch(true)
		c.input_aim = true
		await _wait(1.0)
		await _shot("p2_08_comelerek_nisan")
		p._set_crouch(false)
		c.input_aim = false
		await _wait(0.5)

		# NPC hit (blood, hit reaction).
		var npc := (load(NpcSpawner.NPC_SCENE_PATH) as PackedScene).instantiate() as NpcCharacter
		npc.appearance_seed = 77
		var npc_pos := p.global_position + p.model.global_basis.z * 7.0
		npc.set_home(npc_pos)
		main.world_root.add_child(npc)
		npc.global_position = npc_pos
		npc.set_physics_process.call_deferred(false)
		await _wait(1.0)
		c.input_aim = true
		await _wait(0.6)
		await _aim_at(npc.hitboxes[0].global_position)
		await _wait(0.3)
		await _aim_at(npc.hitboxes[0].global_position)
		await _fire_capture("p2_09_npc_isabet", 0.05)
		await _wait(0.8)

		# Shotgun shell loading.
		c.input_aim = false
		await _equip(&"shotgun_pump")
		c.input_aim = true
		await _wait(0.5)
		await _fire_capture("p2_10_pompali_ates")
		c.input_aim = false
		await _until(func() -> bool: return c.state == "idle", 3.0)
		c.request_reload()
		await _until(func() -> bool: return c.rig.current_clip() == &"shell_insert" and c.rig.clip_progress() > 0.45, 4.0)
		Engine.time_scale = 0.01
		await get_tree().process_frame
		await _shot("p2_11_pompali_fisek_doldurma")
		Engine.time_scale = 1.0
		await _until(func() -> bool: return c.state != "reloading", 6.0)

	# Sniper scope.
	await _equip(&"sniper_bolt")
	cam.yaw = PI
	cam.pitch = -2.0
	c.input_aim = true
	await _wait(1.2)
	await _shot("p2_12_keskin_nisanci_durbun")
	c.input_aim = false
	await _wait(0.5)
	# Front-right view: from behind the body hides a weapon held at low ready.
	cam.yaw = -PI / 3.0
	cam.pitch = -10.0
	await _wait(0.5)
	await _shot("p2_13_keskin_nisanci_hazir")
	cam.yaw = PI

	# Weapon wheel with the stats card.
	main.combat_hud.weapon_wheel.open()
	await _wait(0.2)
	await _shot("p2_14_silah_carki")
	main.combat_hud.weapon_wheel.close(false)
	Engine.time_scale = 1.0

	# Sprint with a long gun.
	await _equip(&"rifle_carbine")
	Input.action_press("sprint")
	# Run sideways across the view so the carried rifle is seen from the side.
	Input.action_press("move_left")
	c.use_device_input = true
	await _wait(1.2)
	await _shot("p2_15_tufekle_kosu")
	Input.action_release("sprint")
	Input.action_release("move_left")
	print("SHOTS DONE")
	get_tree().quit(0)
