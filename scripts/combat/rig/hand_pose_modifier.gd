class_name HandPoseModifier
extends SkeletonModifier3D
## Runs after the two-bone arm IK. Makes the hands actually *hold* the
## weapon:
## * rotates each hand bone to the grip orientation given by its target
##   node (TwoBoneIK3D only places the wrist), so the gun never slides or
##   twists out of the palm;
## * curls the fingers around the grip / handguard (index finger stays
##   straighter on the trigger).

const FINGERS := ["index", "middle", "ring", "pinky"]

var right_target: Node3D
var left_target: Node3D
var right_weight := 0.0
var left_weight := 0.0
## Curl in degrees per joint: {"index": a, "fingers": b, "thumb": c}
var right_curl := {"index": 22.0, "fingers": 78.0, "thumb": 28.0}
var left_curl := {"index": 55.0, "fingers": 62.0, "thumb": 18.0}

var _ids := {}


func _bone(sk: Skeleton3D, n: String) -> int:
	if not _ids.has(n):
		_ids[n] = sk.find_bone(n)
	return _ids[n]


func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	if right_weight > 0.001 and right_target:
		_orient_hand(sk, "r", right_target, right_weight)
		_curl(sk, "r", right_curl, right_weight)
	if left_weight > 0.001 and left_target:
		_orient_hand(sk, "l", left_target, left_weight)
		_curl(sk, "l", left_curl, left_weight)


func _orient_hand(sk: Skeleton3D, side: String, target: Node3D, w: float) -> void:
	var hand := _bone(sk, "hand_" + side)
	var fore := _bone(sk, "lowerarm_" + side)
	if hand < 0 or fore < 0:
		return
	var desired := (sk.global_transform.basis.inverse() * target.global_transform.basis).orthonormalized()
	var parent := sk.get_bone_global_pose(fore).basis.orthonormalized()
	var q := Quaternion(parent.inverse() * desired)
	var cur := sk.get_bone_pose_rotation(hand)
	sk.set_bone_pose_rotation(hand, cur.slerp(q, w).normalized())


func _curl(sk: Skeleton3D, side: String, curl: Dictionary, w: float) -> void:
	for f: String in FINGERS:
		var deg: float = curl["index"] if f == "index" else curl["fingers"]
		for seg in [1, 2, 3]:
			var b := _bone(sk, "%s_0%d_%s" % [f, seg, side])
			if b < 0:
				continue
			# Proximal joints bend a bit less than the middle one.
			var k: float = [0.0, 0.8, 1.0, 0.7][seg]
			var rest := sk.get_bone_rest(b).basis.get_rotation_quaternion()
			var q := rest * Quaternion(Vector3.RIGHT, deg_to_rad(deg * k))
			sk.set_bone_pose_rotation(b, sk.get_bone_pose_rotation(b).slerp(q, w))
	for seg in [2, 3]:
		var b := _bone(sk, "thumb_0%d_%s" % [seg, side])
		if b < 0:
			continue
		var rest := sk.get_bone_rest(b).basis.get_rotation_quaternion()
		var q := rest * Quaternion(Vector3.RIGHT, deg_to_rad(float(curl["thumb"])))
		sk.set_bone_pose_rotation(b, sk.get_bone_pose_rotation(b).slerp(q, w))
