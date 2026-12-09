class_name WeaponModelBuilder
extends RefCounted
## Turns a source gun model (Quaternius Ultimate Gun Pack, CC0) into an
## animatable, real-scale weapon:
##
## * bakes the source mesh into weapon space (metres, grip at origin,
##   muzzle toward -Z) using WeaponData.model_length / grip_offset;
## * splits the magazine and the action (slide / pump / bolt) into separate
##   meshes using WeaponData.magazine_box / action_box, so reloads and the
##   slide / pump can really move;
## * replaces the flat source colours with PBR materials (WeaponMaterials).
##
## Results are cached per weapon id; instancing a weapon only creates nodes.

static var _cache: Dictionary = {}


## Returns {"body": ArrayMesh, "magazine": ArrayMesh or null,
##          "action": ArrayMesh or null, "attachment": ArrayMesh or null}.
static func get_meshes(data: WeaponData) -> Dictionary:
	if _cache.has(data.id):
		return _cache[data.id]
	# Raw weapon space (scaled, not yet shifted by grip_offset): the part boxes
	# in WeaponData are measured in this space.
	var tris := _load_triangles(data.model_path, data.model_length, Vector3.ZERO)
	var parts := {"body": [], "magazine": [], "action": []}
	# Whole mesh islands are assigned to a part when their bounds lie inside
	# the part box, so a part never tears a surface in half.
	for island: Array in _islands(tris):
		var bounds := _bounds(island)
		var key := "body"
		if _inside(bounds, data.magazine_box):
			key = "magazine"
		elif _inside(bounds, data.action_box):
			key = "action"
		parts[key].append_array(island)
	for key: String in parts:
		for t: Dictionary in parts[key]:
			for i in 3:
				t.v[i] += data.grip_offset
	var out := {
		"body": _build_mesh(parts.body),
		"magazine": _build_mesh(parts.magazine) if not parts.magazine.is_empty() else null,
		"action": _build_mesh(parts.action) if not parts.action.is_empty() else null,
		"attachment": null,
	}
	if out.magazine == null and data.magazine_proc.size != Vector3.ZERO:
		out.magazine = _proc_magazine(data)
	if data.attachment_path != "":
		var att := _load_triangles(data.attachment_path, data.attachment_length, Vector3.ZERO, true)
		for t: Dictionary in att:
			for i in 3:
				t.v[i] += data.attachment_offset + data.grip_offset
		out.attachment = _build_mesh(att)
	_cache[data.id] = out
	return out


## Pistols and the bolt rifles have their magazine modelled inside the
## grip / stock (not a separate island). A simple box magazine with a steel
## floor plate is generated there so reloads can show a real magazine.
static func _proc_magazine(data: WeaponData) -> ArrayMesh:
	var box := data.magazine_proc
	var body := BoxMesh.new()
	body.size = Vector3(box.size.x * 0.9, box.size.y, box.size.z * 0.9)
	var plate := BoxMesh.new()
	plate.size = Vector3(box.size.x, box.size.y * 0.08, box.size.z)
	var st := SurfaceTool.new()
	var tilt := Basis(Vector3.RIGHT, deg_to_rad(data.magazine_proc_tilt_deg))
	var centre := box.get_center() + data.grip_offset
	var mesh := ArrayMesh.new()
	st.append_from(body, 0, Transform3D(tilt, centre))
	st.commit(mesh)
	mesh.surface_set_material(0, WeaponMaterials.for_source("Black"))
	st = SurfaceTool.new()
	st.append_from(plate, 0, Transform3D(tilt, centre + tilt * Vector3(0, -box.size.y * 0.5, 0)))
	st.commit(mesh)
	mesh.surface_set_material(1, WeaponMaterials.for_source("DarkMetal"))
	return mesh


static func _inside(inner: AABB, outer: AABB) -> bool:
	if outer.size == Vector3.ZERO:
		return false
	return outer.grow(0.002).encloses(inner)


static func _bounds(tris: Array) -> AABB:
	var b := AABB(tris[0].v[0], Vector3.ZERO)
	for t: Dictionary in tris:
		for v: Vector3 in t.v:
			b = b.expand(v)
	return b


## Connected components of the triangle soup (vertices welded by position).
static func _islands(tris: Array[Dictionary]) -> Array[Array]:
	var parent := PackedInt32Array()
	parent.resize(tris.size())
	for i in tris.size():
		parent[i] = i
	var first_at := {}
	for i in tris.size():
		for v: Vector3 in tris[i].v:
			var k := Vector3i((v * 20000.0).round())
			if first_at.has(k):
				var a := _root(parent, i)
				var b := _root(parent, first_at[k])
				if a != b:
					parent[a] = b
			else:
				first_at[k] = i
	var groups := {}
	for i in tris.size():
		var r := _root(parent, i)
		if not groups.has(r):
			groups[r] = []
		groups[r].append(tris[i])
	var out: Array[Array] = []
	for r: int in groups:
		out.append(groups[r])
	return out


static func _root(parent: PackedInt32Array, x: int) -> int:
	while parent[x] != x:
		parent[x] = parent[parent[x]]
		x = parent[x]
	return x


## Builds the node hierarchy for one weapon instance:
##   WeaponModel (Node3D)
##   ├─ Body (MeshInstance3D)
##   ├─ Magazine (MeshInstance3D, optional)  — rest position = identity
##   ├─ Action (MeshInstance3D, optional)
##   ├─ Attachment (MeshInstance3D, optional)
##   ├─ Muzzle / Eject (Marker3D)
static func instantiate(data: WeaponData) -> Node3D:
	var meshes := get_meshes(data)
	var root := Node3D.new()
	root.name = "WeaponModel"
	for key: String in ["body", "magazine", "action", "attachment"]:
		if meshes[key] == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = key.capitalize()
		mi.mesh = meshes[key]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		root.add_child(mi)
	var muzzle := Marker3D.new()
	muzzle.name = "Muzzle"
	muzzle.position = data.muzzle()
	root.add_child(muzzle)
	var eject := Marker3D.new()
	eject.name = "Eject"
	eject.position = data.eject()
	root.add_child(eject)
	return root


## Loads every triangle of the model's meshes in weapon space.
## Source models: long axis +X (muzzle), +Y up, origin near the grip.
static func _load_triangles(path: String, length: float, offset: Vector3, centre_x := false) -> Array[Dictionary]:
	var scene: Node = (load(path) as PackedScene).instantiate()
	var raw: Array[Dictionary] = []
	_collect(scene, Transform3D.IDENTITY, raw)
	scene.free()
	# Source +X (muzzle) -> weapon -Z, source +Z -> weapon +X.
	var to_weapon := Basis(Vector3.UP, deg_to_rad(90.0))
	var aabb := AABB()
	var first := true
	for t: Dictionary in raw:
		for i in 3:
			t.v[i] = to_weapon * t.v[i]
			t.n[i] = (to_weapon * t.n[i]).normalized()
			if first:
				aabb = AABB(t.v[i], Vector3.ZERO)
				first = false
			else:
				aabb = aabb.expand(t.v[i])
	var s := length / maxf(aabb.size.z, 1e-6)
	var shift := offset
	if centre_x:
		# Attachments: put their rear face at the origin.
		shift += Vector3(-aabb.get_center().x, -aabb.get_center().y, -aabb.end.z) * s
	for t: Dictionary in raw:
		for i in 3:
			t.v[i] = t.v[i] * s + shift
	return raw


static func _collect(n: Node, parent_xf: Transform3D, out: Array[Dictionary]) -> void:
	var xf := parent_xf
	if n is Node3D:
		xf = parent_xf * (n as Node3D).transform
	if n is MeshInstance3D:
		var mi := n as MeshInstance3D
		var mesh := mi.mesh
		for s in mesh.get_surface_count():
			var mat := mi.get_active_material(s)
			var arrays := mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var norms: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			var count := idx.size() if idx.size() > 0 else verts.size()
			var nb := xf.basis.inverse().transposed()
			for k in range(0, count, 3):
				var tri := {"v": [], "n": [], "mat": mat.resource_name if mat else ""}
				for j in 3:
					var vi := idx[k + j] if idx.size() > 0 else k + j
					tri.v.append(xf * verts[vi])
					tri.n.append((nb * norms[vi]).normalized() if norms.size() > vi else Vector3.UP)
				out.append(tri)
	for c in n.get_children():
		_collect(c, xf, out)


static func _build_mesh(tris: Array) -> ArrayMesh:
	var by_mat := {}
	for t: Dictionary in tris:
		if not by_mat.has(t.mat):
			by_mat[t.mat] = []
		by_mat[t.mat].append(t)
	var mesh := ArrayMesh.new()
	for mat_name: String in by_mat:
		var verts := PackedVector3Array()
		var norms := PackedVector3Array()
		for t: Dictionary in by_mat[mat_name]:
			for i in 3:
				verts.append(t.v[i])
				norms.append(t.n[i])
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = norms
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(mesh.get_surface_count() - 1, WeaponMaterials.for_source(mat_name))
	return mesh
