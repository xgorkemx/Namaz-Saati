extends Node3D
## Headless NPC / damage-system test.
##   godot --headless --path . res://scenes/tests/npc_damage_test.tscn
## Builds a flat test yard (ground, walls, a crate, a 15 cm kerb), spawns
## three NPCs with NpcSpawner and checks: bullet rays hit the right Hitbox
## zones, damage flows Hitbox → HealthComponent, hit reaction, headshots,
## death (signal, Death state, disabled hitboxes, corpse not blocking a
## walking CharacterBody3D), respawn, alert() → flee, kerb step-up.
## Prints `NPC PASS/FAIL <name>` lines and `NPC SUMMARY n checks, m failed`;
## exit code = number of failures.

var _checks := 0
var _failed := 0
var _died_count := 0
var _last_damage: DamageInfo
var _crate_pos := Vector3(2.0, 0.5, 1.0)


func _ready() -> void:
	_build_world()
	_run.call_deferred()


func _check(check_name: String, ok: bool, detail := "") -> void:
	_checks += 1
	if ok:
		print("NPC PASS %s %s" % [check_name, detail])
	else:
		_failed += 1
		print("NPC FAIL %s %s" % [check_name, detail])


func _box(size: Vector3, pos: Vector3, layer := PhysicsLayers.WORLD) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = size
	cs.shape = b
	body.add_child(cs)
	add_child(body)
	body.global_position = pos
	return body


func _build_world() -> void:
	_box(Vector3(200, 1, 200), Vector3(0, -0.5, 0))
	_box(Vector3(30, 3, 0.4), Vector3(0, 1.5, -12))
	_box(Vector3(30, 3, 0.4), Vector3(0, 1.5, 12))
	_box(Vector3(0.4, 3, 24), Vector3(-15, 1.5, 0))
	_box(Vector3(1.0, 1.0, 1.0), _crate_pos) # crate the spawner must avoid
	_box(Vector3(6, 0.15, 6), Vector3(10, 0.075, 0)) # kerb / pavement block


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds, true, true).timeout


func _ray(from: Vector3, to: Vector3) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, to, PhysicsLayers.BULLET_MASK)
	q.collide_with_areas = true
	q.collide_with_bodies = true
	return get_world_3d().direct_space_state.intersect_ray(q)


func _bone_pos(npc: NpcCharacter, bone: String) -> Vector3:
	var skel := npc.model.skeleton
	return skel.global_transform * skel.get_bone_global_pose(skel.find_bone(bone)).origin


## Shoots from 6 m in front of the NPC (and slightly to the side) at `target`.
func _shoot_ray(npc: NpcCharacter, target: Vector3) -> Dictionary:
	var fwd := npc.model.global_basis.z.normalized()
	var from := target + fwd * 6.0 + npc.model.global_basis.x.normalized() * 0.4
	return _ray(from, target + (target - from).normalized() * 2.0)


func _damage(amount: float, at: Vector3, dir: Vector3) -> DamageInfo:
	var info := DamageInfo.new()
	info.amount = amount
	info.position = at
	info.direction = dir
	info.impulse = 4.0
	return info


func _run() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame

	# --- Spawner ------------------------------------------------------------
	var npcs := NpcSpawner.spawn_group(self, Vector3(0, 0, 0), 3, 4.0, 4242)
	_check("spawn_count", npcs.size() == 3, "spawned=%d" % npcs.size())
	var spot_ok := true
	for n in npcs:
		var d := Vector2(n.global_position.x - _crate_pos.x, n.global_position.z - _crate_pos.z)
		if absf(d.x) < 0.75 and absf(d.y) < 0.75:
			spot_ok = false
	_check("spawn_avoids_props", spot_ok)
	var space := get_world_3d().direct_space_state
	var spots := NpcSpawner.find_free_spots(space, _crate_pos, 30, 0.6, RandomNumberGenerator.new())
	_check("spawn_rejects_blocked_area", spots.size() < 30, "free_spots_around_crate=%d/30" % spots.size())
	for n in npcs:
		n.idle_time = Vector2(60, 60)
		n._enter_idle()
		n.health.damaged.connect(func(info: DamageInfo, _hp: float) -> void: _last_damage = info)
		n.died.connect(func(_n: NpcCharacter) -> void: _died_count += 1)
	_check("npc_group", get_tree().get_nodes_in_group("npcs").size() == 3)
	_check("hitboxes_built", npcs[0].hitboxes.size() >= 14, "count=%d" % npcs[0].hitboxes.size())
	_check("appearance_varies", npcs[0].model.recolors[0].color != npcs[1].model.recolors[0].color or npcs[0].is_female != npcs[1].is_female)
	await _wait(1.0)
	_check("npc_on_floor", npcs[0].is_on_floor() and absf(npcs[0].global_position.y) < 0.1, "y=%.3f" % npcs[0].global_position.y)

	# --- (a) ray tests ------------------------------------------------------
	for i in npcs.size():
		var n := npcs[i]
		var head_target := _bone_pos(n, "Head") + Vector3.UP * 0.1
		var hit := _shoot_ray(n, head_target)
		var hb := hit.get("collider") as Hitbox
		_check("ray_head_%d" % i, hb != null and hb.zone == DamageInfo.Zone.HEAD and hb.get_character() == n,
			"collider=%s" % (hit.get("collider").name if hit.has("collider") else "none"))
		var chest_target := _bone_pos(n, "spine_03")
		hit = _shoot_ray(n, chest_target)
		hb = hit.get("collider") as Hitbox
		_check("ray_chest_%d" % i, hb != null and hb.zone == DamageInfo.Zone.BODY and hb.get_character() == n,
			"collider=%s" % (hit.get("collider").name if hit.has("collider") else "none"))
		var thigh_target := _bone_pos(n, "thigh_l").lerp(_bone_pos(n, "calf_l"), 0.5)
		hit = _shoot_ray(n, thigh_target)
		hb = hit.get("collider") as Hitbox
		_check("ray_thigh_%d" % i, hb != null and hb.zone == DamageInfo.Zone.LIMB,
			"collider=%s" % (hit.get("collider").name if hit.has("collider") else "none"))
	# A ray just over the head misses the character entirely.
	var over := _bone_pos(npcs[0], "Head") + Vector3.UP * 0.45
	_check("ray_over_head_misses", _shoot_ray(npcs[0], over).is_empty())

	# --- (b) damage through the hitbox --------------------------------------
	var a := npcs[0]
	a.respawn_time = 3.0
	var chest_hb := a.get_hitbox("Chest")
	var dir := -a.model.global_basis.z.normalized()
	chest_hb.apply_damage(_damage(20.0, chest_hb.global_position, dir))
	_check("chest_damage", is_equal_approx(a.health.health, 80.0), "hp=%.1f" % a.health.health)
	_check("chest_zone_body", _last_damage != null and _last_damage.zone == DamageInfo.Zone.BODY and not _last_damage.is_headshot())
	await get_tree().process_frame
	await get_tree().process_frame
	_check("hit_reaction_playing", bool(a.animator.tree.get("parameters/hit/active")))
	_check("flee_on_damage", a.state == NpcCharacter.State.FLEE)
	await _wait(0.6)
	var head_hb := a.get_hitbox("Head")
	head_hb.apply_damage(_damage(30.0, head_hb.global_position, dir))
	_check("headshot_detected", _last_damage != null and _last_damage.is_headshot(), "hp=%.1f" % a.health.health)
	_check("head_damage", is_equal_approx(a.health.health, 50.0), "hp=%.1f" % a.health.health)
	# Hitbox multiplier (armour-style factor) scales damage.
	chest_hb.multiplier = 0.5
	chest_hb.apply_damage(_damage(20.0, chest_hb.global_position, dir))
	chest_hb.multiplier = 1.0
	_check("hitbox_multiplier", is_equal_approx(a.health.health, 40.0), "hp=%.1f" % a.health.health)
	# Armour absorbs part of body hits.
	a.health.armor = 50.0
	chest_hb.apply_damage(_damage(10.0, chest_hb.global_position, dir))
	_check("armor_absorbs", a.health.health > 30.0 and a.health.armor < 50.0, "hp=%.1f armor=%.1f" % [a.health.health, a.health.armor])
	a.health.armor = 0.0
	# Kill.
	chest_hb.apply_damage(_damage(500.0, chest_hb.global_position, dir))
	_check("health_zero", a.health.health == 0.0 and a.health.is_dead())
	_check("died_signal", _died_count == 1, "count=%d" % _died_count)
	_check("npc_dead_state", a.is_dead() and a.animator.is_dead())
	await get_tree().process_frame
	await get_tree().process_frame
	var pb := a.animator.tree.get("parameters/sm/playback") as AnimationNodeStateMachinePlayback
	_check("death_anim_state", pb.get_current_node() == "Death" or pb.get_travel_path().has("Death"), "node=%s" % pb.get_current_node())
	var hp_before := a.health.health
	chest_hb.apply_damage(_damage(10.0, chest_hb.global_position, dir))
	_check("no_damage_when_dead", a.health.health == hp_before and _died_count == 1)
	await _wait(2.0)
	var head_y := _bone_pos(a, "Head").y - a.global_position.y
	_check("death_pose_on_ground", head_y < 0.6, "head_height=%.2f" % head_y)
	_check("death_pose_holds", pb.get_current_node() == "Death", "node=%s" % pb.get_current_node())
	var corpse_head := _bone_pos(a, "spine_03")
	var hit_dead := _shoot_ray(a, corpse_head)
	_check("dead_hitboxes_disabled", not (hit_dead.get("collider") is Hitbox), "collider=%s" % (hit_dead.get("collider").name if hit_dead.has("collider") else "none"))
	_check("corpse_rests_on_floor", absf(a.global_position.y) < 0.2, "y=%.3f" % a.global_position.y)

	# Corpse does not block a character walking through it.
	var walker := CharacterBody3D.new()
	walker.collision_layer = PhysicsLayers.PLAYER
	walker.collision_mask = PhysicsLayers.CHARACTER_MASK
	var wcs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 1.8
	wcs.shape = cap
	wcs.position.y = 0.9
	walker.add_child(wcs)
	add_child(walker)
	var corpse_pos := a.global_position
	walker.global_position = corpse_pos + Vector3(-2.0, 0.02, 0)
	var walked := 0.0
	while walked < 2.0:
		await get_tree().physics_frame
		var dt := get_physics_process_delta_time()
		walker.velocity = Vector3(2.0, -1.0, 0)
		walker.move_and_slide()
		walked += dt
	_check("corpse_not_blocking", walker.global_position.x > corpse_pos.x + 1.5, "walker_dx=%.2f" % (walker.global_position.x - corpse_pos.x))
	walker.queue_free()

	# Respawn (respawn_time = 3 s, ~2.6 s already elapsed since death).
	await _wait(1.5)
	_check("respawned", not a.is_dead() and not a.animator.is_dead() and a.state != NpcCharacter.State.DEAD)
	_check("respawn_full_health", is_equal_approx(a.health.health, a.health.max_health), "hp=%.1f" % a.health.health)
	_check("respawn_at_home", Vector2(a.global_position.x - a.home_position.x, a.global_position.z - a.home_position.z).length() < 0.5)
	await _wait(0.5)
	var hit_alive := _shoot_ray(a, _bone_pos(a, "spine_03"))
	_check("respawn_hitboxes_enabled", hit_alive.get("collider") is Hitbox and (hit_alive.get("collider") as Hitbox).get_character() == a)
	_check("respawn_visible", a.model.visible)
	_check("respawn_body_collides", a.collision_layer == PhysicsLayers.NPC and not a.collision.disabled)

	# --- (c) alert → flee ---------------------------------------------------
	var b := npcs[1]
	var threat := b.global_position + Vector3(1.5, 0, 0.5)
	var d0 := Vector2(b.global_position.x - threat.x, b.global_position.z - threat.z).length()
	b.alert(threat)
	_check("alert_flee_state", b.state == NpcCharacter.State.FLEE)
	await _wait(2.5)
	var d1 := Vector2(b.global_position.x - threat.x, b.global_position.z - threat.z).length()
	_check("flee_distance_grows", d1 > d0 + 3.0, "d0=%.2f d1=%.2f" % [d0, d1])
	var speed := Vector2(b.velocity.x, b.velocity.z).length()
	_check("flee_running", speed > 3.0 or d1 > d0 + 6.0, "speed=%.2f" % speed)
	# Leg animation keeps going during an upper-body hit reaction.
	b.health.max_health = 1000.0
	b.health.reset()
	var bh := b.get_hitbox("Chest")
	var thigh0 := _bone_pos(b, "calf_l") - b.global_position
	bh.apply_damage(_damage(5.0, bh.global_position, Vector3.FORWARD))
	await _wait(0.15)
	var thigh1 := _bone_pos(b, "calf_l") - b.global_position
	_check("legs_move_during_hit", bool(b.animator.tree.get("parameters/hit/active")) and thigh0.distance_to(thigh1) > 0.01,
		"calf_delta=%.3f" % thigh0.distance_to(thigh1))

	# --- Kerb step-up (15 cm pavement block at x = 7..13) --------------------
	var c := npcs[2]
	c.global_position = Vector3(5.5, 0.05, 0)
	c.home_position = Vector3(10, 0.15, 0)
	c.velocity = Vector3.ZERO
	c._enter_wander()
	c._target = Vector3(10, 0.15, 0)
	await _wait(4.0)
	_check("kerb_step_up", c.global_position.y > 0.12 and c.global_position.x > 7.2, "pos=%s" % c.global_position)

	# NpcCharacter.alert_nearby reaches NPCs within the radius only.
	for n in npcs:
		n._enter_idle()
	NpcCharacter.alert_nearby(get_tree(), c.global_position, 1.5)
	_check("alert_nearby", c.state == NpcCharacter.State.FLEE)

	print("NPC SUMMARY %d checks, %d failed" % [_checks, _failed])
	get_tree().quit(_failed)
