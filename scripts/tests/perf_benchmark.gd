extends Node3D
## Reproducible performance benchmark for the downtown region.
##
## Builds the environment + downtown region, reports the region build time and
## static scene statistics (nodes, MultiMesh instances, surfaces, collision
## shapes, memory, textures), then — when a renderer is available — places the
## camera on a fixed path (street level + aerial) and records per view: draw
## calls, primitives, objects (visible + shadow passes), CPU-estimated visible
## MeshInstance / MultiMesh counts, video / texture / buffer memory and frame
## time. Each view is measured with occlusion culling ON and OFF.
##
## Headless (build time + node / shape counts only):
##   godot --headless --path . res://scenes/tests/perf_benchmark.tscn -- --label=after
## Rendered (hold the shared render lock, software Vulkan is slow):
##   flock <lock> xvfb-run -a -s "-screen 0 1280x720x24" godot --path . \
##     --rendering-driver vulkan --resolution 1280x720 \
##     res://scenes/tests/perf_benchmark.tscn -- --label=after --out=/abs/result.json
## Options: --out=<file.json>  --label=<name>  --no-oc-compare  --views=a,b,c
##          --rebuild (headless: build the region a 2nd time with warm caches)
## NOTE: FPS / frame time on the software renderer (lavapipe) is NOT
## representative of a GPU; use draw calls and primitives as the main metric.

const VIEWS := [
	# name, camera position, look-at target
	["street_avenue", Vector3(-3, 1.7, 55), Vector3(-1, 5, -60)],
	["street_crossing", Vector3(14, 2.0, 14), Vector3(-6, 3, -4)],
	["sidewalk", Vector3(-7.5, 1.6, 30), Vector3(-7.2, 1.2, 55)],
	["street_east_west", Vector3(-95, 1.8, -2), Vector3(60, 4, 2)],
	["car_chase_cam", Vector3(40, 4.5, 78), Vector3(-20, 2, 70)],
	["skyline_low", Vector3(-70, 3, 100), Vector3(0, 30, -20)],
	["rooftop_40m", Vector3(30, 40, 30), Vector3(-40, 10, -40)],
	["aerial", Vector3(-170, 120, 170), Vector3(0, 0, 0)],
	["top_down", Vector3(0, 260, 1), Vector3(0, 0, 0)],
]
## Street-level fly-through (averaged): along the z=0 avenue, then north on x=72.
const FLY_PATH := [
	Vector3(-100, 2.0, 3), Vector3(-60, 2.0, 3), Vector3(-20, 2.0, 3), Vector3(20, 2.0, 3),
	Vector3(60, 2.0, 3), Vector3(75, 2.0, -20), Vector3(75, 2.0, -60), Vector3(75, 2.0, -100),
]
const WARMUP_FRAMES := 4
const MEASURE_FRAMES := 3

var _out_path := ""
var _label := "run"
var _compare_oc := true
var _rebuild := false
var _headless := false
var _view_filter: PackedStringArray = []

var _region: Node3D
var _cam: Camera3D
var _result := {}
var _queue: Array = [] # [name, pos, target, oc(bool), fly(bool)]
var _current: Array = []
var _frame := 0
var _samples: Array = []
var _last_usec := 0
var _fly_acc := {}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out_path = a.get_slice("=", 1)
		elif a.begins_with("--label="):
			_label = a.get_slice("=", 1)
		elif a == "--no-oc-compare":
			_compare_oc = false
		elif a == "--rebuild":
			_rebuild = true
		elif a.begins_with("--views="):
			_view_filter = a.get_slice("=", 1).split(",")
	_headless = DisplayServer.get_name() == "headless"
	_result = {"label": _label, "headless": _headless, "renderer": RenderingServer.get_video_adapter_name(),
		"godot": Engine.get_version_info()["string"], "views": {}}

	var env: Node3D = load("res://scenes/environment/environment.tscn").instantiate()
	add_child(env)
	var mem0 := Performance.get_monitor(Performance.MEMORY_STATIC)
	var t0 := Time.get_ticks_usec()
	_region = _make_region()
	add_child(_region)
	var build_ms := (Time.get_ticks_usec() - t0) / 1000.0
	_result["region_build_ms"] = snappedf(build_ms, 0.1)
	_result["region_build_ms_internal"] = snappedf(_region.build_time_ms, 0.1)
	_result["build_static_mem_mb"] = snappedf((Performance.get_monitor(Performance.MEMORY_STATIC) - mem0) / 1048576.0, 0.1)
	_result["region_stats"] = _region.stats
	_result["build_profile"] = _build_profile()
	print("PERF_BUILD_MS %.1f (internal %.1f)" % [build_ms, _region.build_time_ms])

	if _rebuild:
		var t1 := Time.get_ticks_usec()
		var second := _make_region()
		add_child(second)
		_result["region_rebuild_warm_ms"] = snappedf((Time.get_ticks_usec() - t1) / 1000.0, 0.1)
		_result["build_profile_warm"] = _build_profile()
		print("PERF_REBUILD_WARM_MS %.1f" % _result["region_rebuild_warm_ms"])
		second.queue_free()

	# First physics step builds the Jolt compound / mesh shapes.
	await get_tree().physics_frame
	var tp := Time.get_ticks_usec()
	await get_tree().physics_frame
	_result["first_physics_frame_ms"] = snappedf((Time.get_ticks_usec() - tp) / 1000.0, 0.1)

	_result["scene"] = _scene_stats(_region)
	_result["textures"] = _texture_report(_region)
	_result["memory"] = _memory()
	_print_dict("PERF_SCENE", _result["scene"])
	_print_dict("PERF_MEMORY", _result["memory"])
	print("PERF_TEXTURES total_mb=%.1f count=%d" % [_result["textures"]["total_mb"], _result["textures"]["count"]])
	for t: Dictionary in _result["textures"]["largest"]:
		print("  TEX %s %dx%d %.2f MB %s" % [t["path"], t["w"], t["h"], t["mb"], t["format"]])

	if _headless:
		_finish()
		return

	_cam = Camera3D.new()
	_cam.far = 2000.0
	add_child(_cam)
	_cam.make_current()
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	for v: Array in VIEWS:
		if not _view_filter.is_empty() and not _view_filter.has(v[0]):
			continue
		_queue.append([v[0], v[1], v[2], true, false])
		if _compare_oc:
			_queue.append([v[0], v[1], v[2], false, false])
	if _view_filter.is_empty() or _view_filter.has("fly"):
		for i in FLY_PATH.size() - 1:
			var p: Vector3 = FLY_PATH[i]
			var dir: Vector3 = (FLY_PATH[i + 1] - p).normalized()
			_queue.append(["fly", p, p + dir * 50.0 + Vector3.UP * 2.0, true, true])
	_next_view()


func _make_region() -> Node3D:
	var region: Node3D = load("res://scenes/world/regions/downtown_core.tscn").instantiate()
	region.setup(WorldManager.get_region("downtown_core"), {})
	MeshBatcher.reset_profile()
	StaticCollisionBuilder.reset_profile()
	return region


func _build_profile() -> Dictionary:
	var p := {}
	p.merge(MeshBatcher.profile)
	p.merge(StaticCollisionBuilder.profile)
	return p


func _next_view() -> void:
	if _queue.is_empty():
		_finish()
		return
	_current = _queue.pop_front()
	get_viewport().use_occlusion_culling = _current[3]
	_cam.look_at_from_position(_current[1], _current[2])
	_frame = 0
	_samples.clear()
	_last_usec = Time.get_ticks_usec()


func _process(_d: float) -> void:
	if _headless or _current.is_empty():
		return
	var now := Time.get_ticks_usec()
	var frame_ms := (now - _last_usec) / 1000.0
	_last_usec = now
	_frame += 1
	if _frame <= WARMUP_FRAMES:
		return
	_samples.append(_frame_sample(frame_ms))
	if _samples.size() < MEASURE_FRAMES:
		return
	var avg := _average(_samples)
	var vis := _visible_estimate()
	avg.merge(vis)
	var key: String = _current[0] + ("" if _current[3] else "_oc_off")
	if _current[4]:
		for k: String in avg:
			_fly_acc[k] = _fly_acc.get(k, 0.0) + float(avg[k])
		_fly_acc["n"] = _fly_acc.get("n", 0) + 1
	else:
		_result["views"][key] = avg
		_print_dict("PERF_VIEW " + key, avg)
	_next_view()


func _frame_sample(frame_ms: float) -> Dictionary:
	var vp := get_viewport().get_viewport_rid()
	var s := {}
	s["draw_calls"] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	s["primitives"] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	s["objects"] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME)
	s["vis_draw_calls"] = RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
	s["vis_primitives"] = RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
	s["vis_objects"] = RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_VISIBLE, RenderingServer.VIEWPORT_RENDER_INFO_OBJECTS_IN_FRAME)
	s["shadow_draw_calls"] = RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_DRAW_CALLS_IN_FRAME)
	s["shadow_primitives"] = RenderingServer.viewport_get_render_info(vp, RenderingServer.VIEWPORT_RENDER_INFO_TYPE_SHADOW, RenderingServer.VIEWPORT_RENDER_INFO_PRIMITIVES_IN_FRAME)
	s["frame_ms"] = frame_ms
	s["render_cpu_ms"] = RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu()
	s["render_gpu_ms"] = RenderingServer.viewport_get_measured_render_time_gpu(vp)
	s["video_mem_mb"] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0
	s["texture_mem_mb"] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0
	s["buffer_mem_mb"] = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / 1048576.0
	return s


func _average(samples: Array) -> Dictionary:
	var out := {}
	for s: Dictionary in samples:
		for k: String in s:
			out[k] = out.get(k, 0.0) + float(s[k]) / samples.size()
	for k: String in out:
		out[k] = snappedf(out[k], 0.01) if k.ends_with("_ms") or k.ends_with("_mb") else roundi(out[k])
	return out


## CPU estimate of what is in the camera frustum (and inside visibility range).
func _visible_estimate() -> Dictionary:
	var planes := _cam.get_frustum()
	var cam_pos := _cam.global_position
	var mi := 0
	var mmi := 0
	var mm_instances := 0
	for gi: GeometryInstance3D in _region.find_children("*", "GeometryInstance3D", true, false):
		if not gi.is_visible_in_tree():
			continue
		var aabb := gi.global_transform * gi.get_aabb()
		if gi.visibility_range_end > 0.0:
			var d := cam_pos.distance_to(aabb.get_center()) - aabb.size.length() * 0.5
			if d > gi.visibility_range_end + gi.visibility_range_end_margin:
				continue
		if not _aabb_in_frustum(aabb, planes):
			continue
		if gi is MultiMeshInstance3D:
			mmi += 1
			mm_instances += (gi as MultiMeshInstance3D).multimesh.instance_count
		elif gi is MeshInstance3D:
			mi += 1
	return {"est_visible_meshinstances": mi, "est_visible_multimeshes": mmi, "est_visible_mm_instances": mm_instances}


static func _aabb_in_frustum(aabb: AABB, planes: Array[Plane]) -> bool:
	var c := aabb.get_center()
	var e := aabb.size * 0.5
	for p: Plane in planes:
		var r := absf(p.normal.x) * e.x + absf(p.normal.y) * e.y + absf(p.normal.z) * e.z
		if p.distance_to(c) - r > 0.0:
			return false
	return true


func _scene_stats(root: Node) -> Dictionary:
	var s := {"nodes": 0, "mesh_instances": 0, "multimesh_instances": 0, "multimesh_total_instances": 0,
		"draw_surfaces": 0, "draw_surfaces_shadow_casting": 0, "mesh_lod_surfaces": 0, "mesh_surfaces_no_lod": 0,
		"merged_meshes": 0, "unique_meshes": 0, "unique_mesh_vertices": 0,
		"occluders": 0, "lights": 0, "shadow_lights": 0, "with_visibility_range": 0,
		"collision_shapes": 0, "concave_shapes": 0, "concave_faces": 0, "unique_concave_shapes": 0, "box_shapes": 0, "other_shapes": 0}
	var meshes := {}
	var concave := {}
	for n: Node in root.find_children("*", "", true, false):
		s["nodes"] += 1
		var mesh: Mesh = null
		if n is MultiMeshInstance3D:
			s["multimesh_instances"] += 1
			s["multimesh_total_instances"] += (n as MultiMeshInstance3D).multimesh.instance_count
			mesh = (n as MultiMeshInstance3D).multimesh.mesh
		elif n is MeshInstance3D:
			s["mesh_instances"] += 1
			mesh = (n as MeshInstance3D).mesh
		elif n is OccluderInstance3D:
			s["occluders"] += 1
		elif n is Light3D:
			s["lights"] += 1
			if (n as Light3D).shadow_enabled:
				s["shadow_lights"] += 1
		elif n is CollisionShape3D:
			s["collision_shapes"] += 1
			var shape := (n as CollisionShape3D).shape
			if shape is ConcavePolygonShape3D:
				s["concave_shapes"] += 1
				if not concave.has(shape):
					concave[shape] = true
					s["concave_faces"] += (shape as ConcavePolygonShape3D).get_faces().size() / 3
			elif shape is BoxShape3D:
				s["box_shapes"] += 1
			else:
				s["other_shapes"] += 1
		if mesh != null:
			var gi := n as GeometryInstance3D
			s["draw_surfaces"] += mesh.get_surface_count()
			if gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				s["draw_surfaces_shadow_casting"] += mesh.get_surface_count()
			if gi.visibility_range_end > 0.0:
				s["with_visibility_range"] += 1
			if mesh.has_meta("merged_parts"):
				s["merged_meshes"] += 1
			if not meshes.has(mesh):
				meshes[mesh] = true
				s["unique_meshes"] += 1
				for i in mesh.get_surface_count():
					if mesh is ArrayMesh:
						s["unique_mesh_vertices"] += (mesh as ArrayMesh).surface_get_array_len(i)
					var surf := RenderingServer.mesh_get_surface(mesh.get_rid(), i) if not _headless else {}
					if not surf.is_empty():
						if (surf.get("lods", []) as Array).is_empty():
							s["mesh_surfaces_no_lod"] += 1
						else:
							s["mesh_lod_surfaces"] += 1
	s["unique_concave_shapes"] = concave.size()
	return s


## Textures referenced by materials in the region (size estimate incl. mipmaps).
func _texture_report(root: Node) -> Dictionary:
	var textures := {}
	var materials := {}
	for n: Node in root.find_children("*", "GeometryInstance3D", true, false):
		var mesh: Mesh = null
		if n is MultiMeshInstance3D:
			mesh = (n as MultiMeshInstance3D).multimesh.mesh
		elif n is MeshInstance3D:
			mesh = (n as MeshInstance3D).mesh
			var mi := n as MeshInstance3D
			for i in mi.get_surface_override_material_count():
				if mi.get_surface_override_material(i):
					materials[mi.get_surface_override_material(i)] = true
		if (n as GeometryInstance3D).material_override:
			materials[(n as GeometryInstance3D).material_override] = true
		if mesh == null:
			continue
		for i in mesh.get_surface_count():
			var m := mesh.surface_get_material(i)
			if m:
				materials[m] = true
	for m: Material in materials:
		for prop: Dictionary in m.get_property_list():
			if prop["type"] != TYPE_OBJECT:
				continue
			var v: Variant = m.get(prop["name"])
			if v is Texture2D:
				textures[v] = true
		if m is ShaderMaterial:
			var sm := m as ShaderMaterial
			if sm.shader:
				for u: Dictionary in sm.shader.get_shader_uniform_list():
					var v: Variant = sm.get_shader_parameter(u["name"])
					if v is Texture2D:
						textures[v] = true
	var list: Array = []
	var total := 0.0
	for t: Texture2D in textures:
		var w := t.get_width()
		var h := t.get_height()
		var fmt := t.get_class()
		var bpp := 4.0
		if t.resource_path.get_extension() in ["png", "jpg", "jpeg", "webp"]:
			var imp := t.resource_path + ".import"
			var cfg := ConfigFile.new()
			if cfg.load(imp) == OK:
				var mode: int = cfg.get_value("params", "compress/mode", 0)
				fmt = ["lossless", "lossy", "vram", "vram_uncompressed", "basis"][clampi(mode, 0, 4)]
				bpp = 1.0 if mode == 2 else 4.0 # VRAM (BPTC/DXT5 ~1 B/px, DXT1 0.5)
		var mb := w * h * bpp * 1.333 / 1048576.0
		total += mb
		list.append({"path": t.resource_path if t.resource_path != "" else t.get_class(), "w": w, "h": h, "mb": snappedf(mb, 0.01), "format": fmt})
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["mb"] > b["mb"])
	return {"count": list.size(), "materials": materials.size(), "total_mb": snappedf(total, 0.1), "largest": list.slice(0, 15)}


func _memory() -> Dictionary:
	return {
		"static_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1),
		"static_max_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC_MAX) / 1048576.0, 0.1),
		"objects": Performance.get_monitor(Performance.OBJECT_COUNT),
		"resources": Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT),
		"nodes": Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		"video_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, 0.1),
		"texture_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0, 0.1),
		"buffer_mem_mb": snappedf(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED) / 1048576.0, 0.1),
	}


func _finish() -> void:
	if _fly_acc.has("n"):
		var n: int = _fly_acc["n"]
		var fly := {}
		for k: String in _fly_acc:
			if k != "n":
				fly[k] = snappedf(_fly_acc[k] / n, 0.01) if k.ends_with("_ms") or k.ends_with("_mb") else roundi(_fly_acc[k] / n)
		fly["samples"] = n
		_result["views"]["fly_street_avg"] = fly
		_print_dict("PERF_VIEW fly_street_avg", fly)
	if not _headless:
		_result["memory_after_render"] = _memory()
		_print_dict("PERF_MEMORY_AFTER_RENDER", _result["memory_after_render"])
	_result["summary"] = _summary()
	_print_dict("PERF_SUMMARY", _result["summary"])
	if _out_path != "":
		var f := FileAccess.open(_out_path, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(_result, "  ", false))
			print("PERF_JSON ", _out_path)
	get_tree().quit()


func _summary() -> Dictionary:
	var s := {"label": _label, "build_ms": _result["region_build_ms"],
		"collision_shapes": _result["scene"]["collision_shapes"], "draw_surfaces": _result["scene"]["draw_surfaces"],
		"static_mb": _result["memory"]["static_mb"]}
	var views: Dictionary = _result["views"]
	if views.is_empty():
		return s
	var dc := 0.0
	var pr := 0.0
	var ft := 0.0
	var n := 0
	for k: String in views:
		if k.ends_with("_oc_off"):
			continue
		dc += views[k]["draw_calls"]
		pr += views[k]["primitives"]
		ft += views[k]["frame_ms"]
		n += 1
	s["avg_draw_calls"] = roundi(dc / n)
	s["avg_primitives"] = roundi(pr / n)
	s["avg_frame_ms_software"] = snappedf(ft / n, 0.1)
	s["video_mem_mb"] = _result.get("memory_after_render", {}).get("video_mem_mb", 0.0)
	return s


static func _print_dict(prefix: String, d: Dictionary) -> void:
	var parts: PackedStringArray = []
	for k: String in d:
		parts.append("%s=%s" % [k, d[k]])
	print(prefix, " ", " ".join(parts))
