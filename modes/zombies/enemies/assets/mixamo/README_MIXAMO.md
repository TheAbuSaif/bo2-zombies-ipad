# Mixamo Zombie Drop-In Pipeline (Multi-Character Pool)

Drop exported Mixamo files into this directory (`res://modes/zombies/enemies/assets/mixamo/`).
`MixamoRigAdapter.gd` detects them automatically via `ResourceLoader.exists()` (safe for exported iOS `.pck` builds), binds `BoneAttachment3D` hitboxes (`HeadHitbox`, `TorsoHitbox`, `LimbHitbox`), adds glowing amber HDR eyes onto the head bone, and drives a shared `AnimationTree` (`BlendTree` -> `TimeScale` -> `output`) state machine with zero code edits.

Until files are placed here, `zombie_agent.tscn` runs on the articulated procedural placeholder rig so all gameplay states are immediately playable.

## Multi-Character Variety

The 24-zombie pool auto-discovers up to 8 character meshes and pre-assigns them round-robin at startup (zero runtime allocation hitches):

- `zombie_character.fbx` (or `.glb`) — active (*Yaku Zombie*)
- `zombie_character_2.fbx` (or `.glb`) — active (*Zombie Girl*)
- `zombie_character_3.fbx` (or `.glb`) — active (*Fuz Zombie*)
- `zombie_character_4.fbx` … `zombie_character_8.fbx` — optional future drops

All characters automatically share the single set of 7 animation clips below; `MixamoRigAdapter.gd` normalizes bone prefixes (`mixamorig:`, `mixamorig1:`, `mixamorig_`) and remaps every track onto each character's own `Skeleton3D`.

## Export Checklist

### 1. Base Character Mesh(es)
- Pick any Mixamo zombie character(s) and download **T-Pose**:
  - Format: **FBX Binary (`.fbx`)** *(or `.glb`)*
  - Skin: **With Skin**
  - Frames per Second: **30**
  - Keyframe Reduction: **None**
- Save as `zombie_character.fbx`, `zombie_character_2.fbx`, `zombie_character_3.fbx`, etc.

### 2. Shared Animation Clips (Download once, Without Skin)
- Format: **FBX Binary (`.fbx`)** *(or `.glb`)*
- Skin: **Without Skin**
- Frames per Second: **30**
- Keyframe Reduction: **None**
- **In Place**: **ON** for locomotion clips, **OFF** for one-shots/action clips.

| Exact Filename | Suggested Mixamo Clip | In Place |
| :--- | :--- | :--- |
| `walk.fbx` / `.glb` | *Zombie Walk* | **ON** |
| `shamble.fbx` / `.glb` | *Zombie Walk 2* / *Injured Walk* | **ON** |
| `run.fbx` / `.glb` | *Zombie Running* | **ON** |
| `crawl.fbx` / `.glb` | *Zombie Crawl* | **ON** |
| `swipe.fbx` / `.glb` | *Zombie Attack* | OFF |
| `barricade_tear.fbx` / `.glb` | *Zombie Scratch Idle* / *Zombie Biting* | OFF |
| `death.fbx` / `.glb` | *Zombie Death* | OFF |

## Bone Resolution
`MixamoRigAdapter.gd` strips `mixamorig` / `mixamorigN:` / `mixamorig_` prefixes and matches bones case-insensitively:
- **Head Hitbox + Glowing Eyes:** `head`, `neck`
- **Torso Hitbox + Lava FireAura:** `spine2`, `spine1`, `upperchest`, `chest`, `spine`
- **Limb Hitbox:** `hips`, `pelvis`, `leftupleg`, `rightupleg`

## Memory Note (iPad Pro M1)
All textures are ASTC-compressed automatically on iOS export (`import_etc2_astc = true`). Current 3 characters (`Yaku Zombie`, `Zombie Girl`, `Fuz Zombie`) embed `2048×2048` PNGs — if combined RAM/VRAM approaches the 1.5 GB active target after adding environment PBR maps, downscale embedded textures to `1024×1024` (or set `process/size_limit = 1024` on `.import`).
