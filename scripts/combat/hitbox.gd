class_name Hitbox
extends Area3D
## One damage zone of a character (head, torso part, limb), usually attached
## to a skeleton bone through a BoneAttachment3D.
##
## Hitboxes live only on the HITBOX physics layer, never collide or monitor
## anything themselves, and are found by bullet ray casts made with
## `collide_with_areas = true` and PhysicsLayers.BULLET_MASK.
##
## Damage contract: the shooter has already applied the weapon's headshot /
## limb multiplier (reading `zone`). `multiplier` is an extra armour-style
## factor of this zone (default 1). apply_damage() stamps `info.zone`, scales
## the amount and forwards to the owning character's apply_damage() (so it can
## react), or straight to the HealthComponent when the character has none.

@export var zone: DamageInfo.Zone = DamageInfo.Zone.BODY
@export var multiplier := 1.0
## Owning character (e.g. NpcCharacter). May be null if `health` is set.
@export var character: Node
@export var health: HealthComponent


func _init() -> void:
	collision_layer = PhysicsLayers.HITBOX
	collision_mask = 0
	monitoring = false
	monitorable = false
	input_ray_pickable = false


func _ready() -> void:
	add_to_group("hitbox")


func apply_damage(info: DamageInfo) -> void:
	if info == null:
		return
	info.zone = zone
	info.amount *= multiplier
	if character and character.has_method("apply_damage"):
		character.apply_damage(info)
	elif health:
		health.apply_damage(info)


func get_character() -> Node:
	return character


func get_health() -> HealthComponent:
	return health


## Turns the zone on/off for ray queries (dead characters drop their hitboxes).
func set_enabled(on: bool) -> void:
	collision_layer = PhysicsLayers.HITBOX if on else 0
	for c in get_children():
		if c is CollisionShape3D:
			(c as CollisionShape3D).set_deferred("disabled", not on)


func is_enabled() -> bool:
	return collision_layer != 0
