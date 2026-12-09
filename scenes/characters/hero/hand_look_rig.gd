class_name HandLookRig
extends SkeletonModifier3D
## Procedural "he looks at his own hand" pose, layered over any clip:
## a two-bone IK lifts the right arm so the hand sits in front of the face, the forearm twists
## the palm toward the eyes, and the neck + head turn to study it. Everything blends by `weight`.
## Works on any model retargeted to SkeletonProfileHumanoid (bone names are the profile's).
## HeroSkin owns it: use HeroSkin.set_hand_look() / set_hand_turn().

## Where the hand goes: offset from the head bone, in HeroSkin axes (model faces +Z,
## character's right is -X), so it fits any model size.
const HAND_FROM_HEAD := Vector3(-0.08, -0.15, 0.26)
## The elbow bends toward this point, in HeroSkin space (out to the side and down).
const ELBOW_POLE := Vector3(-0.7, 0.85, 0.05)
## How far the hand bows forward while travelling up (keeps it clear of the body).
const RAISE_ARC := 0.22
## How much the fingers relax open toward the rest pose (1 = flat).
const FINGER_OPEN := 0.75
## Forearm twist that turns the palm toward the face (radians), plus hand_turn's range.
const PALM_TWIST := -1.9
const TURN_RANGE := 0.6
## Share of the gaze turn done by the neck (the head does the rest).
const NECK_SHARE := 0.35

## Wrist roll while studying the hand: -1..1 (tween for a "turns it over" beat).
var hand_turn := 0.0

var _weight := 0.0
var _skin: Node3D
var _upper := -1
var _lower := -1
var _hand := -1
var _neck := -1
var _head := -1
var _fingers: PackedInt32Array = []


func build(skeleton: Skeleton3D, skin: Node3D) -> void:
	_skin = skin
	skeleton.add_child(self)
	_upper = skeleton.find_bone("RightUpperArm")
	_lower = skeleton.find_bone("RightLowerArm")
	_hand = skeleton.find_bone("RightHand")
	_neck = skeleton.find_bone("Neck")
	_head = skeleton.find_bone("Head")
	for finger in ["Thumb", "Index", "Middle", "Ring", "Little"]:
		for joint in (["Metacarpal", "Proximal", "Distal"] if finger == "Thumb" else ["Proximal", "Intermediate", "Distal"]):
			var bone := skeleton.find_bone("Right" + finger + joint)
			if bone >= 0:
				_fingers.append(bone)
	active = false


func set_weight(value: float) -> void:
	_weight = clampf(value, 0.0, 1.0)
	active = _weight > 0.001


func _process_modification() -> void:
	var skeleton := get_skeleton()
	if skeleton == null or _upper < 0 or _lower < 0 or _hand < 0:
		return
	# Skin space -> skeleton space (the glTF scene may scale/rotate the skeleton).
	var to_skeleton := skeleton.global_transform.affine_inverse() * _skin.global_transform
	var pole: Vector3 = to_skeleton * ELBOW_POLE
	var forward: Vector3 = (to_skeleton.basis * Vector3.BACK).normalized()  # The skin faces +Z.
	var head_origin := skeleton.get_bone_global_pose(_head).origin if _head >= 0 else Vector3.ZERO

	var upper := skeleton.get_bone_global_pose(_upper)
	var lower := skeleton.get_bone_global_pose(_lower)
	var hand := skeleton.get_bone_global_pose(_hand)
	var shoulder := upper.origin
	var elbow := lower.origin
	var wrist := hand.origin
	var a := shoulder.distance_to(elbow)
	var b := elbow.distance_to(wrist)
	if a < 0.001 or b < 0.001:
		return
	# The hand travels from where the clip has it, bowing forward, up to in front of the face.
	var goal: Vector3 = head_origin + to_skeleton.basis * HAND_FROM_HEAD
	var eased := smoothstep(0.0, 1.0, _weight)
	var target := wrist.lerp(goal, eased) + forward * sin(eased * PI) * RAISE_ARC

	# Two-bone solve in the plane of (shoulder, target, pole).
	var to_target := target - shoulder
	var d := clampf(to_target.length(), absf(a - b) + 0.001, a + b - 0.001)
	var dir := to_target.normalized()
	var bend_axis := dir.cross(pole - shoulder)
	if bend_axis.length_squared() < 1e-6:
		return
	bend_axis = bend_axis.normalized()
	var shoulder_angle := acos(clampf((a * a + d * d - b * b) / (2.0 * a * d), -1.0, 1.0))
	var new_elbow := shoulder + dir.rotated(bend_axis, shoulder_angle) * a
	var new_wrist := shoulder + dir * d

	var q_upper := Quaternion((elbow - shoulder).normalized(), (new_elbow - shoulder).normalized())
	var upper_basis := Basis(q_upper) * upper.basis
	var lower_dir_now := (q_upper * (wrist - elbow)).normalized()
	var forearm := (new_wrist - new_elbow).normalized()
	var q_lower := Quaternion(lower_dir_now, forearm)
	var twist := Quaternion(forearm, PALM_TWIST + hand_turn * TURN_RANGE)
	var lower_basis := Basis(twist * q_lower * q_upper) * lower.basis
	var hand_basis := Basis(twist * q_lower * q_upper) * hand.basis

	# Parent first: each child's origin then follows the (blended) chain above it.
	# The target already starts at the animated hand, so the solve takes over within the first 15%.
	var ik_weight := smoothstep(0.0, 0.15, _weight)
	_set_blended(skeleton, _upper, upper.basis, upper_basis, ik_weight)
	_set_blended(skeleton, _lower, lower.basis, lower_basis, ik_weight)
	_set_blended(skeleton, _hand, hand.basis, hand_basis, ik_weight)
	for bone in _fingers:
		var rest := skeleton.get_bone_rest(bone).basis.get_rotation_quaternion()
		var now := skeleton.get_bone_pose_rotation(bone)
		skeleton.set_bone_pose_rotation(bone, now.slerp(rest, FINGER_OPEN * _weight))

	# Gaze: turn neck + head so the face points at the (blended) hand.
	if _neck < 0 or _head < 0:
		return
	var hand_now := skeleton.get_bone_global_pose(_hand).origin
	var head := skeleton.get_bone_global_pose(_head)
	var look := (hand_now - head.origin).normalized()
	var gaze := Quaternion(forward, look)
	var neck := skeleton.get_bone_global_pose(_neck)
	var neck_turn := Quaternion.IDENTITY.slerp(gaze, NECK_SHARE * _weight)
	skeleton.set_bone_global_pose(_neck, Transform3D(Basis(neck_turn) * neck.basis, neck.origin))
	# The head already carries the neck's turn; top it up to the full gaze.
	var head_total := Quaternion.IDENTITY.slerp(gaze, _weight)
	var head_now := skeleton.get_bone_global_pose(_head)
	skeleton.set_bone_global_pose(_head, Transform3D(Basis(head_total * neck_turn.inverse()) * head_now.basis, head_now.origin))


## Rotates a bone (keeping where its parent chain put it) from its animated basis toward
## `solved` by `weight`.
func _set_blended(skeleton: Skeleton3D, bone: int, animated: Basis, solved: Basis, weight: float) -> void:
	var scale := animated.get_scale()
	var q := animated.get_rotation_quaternion().slerp(solved.get_rotation_quaternion(), weight)
	var origin := skeleton.get_bone_global_pose(bone).origin
	skeleton.set_bone_global_pose(bone, Transform3D(Basis(q).scaled_local(scale), origin))
