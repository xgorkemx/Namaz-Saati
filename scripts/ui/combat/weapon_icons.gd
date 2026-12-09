class_name WeaponIcons
extends Node
## Renders every weapon model once into a transparent side-view texture for
## the HUD (ammo panel, weapon wheel) and caches it per weapon id.
##
## Each icon is drawn in an isolated SubViewport (own_world_3d) with an
## orthographic camera looking at the weapon's right side (muzzle points to
## screen right), a warm key light, a cool rim light from behind and a
## bright sky for metal reflections, so the dark gun reads on dark UI.
## A soft light halo (rendered as a second, flat-white silhouette pass and
## blurred) is composited under the gun to separate it from the panel.
##
## `get_icon(id)` immediately returns a texture object that stays blank
## (fully transparent) until the render finishes; the same object is then
## updated in place, so callers can keep the reference. `icon_ready(id)` is
## emitted when it changes. In headless runs nothing is rendered and the
## textures simply stay blank.

signal icon_ready(id: StringName)

const ICON_SIZE := Vector2i(512, 200)
## Fraction of the image the weapon may fill (leaves room for the halo).
const FILL := 0.84
const HALO_COLOR := Color(0.62, 0.68, 0.78)
const HALO_STRENGTH := 0.55

var _textures: Dictionary = {}  # StringName -> ImageTexture
var _queue: Array[StringName] = []
var _busy := false
var _headless := false
var _done: Dictionary = {}  # StringName -> true


func _ready() -> void:
	_headless = DisplayServer.get_name() == "headless"


## Queues every registry weapon for rendering (call once at startup).
func render_all() -> void:
	for d in WeaponRegistry.all():
		get_icon(d.id)


## Texture for a weapon id. Blank until the icon has been rendered.
func get_icon(id: StringName) -> Texture2D:
	if id == &"":
		return null
	if _textures.has(id):
		return _textures[id]
	var blank := Image.create_empty(ICON_SIZE.x, ICON_SIZE.y, false, Image.FORMAT_RGBA8)
	var tex := ImageTexture.create_from_image(blank)
	_textures[id] = tex
	if WeaponRegistry.get_weapon(id) != null and not _headless:
		_queue.append(id)
		if not _busy and is_inside_tree():
			_pump.call_deferred()
	return tex


## True once the icon for `id` has been rendered (never in headless runs).
func is_ready(id: StringName) -> bool:
	return _done.has(id)


func _enter_tree() -> void:
	if not _queue.is_empty() and not _busy:
		_pump.call_deferred()


## Renders queued icons one after another (each takes a few frames).
func _pump() -> void:
	if _busy or not is_inside_tree():
		return
	_busy = true
	while not _queue.is_empty() and is_inside_tree():
		var id: StringName = _queue[0]
		await _render(id)
		_queue.erase(id)
	_busy = false


func _render(id: StringName) -> void:
	var data := WeaponRegistry.get_weapon(id)
	if data == null:
		return
	var vp := SubViewport.new()
	vp.size = ICON_SIZE
	vp.own_world_3d = true
	vp.transparent_bg = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	add_child(vp)

	var model := WeaponModelBuilder.instantiate(data)
	vp.add_child(model)
	var aabb := _model_aabb(model)

	var we := WorldEnvironment.new()
	we.environment = _environment()
	vp.add_child(we)

	# Side view from +X: camera right = -Z, so the muzzle points to the right.
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	var aspect := float(ICON_SIZE.x) / float(ICON_SIZE.y)
	cam.size = maxf(aabb.size.y, aabb.size.z / aspect) / FILL
	cam.near = 0.01
	cam.far = 10.0
	var centre := aabb.get_center()
	vp.add_child(cam)
	cam.look_at_from_position(centre + Vector3(2.0, 0, 0), centre, Vector3.UP)
	cam.current = true

	# Key: warm, from camera side, above and slightly in front of the muzzle.
	var key := DirectionalLight3D.new()
	key.light_energy = 2.2
	key.light_color = Color(1.0, 0.96, 0.9)
	vp.add_child(key)
	key.look_at_from_position(centre + Vector3(1.0, 1.1, -0.6), centre, Vector3.UP)
	# Fill: soft, from below-front.
	var fill := DirectionalLight3D.new()
	fill.light_energy = 0.7
	fill.light_color = Color(0.85, 0.9, 1.0)
	vp.add_child(fill)
	fill.look_at_from_position(centre + Vector3(1.0, -0.6, 0.5), centre, Vector3.UP)
	# Rim: strong cool light from behind and above, outlines the top edge.
	var rim := DirectionalLight3D.new()
	rim.light_energy = 3.0
	rim.light_color = Color(0.75, 0.85, 1.0)
	vp.add_child(rim)
	rim.look_at_from_position(centre + Vector3(-1.0, 0.9, 0.3), centre, Vector3.UP)

	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	if not is_instance_valid(vp):
		return
	var gun := vp.get_texture().get_image()

	# Second pass: flat white silhouette for the halo.
	var flat := StandardMaterial3D.new()
	flat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flat.albedo_color = Color.WHITE
	for mi in model.find_children("*", "MeshInstance3D", true, false):
		(mi as MeshInstance3D).material_override = flat
	for l: DirectionalLight3D in [key, fill, rim]:
		l.visible = false
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	var sil: Image = vp.get_texture().get_image() if is_instance_valid(vp) else null
	if is_instance_valid(vp):
		vp.queue_free()

	if gun == null or gun.is_empty():
		return
	gun.convert(Image.FORMAT_RGBA8)
	var out := gun
	if sil != null and not sil.is_empty():
		out = _composite_halo(gun, sil)
	var tex: ImageTexture = _textures.get(id)
	if tex == null:
		return
	if tex.get_size() == Vector2(out.get_size()):
		tex.update(out)
	else:
		tex.set_image(out)
	_done[id] = true
	icon_ready.emit(id)


func _environment() -> Environment:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.75, 0.82, 0.95)
	sky_mat.sky_horizon_color = Color(0.95, 0.95, 0.95)
	sky_mat.ground_bottom_color = Color(0.25, 0.25, 0.27)
	sky_mat.ground_horizon_color = Color(0.7, 0.7, 0.72)
	sky_mat.sky_energy_multiplier = 1.4
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.9
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	env.tonemap_exposure = 1.15
	return env


func _model_aabb(root: Node3D) -> AABB:
	var out := AABB()
	var first := true
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh == null:
			continue
		var b := mi.transform * mi.mesh.get_aabb()
		out = b if first else out.merge(b)
		first = false
	if first:
		out = AABB(Vector3(-0.05, -0.05, -0.2), Vector3(0.1, 0.1, 0.4))
	return out


## Blurs the silhouette (cheap down/up-sampling), tints it and puts the gun
## on top: a soft light glow around the weapon outline.
func _composite_halo(gun: Image, sil: Image) -> Image:
	sil.convert(Image.FORMAT_RGBA8)
	var w := sil.get_width()
	var h := sil.get_height()
	var blur := sil.duplicate() as Image
	blur.resize(maxi(w / 8, 1), maxi(h / 8, 1), Image.INTERPOLATE_BILINEAR)
	blur.resize(maxi(w / 3, 1), maxi(h / 3, 1), Image.INTERPOLATE_BILINEAR)
	blur.resize(w, h, Image.INTERPOLATE_CUBIC)
	# Tint: white silhouette -> halo colour, alpha scaled by HALO_STRENGTH.
	# Done at 1/4 resolution to keep the per-pixel GDScript loop cheap.
	var small := blur.duplicate() as Image
	small.resize(maxi(w / 4, 1), maxi(h / 4, 1), Image.INTERPOLATE_BILINEAR)
	for y in small.get_height():
		for x in small.get_width():
			var a := small.get_pixel(x, y).a
			small.set_pixel(x, y, Color(HALO_COLOR, clampf(a * HALO_STRENGTH * 1.6, 0.0, HALO_STRENGTH)))
	small.resize(w, h, Image.INTERPOLATE_BILINEAR)
	var out := Image.create_empty(w, h, false, Image.FORMAT_RGBA8)
	out.blend_rect(small, Rect2i(0, 0, w, h), Vector2i.ZERO)
	out.blend_rect(gun, Rect2i(0, 0, w, h), Vector2i.ZERO)
	return out
