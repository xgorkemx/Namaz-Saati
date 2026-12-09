class_name Ballistics
extends RefCounted
## Bullet resolution shared by the player and (later) NPC shooters.
##
## * Hitscan: one ray per bullet / pellet against BULLET_MASK (world,
##   vehicles and character hitboxes, which are Area3Ds).
## * Penetration: a round with `penetration` > 0 measures the thickness of a
##   thin world surface (back-ray from behind the hit) and continues with
##   reduced damage when it is thin enough (doors, fences, car panels).
## * Damage: weapon damage × distance falloff × zone multiplier, sent as a
##   DamageInfo to the hitbox (→ character), vehicles get take_hit(), rigid
##   bodies an impulse.
## * BallisticProjectile (below) handles slow, dropping rounds (snipers).

const MAX_THICKNESS_PER_LEVEL := 0.25


## Result dictionary: {hit, position, normal, collider, end, killed,
## headshot, character}
static func trace(space: PhysicsDirectSpaceState3D, from: Vector3, dir: Vector3, data: WeaponData,
		exclude: Array[RID], source: Node, fx: WeaponFX, max_dist := -1.0, damage_scale := 1.0) -> Dictionary:
	var result := {"hit": false, "end": from + dir * (data.range_max if max_dist < 0.0 else max_dist),
		"killed": false, "headshot": false, "character": null}
	var remaining := data.range_max if max_dist < 0.0 else max_dist
	var travelled := 0.0
	var pen_left := data.penetration
	var origin := from
	var ex := exclude.duplicate()
	var dmg_scale := damage_scale
	for _i in 4:
		var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * remaining, PhysicsLayers.BULLET_MASK, ex)
		q.collide_with_areas = true
		q.hit_back_faces = false
		var hit := space.intersect_ray(q)
		if hit.is_empty():
			return result
		var pos: Vector3 = hit.position
		var seg := origin.distance_to(pos)
		travelled += seg
		remaining -= seg
		var collider: Object = hit.collider
		if not result.hit:
			result.hit = true
			result.position = pos
			result.normal = hit.normal
			result.collider = collider
		result.end = pos
		var surface := WeaponFX.surface_for(collider, hit.normal, pos)
		if fx:
			fx.impact(pos, hit.normal, surface, collider, dir)
		if collider is Hitbox:
			var hb := collider as Hitbox
			var info := make_info(data, hb.zone, pos, hit.normal, dir, travelled, source, dmg_scale)
			var ch := hb.get_character()
			var was_dead: bool = ch != null and ch.has_method("is_dead") and ch.is_dead()
			hb.apply_damage(info)
			if ch != null and not was_dead:
				result.character = ch
				result.headshot = info.is_headshot()
				result.killed = ch.has_method("is_dead") and ch.is_dead()
			return result
		_hit_world_object(collider, data, pos, dir, dmg_scale * data.falloff(travelled), source)
		# Penetration through thin surfaces (not through vehicles' engines…
		# but through their panels: treated the same here).
		if pen_left <= 0 or remaining <= 0.5:
			return result
		var max_t := MAX_THICKNESS_PER_LEVEL * pen_left
		var back := PhysicsRayQueryParameters3D.create(pos + dir * max_t, pos + dir * 0.002, PhysicsLayers.WORLD | PhysicsLayers.VEHICLE)
		var exit := space.intersect_ray(back)
		if exit.is_empty() or exit.collider != collider:
			return result
		var thickness := pos.distance_to(exit.position)
		pen_left -= 1
		dmg_scale *= clampf(0.65 - thickness, 0.25, 0.6)
		if fx:
			fx.impact(exit.position, exit.normal, surface, collider, dir)
		origin = exit.position + dir * 0.01
		remaining -= thickness
	return result


static func make_info(data: WeaponData, zone: int, pos: Vector3, normal: Vector3, dir: Vector3,
		dist: float, source: Node, scale := 1.0) -> DamageInfo:
	var info := DamageInfo.new()
	var mult := 1.0
	if zone == DamageInfo.Zone.HEAD:
		mult = data.headshot_multiplier
	elif zone == DamageInfo.Zone.LIMB:
		mult = data.limb_multiplier
	info.amount = data.damage * data.falloff(dist) * mult * scale
	info.position = pos
	info.normal = normal
	info.direction = dir
	info.zone = zone
	info.weapon_id = data.id
	info.category = data.category
	info.impulse = data.impulse
	info.source = source
	info.distance = dist
	return info


static func _hit_world_object(collider: Object, data: WeaponData, pos: Vector3, dir: Vector3, scale: float, source: Node) -> void:
	if collider is RigidBody3D:
		var rb := collider as RigidBody3D
		rb.apply_impulse(dir * data.impulse * scale, pos - rb.global_position)
	if collider.has_method("apply_damage"):
		collider.apply_damage(make_info(data, DamageInfo.Zone.BODY, pos, -dir, dir, 0.0, source, scale))
	elif collider.has_method("take_hit"):
		collider.take_hit(data.damage * scale * 0.5, pos, dir)


## Random direction inside a cone of `deg` degrees around `dir`
## (uniform over the disc, so the pattern is natural, not centre-heavy).
static func spread_dir(dir: Vector3, deg: float, rng: RandomNumberGenerator) -> Vector3:
	if deg <= 0.0001:
		return dir
	var r := tan(deg_to_rad(deg)) * sqrt(rng.randf())
	var a := rng.randf() * TAU
	var right := dir.cross(Vector3.UP)
	if right.length_squared() < 1e-6:
		right = Vector3.RIGHT
	right = right.normalized()
	var up := right.cross(dir).normalized()
	return (dir + right * cos(a) * r + up * sin(a) * r).normalized()
