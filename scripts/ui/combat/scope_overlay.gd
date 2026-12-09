class_name ScopeOverlay
extends Control
## Full-screen sniper scope view: black tube surround with a circular lens,
## chromatic edge, lens tint and a crisp mil-dot reticle
## (assets/materials/shaders/ui_scope.gdshader). Shown while
## `combat.is_scoped()`; fades / zooms in and out quickly.

const SHADER := preload("res://assets/materials/shaders/ui_scope.gdshader")
const FADE_IN := 0.16
const FADE_OUT := 0.09

var combat: Object

var _rect: ColorRect
var _mat: ShaderMaterial
var _fade := 0.0


func _ready() -> void:
	CombatUIStyle.fill_parent(self)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_rect = ColorRect.new()
	CombatUIStyle.fill_parent(_rect)
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.material = _mat
	add_child(_rect)
	visible = false


func bind(p_combat: Object) -> void:
	combat = p_combat


## 0..1 current fade (1 = fully scoped view).
func get_fade() -> float:
	return _fade


func _process(delta: float) -> void:
	var want := combat != null and bool(combat.is_scoped())
	if want:
		_fade = minf(1.0, _fade + delta / FADE_IN)
	else:
		_fade = maxf(0.0, _fade - delta / FADE_OUT)
	visible = _fade > 0.0
	if not visible:
		return
	var s := CombatUIStyle.ui_scale(self)
	_mat.set_shader_parameter("rect_size", size)
	_mat.set_shader_parameter("fade", ease(_fade, 0.6))
	_mat.set_shader_parameter("px_scale", s)
