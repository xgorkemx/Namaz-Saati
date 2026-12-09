class_name HealthComponent
extends Node
## Hit points of one damageable thing (NPC, player, ...).
##
## Damage arrives as a DamageInfo, usually forwarded by a Hitbox. Optional
## armour is a separate pool of points: while it lasts it absorbs
## `armor_absorb` of every non-head hit (the absorbed part is taken from the
## armour pool instead of health). Headshots always go straight to health.

signal damaged(info: DamageInfo, health: float)
signal died(info: DamageInfo)
signal healed(amount: float, health: float)

@export var max_health := 100.0
## Armour points; 0 = no armour.
@export var armor := 0.0
@export var max_armor := 100.0
## Fraction (0..1) of body/limb damage the armour pool absorbs.
@export_range(0.0, 1.0) var armor_absorb := 0.6
## While true every hit is ignored (cutscenes, spawn protection).
@export var invulnerable := false

var health := 100.0
var last_damage: DamageInfo
var _dead := false


func _ready() -> void:
	health = max_health


func apply_damage(info: DamageInfo) -> void:
	if _dead or invulnerable or info == null or info.amount <= 0.0:
		return
	var amount := info.amount
	if armor > 0.0 and not info.is_headshot():
		var absorbed := minf(amount * armor_absorb, armor)
		armor -= absorbed
		amount -= absorbed
	health = maxf(health - amount, 0.0)
	last_damage = info
	damaged.emit(info, health)
	if health <= 0.0:
		_dead = true
		died.emit(info)


## Restores up to `amount` HP (dead characters cannot be healed; use reset()).
func heal(amount: float) -> void:
	if _dead or amount <= 0.0:
		return
	var before := health
	health = minf(health + amount, max_health)
	if health > before:
		healed.emit(health - before, health)


func add_armor(amount: float) -> void:
	armor = clampf(armor + amount, 0.0, max_armor)


func is_dead() -> bool:
	return _dead


func get_health_ratio() -> float:
	return health / max_health if max_health > 0.0 else 0.0


## Full health, alive again (respawn). Armour is left untouched.
func reset() -> void:
	_dead = false
	health = max_health
	last_damage = null
