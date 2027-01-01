class_name MixamoRigAdapter
extends Node
## Drop-in Mixamo Skeleton3D + AnimationTree adapter for ZombieAgent.
## Uses ResourceLoader.exists() (iOS .pck safe) and caches loaded character/clips
## statically so all 24 pooled zombies share one copy in memory.
## Falls back cleanly to the articulated placeholder rig when Mixamo files are absent.

const MIXAMO_DIR: String = "res://modes/zombies/enemies/assets/mixamo/"
const CHARACTER_STEMS: Array[String] = [
	"zombie_character",
	"zombie_character_2",
	"zombie_character_3",
	"zombie_character_4",
	"zombie_character_5",
	"zombie_character_6",
	"zombie_character_7",
	"zombie_character_8",
]
const CLIP_NAMES: Array[StringName] = [
	&"walk",
	&"shamble",
	&"run",
	&"crawl",
	&"swipe",
	&"barricade_tear",
	&"death",
]
const STANDING_DEATH_CANDIDATES: Array[StringName] = [
	&"death",
	&"death_2",
	&"death_3",
	&"death_4",
	&"death_headshot",
]
const CRAWLER_DEATH_CANDIDATES: Array[StringName] = [
	&"crawl_death",
	&"crawl_death_2",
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
static var _cached_variants: Array[Dictionary] = []
static var _shared_eye_mesh: SphereMesh = null
static var _shared_eye_mat: StandardMaterial3D = null

var has_mixamo_rig: bool = false
var variant_index: int = 0

var _visual_rig: Node3D = null
var _base_rig_pos: Vector3 = Vector3.ZERO
var _anim_tree: AnimationTree = null
var _state_playback: AnimationNodeStateMachinePlayback = null
var _available_clips: Dictionary = {}
var _standing_death_clips: Array[StringName] = []
var _crawler_death_clips: Array[StringName] = []
var _current_state: StringName = &"walk"
var _anim_phase: float = 0.0
var _crawler_slump_active: bool = false
var _crawler_slump_t: float = 0.0
var _crawler_slump_roll: float = 0.0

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
	if not _cached_variants.is_empty() and _visual_rig != null:
		var slot_idx: int = get_parent().get_index() if get_parent() != null else 0
		variant_index = posmod(slot_idx, _cached_variants.size())
		_bind_mixamo_rig(_cached_variants[variant_index], head_hb, torso_hb, limb_hb)


static func get_variant_count() -> int:
	_ensure_cache_loaded()
	return _cached_variants.size()


static func _ensure_eye_resources() -> void:
	if _shared_eye_mesh == null:
		_shared_eye_mesh = SphereMesh.new()
		_shared_eye_mesh.radius = 0.015
		_shared_eye_mesh.height = 0.030
		_shared_eye_mesh.radial_segments = 6
		_shared_eye_mesh.rings = 4
	if _shared_eye_mat == null:
		_shared_eye_mat = StandardMaterial3D.new()
		_shared_eye_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_shared_eye_mat.albedo_color = Color(1.0, 0.58, 0.08, 1.0)
		_shared_eye_mat.emission_enabled = true
		_shared_eye_mat.emission = Color(1.0, 0.52, 0.06, 1.0)
		_shared_eye_mat.emission_energy_multiplier = 4.2


static func _ensure_cache_loaded() -> void:
	if _cache_checked:
		return
	_cache_checked = true
	_cached_variants.clear()

	# Load the 7 shared raw animation clips plus any optional death/crawler-death variety clips once.
	var all_clip_names: Array[StringName] = []
	for c: StringName in CLIP_NAMES:
		all_clip_names.append(c)
	for c: StringName in STANDING_DEATH_CANDIDATES:
		if not all_clip_names.has(c):
			all_clip_names.append(c)
	for c: StringName in CRAWLER_DEATH_CANDIDATES:
		if not all_clip_names.has(c):
			all_clip_names.append(c)

	var raw_clips: Dictionary = {}
	for clip_name: StringName in all_clip_names:
		for ext: String in CLIP_EXTENSIONS:
			var clip_path: String = MIXAMO_DIR + String(clip_name) + ext
			if not ResourceLoader.exists(clip_path):
				continue
			var clip_res: Resource = ResourceLoader.load(clip_path)
			var anim: Animation = _extract_animation(clip_res)
			if anim != null:
				raw_clips[clip_name] = anim
				break

	# Auto-discover all Mixamo character meshes and build a per-variant remapped AnimationLibrary.
	for stem: String in CHARACTER_STEMS:
		var char_path: String = ""
		for ext: String in CHAR_EXTENSIONS:
			var candidate: String = MIXAMO_DIR + stem + ext
			if ResourceLoader.exists(candidate):
				char_path = candidate
				break
		if char_path.is_empty():
			continue

		var loaded_res: Resource = ResourceLoader.load(char_path)
		if not (loaded_res is PackedScene):
			continue
		var char_scene: PackedScene = loaded_res as PackedScene
		var lib := AnimationLibrary.new()

		var temp_instance: Node = char_scene.instantiate()
		var temp_skel: Skeleton3D = null
		var skel_rel_path: String = ""
		if temp_instance != null:
			temp_skel = _find_node_of_type(temp_instance, "Skeleton3D") as Skeleton3D
			if temp_skel != null:
				skel_rel_path = _get_relative_node_path(temp_instance, temp_skel)

			# First include any matching embedded clips inside the character file itself.
			var embedded_ap: AnimationPlayer = _find_node_of_type(temp_instance, "AnimationPlayer") as AnimationPlayer
			if embedded_ap != null:
				for anim_name: StringName in embedded_ap.get_animation_list():
					var normalized: StringName = _normalize_clip_name(String(anim_name))
					if CLIP_NAMES.has(normalized) and not lib.has_animation(normalized):
						var emb_anim: Animation = embedded_ap.get_animation(anim_name)
						if emb_anim != null:
							var emb_dup: Animation = emb_anim.duplicate() as Animation
							if temp_skel != null and not skel_rel_path.is_empty():
								_remap_animation_tracks(emb_dup, skel_rel_path, temp_skel)
							emb_dup.loop_mode = Animation.LOOP_LINEAR if LOOPING_CLIPS.has(normalized) else Animation.LOOP_NONE
							lib.add_animation(normalized, emb_dup)

		# Override with shared standalone Mixamo clips remapped onto this character's skeleton.
		for clip_key: Variant in raw_clips.keys():
			var clip_name: StringName = clip_key as StringName
			var src_anim: Animation = raw_clips[clip_name] as Animation
			if src_anim == null:
				continue
			var dup: Animation = src_anim.duplicate() as Animation
			if temp_skel != null and not skel_rel_path.is_empty():
				_remap_animation_tracks(dup, skel_rel_path, temp_skel)
			dup.loop_mode = Animation.LOOP_LINEAR if LOOPING_CLIPS.has(clip_name) else Animation.LOOP_NONE
			if lib.has_animation(clip_name):
				lib.remove_animation(clip_name)
			lib.add_animation(clip_name, dup)

		if temp_instance != null:
			temp_instance.queue_free()

		_cached_variants.append({
			"scene": char_scene,
			"anim_lib": lib,
			"path": char_path,
		})


static func _get_relative_node_path(ancestor: Node, target: Node) -> String:
	if ancestor == null or target == null:
		return ""
	if ancestor == target:
		return "."
	var parts: PackedStringArray = PackedStringArray()
	var curr: Node = target
	while curr != null and curr != ancestor:
		parts.append(String(curr.name))
		curr = curr.get_parent()
	if curr != ancestor:
		return ""
	parts.reverse()
	return "/".join(parts)


static func _normalize_bone_key(raw_name: String) -> String:
	var clean: String = raw_name.to_lower()
	var colon_idx: int = clean.rfind(":")
	if colon_idx >= 0:
		clean = clean.substr(colon_idx + 1)
	if clean.begins_with("mixamorig"):
		var idx: int = 9
		while idx < clean.length():
			var ch: int = clean.unicode_at(idx)
			if ch >= 48 and ch <= 57:
				idx += 1
			else:
				break
		if idx < clean.length() and clean.unicode_at(idx) == 95: # '_'
			idx += 1
		clean = clean.substr(idx)
	return clean


static func _remap_animation_tracks(anim: Animation, skel_rel_path: String, skeleton: Skeleton3D) -> void:
	if anim == null or skeleton == null or skel_rel_path.is_empty():
		return
	var bone_lookup: Dictionary = {}
	var bone_count: int = skeleton.get_bone_count()
	for i: int in bone_count:
		var exact_name: String = skeleton.get_bone_name(i)
		bone_lookup[_normalize_bone_key(exact_name)] = exact_name

	for t: int in anim.get_track_count():
		var tp: NodePath = anim.track_get_path(t)
		var sub: String = String(tp.get_concatenated_subnames())
		if sub.is_empty():
			continue
		var target_bone: String = ""
		if skeleton.find_bone(sub) >= 0:
			target_bone = sub
		else:
			var key: String = _normalize_bone_key(sub)
			if bone_lookup.has(key):
				target_bone = String(bone_lookup[key])
		if not target_bone.is_empty():
			anim.track_set_path(t, NodePath(skel_rel_path + ":" + target_bone))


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
		variant: Dictionary,
		head_hb: HitboxComponent,
		torso_hb: HitboxComponent,
		limb_hb: HitboxComponent
) -> void:
	var char_scene: PackedScene = variant.get("scene") as PackedScene
	var anim_lib: AnimationLibrary = variant.get("anim_lib") as AnimationLibrary
	if char_scene == null:
		return
	var char_inst: Node = char_scene.instantiate()
	if char_inst == null:
		return
	char_inst.name = "MixamoCharacter"
	# Mixamo characters face +Z; Godot 3D / ZombieAgent forward is -Z.
	if char_inst is Node3D:
		(char_inst as Node3D).rotation.y = PI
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
		var head_attach: BoneAttachment3D = _attach_hitbox_to_bone(skeleton, head_hb, ["head", "neck"], Vector3.ZERO)
		var torso_attach: BoneAttachment3D = _attach_hitbox_to_bone(skeleton, torso_hb, ["spine2", "spine1", "upperchest", "chest", "spine"], Vector3.ZERO)
		_attach_hitbox_to_bone(skeleton, limb_hb, ["hips", "pelvis", "leftupleg", "rightupleg"], Vector3(0.0, -0.45, 0.0))
		if head_attach != null:
			_attach_glowing_eyes(head_attach)
		if torso_attach != null and _torso_anchor != null:
			var fire_aura: Node3D = _torso_anchor.get_node_or_null("FireAura") as Node3D
			if fire_aura != null:
				fire_aura.reparent(torso_attach, false)
				fire_aura.transform = Transform3D(Basis.IDENTITY, Vector3.ZERO)

	# Wire AnimationPlayer + AnimationTree (BlendTree -> TimeScale -> output).
	if anim_lib != null and anim_lib.get_animation_list().size() > 0:
		var ap: AnimationPlayer = _find_node_of_type(char_inst, "AnimationPlayer") as AnimationPlayer
		if ap == null:
			ap = AnimationPlayer.new()
			ap.name = "MixamoAnimPlayer"
			char_inst.add_child(ap)
		ap.autoplay = ""
		ap.stop()
		ap.root_node = ap.get_path_to(char_inst)
		if ap.has_animation_library(&"mixamo"):
			ap.remove_animation_library(&"mixamo")
		ap.add_animation_library(&"mixamo", anim_lib)

		var fallback_clip: StringName = anim_lib.get_animation_list()[0]
		if anim_lib.has_animation(&"walk"):
			fallback_clip = &"walk"

		var sm := AnimationNodeStateMachine.new()
		_available_clips.clear()
		_standing_death_clips.clear()
		_crawler_death_clips.clear()
		var death_state_names: Array[StringName] = []

		for clip_name: StringName in CLIP_NAMES:
			var target_clip: StringName = clip_name if anim_lib.has_animation(clip_name) else fallback_clip
			var anim_node := AnimationNodeAnimation.new()
			anim_node.animation = StringName("mixamo/" + String(target_clip))
			sm.add_node(clip_name, anim_node)
			_available_clips[clip_name] = true
			if clip_name == &"death":
				death_state_names.append(clip_name)
				_standing_death_clips.append(clip_name)

		for d_clip: StringName in STANDING_DEATH_CANDIDATES:
			if d_clip == &"death" or not anim_lib.has_animation(d_clip):
				continue
			var d_node := AnimationNodeAnimation.new()
			d_node.animation = StringName("mixamo/" + String(d_clip))
			sm.add_node(d_clip, d_node)
			_available_clips[d_clip] = true
			_standing_death_clips.append(d_clip)
			death_state_names.append(d_clip)

		for c_clip: StringName in CRAWLER_DEATH_CANDIDATES:
			if not anim_lib.has_animation(c_clip):
				continue
			var c_node := AnimationNodeAnimation.new()
			c_node.animation = StringName("mixamo/" + String(c_clip))
			sm.add_node(c_clip, c_node)
			_available_clips[c_clip] = true
			_crawler_death_clips.append(c_clip)
			death_state_names.append(c_clip)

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
			for extra_death: StringName in death_state_names:
				if extra_death == &"death":
					continue
				var dtr := AnimationNodeStateMachineTransition.new()
				dtr.xfade_time = 0.08
				sm.add_transition(from_clip, extra_death, dtr)

		var bt := AnimationNodeBlendTree.new()
		bt.add_node(&"StateMachine", sm)
		bt.add_node(&"TimeScale", AnimationNodeTimeScale.new())
		bt.connect_node(&"TimeScale", 0, &"StateMachine")
		bt.connect_node(&"output", 0, &"TimeScale")

		# Add AnimationTree to the SceneTree BEFORE calling get_path_to().
		_anim_tree = AnimationTree.new()
		_anim_tree.name = "MixamoAnimTree"
		char_inst.add_child(_anim_tree)
		_anim_tree.tree_root = bt
		_anim_tree.anim_player = _anim_tree.get_path_to(ap)
		_anim_tree.root_node = _anim_tree.get_path_to(char_inst)
		_anim_tree.active = true
		_anim_tree.set("parameters/TimeScale/scale", 1.0)
		_state_playback = _anim_tree.get("parameters/StateMachine/playback") as AnimationNodeStateMachinePlayback
		if _state_playback != null:
			_state_playback.start(&"walk", true)

	has_mixamo_rig = true


func _attach_glowing_eyes(head_attach: BoneAttachment3D) -> void:
	_ensure_eye_resources()
	for side: int in [-1, 1]:
		var eye := MeshInstance3D.new()
		eye.name = "EyeGlowL" if side < 0 else "EyeGlowR"
		eye.mesh = _shared_eye_mesh
		eye.material_override = _shared_eye_mat
		eye.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		eye.position = Vector3(float(side) * 0.032, 0.088, 0.095)
		head_attach.add_child(eye)


func _attach_hitbox_to_bone(
		skeleton: Skeleton3D,
		hitbox: HitboxComponent,
		candidates: Array[String],
		local_offset: Vector3
) -> BoneAttachment3D:
	if hitbox == null:
		return null
	var bone_idx: int = _find_bone_by_suffix(skeleton, candidates)
	if bone_idx < 0:
		return null
	var attachment := BoneAttachment3D.new()
	attachment.name = String(hitbox.name) + "_BoneAttach"
	attachment.bone_idx = bone_idx
	skeleton.add_child(attachment)
	hitbox.reparent(attachment, false)
	hitbox.transform = Transform3D(Basis.IDENTITY, local_offset)
	return attachment


func _find_bone_by_suffix(skeleton: Skeleton3D, candidates: Array[String]) -> int:
	var count: int = skeleton.get_bone_count()
	for cand: String in candidates:
		for i: int in count:
			var clean: String = _normalize_bone_key(skeleton.get_bone_name(i))
			if clean == cand or clean.ends_with("_" + cand):
				return i
	return -1


func _get_time_scale_for_state(state_name: StringName) -> float:
	if state_name == &"swipe":
		return 2.2
	if state_name == &"barricade_tear":
		return 1.35
	if state_name == &"run":
		return 1.15
	if String(state_name).begins_with("death"):
		return randf_range(1.75, 2.25)
	if String(state_name).begins_with("crawl_death"):
		return randf_range(1.25, 1.55)
	return 1.0


func play_death(is_crawler: bool, is_headshot: bool = false) -> void:
	if not has_mixamo_rig or _anim_tree == null or _state_playback == null:
		_current_state = &"dead"
		return

	if is_crawler:
		if not _crawler_death_clips.is_empty():
			var c_clip: StringName = _crawler_death_clips[randi() % _crawler_death_clips.size()]
			_current_state = c_clip
			_crawler_slump_active = false
			_anim_tree.set("parameters/TimeScale/scale", _get_time_scale_for_state(c_clip))
			_state_playback.start(c_clip, true)
		else:
			# Never snap a prone crawler up into a standing death clip!
			# Smoothly decelerate crawl and slump flat on the ground.
			_current_state = &"dead"
			_crawler_slump_active = true
			_crawler_slump_t = 0.0
			_crawler_slump_roll = deg_to_rad(randf_range(-16.0, 16.0))
			_anim_tree.set("parameters/TimeScale/scale", 0.55)
		return

	var target_clip: StringName = &"death"
	if is_headshot and _available_clips.has(&"death_headshot"):
		target_clip = &"death_headshot"
	elif not _standing_death_clips.is_empty():
		target_clip = _standing_death_clips[randi() % _standing_death_clips.size()]

	_crawler_slump_active = false
	_current_state = target_clip
	_anim_tree.set("parameters/TimeScale/scale", _get_time_scale_for_state(target_clip))
	_state_playback.start(target_clip, true)


func play_state(state_name: StringName) -> void:
	_current_state = state_name
	if has_mixamo_rig and _anim_tree != null and _state_playback != null and _available_clips.has(state_name):
		_anim_tree.set("parameters/TimeScale/scale", _get_time_scale_for_state(state_name))
		if (state_name == &"swipe" or state_name == &"death") and _state_playback.get_current_node() == state_name:
			_state_playback.start(state_name, true)
		else:
			_state_playback.travel(state_name)


func reset_pose() -> void:
	_anim_phase = randf() * TAU
	_current_state = &"walk"
	_crawler_slump_active = false
	_crawler_slump_t = 0.0
	_crawler_slump_roll = 0.0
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
	if has_mixamo_rig and _anim_tree != null and _state_playback != null:
		_anim_tree.set("parameters/TimeScale/scale", 1.0)
		_state_playback.start(&"walk", true)


func apply_hit_flinch() -> void:
	if not has_mixamo_rig and _visual_rig != null and _current_state != &"dead":
		_visual_rig.rotation.x += deg_to_rad(6.0)


func update_pose(delta: float, move_speed: float) -> void:
	if _crawler_slump_active:
		_crawler_slump_t = minf(_crawler_slump_t + delta / 0.28, 1.0)
		var ease_t: float = 1.0 - pow(1.0 - _crawler_slump_t, 2.0)
		if _anim_tree != null:
			_anim_tree.set("parameters/TimeScale/scale", lerpf(0.55, 0.0, ease_t))
		if _visual_rig != null:
			_visual_rig.position.y = lerpf(_base_rig_pos.y, _base_rig_pos.y - 0.08, ease_t)
			_visual_rig.rotation.z = lerpf(0.0, _crawler_slump_roll, ease_t)
		return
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
