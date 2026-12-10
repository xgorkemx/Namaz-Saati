class_name NightLightDecals
extends Node3D
## Pools of light painted onto the ground (and wall bases) at night: under
## every street / wall lamp and in front of lit shop fronts.
##
## Only the few dozen lamps nearest the camera can be real-time lights
## (CityLightPool); without these the street beyond ~60 m is black between
## glowing bulbs. Each pool is a Decal with a radial emission texture, so it
## costs no lighting work; its energy follows `city_night` and it fades out
## with distance. By day the whole node is hidden.

const LAMP_FADE := 150.0
const SHOP_FADE := 90.0

static var _tex: GradientTexture2D
static var _tex_wide: GradientTexture2D

var _decals: Array[Decal] = []
var _base_energy: PackedFloat32Array = PackedFloat32Array()
var _night := -1.0


static func _radial(soft: float) -> GradientTexture2D:
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, soft, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1), Color(0.45, 0.45, 0.45), Color(0, 0, 0)])
	g.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
	var t := GradientTexture2D.new()
	t.gradient = g
	t.width = 128
	t.height = 128
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	return t


## A round pool centred under `pos` (ground height `ground`).
func add_pool(pos: Vector3, ground: float, radius: float, color: Color, energy: float) -> void:
	if _tex == null:
		_tex = _radial(0.25)
	var d := _make(_tex, color, energy, LAMP_FADE)
	d.size = Vector3(radius * 2.0, 7.0, radius * 2.0)
	d.position = Vector3(pos.x, ground + 2.5, pos.z)


## Spill from a shop window: a soft oval in front of the wall a-c.
func add_spill(a: Vector3, c: Vector3, out: Vector3, ground: float, depth: float, color: Color, energy: float) -> void:
	if _tex_wide == null:
		_tex_wide = _radial(0.4)
	var d := _make(_tex_wide, color, energy, SHOP_FADE)
	var mid := (a + c) * 0.5
	var along := (c - a)
	along.y = 0.0
	var len := along.length()
	if len < 0.5:
		d.queue_free()
		_decals.pop_back()
		_base_energy.remove_at(_base_energy.size() - 1)
		return
	d.size = Vector3(len * 1.15, 3.2, depth * 2.0)
	d.basis = Basis(along / len, Vector3.UP, (along / len).cross(Vector3.UP))
	d.position = Vector3(mid.x, ground + 0.8, mid.z) + out * 0.2
	# Pavement only, not the facade above.
	d.normal_fade = 0.7


func _make(tex: Texture2D, color: Color, energy: float, fade: float) -> Decal:
	var d := Decal.new()
	d.texture_emission = tex
	d.modulate = color
	d.emission_energy = 0.0
	d.albedo_mix = 0.0
	d.normal_fade = 0.35
	d.upper_fade = 0.25
	d.lower_fade = 0.6
	d.distance_fade_enabled = true
	d.distance_fade_begin = fade
	d.distance_fade_length = 40.0
	add_child(d)
	_decals.append(d)
	_base_energy.append(energy)
	return d


func count() -> int:
	return _decals.size()


func _process(_delta: float) -> void:
	var night := CityLightPool.night_level
	if absf(night - _night) < 0.01:
		return
	_night = night
	visible = night > 0.02
	if not visible:
		return
	for i in _decals.size():
		_decals[i].emission_energy = _base_energy[i] * night
