class_name WeaponPoseModifier
extends SkeletonModifier3D
## Runs between the spine aim layer and the arm IK. At this point the
## skeleton holds the animated + aim-twisted pose, so the weapon rig can read
## the real shoulder positions and place the weapon and the hand IK targets
## without a frame of lag.

var rig: WeaponRig


func _process_modification_with_delta(delta: float) -> void:
	if rig:
		rig._solve(delta)
