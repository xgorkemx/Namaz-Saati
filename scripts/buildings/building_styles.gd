class_name BuildingStyles
extends RefCounted
## Facade style catalogue for the modular building generator. Every entry
## names kit pieces (Quaternius Downtown City MegaKit, glTF export) by role.
## Adding a style = adding an entry here; no generator changes needed.
##
## Module conventions: facade face at local z = 0 facing +Z, interior towards
## -Z, 2 m or 4 m wide, 3 m tall (one storey).

const STYLES := {
	"brick_classic": {
		"display": "Klasik tuğla",
		"ground_street": ["Metal_FirstFloor_Window", "Metal_FirstFloor_Window", "Metal_FirstFloor_Wall"],
		"ground_plain": "Brick_Plain_3",
		"door_frame": "DoorFrame_Wooden",
		"door": "Door_2",
		"window2": ["Brick_Window_Trim", "Brick_Window_Trim_Single", "Brick_Window_Square_Single"],
		"window4": [],
		"plain2": "Brick_Plain_3",
		"top2": "",
		"band": "Brick_Ornament_Horizontal",
		"cornice": "Cornice_Brick_Center",
		"corner": ["Trim_Column_Bottom", "Trim_Column_Center", "Trim_Column_Top"],
		"window_ac_chance": 0.14,
		"floors_bias": 0.0,
		"awning_chance": 0.55,
		"water_tank_chance": 0.45,
	},
	"brick_pale": {
		"display": "Açık tuğla",
		"ground_street": ["Trim_FirstFloor_Window_001", "Trim_FirstFloor_Window_001", "Trim_FirstFloor_Wall"],
		"ground_plain": "Trim_FirstFloor_Wall",
		"door_frame": "DoorFrame_Trim",
		"door": "Door_3",
		"window2": ["Brick_Window_Square_Single"],
		"window4": ["Brick_Inset_Window", "Brick_Inset_Window_Curved", "Brick_RedWhite_DoubleWindow", "Brick_Window_CurvedDouble", "Brick_Inset_Window_Curved_Small"],
		"plain2": "Brick_TopTrim",
		"top2": "",
		"band": "",
		"cornice": "Cornice_Trim_Center",
		"corner": ["Trim_Column_Bottom", "Trim_Column_Center", "Trim_Column_Top"],
		"window_ac_chance": 0.08,
		"floors_bias": 0.0,
		"awning_chance": 0.35,
		"water_tank_chance": 0.3,
	},
	"trim_classic": {
		"display": "Krem taş",
		"ground_street": ["Trim_FirstFloor_Window_001", "Trim_FirstFloor_Window_001"],
		"ground_plain": "Trim_FirstFloor_Wall",
		"door_frame": "DoorFrame_Trim",
		"door": "Door_1",
		"window2": ["Trim_Window"],
		"window4": [],
		"plain2": "Trim_Plain_3",
		"top2": "",
		"band": "",
		"cornice": "Cornice_Trim_Center",
		"corner": ["Trim_Column_Bottom", "Trim_Column_Center", "Trim_Column_Top"],
		"window_ac_chance": 0.1,
		"floors_bias": 0.1,
		"awning_chance": 0.3,
		"water_tank_chance": 0.25,
	},
	"residential": {
		"display": "Balkonlu konut",
		"ground_street": ["Trim_FirstFloor_Window_001", "Trim_FirstFloor_Wall"],
		"ground_plain": "Trim_FirstFloor_Wall",
		"door_frame": "DoorFrame_Wooden",
		"door": "Door_1",
		"window2": ["Trim_Window", "Brick_Window_Square_Single"],
		"window4": [],
		"plain2": "Trim_Plain_3",
		"top2": "",
		"band": "",
		"cornice": "Cornice_Trim_Center",
		"corner": ["Trim_Column_Bottom", "Trim_Column_Center", "Trim_Column_Top"],
		"window_ac_chance": 0.12,
		"floors_bias": 0.0,
		"awning_chance": 0.15,
		"balcony_chance": 0.85,
		"water_tank_chance": 0.2,
	},
	"glass_tower": {
		"display": "Cam kule",
		"ground_street": "Metal_FirstFloor_Window",
		"ground_plain": "Metal_FirstFloor_Wall",
		"door_frame": "DoorFrame_Metal_Single",
		"door": "Door_3",
		"window2": ["Metal_FullWindow", "Metal_Window_Half"],
		"window4": [],
		"plain2": "Metal_Plain_3",
		"top2": "",
		"band": "",
		"cornice": "Cornice_Metal_Center",
		"corner": ["Metal_Column_Bottom", "Metal_Column_Center", "Metal_Column_Top"],
		"window_ac_chance": 0.0,
		"floors_bias": 0.35,
		"setback_chance": 0.65,
	},
}

## Complete pre-assembled kit buildings, used for some lots.
## size: footprint (width X, depth Z) incl. stoop; center_x: AABB centre offset.
const PREBUILT := {
	"Building_Small_1": {"width": 12.5, "depth": 14.6, "center_x": -1.0, "front_z": 2.31, "height": 17.0},
	"Building_Medium_2_001": {"width": 15.1, "depth": 13.1, "center_x": 0.0, "front_z": 0.57, "height": 25.0},
	"Building_Large_2": {"width": 20.7, "depth": 16.7, "center_x": 1.0, "front_z": 0.32, "height": 28.0},
}


static func pick_weighted(weights: Dictionary, rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for k: String in weights:
		total += float(weights[k])
	var r := rng.randf() * total
	for k: String in weights:
		r -= float(weights[k])
		if r <= 0.0:
			return k
	return weights.keys()[0]
