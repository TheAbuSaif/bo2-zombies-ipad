class_name MixamoRigAdapter
extends Node
## Drop-in Mixamo Skeleton3D + AnimationTree adapter for ZombieAgent.
## Uses ResourceLoader.exists() (iOS .pck safe) and caches loaded character/clips
## statically so all 24 pooled zombies share one copy in memory.
## Falls back cleanly to the articulated placeholder rig when Mixamo files are absent.

const MIXAMO_DIR: String = "res://modes/zombies/enemies/assets/mixamo/"
const CLIP_NAMES: Array[StringName] = [
	&"walk",
	&"shamble",
	&"run",
	&"crawl",
	&"swipe",
	&"barricade_tear",
	&"death",
]
const LOOPING_CLIPS: Array[StringName] = [
	&"walk",
	&"shamble",
	&"run",
	&"crawl",
	&"barricade_tear",
]
const CHAR_EXTENSIONS: Array[String] = [".glb", ".fbx"]
const CLIP_EXTENSIONS: Array[String] = [".glb", ".fbx", ".res", ".tres"]

static var _cache_checked: bool = false
static var _cached_char_scene: PackedScene = null
static var _cached_anim_lib: AnimationLibrary = null

var has_mixamo_rig: bool = false

var _visual_rig: Node3D = null
var _base_rig_pos: Vector3 = Vector3.ZERO
var _anim_tree: AnimationTree = null
var _state_playback: AnimationNodeStateMachinePlayback = null
var _available_clips: Dictionary = {}
var _current_state: StringName = &"walk"
var _anim_phase: float = 0.0

# Placeholder rig fallback references.
var _head_anchor: Node3D = null
var _torso_anchor: Node3D = null
var _limb_anchor: Node3D = null
var _arm_l: Node3D = null
var _arm_r: Node3D = null
var _leg_l: Node3D = null
var _leg_r: Node3D = null
var _base_head_pos: Vector3 = Vector3(0.0, 1.56, 0.0)
var _base_torso_pos: Vector3 = Vector3(0.0, 1.06, 0.0)
var _base_limb_pos: Vector3 = Vector3(0.0, 0.38, 0.0)


func setup(
		visual_rig: Node3D,
		head_hb: HitboxComponent,
		torso_hb: HitboxComponent,
		limb_hb: HitboxComponent
) -> void:
	_visual_rig = visual_rig
	if _visual_rig != null:
		_base_rig_pos = _visual_rig.position
		_head_anchor = _visual_rig.get_node_or_null("HeadAnchor") as Node3D
		_torso_anchor = _visual_rig.get_node_or_null("TorsoAnchor") as Node3D
		_limb_anchor = _visual_rig.get_node_or_null("LimbAnchor") as Node3D
		if _head_anchor != null:
			_base_head_pos = _head_anchor.position
		if _torso_anchor != null:
			_base_torso_pos = _torso_anchor.position
			_arm_l = _torso_anchor.get_node_or_null("ArmL") as Node3D
			_arm_r = _torso_anchor.get_node_or_null("ArmR") as Node3D
		if _limb_anchor != null:
			_base_limb_pos = _limb_anchor.position
			_leg_l = _limb_anchor.get_node_or_null("LegL") as Node3D
			_leg_r = _limb_anchor.get_node_or_null("LegR") as Node3D

	_ensure_cache_loaded()
	if _cached_char_scene != null and _visual_rig != null:
		_bind_mixamo_rig(head_hb, torso_hb, limb_hb)


static func _ensure_cache_loaded() -> void:
	if _cache_checked:
		return
	_cache_checked = true

	var char_path: String = ""
	for ext: String in CHAR_EXTENSIONS:
		var candidate: String = MIXAMO_DIR + "zombie_character" + ext
		if ResourceLoader.exists(candidate):
			char_path = candidate
			break

	if char_path.is_empty():
		return

	var loaded_res: Resource = ResourceLoader.load(char_path)
	if not (loaded_res is PackedScene):
		return
	_cached_char_scene = loaded_res as PackedScene

	var lib := AnimationLibrary.new()

	# First check any animations embedded inside zombie_character itself.
	var temp_instance: Node = _cached_char_scene.instantiate()
	if temp_instance != null:
		var embedded_ap: AnimationPlayer = _find_node_of_type(temp_instance, "AnimationPlayer") as AnimationPlayer
		if embedded_ap != null:
			for anim_name: StringName in embedded_ap.get_animation_list():
				var normalized: StringName = _normalize_clip_name(String(anim_name))
				if CLIP_NAMES.has(normalized) and not lib.has_animation(normalized):
					var anim: Animation = embedded_ap.get_animation(anim_name)
					if anim != null:
						var dup: Animation = anim.duplicate() as Animation
						if LOOPING_CLIPS.has(normalized):
							dup.loop_mode = Animation.LOOP_LINEAR
						else:
							dup.loop_mode = Animation.LOOP_NONE
						lib.add_animation(normalized, dup)
		temp_instance.queue_free()

	# Then load standalone clip files (overriding embedded clips of the same name).
	for clip_name: StringName in CLIP_NAMES:
		for ext: String in CLIP_EXTENSIONS:
			var clip_path: String = MIXAMO_DIR + String(clip_name) + ext
			if not ResourceLoader.exists(clip_path):
				continue
			var clip_res: Resource = ResourceLoader.load(clip_path)
			var anim: Animation = _extract_animation(clip_res)
			if anim != null:
				var dup: Animation = anim.duplicate() as Animation
				if LOOPING_CLIPS.has(clip_name):
					dup.loop_mode = Animation.LOOP_LINEAR
				else:
					dup.loop_mode = Animation.LOOP_NONE
				if lib.has_animation(clip_name):
					lib.remove_animation(clip_name)
				lib.add_animation(clip_name, dup)
				break

	_cached_anim_lib = lib


static func _extract_animation(res: Resource) -> Animation:
	if res is Animation:
		return res as Animation
	if res is PackedScene:
		var inst: Node = (res as PackedScene).instantiate()
		if inst == null:
			return null
		var result: Animation = null
		var ap: AnimationPlayer = _find_node_of_type(inst, "AnimationPlayer") as AnimationPlayer
		if ap != null:
			var list: PackedStringArray = ap.get_animation_list()
			for n: String in list:
				if n != "RESET":
					result = ap.get_animation(n)
					break
		inst.queue_free()
		return result
	return null


static func _normalize_clip_name(raw_name: String) -> StringName:
	var lower: String = raw_name.to_lower().strip_edges()
	lower = lower.replace("mixamo_com", "").strip_edges()
	if lower.contains("barricade") or lower.contains("tear"):
		return &"barricade_tear"
	if lower.contains("shamble") or lower.contains("jog"):
		return &"shamble"
	if lower.contains("crawl"):
		return &"crawl"
	if lower.contains("run") or lower.contains("sprint"):
		return &"run"
	if lower.contains("swipe") or lower.contains("attack"):
		return &"swipe"
	if lower.contains("death") or lower.contains("die"):
		return &"death"
	if lower.contains("walk"):
		return &"walk"
	return StringName(lower)


static func _find_node_of_type(root: Node, type_name: String) -> Node:
	if root.is_class(type_name):
		return root
	for child: Node in root.get_children():
		var found: Node = _find_node_of_type(child, type_name)
		if found != null:
			return found
	return null


func _bind_mixamo_rig(
		head_hb: HitboxComponent,
		torso_hb: HitboxComponent,
		limb_hb: HitboxComponent
) -> void:
	var char_inst: Node = _cached_char_scene.instantiate()
	if char_inst == null:
		return
	char_inst.name = "MixamoCharacter"
	_visual_rig.add_child(char_inst)

	# Hide placeholder mesh visuals (keep anchor hierarchy intact for fallback safety).
	for child: Node in [_head_anchor, _torso_anchor, _limb_anchor]:
		if child == null:
			continue
		for sub: Node in child.get_children():
			if sub is MeshInstance3D:
				(sub as MeshInstance3D).visible = false

	# Attach BoneAttachment3D hitboxes by case-insensitive suffix match.
	var skeleton: Skeleton3D = _find_node_of_type(char_inst, "Skeleton3D") as Skeleton3D
	if skeleton != null:
		_attach_hitbox_to_bone(skeleton, head_hb, ["head", "neck"], Vector3.ZERO)
		_attach_hitbox_to_bone(skeleton, torso_hb, ["spine2", "spine1", "upperchest", "chest", "spine"], Vector3.ZERO)
		_attach_hitbox_to_bone(skeleton, limb_hb, ["hips", "pelvis", "leftupleg", "rightupleg"], Vector3(0.0, -0.45, 0.0))

	# Wire AnimationPlayer + AnimationTree state machine.
	if _cached_anim_lib != null and _cached_anim_lib.get_animation_list().size() > 0:
		var ap: AnimationPlayer = _find_node_of_type(char_inst, "AnimationPlayer") as AnimationPlayer
		if ap == null:
			ap = AnimationPlayer.new()
			ap.name = "MixamoAnimPlayer"
			char_inst.add_child(ap)
		if ap.has_animation_library(&"mixamo"):
			ap.remove_animation_library(&"mixamo")
		ap.add_animation_library(&"mixamo", _cached_anim_lib)

		var fallback_clip: StringName = _cached_anim_lib.get_animation_list()[0]
		if _cached_anim_lib.has_animation(&"walk"):
			fallback_clip = &"walk"

		var sm := AnimationNodeStateMachine.new()
		_available_clips.clear()
		for clip_name: StringName in CLIP_NAMES:
			var target_clip: StringName = clip_name if _cached_anim_lib.has_animation(clip_name) else fallback_clip
			var anim_node := AnimationNodeAnimation.new()
			anim_node.animation = StringName("mixamo/" + String(target_clip))
			sm.add_node(clip_name, anim_node)
			_available_clips[clip_name] = true

		# Connect transitions from Start and between states so travel() is always valid.
		var start_tr := AnimationNodeStateMachineTransition.new()
		start_tr.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
		sm.add_transition(&"Start", &"walk", start_tr)
		for from_clip: StringName in CLIP_NAMES:
			if from_clip == &"death":
				continue
			for to_clip: StringName in CLIP_NAMES:
				if from_clip == to_clip:
					continue
				var tr := AnimationNodeStateMachineTransition.new()
				tr.xfade_time = 0.08 if (to_clip == &"swipe" or to_clip == &"death") else 0.14
				sm.add_transition(from_clip, to_clip, tr)

		_anim_tree = AnimationTree.new()
		_anim_tree.name = "MixamoAnimTree"
		_anim_tree.tree_root = sm
		_anim_tree.anim_player = _anim_tree.get_path_to(ap)
		char_inst.add_child(_anim_tree)
		_anim_tree.active = true
		_state_playback = _anim_tree.get("parameters/playback") as AnimationNodeStateMachinePlayback

	has_mixamo_rig = true


func _attach_hitbox_to_bone(
		skeleton: Skeleton3D,
		hitbox: HitboxComponent,
		candidates: Array[String],
		local_offset: Vector3
) -> void:
	if hitbox == null:
		return
	var bone_idx: int = _find_bone_by_suffix(skeleton, candidates)
	if bone_idx < 0:
		return
	var attachment := BoneAttachment3D.new()
	attachment.name = String(hitbox.name) + "_BoneAttach"
	attachment.bone_idx = bone_idx
	skeleton.add_child(attachment)
	hitbox.reparent(attachment, false)
	hitbox.transform = Transform3D(Basis.IDENTITY, local_offset)


func _find_bone_by_suffix(skeleton: Skeleton3D, candidates: Array[String]) -> int:
	var count: int = skeleton.get_bone_count()
	for cand: String in candidates:
		for i: int in count:
			var raw: String = skeleton.get_bone_name(i).to_lower()
			var clean: String = raw
			var colon_idx: int = clean.rfind(":")
			if colon_idx >= 0:
				clean = clean.substr(colon_idx + 1)
			if clean.begins_with("mixamorig_"):
				clean = clean.substr(10)
			if clean == cand or clean.ends_with("_" + cand):
				return i
	return -1


func play_state(state_name: StringName) -> void:
	_current_state = state_name
	if has_mixamo_rig and _state_playback != null and _available_clips.has(state_name):
		_state_playback.travel(state_name)


func reset_pose() -> void:
	_anim_phase = randf() * TAU
	_current_state = &"walk"
	if _visual_rig != null:
		_visual_rig.position = _base_rig_pos
		_visual_rig.rotation = Vector3.ZERO
	if _head_anchor != null:
		_head_anchor.position = _base_head_pos
	if _torso_anchor != null:
		_torso_anchor.position = _base_torso_pos
		_torso_anchor.rotation = Vector3.ZERO
	if _limb_anchor != null:
		_limb_anchor.position = _base_limb_pos
	if _arm_l != null:
		_arm_l.rotation = Vector3(deg_to_rad(8.0), 0.0, 0.0)
	if _arm_r != null:
		_arm_r.rotation = Vector3(deg_to_rad(8.0), 0.0, 0.0)
	if _leg_l != null:
		_leg_l.rotation = Vector3.ZERO
	if _leg_r != null:
		_leg_r.rotation = Vector3.ZERO
	if has_mixamo_rig and _state_playback != null:
		_state_playback.start(&"walk")


func apply_hit_flinch() -> void:
	if not has_mixamo_rig and _visual_rig != null and _current_state != &"dead":
		_visual_rig.rotation.x += deg_to_rad(6.0)


func update_pose(delta: float, move_speed: float) -> void:
	if has_mixamo_rig or _visual_rig == null:
		return

	match _current_state:
		&"walk", &"shamble", &"run":
			_anim_phase += delta * (2.6 + move_speed * 1.45)
			var bob_y: float = absf(sin(_anim_phase)) * (0.045 if _current_state == &"walk" else 0.075)
			var sway_z: float = sin(_anim_phase * 0.5) * deg_to_rad(3.5 + minf(move_speed, 5.2))
			var lean_x: float = deg_to_rad(-4.0 - minf(move_speed * 2.1, 13.0))
			_visual_rig.position = _base_rig_pos + Vector3(0.0, bob_y, 0.0)
			_visual_rig.rotation = Vector3(lean_x, 0.0, sway_z)
			var stride: float = sin(_anim_phase * 0.5) * deg_to_rad(18.0 + minf(move_speed * 3.0, 14.0))
			if _leg_l != null:
				_leg_l.rotation.x = stride
			if _leg_r != null:
				_leg_r.rotation.x = -stride
			if _arm_l != null:
				_arm_l.rotation.x = deg_to_rad(10.0) - stride * 0.35
			if _arm_r != null:
				_arm_r.rotation.x = deg_to_rad(10.0) + stride * 0.35

		&"barricade_tear":
			_anim_phase += delta * 6.8
			var reach_l: float = sin(_anim_phase)
			var reach_r: float = sin(_anim_phase + PI)
			_visual_rig.position = _base_rig_pos + Vector3(0.0, absf(sin(_anim_phase * 0.5)) * 0.03, 0.0)
			_visual_rig.rotation = Vector3(deg_to_rad(-10.0), 0.0, sin(_anim_phase * 0.5) * deg_to_rad(4.0))
			if _arm_l != null:
				_arm_l.rotation.x = deg_to_rad(18.0 + reach_l * 24.0)
			if _arm_r != null:
				_arm_r.rotation.x = deg_to_rad(18.0 + reach_r * 24.0)

		&"crawl":
			_anim_phase += delta * 3.8
			_visual_rig.position = _base_rig_pos
			_visual_rig.rotation = Vector3(0.0, sin(_anim_phase) * deg_to_rad(5.0), 0.0)
			if _head_anchor != null:
				_head_anchor.position = Vector3(0.0, 0.50, -0.34)
			if _torso_anchor != null:
				_torso_anchor.position = Vector3(0.0, 0.42, 0.0)
				_torso_anchor.rotation = Vector3(deg_to_rad(-72.0), 0.0, 0.0)
			if _limb_anchor != null:
				_limb_anchor.position = Vector3(0.0, 0.24, 0.34)
			if _arm_l != null:
				_arm_l.rotation.x = deg_to_rad(18.0 + sin(_anim_phase) * 26.0)
			if _arm_r != null:
				_arm_r.rotation.x = deg_to_rad(18.0 - sin(_anim_phase) * 26.0)

		&"swipe":
			_anim_phase += delta * 10.5
			var lunge: float = sin(_anim_phase)
			_visual_rig.rotation.x = deg_to_rad(-18.0 * maxf(lunge, 0.0))
			if _arm_r != null:
				_arm_r.rotation.x = deg_to_rad(-28.0 * lunge)

		&"dead":
			_visual_rig.rotation.x = lerpf(_visual_rig.rotation.x, deg_to_rad(86.0), clampf(delta * 8.0, 0.0, 1.0))
			_visual_rig.position.y = lerpf(_visual_rig.position.y, -0.35, clampf(delta * 5.0, 0.0, 1.0))
