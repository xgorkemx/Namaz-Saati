class_name AimSpineModifier
extends SkeletonModifier3D
## Upper-body aiming layer, applied after the AnimationTree pose:
## * twists the spine (yaw) so the chest faces the aim direction even when
##   the legs face the movement direction (strafing) — long guns add a
##   bladed-stance offset so the support shoulder comes forward;
## * bends the spine and head toward the aim pitch;
## * adds the shoulder / upper-body recoil reaction (lean back).
## Rotations are spread over the spine bones so no single joint kinks.

@export var spine_bones: PackedStringArray = ["spine_01", "spine_02", "spine_03"]
@export var spine_weights: PackedFloat32Array = [0.25, 0.35, 0.4]
@export var neck_bone := "neck_01"
@export var head_bone := "Head"

## Chest yaw relative to the hips, radians (+ = turn left, skeleton up axis).
var twist := 0.0
## Spine pitch, radians (+ = lean forward / look down) about `pitch_axis`.
var pitch := 0.0
## Extra pitch on neck + head so the eyes follow the aim.
var head_pitch := 0.0
## Recoil reaction (radians, + = shoulders kicked back).
var recoil_lean := 0.0
## Side lean (radians) — small roll while aiming long guns (cheek weld).
var roll := 0.0
## Skeleton-space axis for pitch (the aim's right vector).
var pitch_axis := Vector3.RIGHT
## Skeleton-space forward axis for roll.
var roll_axis := Vector3.BACK
var weight := 0.0

var _ids: PackedInt32Array = []
var _neck := -1
var _head := -1


func _resolve(sk: Skeleton3D) -> void:
	_ids.clear()
	for n in spine_bones:
		_ids.append(sk.find_bone(n))
	_neck = sk.find_bone(neck_bone)
	_head = sk.find_bone(head_bone)


func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	if sk == null or weight <= 0.001:
		return
	if _ids.is_empty():
		_resolve(sk)
	var up := Vector3.UP
	for i in _ids.size():
		var b := _ids[i]
		if b < 0:
			continue
		var w := spine_weights[i] * weight
		_rotate(sk, b, up, twist * w)
		_rotate(sk, b, pitch_axis, (pitch - recoil_lean) * w)
		_rotate(sk, b, roll_axis, roll * w)
	if _neck >= 0:
		_rotate(sk, _neck, pitch_axis, head_pitch * 0.4 * weight)
	if _head >= 0:
		_rotate(sk, _head, pitch_axis, head_pitch * 0.6 * weight)


## Rotates bone `b` about a skeleton-space axis through its origin.
static func _rotate(sk: Skeleton3D, b: int, axis: Vector3, angle: float) -> void:
	if absf(angle) < 1e-5:
		return
	var g := sk.get_bone_global_pose(b)
	var local_axis := (g.basis.orthonormalized().inverse() * axis).normalized()
	var q := sk.get_bone_pose_rotation(b) * Quaternion(local_axis, angle)
	sk.set_bone_pose_rotation(b, q.normalized())
