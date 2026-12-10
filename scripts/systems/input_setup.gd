extends Node
## Registers every gameplay input action in code so all bindings live in one
## reviewable place (keyboard/mouse + gamepad). Autoload: runs before gameplay.
##
## Bindings are tagged explicitly because Key, MouseButton and JoyButton enum
## values overlap numerically.

const DEADZONE := 0.2


static func _key(code: Key) -> Array: return ["key", code]
static func _mouse(code: MouseButton) -> Array: return ["mouse", code]
static func _pad(code: JoyButton) -> Array: return ["pad", code]
static func _axis(axis: JoyAxis, dir: float) -> Array: return ["axis", axis, dir]


func _bindings() -> Dictionary:
	return {
		# On foot
		"move_forward": [_key(KEY_W), _key(KEY_UP), _axis(JOY_AXIS_LEFT_Y, -1.0)],
		"move_back": [_key(KEY_S), _key(KEY_DOWN), _axis(JOY_AXIS_LEFT_Y, 1.0)],
		"move_left": [_key(KEY_A), _key(KEY_LEFT), _axis(JOY_AXIS_LEFT_X, -1.0)],
		"move_right": [_key(KEY_D), _key(KEY_RIGHT), _axis(JOY_AXIS_LEFT_X, 1.0)],
		"sprint": [_key(KEY_SHIFT), _pad(JOY_BUTTON_A)],
		"walk": [_key(KEY_ALT), _pad(JOY_BUTTON_LEFT_STICK)],
		"jump": [_key(KEY_SPACE), _pad(JOY_BUTTON_X)],
		"crouch": [_key(KEY_C), _key(KEY_CTRL), _pad(JOY_BUTTON_B)],
		"attack": [_mouse(MOUSE_BUTTON_LEFT), _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)],
		# Weapons
		"aim": [_mouse(MOUSE_BUTTON_RIGHT), _axis(JOY_AXIS_TRIGGER_LEFT, 1.0)],
		"reload": [_key(KEY_R), _pad(JOY_BUTTON_RIGHT_SHOULDER)],
		"weapon_wheel": [_key(KEY_TAB), _pad(JOY_BUTTON_LEFT_SHOULDER)],
		"weapon_holster": [_key(KEY_QUOTELEFT), _key(KEY_0), _pad(JOY_BUTTON_DPAD_DOWN)],
		"weapon_cat_1": [_key(KEY_1)],
		"weapon_cat_2": [_key(KEY_2)],
		"weapon_cat_3": [_key(KEY_3)],
		"weapon_cat_4": [_key(KEY_4)],
		"weapon_cat_5": [_key(KEY_5)],
		"weapon_next": [_pad(JOY_BUTTON_DPAD_RIGHT)],
		"shoulder_swap": [_key(KEY_X), _pad(JOY_BUTTON_DPAD_LEFT)],
		"fire_mode": [_key(KEY_B)],
		# Camera
		"camera_left": [_axis(JOY_AXIS_RIGHT_X, -1.0)],
		"camera_right": [_axis(JOY_AXIS_RIGHT_X, 1.0)],
		"camera_up": [_axis(JOY_AXIS_RIGHT_Y, -1.0)],
		"camera_down": [_axis(JOY_AXIS_RIGHT_Y, 1.0)],
		"camera_zoom_in": [_mouse(MOUSE_BUTTON_WHEEL_UP)],
		"camera_zoom_out": [_mouse(MOUSE_BUTTON_WHEEL_DOWN)],
		"camera_look_back": [_key(KEY_V), _pad(JOY_BUTTON_RIGHT_STICK)],
		# Vehicle. F enters and exits (never E). Keys shared with on-foot
		# actions (C crouch / R reload / Space jump) are context-separated: the
		# on-foot handlers ignore them while driving and vice versa.
		"vehicle_enter_exit": [_key(KEY_F), _pad(JOY_BUTTON_Y)],
		"vehicle_throttle": [_key(KEY_W), _key(KEY_UP), _axis(JOY_AXIS_TRIGGER_RIGHT, 1.0)],
		"vehicle_brake": [_key(KEY_S), _key(KEY_DOWN), _axis(JOY_AXIS_TRIGGER_LEFT, 1.0)],
		"vehicle_steer_left": [_key(KEY_A), _key(KEY_LEFT), _axis(JOY_AXIS_LEFT_X, -1.0)],
		"vehicle_steer_right": [_key(KEY_D), _key(KEY_RIGHT), _axis(JOY_AXIS_LEFT_X, 1.0)],
		"vehicle_handbrake": [_key(KEY_SPACE), _pad(JOY_BUTTON_X)],
		"vehicle_headlights": [_key(KEY_E), _pad(JOY_BUTTON_DPAD_UP)],
		"vehicle_camera": [_key(KEY_C), _pad(JOY_BUTTON_DPAD_RIGHT)],
		"vehicle_engine": [_key(KEY_R), _pad(JOY_BUTTON_DPAD_DOWN)],
		"vehicle_horn": [_key(KEY_Q), _pad(JOY_BUTTON_LEFT_SHOULDER)],
		# UI / meta
		"pause": [_key(KEY_ESCAPE), _pad(JOY_BUTTON_START)],
		"toggle_help": [_key(KEY_F1), _pad(JOY_BUTTON_BACK)],
		"toggle_debug": [_key(KEY_F3)],
		"quick_save": [_key(KEY_F5)],
		"quick_load": [_key(KEY_F9)],
		"quality_cycle": [_key(KEY_F8)],
		"time_advance": [_key(KEY_T)],
		"time_cycle_toggle": [_key(KEY_N)],
		"weather_cycle": [_key(KEY_F6)],
		"ezan_play": [_key(KEY_F7)],
		# Pause menu (ESC): only read while the menu is open, so they may share
		# keys with gameplay actions ("ui_" prefix = menu context).
		"ui_menu_prev_tab": [_key(KEY_Q), _pad(JOY_BUTTON_LEFT_SHOULDER)],
		"ui_menu_next_tab": [_key(KEY_E), _pad(JOY_BUTTON_RIGHT_SHOULDER)],
		"ui_map_center": [_key(KEY_C), _pad(JOY_BUTTON_RIGHT_STICK)],
		"ui_map_clear_waypoint": [_key(KEY_DELETE), _key(KEY_BACKSPACE), _pad(JOY_BUTTON_Y)],
	}


func _enter_tree() -> void:
	var table := _bindings()
	for action: String in table:
		if InputMap.has_action(action):
			InputMap.erase_action(action)
		InputMap.add_action(action, DEADZONE)
		for binding: Array in table[action]:
			InputMap.action_add_event(action, _make_event(binding))


func _make_event(binding: Array) -> InputEvent:
	match binding[0]:
		"key":
			var k := InputEventKey.new()
			k.physical_keycode = binding[1]
			return k
		"mouse":
			var m := InputEventMouseButton.new()
			m.button_index = binding[1]
			return m
		"pad":
			var b := InputEventJoypadButton.new()
			b.button_index = binding[1]
			return b
		_:
			var a := InputEventJoypadMotion.new()
			a.axis = binding[1]
			a.axis_value = binding[2]
			return a
