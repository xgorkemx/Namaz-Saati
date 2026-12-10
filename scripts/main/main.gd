extends Node
## Game entry point. Wires the global systems together:
## environment → WorldManager (region streaming + bounds) → player → vehicles
## → camera → HUD → pause menu (ESC). Owns pause / save / load / quality hotkeys.

const PLAYER_SCENE := preload("res://scenes/player/player.tscn")
const CAMERA_SCENE := preload("res://scenes/camera/camera_rig.tscn")
const VEHICLE_SCENE := preload("res://scenes/vehicles/vehicle.tscn")
const ENVIRONMENT_SCENE := preload("res://scenes/environment/environment.tscn")

var environment: Node
var sea_traffic: SeaTraffic
var bosphorus_bridge: BosphorusBridge

var world_root: Node3D
var player: PlayerController
var camera_rig: ThirdPersonCamera
var hud: HUD
var pause_menu: PauseMenu
var vehicles: Array[VehicleController] = []
var inventory: WeaponInventory
var combat: CombatController
var combat_hud: CombatHUD
var weapon_fx: WeaponFX
var weapon_audio: WeaponAudio
var npcs: Array[NpcCharacter] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	environment = ENVIRONMENT_SCENE.instantiate()
	# Time of day, weather and the call to prayer stop while the menu is open.
	environment.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(environment)
	world_root = Node3D.new()
	world_root.name = "WorldRoot"
	world_root.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world_root)

	hud = HUD.new()
	hud.name = "HUD"
	add_child(hud)
	(environment.get("ezan") as EzanSystem).started.connect(func(p: String) -> void:
		if p != "":
			hud.notify("%s ezanı okunuyor" % p))

	player = PLAYER_SCENE.instantiate()
	player.process_mode = Node.PROCESS_MODE_PAUSABLE
	var start := WorldManager.get_region(WorldManager.start_region)
	player.position = Vector3(start.bounds.get_center().x, 2.0, start.bounds.get_center().y)
	world_root.add_child(player)

	WorldManager.region_entered.connect(_on_region_entered)
	WorldManager.region_loaded.connect(_on_region_loaded)
	WorldManager.target_returned_to_bounds.connect(func(_t: Node3D) -> void:
		hud.notify("Harita sınırı — geri döndürüldün"))
	# Synchronous initial load: the start region is built before the first frame.
	WorldManager.attach(world_root, player)

	var region: RegionRoot = WorldManager.loaded_regions.get(WorldManager.start_region)
	if region:
		var spawn := region.get_player_spawn()
		player.teleport_to(_find_free_spot(spawn.origin))
		player.model.rotation.y = spawn.basis.get_euler().y

	camera_rig = CAMERA_SCENE.instantiate()
	camera_rig.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(camera_rig)
	camera_rig.set_target(player, false)
	camera_rig.yaw = player.model.rotation.y + PI
	player.camera = camera_rig

	GameSettings.register_camera(camera_rig.camera)

	_setup_combat()

	pause_menu = PauseMenu.new()
	pause_menu.name = "PauseMenu"
	add_child(pause_menu)
	pause_menu.bind(player, environment)
	pause_menu.action.connect(_on_pause_action)

	player.vehicle_entered.connect(_on_vehicle_entered)
	player.vehicle_exited.connect(_on_vehicle_exited)
	player.interaction_hint_changed.connect(hud.set_hint)
	camera_rig.vehicle_view_changed.connect(func(n: String) -> void: hud.notify("Kamera: " + n))
	for v in get_tree().get_nodes_in_group("vehicles"):
		_connect_vehicle_feedback(v as VehicleController)

	if not GameSettings.has_cli_flag("--no-mouse-capture"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if GameSettings.has_cli_flag("--autotest"):
		var t: Node = load("res://scripts/tests/gameplay_smoke_test.gd").new()
		t.name = "GameplaySmokeTest"
		add_child(t)
	if GameSettings.has_cli_flag("--bridgetest"):
		var bt: Node = load("res://scripts/tests/bridge_drive_test.gd").new()
		bt.name = "BridgeDriveTest"
		add_child(bt)
	if GameSettings.has_cli_flag("--menutest"):
		var mt: Node = load("res://scripts/tests/pause_menu_test.gd").new()
		mt.name = "PauseMenuTest"
		add_child(mt)
	if GameSettings.has_cli_flag("--weapontest"):
		var wt: Node = load("res://scripts/tests/weapon_system_test.gd").new()
		wt.name = "WeaponSystemTest"
		add_child(wt)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--weaponshots="):
			var ws: Node = load("res://scripts/tests/weapon_screenshots.gd").new()
			ws.name = "WeaponScreenshots"
			add_child(ws)
		elif a.begins_with("--charshots="):
			var chs: Node = load("res://scripts/tests/character_screenshots.gd").new()
			chs.name = "CharacterScreenshots"
			add_child(chs)
		elif a.begins_with("--carshots="):
			var cs: Node = load("res://scripts/tests/car_screenshots.gd").new()
			cs.name = "CarScreenshots"
			add_child(cs)


## Part 2 weapon system: inventory (all weapons owned for now), effects,
## audio, the combat controller on the player and the combat HUD; plus a
## group of pedestrians near the start to test damage on.
func _setup_combat() -> void:
	WeaponAudio.ensure_buses()
	inventory = WeaponInventory.new()
	inventory.name = "WeaponInventory"
	add_child(inventory)
	if inventory.owned_ids().is_empty():
		inventory.give_all()
	weapon_fx = WeaponFX.new()
	weapon_fx.name = "WeaponFX"
	world_root.add_child(weapon_fx)
	weapon_audio = WeaponAudio.new()
	weapon_audio.name = "WeaponAudio"
	world_root.add_child(weapon_audio)
	weapon_fx.audio = weapon_audio
	var health := HealthComponent.new()
	health.name = "Health"
	health.invulnerable = true # no enemies shoot back yet (Part 3)
	player.add_child(health)
	player.health = health
	combat = CombatController.new()
	combat.name = "CombatController"
	combat.process_mode = Node.PROCESS_MODE_PAUSABLE
	world_root.add_child(combat)
	combat.setup(player, camera_rig, inventory, weapon_fx, weapon_audio)
	combat_hud = CombatHUD.new()
	add_child(combat_hud)
	combat_hud.bind(combat, camera_rig.camera)
	combat.wheel = combat_hud.weapon_wheel
	if not GameSettings.has_cli_flag("--no-npcs"):
		_spawn_npcs.call_deferred()


func _spawn_npcs() -> void:
	# Colliders built this frame need a physics step before shape queries.
	await get_tree().physics_frame
	await get_tree().physics_frame
	var c := player.global_position + player.model.global_basis.z * 10.0
	npcs = NpcSpawner.spawn_group(world_root, c, 6, 9.0, 4242)


## Props are scattered procedurally, so a data-defined spawn can land on a
## planter or bench: search outward for a spot where the player capsule fits.
func _find_free_spot(origin: Vector3) -> Vector3:
	var space := player.get_world_3d().direct_space_state
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = capsule
	q.collision_mask = PhysicsLayers.WORLD | PhysicsLayers.VEHICLE
	for ring in 8:
		var steps := 1 if ring == 0 else 8
		for k in steps:
			var a := TAU * k / steps
			var p := origin + Vector3(cos(a), 0, sin(a)) * ring * 0.75
			q.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP * 1.05)
			if space.intersect_shape(q, 1).is_empty():
				return p
	return origin


func _on_region_loaded(id: String, root: Node3D) -> void:
	if root is RegionRoot:
		_spawn_vehicles(id, root as RegionRoot)
	# Istanbul regions: ferries, cargo ships and boats on the shared sea.
	if id.begins_with("istanbul_"):
		if sea_traffic == null:
			sea_traffic = SeaTraffic.new()
			sea_traffic.name = "SeaTraffic"
			world_root.add_child(sea_traffic)
		sea_traffic.setup(root)
	# 15 Temmuz Şehitler Köprüsü spans Ortaköy and Beylerbeyi; built once and kept.
	if (id == "istanbul_ortakoy" or id == "istanbul_beylerbeyi") and bosphorus_bridge == null:
		bosphorus_bridge = BosphorusBridge.new()
		bosphorus_bridge.name = "BosphorusBridge"
		bosphorus_bridge.end_heights = BosphorusBridge.LAND_END_HEIGHTS
		if bosphorus_bridge.build():
			world_root.add_child(bosphorus_bridge)
		else:
			bosphorus_bridge.free()


func _spawn_vehicles(region_id: String, region: RegionRoot) -> void:
	var i := 0
	for s: Dictionary in region.get_vehicle_spawns():
		var v: VehicleController = VEHICLE_SCENE.instantiate()
		var spec_path: String = s.get("vehicle", "")
		if spec_path != "" and ResourceLoader.exists(spec_path):
			v.spec = load(spec_path)
		v.save_id = "%s_vehicle_%d" % [region_id, i]
		v.process_mode = Node.PROCESS_MODE_PAUSABLE
		world_root.add_child(v)
		var t: Transform3D = s.transform
		v.global_transform = Transform3D(t.basis, t.origin + Vector3.UP * 0.25)
		vehicles.append(v)
		i += 1


func _on_region_entered(_id: String, display_name: String) -> void:
	var def := WorldManager.get_region(_id)
	hud.show_region(display_name, WorldManager.world_name + (" · " + def.district if def and def.district != "" else ""))


## On-screen feedback for the vehicle controls (R engine, E headlights).
func _connect_vehicle_feedback(v: VehicleController) -> void:
	if v == null or v.engine_changed.is_connected(_on_engine_changed):
		return
	v.engine_changed.connect(_on_engine_changed)
	v.headlights_toggled.connect(func(on: bool) -> void: hud.notify("Farlar: " + ("açık" if on else "kapalı")))
	v.engine_start_failed.connect(func() -> void: hud.notify("Motor çalışmıyor — araç hasarlı"))


func _on_engine_changed(on: bool) -> void:
	# Only manual R presses: the automatic start / stop on entry and exit is silent.
	if player.state == PlayerController.State.DRIVING:
		hud.notify("Motor: " + ("çalıştı" if on else "durdu"))


func _on_vehicle_entered(v: Node3D) -> void:
	_connect_vehicle_feedback(v as VehicleController)
	camera_rig.set_target(v, true)
	WorldManager.set_tracked_target(v)
	hud.set_vehicle(v as VehicleController)


func _on_vehicle_exited(_v: Node3D) -> void:
	camera_rig.set_target(player, false)
	camera_rig.yaw = player.model.rotation.y + PI
	WorldManager.set_tracked_target(player)
	hud.set_vehicle(null)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause"):
		_set_paused(not get_tree().paused)
		get_viewport().set_input_as_handled()
	elif get_tree().paused:
		# Gameplay keys are disabled while the menu is open.
		return
	elif event.is_action_pressed("toggle_help"):
		hud.toggle_help()
	elif event.is_action_pressed("weapon_wheel") and combat_hud and not player.is_driving():
		combat_hud.weapon_wheel.open()
	elif event.is_action_released("weapon_wheel") and combat_hud:
		combat_hud.weapon_wheel.close()
	elif event.is_action_pressed("toggle_debug"):
		hud.toggle_debug()
	elif event.is_action_pressed("quick_save"):
		_on_pause_action("save")
	elif event.is_action_pressed("quick_load"):
		_on_pause_action("load")
	elif event.is_action_pressed("quality_cycle"):
		_on_pause_action("quality")
	elif event.is_action_pressed("time_advance"):
		var t: float = fmod(float(environment.get("time_of_day")) + 1.0, 24.0)
		environment.set("time_of_day", t)
		hud.notify("Saat %02d:%02d" % [int(t), int(fmod(t, 1.0) * 60.0)])
	elif event.is_action_pressed("weather_cycle"):
		hud.notify("Hava: %s" % environment.call("cycle_weather"))
	elif event.is_action_pressed("ezan_play"):
		var ez: EzanSystem = environment.get("ezan")
		if ez.is_playing():
			ez.stop()
			hud.notify("Ezan durduruldu")
		elif not ez.play():
			var nx: Array = ez.next_prayer()
			hud.notify("Yakında cami yok · sıradaki: %s ezanı (%d dk)" % [nx[0], int(float(nx[1]) * 60.0)])
	elif event.is_action_pressed("time_cycle_toggle"):
		var on: bool = not bool(environment.get("cycle_enabled"))
		environment.set("cycle_enabled", on)
		hud.notify("Gün döngüsü: %s" % ("açık" if on else "durdu"))
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## ESC: pauses the tree (world, player, vehicles, NPCs, combat, time of day)
## and opens the pause menu; the HUDs are hidden while it is open.
func _set_paused(p: bool) -> void:
	if not p and pause_menu.graphics.confirm_pending():
		return # a display change is waiting for "Koru" / "Geri dön"
	get_tree().paused = p
	if p:
		if combat_hud:
			combat_hud.weapon_wheel.close()
		pause_menu.open()
	else:
		pause_menu.close()
	hud.visible = not p
	if combat_hud:
		combat_hud.visible = not p
	if p:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif not GameSettings.has_cli_flag("--no-mouse-capture"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Feedback goes to the menu while it is open (the HUD is hidden then).
func _notify(text: String) -> void:
	if pause_menu and pause_menu.is_open:
		pause_menu.show_status(text)
	else:
		hud.notify(text)


func _on_pause_action(action: String) -> void:
	match action:
		"resume":
			_set_paused(false)
		"save":
			_notify("Kaydedildi" if SaveSystem.save_game("quick") else "Kayıt başarısız")
		"load":
			if SaveSystem.load_game("quick"):
				_notify("Kayıt yüklendi")
				if player.is_driving():
					_on_vehicle_entered(player.current_vehicle)
				else:
					_on_vehicle_exited(null)
			else:
				_notify("Hızlı kayıt bulunamadı")
		"quality":
			GameSettings.cycle_quality()
			hud.notify("Grafik kalitesi: %s" % GameSettings.QUALITY_NAMES[GameSettings.quality])
		"help":
			_set_paused(false)
			hud.toggle_help()
		"arrived":
			hud.notify("Hedefe ulaşıldı")
		"quit":
			get_tree().quit()
