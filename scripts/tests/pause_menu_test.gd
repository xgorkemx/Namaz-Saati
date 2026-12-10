extends Node
## ESC pause menu test in the real main scene:
##   godot --path . -- --menutest --no-mouse-capture [--shots=DIR]
## Opens the menu with the "pause" action, checks the pause (player, vehicles,
## time of day frozen), the map (player marker = real position / facing,
## click → waypoint → GPS route), tab switching, every graphics setting against
## the real Viewport / light / camera / WorldManager / Engine state, the
## settings file round trip, display-change auto revert, defaults, and closing.
## user://settings.cfg is backed up and restored. Prints MENU PASS/FAIL lines
## and quits with code 0 when every check passes.

const CFG := "user://settings.cfg"

var main: Node
var menu: PauseMenu
var failures := 0
var checks := 0
var shots_dir := ""
var _cfg_backup := ""
var _had_cfg := false


func _ready() -> void:
	main = get_parent()
	process_mode = Node.PROCESS_MODE_ALWAYS
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shots="):
			shots_dir = a.get_slice("=", 1)
	_had_cfg = FileAccess.file_exists(CFG)
	if _had_cfg:
		_cfg_backup = FileAccess.get_file_as_string(CFG)
	_run.call_deferred()


func _check(name: String, ok: bool, detail := "") -> void:
	checks += 1
	print("MENU %s %s %s" % ["PASS" if ok else "FAIL", name, detail])
	if not ok:
		failures += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _action(action: String) -> void:
	for pressed in [true, false]:
		var ev := InputEventAction.new()
		ev.action = action
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await _frames(2)


func _shot(name: String) -> void:
	if shots_dir == "" or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute(shots_dir)
	img.save_png("%s/%s.png" % [shots_dir, name])
	print("MENU shot ", name)


func _run() -> void:
	await _frames(5)
	menu = main.get("pause_menu")
	_check("menu_created", menu != null)
	if menu == null:
		return _finish()
	var player: PlayerController = main.get("player")
	var env: Node = main.get("environment")
	var vehicles: Array = main.get("vehicles")
	var hud: CanvasLayer = main.get("hud")
	_check("starts_closed", not menu.is_open and not get_tree().paused)

	# --- Open with ESC (the existing "pause" action) ---------------------------------
	env.set("cycle_enabled", true)
	await _frames(3)
	await _action("pause")
	await _frames(3)
	_check("esc_opens_menu", menu.is_open and get_tree().paused)
	_check("map_tab_first", menu.current_tab == 0)
	_check("mouse_visible", Input.mouse_mode == Input.MOUSE_MODE_VISIBLE)
	_check("hud_hidden", not hud.visible)

	var p0 := player.global_position
	var t0 := float(env.get("time_of_day"))
	var v0: Vector3 = (vehicles[0] as Node3D).global_position if not vehicles.is_empty() else Vector3.ZERO
	var frames0 := Engine.get_process_frames()
	await get_tree().create_timer(1.5, true, false, true).timeout
	_check("frames_rendered_meanwhile", Engine.get_process_frames() > frames0)
	_check("player_frozen", player.global_position.distance_to(p0) < 0.001, str(player.global_position - p0))
	_check("time_frozen", is_equal_approx(float(env.get("time_of_day")), t0), "%.4f→%.4f" % [t0, float(env.get("time_of_day"))])
	if not vehicles.is_empty():
		_check("vehicle_frozen", (vehicles[0] as Node3D).global_position.distance_to(v0) < 0.001)

	# --- Map: real position and facing --------------------------------------------------
	var mv := menu.map_view
	var ppos := Vector2(player.global_position.x, player.global_position.z)
	var fwd := player.model.global_basis.z
	_check("map_player_position", mv.player_pos.distance_to(ppos) < 0.01, "%s vs %s" % [mv.player_pos, ppos])
	_check("map_player_heading", mv.player_dir.normalized().dot(Vector2(fwd.x, fwd.z).normalized()) > 0.999)
	_check("map_tiles_loaded", mv.tiles.size() == 6, str(mv.tiles.size()))
	_check("map_centered_on_player", mv.world_to_screen(ppos).distance_to(mv.size * 0.5) < 1.0)
	var probe := Vector2(123.4, -456.7)
	_check("map_projection_roundtrip", mv.screen_to_world(mv.world_to_screen(probe)).distance_to(probe) < 0.01)
	mv.set_zoom_at(0.9, mv.size * 0.5)
	await _frames(2)
	await _shot("menu_map_player")

	# Click on the map → waypoint at that world position → GPS route.
	var target_world := ppos + Vector2(180, 120)
	mv.zoom = 0.5
	mv.center = ppos + Vector2(90, 60)
	await _frames(1)
	var screen_pt := mv.get_global_transform_with_canvas() * mv.world_to_screen(target_world)
	# The headless display is a 64×64 window: there the click goes straight to
	# the map's handler; a windowed run sends a real mouse event through the GUI.
	var headless := DisplayServer.get_name() == "headless"
	if headless:
		mv.call("_click", mv.world_to_screen(target_world))
	for pressed in ([] if headless else [true, false]):
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.pressed = pressed
		mb.position = screen_pt
		mb.global_position = screen_pt
		get_viewport().push_input(mb)
		await _frames(1)
	await _frames(2)
	var snapped := mv.has_waypoint and mv.waypoint_name != ""
	_check("click_sets_waypoint", mv.has_waypoint and (snapped or mv.waypoint.distance_to(target_world) < 3.0),
		"%s (%s)" % [mv.waypoint, mv.waypoint_name])
	var pts: PackedVector2Array = mv.route.get("points", PackedVector2Array())
	_check("gps_route_found", pts.size() >= 2 and mv.route_length() > 0.0,
		"%d points, %.0f m" % [pts.size(), mv.route_length()])
	if pts.size() >= 2:
		_check("route_starts_at_player", pts[0].distance_to(ppos) < 0.01)
		_check("route_not_shorter_than_line", mv.route_length() >= ppos.distance_to(mv.waypoint) - 0.5)

	# Route to a far point of interest (across districts) and a screenshot.
	var far_poi := {}
	for p: Dictionary in mv.pois:
		if p.c == "ferry" and Vector2(p.x, p.z).distance_to(ppos) > 1500.0:
			far_poi = p
			break
	if not far_poi.is_empty():
		var t_start := Time.get_ticks_usec()
		mv.set_waypoint(Vector2(far_poi.x, far_poi.z), far_poi.n)
		var ms := (Time.get_ticks_usec() - t_start) / 1000.0
		_check("long_route", mv.route_length() > Vector2(far_poi.x, far_poi.z).distance_to(ppos),
			"%s: %.0f m in %.1f ms" % [far_poi.n, mv.route_length(), ms])
		mv.zoom = 0.28
		mv.center = (ppos + Vector2(far_poi.x, far_poi.z)) * 0.5
		await _frames(3)
		await _shot("menu_map_route")
	mv.clear_waypoint()
	_check("waypoint_cleared", not mv.has_waypoint and mv.route.is_empty())
	mv.set_waypoint(target_world, "")

	# --- Tabs (Q / E) ---------------------------------------------------------------------
	await _action("ui_menu_next_tab")
	await _frames(2)
	_check("e_next_tab", menu.current_tab == 1 and menu.graphics.is_visible_in_tree())
	await _shot("menu_graphics")

	# --- Graphics settings → real engine state ----------------------------------------
	var g := menu.graphics
	var vp := get_viewport()
	var sun: DirectionalLight3D = env.get("sun")
	var cam: Camera3D = main.get("camera_rig").camera
	g.refresh()
	g.set_pending("shadows", 0)
	g.set_pending("render_scale", 0)
	g.set_pending("aa", 3)
	g.set_pending("aniso", 2)
	g.set_pending("view", 0)
	g.set_pending("texture", 0)
	g.set_pending("ambient", 0)
	g.set_pending("effects", 0)
	g.set_pending("fps_limit", 0)
	_check("pending_marked_custom", g.is_pending())
	g.apply_pending()
	await _frames(2)
	_check("apply_shadows_off", sun != null and not sun.shadow_enabled)
	_check("apply_render_scale", is_equal_approx(vp.scaling_3d_scale, 0.5) and vp.scaling_3d_mode == Viewport.SCALING_3D_MODE_FSR)
	_check("apply_msaa4", vp.msaa_3d == Viewport.MSAA_4X and not vp.use_taa)
	_check("apply_aniso4", vp.anisotropic_filtering_level == Viewport.ANISOTROPY_4X)
	_check("apply_view_distance", is_equal_approx(cam.far, 900.0) and is_equal_approx(WorldManager.load_distance, 700.0),
		"far %.0f load %.0f" % [cam.far, WorldManager.load_distance])
	_check("apply_texture_bias", is_equal_approx(vp.texture_mipmap_bias, 1.0))
	var wenv: Environment = env.get("environment")
	if wenv:
		_check("apply_ambient_effects_off", not wenv.ssao_enabled and not wenv.ssil_enabled and not wenv.glow_enabled and not wenv.ssr_enabled)
	_check("apply_fps_limit", Engine.max_fps == 30)
	_check("custom_flag", GameSettings.custom)

	# Saved to user://settings.cfg and loaded back.
	var cf := ConfigFile.new()
	_check("settings_file_saved", cf.load(CFG) == OK and int(cf.get_value("graphics", "shadows", -1)) == 0
		and int(cf.get_value("display", "fps_limit", -1)) == 0)
	GameSettings.gfx.shadows = 5
	GameSettings.display.fps_limit = 4
	_check("settings_file_loads", GameSettings.load_settings() and GameSettings.gfx.shadows == 0 and GameSettings.display.fps_limit == 0)

	# Preset row: a preset fills every setting (Orta keeps software rendering usable).
	g.set_pending("preset", GameSettings.Quality.MEDIUM)
	g.apply_pending()
	await _frames(2)
	_check("preset_fills_settings", not GameSettings.custom and GameSettings.gfx == GameSettings.preset_values(GameSettings.Quality.MEDIUM)
		and sun.shadow_enabled and is_equal_approx(vp.scaling_3d_scale, 1.0) and vp.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA)

	# Display change → confirm dialog → auto revert when not confirmed.
	if DisplayServer.get_name() != "headless":
		var before: Dictionary = GameSettings.display.duplicate()
		var size_before := DisplayServer.window_get_size()
		g.set_pending("vsync", 0 if before.vsync else 1)
		g.set_pending("resolution", g.value_of("resolution") - 1)
		g.apply_pending()
		await _frames(3)
		_check("display_applied_awaits_confirm", g.confirm_pending()
			and DisplayServer.window_get_vsync_mode() == (DisplayServer.VSYNC_ENABLED if GameSettings.display.vsync else DisplayServer.VSYNC_DISABLED),
			"window %s → %s" % [size_before, DisplayServer.window_get_size()])
		await _shot("menu_confirm")
		await _action("pause") # ESC must not close the menu while the dialog is open
		_check("esc_blocked_during_confirm", menu.is_open and get_tree().paused)
		g.set("_confirm_left", 0.3)
		await get_tree().create_timer(1.0, true, false, true).timeout
		await _frames(2)
		_check("display_auto_revert", not g.confirm_pending() and GameSettings.display.resolution == before.resolution
			and GameSettings.display.window_mode == before.window_mode and GameSettings.display.vsync != before.vsync,
			"window now %s" % DisplayServer.window_get_size())

	# Defaults.
	g.reset_to_defaults()
	await _frames(2)
	_check("defaults", GameSettings.quality == GameSettings.default_quality() and not GameSettings.custom
		and GameSettings.display == GameSettings.SAFE_DISPLAY and Engine.max_fps == 0)

	# Back to the map tab with Q, then the game tab twice with E.
	await _action("ui_menu_prev_tab")
	_check("q_prev_tab", menu.current_tab == 0)
	await _action("ui_menu_next_tab")
	await _action("ui_menu_next_tab")
	_check("game_tab", menu.current_tab == 2)
	await _shot("menu_game")

	# --- Close with ESC --------------------------------------------------------------------
	await _action("pause")
	await _frames(3)
	_check("esc_closes_menu", not menu.is_open and not get_tree().paused and hud.visible)
	var t1 := float(env.get("time_of_day"))
	await get_tree().create_timer(1.5, true, false, true).timeout
	_check("time_runs_again", float(env.get("time_of_day")) != t1)
	_check("gps_strip_shown", menu.get("_gps").visible, menu.get("_gps_label").text)
	await _shot("menu_gps_strip")
	_finish()


func _finish() -> void:
	# Leave the player's own settings untouched.
	if _had_cfg:
		var f := FileAccess.open(CFG, FileAccess.WRITE)
		f.store_string(_cfg_backup)
		f.close()
	elif FileAccess.file_exists(CFG):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CFG))
	print("MENU SUMMARY %d/%d passed" % [checks - failures, checks])
	get_tree().quit(1 if failures > 0 else 0)
