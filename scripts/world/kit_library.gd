class_name KitLibrary
extends RefCounted
## Loads modular kit pieces (glTF scenes) once and exposes them as reusable
## `Piece` objects: a list of (mesh, local transform) parts plus a bounding box
## and an optional collision shape. Meshes keep their importer-generated LODs.
##
## Materials of the Quaternius Downtown kit are fixed up once: the Standard
## (free) version stores wear masks in vertex colours, which Godot would
## otherwise multiply into albedo (red/black blotches).

const CITY_KIT := "res://assets/buildings/downtown_city_kit/"
const POLYHAVEN := "res://assets/props/polyhaven/"


class Piece:
	var name := ""
	## Array of [Mesh, Transform3D] in piece space.
	var parts: Array = []
	var aabb := AABB()
	var _collision: ConcavePolygonShape3D
	var _collision_built := false

	## Triangle collision of every non-decal surface (cached).
	func get_collision_shape() -> ConcavePolygonShape3D:
		if _collision_built:
			return _collision
		_collision_built = true
		var faces := PackedVector3Array()
		for part: Array in parts:
			var mesh: Mesh = part[0]
			var xf: Transform3D = part[1]
			for s in mesh.get_surface_count():
				var mat := mesh.surface_get_material(s)
				if mat and "Decal" in mat.resource_name:
					continue
				var arrays := mesh.surface_get_arrays(s)
				var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
				var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				if idx.is_empty():
					for v in verts:
						faces.append(xf * v)
				else:
					for i in idx:
						faces.append(xf * verts[i])
		if faces.size() >= 3:
			_collision = ConcavePolygonShape3D.new()
			_collision.set_faces(faces)
			_collision.backface_collision = true
		return _collision


static var _cache: Dictionary = {}
static var _fixed_materials: Dictionary = {}


static func city(piece_name: String) -> Piece:
	return get_piece(CITY_KIT + piece_name + ".gltf")


## Poly Haven assets often ship several variants side by side in one file;
## `nodes` selects the meshes forming one prop and `pivot` re-centres it.
static func polyhaven(asset_id: String, nodes: PackedStringArray = [], pivot := Vector3.ZERO) -> Piece:
	return get_piece("%s%s/%s_1k.gltf" % [POLYHAVEN, asset_id, asset_id], nodes, pivot)


static func get_piece(path: String, nodes: PackedStringArray = [], pivot := Vector3.ZERO) -> Piece:
	var key := "%s|%s|%s" % [path, ",".join(nodes), pivot]
	if _cache.has(key):
		return _cache[key]
	var packed: PackedScene = load(path)
	if packed == null:
		push_error("KitLibrary: missing piece %s" % path)
		return null
	var scene: Node = packed.instantiate()
	var piece := Piece.new()
	piece.name = path.get_file().get_basename()
	var first := true
	for mi: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		if not nodes.is_empty() and not nodes.has(mi.name):
			continue
		if mi.mesh == null:
			continue
		var xf := _relative_transform(mi, scene)
		xf.origin -= pivot
		_fix_materials(mi.mesh, path.begins_with(CITY_KIT))
		piece.parts.append([mi.mesh, xf])
		var box := xf * mi.mesh.get_aabb()
		piece.aabb = box if first else piece.aabb.merge(box)
		first = false
	scene.free()
	if piece.parts.is_empty():
		push_error("KitLibrary: no meshes matched in %s %s" % [path, nodes])
	_cache[key] = piece
	return piece


static func _relative_transform(node: Node3D, root: Node) -> Transform3D:
	var xf := node.transform
	var p := node.get_parent()
	while p != null and p != root:
		if p is Node3D:
			xf = (p as Node3D).transform * xf
		p = p.get_parent()
	return xf


static func _fix_materials(mesh: Mesh, is_city_kit: bool) -> void:
	for s in mesh.get_surface_count():
		var mat := mesh.surface_get_material(s) as BaseMaterial3D
		if mat == null:
			continue
		if is_city_kit and mat.resource_name.begins_with("MI_FakeInterior") and mesh is ArrayMesh:
			# The free kit ships a flat grey placeholder; use interior mapping.
			(mesh as ArrayMesh).surface_set_material(s, interior_material())
			continue
		if _fixed_materials.has(mat.get_instance_id()):
			continue
		_fixed_materials[mat.get_instance_id()] = true
		mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		if not is_city_kit:
			continue
		mat.vertex_color_use_as_albedo = false
		var n := mat.resource_name
		if n == "MI_Glass":
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mat.albedo_color = Color(0.22, 0.27, 0.3, 0.32)
			mat.metallic = 0.85
			mat.roughness = 0.03
			mat.metallic_specular = 1.0
		elif n == "MI_Asphalt":
			mat.roughness = 0.92
		elif n == "MI_StreetDecals":
			mat.roughness = 0.8
	# Phase 2: the material system may replace / upgrade any surface.
	if mesh is ArrayMesh:
		for s in mesh.get_surface_count():
			var current := mesh.surface_get_material(s)
			if current == null:
				continue
			var replacement := MaterialLibrary.remap(current, is_city_kit)
			if replacement != current:
				(mesh as ArrayMesh).surface_set_material(s, replacement)


static func interior_material() -> ShaderMaterial:
	if _cache.has("interior_material"):
		return _cache["interior_material"]
	var m := ShaderMaterial.new()
	m.shader = load("res://assets/materials/shaders/fake_interior.gdshader")
	m.set_shader_parameter("room_a", load(CITY_KIT + "T_lit_interior_1.png"))
	m.set_shader_parameter("room_b", load(CITY_KIT + "T_lit_interior_2.png"))
	m.set_shader_parameter("room_c", load(CITY_KIT + "T_dark_interior.png"))
	_cache["interior_material"] = m
	return m


## Triplanar PBR material from a Poly Haven texture set (diff / nor_gl / arm).
static func make_polyhaven_triplanar(asset_id: String, res: String, scale: float, tint := Color.WHITE) -> StandardMaterial3D:
	var key := "ph_triplanar|%s|%s|%s" % [asset_id, scale, tint]
	if _cache.has(key):
		return _cache[key]
	var base := "res://assets/textures/polyhaven/%s/%s_" % [asset_id, asset_id]
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(base + "diff_%s.jpg" % res)
	m.albedo_color = tint
	m.normal_enabled = true
	m.normal_texture = load(base + "nor_gl_%s.jpg" % res)
	var arm: Texture2D = load(base + "arm_%s.jpg" % res)
	m.ao_enabled = true
	m.ao_texture = arm
	m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.roughness_texture = arm
	m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_cache[key] = m
	return m


## Shared triplanar ground material built from the kit's concrete set.
static func make_triplanar_material(base: String, scale := 0.33, tint := Color.WHITE) -> StandardMaterial3D:
	var key := "triplanar|%s|%s|%s" % [base, scale, tint]
	if _cache.has(key):
		return _cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(CITY_KIT + "T_%s_BaseColor.png" % base)
	m.albedo_color = tint
	var nrm := CITY_KIT + "T_%s_Normal.png" % base
	if ResourceLoader.exists(nrm):
		m.normal_enabled = true
		m.normal_texture = load(nrm)
	var orm := CITY_KIT + "T_%s_ORM.png" % base
	if ResourceLoader.exists(orm):
		m.roughness_texture = load(orm)
		m.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		m.ao_enabled = true
		m.ao_texture = load(orm)
		m.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE * scale
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_cache[key] = m
	return m
