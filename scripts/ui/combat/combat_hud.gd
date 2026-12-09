class_name CombatHUD
extends CanvasLayer
## Combat UI layer (above the normal HUD, layer 10): owns the crosshair,
## sniper scope overlay, ammo panel, weapon wheel, the weapon icon renderer
## and a red damage vignette.
##
## Usage (integrator):
##   var combat_hud := CombatHUD.new()
##   add_child(combat_hud)
##   combat_hud.bind(combat_controller, camera)
##   # "weapon_wheel" pressed / released:
##   combat_hud.weapon_wheel.open() / combat_hud.weapon_wheel.close()
##   # player hurt:
##   combat_hud.flash_damage(0.4)

const DAMAGE_SHADER := preload("res://assets/materials/shaders/ui_damage.gdshader")
## Seconds for a full-strength damage flash to fade out.
const DAMAGE_FADE := 0.9

var combat: Object
var camera: Camera3D

var icons: WeaponIcons
var scope_overlay: ScopeOverlay
var crosshair: Crosshair
var ammo_panel: AmmoPanel
var weapon_wheel: WeaponWheel

var _root: Control
var _damage: ColorRect
var _damage_mat: ShaderMaterial
var _damage_level := 0.0
var _low_health := 0.0


func _init() -> void:
	layer = 11
	name = "CombatHUD"
	# Children are built here (not in _ready) so the public members exist
	# as soon as the node is created.
	icons = WeaponIcons.new()
	icons.name = "WeaponIcons"
	add_child(icons)

	_root = Control.new()
	_root.name = "Root"
	CombatUIStyle.fill_parent(_root)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_damage_mat = ShaderMaterial.new()
	_damage_mat.shader = DAMAGE_SHADER
	_damage = ColorRect.new()
	_damage.name = "DamageVignette"
	CombatUIStyle.fill_parent(_damage)
	_damage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_damage.material = _damage_mat
	_damage.visible = false
	_root.add_child(_damage)

	scope_overlay = ScopeOverlay.new()
	scope_overlay.name = "ScopeOverlay"
	_root.add_child(scope_overlay)

	crosshair = Crosshair.new()
	crosshair.name = "Crosshair"
	_root.add_child(crosshair)

	ammo_panel = AmmoPanel.new()
	ammo_panel.name = "AmmoPanel"
	_root.add_child(ammo_panel)

	weapon_wheel = WeaponWheel.new()
	weapon_wheel.name = "WeaponWheel"
	_root.add_child(weapon_wheel)


func _ready() -> void:
	icons.render_all()


## Connects every widget to the combat controller and gameplay camera.
## Can be called again to rebind (e.g. after a respawn).
func bind(p_combat: Object, p_camera: Camera3D) -> void:
	combat = p_combat
	camera = p_camera
	crosshair.bind(combat, camera)
	scope_overlay.bind(combat)
	ammo_panel.bind(combat, icons)
	weapon_wheel.bind(combat, icons)


## Red edge flash when the player takes damage. `amount` 0..1 (fraction
## of max health lost is a good input); repeated hits stack up to 1.
func flash_damage(amount: float) -> void:
	_damage_level = clampf(maxf(_damage_level, 0.0) + clampf(amount, 0.0, 1.0) * 1.4 + 0.15, 0.0, 1.0)


## Persistent faint vignette for low health (0 = none .. 1 = critical).
func set_low_health(level: float) -> void:
	_low_health = clampf(level, 0.0, 1.0)


func _process(delta: float) -> void:
	_damage_level = maxf(0.0, _damage_level - delta / DAMAGE_FADE)
	var lowpulse := _low_health * (0.22 + 0.08 * sin(Time.get_ticks_msec() * 0.006))
	var level := maxf(_damage_level, lowpulse)
	_damage.visible = level > 0.003
	if _damage.visible:
		_damage_mat.set_shader_parameter("intensity", level)
		_damage_mat.set_shader_parameter("rect_size", _damage.size)
