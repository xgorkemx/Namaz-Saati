class_name CharacterAppearance
extends Node3D
## Assembles a modular Quaternius character on one skeleton:
##   * the body scene (child "Body") is a clothed outfit (Modular Character
##     Outfits) that carries the skeleton;
##   * a head is taken from a Universal Base Character (only the triangles
##     skinned to the neck/head bones are kept, as the outfit readme advises);
##   * rigged accessories (hair, eyebrows, beard) are re-bound by bone name.
## Outfit colours can be re-tinted by hue range so one outfit gives several
## modern-looking variants (e.g. the blue shirt becomes charcoal).

@export_file("*.gltf", "*.glb") var head_source := ""
@export var head_bones: PackedStringArray = ["neck_01", "Head"]
@export var accessories: Array[String] = []
@export var hair_color := Color(0.09, 0.065, 0.05)
## Up to 3 entries: {"hue": [a, b], "sat": [a, b], "val": [a, b], "color": Color}
## (HSV windows, 0..1; hue wraps when a > b).
@export var recolors: Array[Dictionary] = []

var skeleton: Skeleton3D


func _ready() -> void:
	skeleton = find_child("Skeleton3D", true, false) as Skeleton3D
	if skeleton == null:
		push_error("CharacterAppearance: no Skeleton3D under %s" % name)
		return
	if head_source != "":
		_attach(head_source, true)
	for path in accessories:
		_attach(path, false)
	_tune_materials(self)


func _attach(path: String, head_only: bool) -> void:
	var packed := load(path) as PackedScene
	if packed == null:
		push_error("CharacterAppearance: missing %s" % path)
		return
	var inst := packed.instantiate()
	var src_skel := inst.find_child("Skeleton3D", true, false) as Skeleton3D
	for mi: MeshInstance3D in inst.find_children("*", "MeshInstance3D", true, false):
		var skin := mi.skin.duplicate() as Skin if mi.skin else null
		if skin and src_skel:
			# Bind by bone name so index differences between files don't matter.
			for i in skin.get_bind_count():
				if skin.get_bind_name(i) == &"":
					skin.set_bind_name(i, src_skel.get_bone_name(skin.get_bind_bone(i)))
		if head_only and skin and src_skel:
			var trimmed := _keep_bones(mi.mesh, skin, src_skel)
			if trimmed == null:
				continue
			mi.mesh = trimmed
		var mesh_xform := mi.transform
		mi.get_parent().remove_child(mi)
		mi.owner = null
		skeleton.add_child(mi)
		mi.transform = mesh_xform
		mi.skin = skin
		mi.skeleton = NodePath("..")
		if path.get_file().begins_with("Hair") or path.get_file().begins_with("Eyebrows") or String(mi.name).begins_with("Eyebrows"):
			_tint(mi, hair_color)
	inst.free()


## Returns a copy of `mesh` with only the triangles whose vertices are mostly
## weighted to `head_bones`. Meshes with no such triangles return null.
func _keep_bones(mesh: Mesh, skin: Skin, src_skel: Skeleton3D) -> ArrayMesh:
	var keep_binds := {}
	for i in skin.get_bind_count():
		var bone_name := String(skin.get_bind_name(i))
		if bone_name in head_bones or bone_name.begins_with("FACIAL") or bone_name.contains("eye") or bone_name.contains("jaw"):
			keep_binds[i] = true
	var out := ArrayMesh.new()
	for s in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(s)
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		if bones.is_empty() or indices.is_empty():
			continue
		var per_vertex := bones.size() / (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		var keep_vertex := PackedByteArray()
		keep_vertex.resize((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
		for v in keep_vertex.size():
			var w_keep := 0.0
			for k in per_vertex:
				if keep_binds.has(bones[v * per_vertex + k]):
					w_keep += weights[v * per_vertex + k]
			keep_vertex[v] = 1 if w_keep >= 0.5 else 0
		var new_idx := PackedInt32Array()
		for t in range(0, indices.size(), 3):
			if keep_vertex[indices[t]] and keep_vertex[indices[t + 1]] and keep_vertex[indices[t + 2]]:
				new_idx.append(indices[t])
				new_idx.append(indices[t + 1])
				new_idx.append(indices[t + 2])
		if new_idx.is_empty():
			continue
		arrays[Mesh.ARRAY_INDEX] = new_idx
		# Keep custom-channel formats / 8-weight flag of the source surface.
		var flags: int = mesh.surface_get_format(s) & ~(Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES | ((1 << Mesh.ARRAY_FORMAT_CUSTOM_BASE) - 1))
		if per_vertex == 8:
			flags |= Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
		out.surface_set_material(out.get_surface_count() - 1, mesh.surface_get_material(s))
	return out if out.get_surface_count() > 0 else null


func _tint(mi: MeshInstance3D, color: Color) -> void:
	for s in mi.mesh.get_surface_count():
		var mat := mi.get_active_material(s) as StandardMaterial3D
		if mat:
			mat = mat.duplicate()
			mat.albedo_color = Color(color, 1.0)
			mi.set_surface_override_material(s, mat)


func _tune_materials(root: Node) -> void:
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		for s in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(s) as StandardMaterial3D
			if mat == null:
				continue
			if mat.vertex_color_use_as_albedo:
				mat = mat.duplicate()
				mat.vertex_color_use_as_albedo = false
				mi.set_surface_override_material(s, mat)
			if not recolors.is_empty() and (mat.resource_name.contains("Peasant") or mat.resource_name.contains("Ranger")):
				mi.set_surface_override_material(s, _recolor_material(mat))


func _recolor_material(src: StandardMaterial3D) -> Material:
	var sm := ShaderMaterial.new()
	sm.shader = preload("res://assets/materials/shaders/outfit_recolor.gdshader")
	sm.set_shader_parameter("albedo_tex", src.albedo_texture)
	sm.set_shader_parameter("normal_tex", src.normal_texture)
	sm.set_shader_parameter("orm_tex", src.roughness_texture)
	sm.set_shader_parameter("use_normal", src.normal_texture != null)
	for i in mini(recolors.size(), 3):
		var r: Dictionary = recolors[i]
		for key in ["hue", "sat", "val"]:
			var w: Array = r.get(key, [0.0, 1.0])
			sm.set_shader_parameter("%s_%d" % [key, i], Vector2(w[0], w[1]))
		sm.set_shader_parameter("color_%d" % i, r.get("color", Color.WHITE))
	return sm
