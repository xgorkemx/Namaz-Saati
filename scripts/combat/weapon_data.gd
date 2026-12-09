class_name WeaponData
extends Resource
## Data-driven weapon definition. One `.tres` per weapon in `data/weapons/`.
## Gameplay, animation, audio and UI all read from this resource; adding a
## weapon means adding a file, not code.
##
## Weapon space (metres): origin = centre of the firing-hand grip,
## -Z = muzzle direction, +Y = up, +X = weapon right.
## Points and part boxes below are measured on the scaled source model
## ("raw" space); `grip_offset` then moves everything so the grip sits at the
## origin. Use the accessor functions (muzzle(), support(), ...) at runtime.

enum Category { PISTOL, SMG, RIFLE, SHOTGUN, SNIPER }
enum FireMode { SEMI, AUTO, BURST, PUMP, BOLT }

const CATEGORY_NAMES := ["Tabanca", "Hafif Makineli", "Saldırı Tüfeği", "Pompalı", "Keskin Nişancı"]
const FIRE_MODE_NAMES := ["Yarı otomatik", "Tam otomatik", "Seri (3'lü)", "Pompalı", "Sürgülü"]

@export var id: StringName
@export var display_name := ""
@export_multiline var description := ""
@export var category := Category.PISTOL
## Order inside its category on the weapon wheel.
@export var slot_order := 0

@export_group("Model")
@export_file("*.fbx", "*.glb", "*.gltf") var model_path := ""
## Overall length in metres; the source model is scaled to match.
@export var model_length := 0.2
## Shift applied after scaling so the firing grip sits at the origin.
@export var grip_offset := Vector3.ZERO
## Left (support) hand position on the weapon.
@export var support_point := Vector3(0, -0.02, -0.25)
## Left hand rotation tweak (degrees, weapon space).
@export var support_rotation_deg := Vector3.ZERO
@export var muzzle_point := Vector3(0, 0.05, -0.2)
@export var eject_point := Vector3(0.02, 0.05, -0.05)
## Height of the sight line above the grip (used to align aim pose).
@export var sight_height := 0.06
## Where the stock meets the shoulder (long guns); z > 0 is behind the grip.
@export var stock_point := Vector3(0, 0.03, 0.2)
## Triangles whose centre falls inside these boxes become separate,
## animatable parts. Empty box (size zero) = no part.
@export var magazine_box := AABB()
## Magazine generated as a box when it is not a separate island in the
## source model (pistols: inside the grip). Raw space.
@export var magazine_proc := AABB()
@export var magazine_proc_tilt_deg := 0.0
## Pistol slide, shotgun pump fore-end or rifle bolt handle.
@export var action_box := AABB()
## "slide" (pistols), "pump" (support hand rides it), "handle" (charging
## handle), "bolt" (bolt-action handle, worked by the firing hand).
@export var action_kind := "slide"
## Local translation of the action part at full travel (slide back / pump back).
@export var action_travel := Vector3(0, 0, 0.03)
@export_file("*.fbx", "*.glb", "*.gltf") var attachment_path := ""
@export var attachment_length := 0.0
@export var attachment_offset := Vector3.ZERO
## Holster location: "thigh" (pistols), "chest" (compact), "back" (long guns).
@export var holster := "thigh"

@export_group("Ballistics")
@export var damage := 25.0
## Projectiles per shot (shotgun pellets).
@export var pellets := 1
## Pellet cone (degrees) for multi-pellet weapons.
@export var pellet_spread := 0.0
@export var headshot_multiplier := 2.0
@export var limb_multiplier := 0.75
## Full damage up to this range (m).
@export var range_effective := 40.0
## Beyond this range a shot does nothing (m).
@export var range_max := 150.0
## Damage fraction remaining at range_max.
@export var falloff_min := 0.4
## Impulse (N·s) applied to rigid bodies per hit.
@export var impulse := 3.0
## Thin surfaces / bodies a bullet can pass through.
@export var penetration := 0
## Simulated ballistic projectile (velocity + gravity drop) instead of hitscan.
@export var projectile := false
@export var muzzle_velocity := 400.0

@export_group("Handling")
@export var fire_mode := FireMode.SEMI
@export var burst_count := 3
## Rounds per minute.
@export var rpm := 400.0
@export var magazine_size := 15
@export var max_reserve := 120
@export var start_reserve := 60
## Tactical reload (round still chambered).
@export var reload_time := 1.6
## Reload from empty (extra slide / bolt / charging-handle work).
@export var empty_reload_time := 2.0
## Shotguns: rounds are loaded one at a time.
@export var reload_per_round := false
@export var round_load_time := 0.45
@export var draw_time := 0.45
@export var holster_time := 0.4
## Seconds to reach full aim.
@export var aim_time := 0.2
@export var move_speed_multiplier := 1.0

@export_group("Accuracy (degrees)")
@export var spread_hip := 2.5
@export var spread_aim := 0.4
@export var spread_moving := 1.2
@export var spread_per_shot := 0.6
@export var spread_max := 6.0
## Degrees per second the bloom recovers.
@export var spread_recovery := 8.0

@export_group("Recoil")
## Camera kick per shot (degrees up).
@export var recoil_vertical := 1.2
## Random horizontal kick range (degrees).
@export var recoil_horizontal := 0.4
## Each consecutive shot scales recoil by (1 + growth * n), capped.
@export var recoil_growth := 0.08
## Degrees per second the camera returns toward the pre-fire aim.
@export var recoil_recovery := 6.0
## Visual kick of the weapon model.
@export var kick_back := 0.03
@export var kick_up_deg := 4.0
## 1–10 rating shown in the tooltip.
@export_range(1, 10) var recoil_rating := 3

@export_group("Aim")
@export var aim_fov := 55.0
@export var scope := false
@export var scope_fov := 14.0
## Mouse sensitivity multiplier while aiming.
@export var aim_sensitivity := 0.75
## 1–10 rating shown in the tooltip ("nişan hassasiyeti").
@export_range(1, 10) var precision_rating := 5

@export_group("Audio / FX")
@export var shot_sound := "shot_pistol_std"
@export var distant_sound := "dist_pistol"
## Mechanical sound set: "pistol", "rifle", "shotgun", "sniper".
@export var mech_sound_set := "pistol"
@export var suppressed := false
@export var muzzle_flash_scale := 1.0
## 0..1 chance that a round shows a tracer.
@export var tracer_chance := 0.35
## "pistol", "rifle", "shell" (shotgun hull).
@export var casing := "pistol"


func muzzle() -> Vector3:
	return muzzle_point + grip_offset


func eject() -> Vector3:
	return eject_point + grip_offset


func support() -> Vector3:
	return support_point + grip_offset


func stock() -> Vector3:
	return stock_point + grip_offset


func sight() -> float:
	return sight_height + grip_offset.y


## Centre of the magazine part (rest position), weapon space.
func magazine_centre() -> Vector3:
	var box := magazine_box if magazine_box.size != Vector3.ZERO else magazine_proc
	return box.get_center() + grip_offset


## Action part centre (slide / pump / handle / bolt), weapon space.
func action_centre() -> Vector3:
	return action_box.get_center() + grip_offset


func seconds_per_shot() -> float:
	return 60.0 / maxf(rpm, 1.0)


func category_name() -> String:
	return CATEGORY_NAMES[category]


func fire_mode_name() -> String:
	return FIRE_MODE_NAMES[fire_mode]


func is_two_handed_long_gun() -> bool:
	return category != Category.PISTOL


## Damage multiplier for distance `d` (linear falloff after effective range).
func falloff(d: float) -> float:
	if d <= range_effective:
		return 1.0
	if d >= range_max:
		return 0.0
	return lerpf(1.0, falloff_min, (d - range_effective) / maxf(range_max - range_effective, 0.01))


## Stat lines for the inventory tooltip (Turkish UI).
func tooltip_rows() -> Array[Array]:
	var dmg := "%d" % roundi(damage) if pellets == 1 else "%d × %d saçma" % [roundi(damage), pellets]
	var reload := "%.1f s" % reload_time
	if reload_per_round:
		reload = "%.2f s / fişek" % round_load_time
	elif not is_equal_approx(reload_time, empty_reload_time):
		reload = "%.1f s (boş: %.1f s)" % [reload_time, empty_reload_time]
	return [
		["Kategori", category_name()],
		["Hasar", dmg],
		["Şarjör", "%d" % magazine_size],
		["Toplam mühimmat", "%d" % max_reserve],
		["Ateş modu", fire_mode_name()],
		["Doldurma süresi", reload],
		["Ateş hızı", "%d atış/dk" % roundi(rpm)],
		["Geri tepme", "%d / 10" % recoil_rating],
		["Nişan hassasiyeti", "%d / 10" % precision_rating],
		["Etkili menzil", "%d m" % roundi(range_effective)],
	]
