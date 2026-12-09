class_name BallisticProjectile
extends Node3D
## A physical round for long-range weapons: travels at the weapon's muzzle
## velocity with gravity drop and is swept with a ray every physics step,
## so it can't tunnel through thin walls. On impact it resolves damage with
## Ballistics.trace over the last segment.

signal resolved(result: Dictionary)

var data: WeaponData
var velocity := Vector3.ZERO
var exclude: Array[RID] = []
var source: Node
var fx: WeaponFX
var _travelled := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func launch(p_data: WeaponData, from: Vector3, dir: Vector3, p_exclude: Array[RID], p_source: Node, p_fx: WeaponFX) -> void:
	data = p_data
	velocity = dir.normalized() * data.muzzle_velocity
	exclude = p_exclude
	source = p_source
	fx = p_fx
	global_position = from
	top_level = true


func _physics_process(delta: float) -> void:
	var from := global_position
	velocity.y -= _gravity * delta
	var step := velocity * delta
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, from + step, PhysicsLayers.BULLET_MASK, exclude)
	q.collide_with_areas = true
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		var dir := step.normalized()
		var res := Ballistics.trace(space, from, dir, data, exclude, source, fx, step.length() + 0.5,
			data.falloff(_travelled) / maxf(data.falloff(0.0), 0.001))
		resolved.emit(res)
		queue_free()
		return
	global_position = from + step
	_travelled += step.length()
	if _travelled > data.range_max or global_position.y < -50.0:
		resolved.emit({"hit": false, "killed": false, "headshot": false, "character": null})
		queue_free()
