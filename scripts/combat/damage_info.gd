class_name DamageInfo
extends RefCounted
## One hit, passed from the weapon system to whatever was hit.
## Receivers implement `apply_damage(info: DamageInfo)` (Hitbox,
## HealthComponent owners) or the older `take_hit(amount, at, dir)`
## (vehicles, Phase 1).

enum Zone { BODY, HEAD, LIMB }

var amount := 0.0
var position := Vector3.ZERO
var normal := Vector3.UP
## Travel direction of the bullet (normalised).
var direction := Vector3.FORWARD
var zone := Zone.BODY
var weapon_id: StringName = &""
var category := 0
## Impulse in N·s to push physics bodies / ragdoll-like reactions.
var impulse := 0.0
## Node that fired (player or NPC); may be null.
var source: Node
var distance := 0.0


func is_headshot() -> bool:
	return zone == Zone.HEAD
