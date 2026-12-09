class_name HeroSkin
extends Node3D
## Visual model + animation for the hero. States talk to this API only, so swapping the
## placeholder mannequin for the real hero model later touches nothing else.
## Animations: Quaternius Universal Animation Library 1 + 2 (CC0), both retargeted at import onto
## Godot's SkeletonProfileHumanoid via bone maps, so any humanoid clip plays on any humanoid model.
## Godot's glTF importer strips the "_Loop" suffix from clip names and sets those clips to loop.

const IDLE := &"Idle"
const WALK := &"Walk"
const JOG := &"Jog_Fwd"
const SPRINT := &"Sprint"
const CROUCH_IDLE := &"Crouch_Idle"
const CROUCH_MOVE := &"Crouch_Fwd"
const JUMP_START := &"Jump_Start"
const JUMP_LOOP := &"Jump"
const JUMP_LAND := &"Jump_Land"
const DANCE := &"Dance"
const DEATH := &"Death01"
const SLIDE_START := &"ual2/Slide_Start"
const SLIDE_LOOP := &"ual2/Slide"
const CLIMB := &"ual2/ClimbUp_1m"
const HIT := &"ual2/Hit_Knockback"
const GUN_AIM_DOWN := &"Pistol_Aim_Down"
const GUN_AIM := &"Pistol_Aim_Neutral"
const GUN_AIM_UP := &"Pistol_Aim_Up"
const GUN_SHOOT := &"Pistol_Shoot"
const GET_UP := &"ual2/LayToIdle"
const FIST_PUMP := &"ual2/Yes"

const UAL2_LIBRARY: AnimationLibrary = preload("res://assets/models/characters/animations/ual2_animations.glb")

@export var blend_time := 0.18
@export_group("Playback speed references (m/s at which each cycle plays at 1x)")
@export var walk_reference_speed := 1.8
@export var jog_reference_speed := 5.0
@export var sprint_reference_speed := 7.5
@export var crouch_reference_speed := 2.2
@export_group("Juice")
## Squash spring: stiffness and damping (lower damping = more wobble after a landing).
@export var squash_stiffness := 260.0
@export var squash_damping := 16.0
## Max sideways lean into turns (radians).
@export var max_lean := 0.3

## Locomotion speed bands (m/s). Each switch has a little hysteresis so the clips don't
## flicker when speed hovers on a boundary.
const IDLE_BELOW := 0.3
const WALK_BELOW := 3.6
const JOG_BELOW := 6.6
const HYSTERESIS := 0.35

var _player: AnimationPlayer
var _current: StringName
## While > 0, locomotion updates don't override a one-shot (e.g. the landing).
var _hold_time := 0.0
## One-shot clip to continue into when the current one finishes (e.g. slide start -> slide loop).
var _queued: StringName = &""
var _start_clip: StringName = IDLE
## Gun mode: an AnimationTree layering an aim pose on the upper body over walking legs.
var _gun_tree: AnimationTree
var _right_hand: BoneAttachment3D
var _hand_rig: HandLookRig
var _squash := 0.0
var _squash_velocity := 0.0
var _lean := 0.0
var _lean_target := 0.0


func _ready() -> void:
	_player = find_child("AnimationPlayer", true, false) as AnimationPlayer
	assert(_player, "HeroSkin needs an AnimationPlayer inside the model")
	if not _player.has_animation_library(&"ual2"):
		_player.add_animation_library(&"ual2", UAL2_LIBRARY)
	_play(_start_clip, 0.0)


func _process(delta: float) -> void:
	_hold_time = maxf(_hold_time - delta, 0.0)
	if _queued != &"" and not _player.is_playing():
		_play(_queued, 0.1)
		_queued = &""
	# Squash & stretch: a damped spring back to 1, volume roughly preserved.
	_squash_velocity += (-squash_stiffness * _squash - squash_damping * _squash_velocity) * delta
	_squash += _squash_velocity * delta
	var wide := 1.0 + _squash * 0.55
	scale = Vector3(wide, 1.0 - _squash, wide)
	# Lean into turns.
	_lean = lerpf(_lean, _lean_target, 1.0 - exp(-10.0 * delta))
	_lean_target = move_toward(_lean_target, 0.0, delta * 1.5)
	rotation.z = _lean


## Kick the squash spring: positive squashes (landing), negative stretches (take-off).
func squash(amount: float) -> void:
	_squash = clampf(amount, -0.35, 0.35)
	_squash_velocity = 0.0


## Lean sideways (radians, + = toward the character's left). Decays unless refreshed.
func set_lean(angle: float) -> void:
	_lean_target = clampf(angle, -max_lean, max_lean)


func update_locomotion(speed: float) -> void:
	if _hold_time > 0.0 and speed < 0.5:
		return
	# Bands shift toward the clip already playing, so hovering speeds don't flicker.
	var idle_below := IDLE_BELOW + (HYSTERESIS * 0.5 if _current == IDLE else 0.0)
	var walk_below := WALK_BELOW + (HYSTERESIS if _current == WALK else -HYSTERESIS if _current == JOG else 0.0)
	var jog_below := JOG_BELOW + (HYSTERESIS if _current == JOG else -HYSTERESIS if _current == SPRINT else 0.0)
	if speed < idle_below:
		_play(IDLE)
	elif speed < walk_below:
		_play(WALK, blend_time, speed / walk_reference_speed)
	elif speed < jog_below:
		_play(JOG, blend_time, speed / jog_reference_speed)
	else:
		_play(SPRINT, blend_time, speed / sprint_reference_speed)


func update_crouch(speed: float) -> void:
	if speed < 0.3:
		_play(CROUCH_IDLE)
	else:
		_play(CROUCH_MOVE, blend_time, speed / crouch_reference_speed)


func update_air(vertical_speed: float) -> void:
	if _current == JUMP_START and _player.is_playing() and vertical_speed > 0.0:
		return
	_play(JUMP_LOOP, 0.2)


func play_jump() -> void:
	_hold_time = 0.0
	_play(JUMP_START, 0.06, 1.3, true)


func play_fall() -> void:
	_play(JUMP_LOOP, 0.25)


func play_land(impact_speed: float) -> void:
	if impact_speed > 7.0:
		_play(JUMP_LAND, 0.05, 1.4, true)
		_hold_time = 0.18


func play_slide() -> void:
	_play(SLIDE_START, 0.08, 1.4, true)
	_queued = SLIDE_LOOP


func end_slide() -> void:
	_queued = &""


## Plays the climb-up clip stretched to the scripted mantle duration.
func play_mantle(duration: float) -> void:
	var length := _player.get_animation(CLIMB).length
	_play(CLIMB, 0.06, length / maxf(duration, 0.05), true)


func play_hit() -> void:
	_play(HIT, 0.05, 1.3, true)
	_hold_time = 0.35


func play_death() -> void:
	_queued = &""
	_play(DEATH, 0.1, 1.0, true)


func play_emote() -> void:
	_play(DANCE, 0.25)


# --- Gun mode (on-rails shooter) ------------------------------------------------------------

## Upper-body aim over lower-body locomotion. While on, the AnimationTree drives the skeleton
## and the regular play_* / update_* calls have no visible effect.
func set_gun_mode(enabled: bool) -> void:
	if enabled and _gun_tree == null:
		_gun_tree = _build_gun_tree()
	if _gun_tree:
		_gun_tree.active = enabled
	if not enabled:
		_current = &""
		_play(IDLE, 0.2)


## speed: m/s of the legs; aim_pitch: -1 (down) .. 1 (up).
func set_gun_motion(speed: float, aim_pitch: float) -> void:
	_gun_tree.set(&"parameters/legs/blend_position", speed)
	_gun_tree.set(&"parameters/aim/blend_position", clampf(aim_pitch, -1.0, 1.0))


func play_gun_shot() -> void:
	_gun_tree.set(&"parameters/shot/request", AnimationNodeOneShot.ONE_SHOT_REQUEST_FIRE)


## Node that follows the right hand bone (weapon mount point).
func right_hand() -> Node3D:
	if _right_hand == null:
		_right_hand = attach_to_bone(&"RightHand")
	return _right_hand


## New node that follows a humanoid bone (Head, RightHand, ...), for props like helmets.
func attach_to_bone(bone: StringName) -> BoneAttachment3D:
	var attachment := BoneAttachment3D.new()
	_skeleton().add_child(attachment)
	attachment.bone_name = bone
	return attachment


## Plays any clip by name (cutscenes, NPC poses). Library clips use "ual2/Name".
## Safe to call before the skin enters the tree (applied on _ready).
func play_clip(anim: StringName, blend := blend_time) -> void:
	if _player == null:
		_start_clip = anim
		return
	_queued = &""
	_play(anim, blend)


## Lying flat, about to get up (the first frame of the get-up clip, held).
func pose_lying() -> void:
	_queued = &""
	_play(GET_UP, 0.0, 0.0, true)


## Rolls over and stands up from pose_lying(). Returns the clip duration.
func play_get_up(speed := 1.0) -> float:
	_queued = IDLE
	_play(GET_UP, 0.15, speed, true)
	return _player.get_animation(GET_UP).length / speed


## "Looks at his own hand": IK lifts the right hand in front of the face, palm turned in,
## and the head tilts to study it. 0 = off, 1 = full pose; tween it for a smooth raise.
## Layered over whatever clip is playing (use Idle underneath).
func set_hand_look(weight: float) -> void:
	if _hand_rig == null:
		if weight <= 0.0:
			return
		_hand_rig = HandLookRig.new()
		_hand_rig.build(_skeleton(), self)
	_hand_rig.set_weight(weight)


## Small wrist turn while looking (the hand is studied from both sides). -1..1.
func set_hand_turn(amount: float) -> void:
	if _hand_rig:
		_hand_rig.hand_turn = amount


## Recolours the whole body (NPCs reuse the mannequin with a different look).
func set_tint(color: Color) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.55
	for node in find_children("*", "MeshInstance3D", true, false):
		(node as MeshInstance3D).material_override = material


func _build_gun_tree() -> AnimationTree:
	var legs := AnimationNodeBlendSpace1D.new()
	legs.min_space = 0.0
	legs.max_space = 6.0
	for point: Array in [[IDLE, 0.0], [WALK, walk_reference_speed], [JOG, jog_reference_speed]]:
		legs.add_blend_point(_clip(point[0]), point[1])
	var aim := AnimationNodeBlendSpace1D.new()
	aim.min_space = -1.0
	aim.max_space = 1.0
	for point: Array in [[GUN_AIM_DOWN, -1.0], [GUN_AIM, 0.0], [GUN_AIM_UP, 1.0]]:
		aim.add_blend_point(_clip(point[0]), point[1])

	var upper_body := _upper_body_tracks()
	var mix := AnimationNodeBlend2.new()
	var shot := AnimationNodeOneShot.new()
	shot.fadein_time = 0.03
	shot.fadeout_time = 0.12
	for filtered: AnimationNode in [mix, shot]:
		filtered.filter_enabled = true
		for track in upper_body:
			filtered.set_filter_path(track, true)

	var graph := AnimationNodeBlendTree.new()
	graph.add_node(&"legs", legs)
	graph.add_node(&"aim", aim)
	graph.add_node(&"mix", mix)
	graph.add_node(&"shoot_clip", _clip(GUN_SHOOT))
	graph.add_node(&"shot", shot)
	graph.connect_node(&"mix", 0, &"legs")
	graph.connect_node(&"mix", 1, &"aim")
	graph.connect_node(&"shot", 0, &"mix")
	graph.connect_node(&"shot", 1, &"shoot_clip")
	graph.connect_node(&"output", 0, &"shot")

	var tree := AnimationTree.new()
	tree.tree_root = graph
	# Same root as the AnimationPlayer so "%GeneralSkeleton:..." tracks resolve.
	var model_root := _player.get_node(_player.root_node)
	model_root.add_child(tree)
	tree.anim_player = tree.get_path_to(_player)
	tree.set(&"parameters/mix/blend_amount", 1.0)
	return tree


func _skeleton() -> Skeleton3D:
	return find_child("GeneralSkeleton", true, false) as Skeleton3D


func _clip(anim: StringName) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = anim
	return node


func _upper_body_tracks() -> Array[NodePath]:
	var bones: Array[String] = ["Spine", "Chest", "UpperChest", "Neck", "Head"]
	for side in ["Left", "Right"]:
		for part in ["Shoulder", "UpperArm", "LowerArm", "Hand"]:
			bones.append(side + part)
		for finger in ["Thumb", "Index", "Middle", "Ring", "Little"]:
			for joint in (["Metacarpal", "Proximal", "Distal"] if finger == "Thumb" else ["Proximal", "Intermediate", "Distal"]):
				bones.append(side + finger + joint)
	var tracks: Array[NodePath] = []
	for bone in bones:
		tracks.append(NodePath("%GeneralSkeleton:" + bone))
	return tracks


func _play(anim: StringName, blend := blend_time, speed := 1.0, restart := false) -> void:
	_player.speed_scale = speed
	if anim == _current and not restart:
		return
	_current = anim
	_player.play(anim, blend)
	if restart:
		_player.seek(0.0, true)
