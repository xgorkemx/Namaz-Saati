class_name CharacterAnimator
extends Node
## Drives a humanoid model (Quaternius UE-compatible skeleton) with the
## Universal Animation Library. Builds an AnimationTree in code:
##
##   StateMachine ── Locomotion (BlendSpace1D: idle/walk/jog/sprint by speed)
##                ├─ Crouch     (BlendSpace1D: crouch idle/move)
##                ├─ Fall       (jump loop) ── Land
##                ├─ SitEnter ─ Drive ─ SitExit   (vehicle seat)
##   OneShot "attack" (upper-body filtered punches) on top.
##
## Gameplay code only sets high-level state through the public API, so other
## characters (NPCs in Phase 3) can reuse this component unchanged.

const LIBRARY_PATH := "res://assets/animations/universal_animation_library/UAL1_Standard.glb"
const LIB := "ual"
const XFADE := 0.18
const UPPER_BODY_ROOT := "spine_01"

## Speeds (m/s) at which each locomotion clip plays at its natural pace.
const LOCO_POINTS := {"Idle": 0.0, "Walk": 1.5, "Jog_Fwd": 4.2, "Sprint": 6.8}
const CROUCH_POINTS := {"Crouch_Idle": 0.0, "Crouch_Fwd": 1.4}

@export var model_path: NodePath

static var _library: AnimationLibrary

var anim_player: AnimationPlayer
var tree: AnimationTree
var _playback: AnimationNodeStateMachinePlayback
var _state := "Locomotion"
var _punch_index := 0


func _ready() -> void:
	var model := get_node(model_path) as Node3D
	anim_player = AnimationPlayer.new()
	anim_player.name = "AnimationPlayer"
	model.add_child(anim_player)
	anim_player.add_animation_library(LIB, _get_library())

	tree = AnimationTree.new()
	tree.name = "AnimationTree"
	model.add_child(tree)
	tree.anim_player = tree.get_path_to(anim_player)
	tree.tree_root = _build_tree(model)
	tree.active = true
	_playback = tree.get("parameters/sm/playback")
	_playback.start("Locomotion")


static func _get_library() -> AnimationLibrary:
	if _library:
		return _library
	var scene: Node = (load(LIBRARY_PATH) as PackedScene).instantiate()
	var ap := scene.get_node("AnimationPlayer") as AnimationPlayer
	_library = ap.get_animation_library("").duplicate(true)
	scene.free()
	for loop_name in ["Idle", "Walk", "Jog_Fwd", "Sprint", "Crouch_Idle", "Crouch_Fwd", "Jump", "Driving"]:
		if _library.has_animation(loop_name):
			_library.get_animation(loop_name).loop_mode = Animation.LOOP_LINEAR
	return _library


func _build_tree(model: Node) -> AnimationNodeBlendTree:
	var root := AnimationNodeBlendTree.new()
	var sm := AnimationNodeStateMachine.new()

	var loco := AnimationNodeBlendSpace1D.new()
	loco.min_space = 0.0
	loco.max_space = 7.0
	for clip: String in LOCO_POINTS:
		loco.add_blend_point(_anim(clip), LOCO_POINTS[clip], -1, clip)
	loco.sync = true
	sm.add_node("Locomotion", loco, Vector2(0, 0))

	var crouch := AnimationNodeBlendSpace1D.new()
	crouch.max_space = 1.4
	for clip: String in CROUCH_POINTS:
		crouch.add_blend_point(_anim(clip), CROUCH_POINTS[clip], -1, clip)
	sm.add_node("Crouch", crouch, Vector2(0, 150))

	sm.add_node("Fall", _anim("Jump"), Vector2(200, 0))
	sm.add_node("Land", _anim("Jump_Land"), Vector2(400, 0))
	sm.add_node("SitEnter", _anim("Sitting_Enter"), Vector2(0, 300))
	sm.add_node("Drive", _anim("Driving"), Vector2(200, 300))
	sm.add_node("SitExit", _anim("Sitting_Exit"), Vector2(400, 300))

	var states := ["Locomotion", "Crouch", "Fall", "Land", "SitEnter", "Drive", "SitExit"]
	for a: String in states:
		for b: String in states:
			if a != b:
				var t := AnimationNodeStateMachineTransition.new()
				t.xfade_time = XFADE
				sm.add_transition(a, b, t)
	root.add_node("sm", sm, Vector2(0, 0))

	# Punches: alternating jab / cross on the upper body.
	var punches := AnimationNodeTransition.new()
	punches.add_input("jab")
	punches.add_input("cross")
	punches.xfade_time = 0.05
	root.add_node("punch_select", punches, Vector2(0, 200))
	root.add_node("jab", _anim("Punch_Jab"), Vector2(-200, 150))
	root.add_node("cross", _anim("Punch_Cross"), Vector2(-200, 250))
	root.connect_node("punch_select", 0, "jab")
	root.connect_node("punch_select", 1, "cross")

	var shot := AnimationNodeOneShot.new()
	shot.fadein_time = 0.08
	shot.fadeout_time = 0.2
	shot.filter_enabled = true
	var skeleton := model.find_child("Skeleton3D", true, false) as Skeleton3D
	if skeleton:
		var rel := String(model.get_path_to(skeleton))
		var upper := skeleton.find_bone(UPPER_BODY_ROOT)
		for i in skeleton.get_bone_count():
			if _is_descendant(skeleton, i, upper):
				shot.set_filter_path(NodePath("%s:%s" % [rel, skeleton.get_bone_name(i)]), true)
	root.add_node("attack", shot, Vector2(250, 0))
	root.connect_node("attack", 0, "sm")
	root.connect_node("attack", 1, "punch_select")
	root.connect_node("output", 0, "attack")
	return root


static func _is_descendant(skel: Skeleton3D, bone: int, ancestor: int) -> bool:
	var b := bone
	while b != -1:
		if b == ancestor:
			return true
		b = skel.get_bone_parent(b)
	return false


func _anim(clip: String) -> AnimationNodeAnimation:
	var n := AnimationNodeAnimation.new()
	n.animation = "%s/%s" % [LIB, clip]
	return n


# --- Public API -------------------------------------------------------------

func set_locomotion(speed: float, crouching: bool) -> void:
	tree.set("parameters/sm/Locomotion/blend_position", speed)
	tree.set("parameters/sm/Crouch/blend_position", minf(speed, 1.4))
	if _state in ["Locomotion", "Crouch", "Land"]:
		var want := "Crouch" if crouching else "Locomotion"
		if _state == "Land" and speed < 0.5:
			return
		_travel(want)


func set_airborne() -> void:
	if _state != "Fall":
		_travel("Fall")


func land() -> void:
	_travel("Land")
	get_tree().create_timer(0.35).timeout.connect(func() -> void:
		if _state == "Land":
			_travel("Locomotion"))


func punch() -> void:
	tree.set("parameters/punch_select/transition_request", "jab" if _punch_index % 2 == 0 else "cross")
	_punch_index += 1
	tree.set("parameters/attack/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


func is_attacking() -> bool:
	return bool(tree.get("parameters/attack/active"))


func enter_seat() -> void:
	_travel("SitEnter")


func drive() -> void:
	_travel("Drive")


func exit_seat() -> void:
	_travel("SitExit")


func reset_to_locomotion() -> void:
	_travel("Locomotion")


func clip_length(clip: String) -> float:
	var a := anim_player.get_animation("%s/%s" % [LIB, clip])
	return a.length if a else 0.0


func _travel(state: String) -> void:
	_state = state
	_playback.travel(state)
