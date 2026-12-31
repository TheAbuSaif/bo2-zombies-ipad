# Mixamo Zombie Drop-In Pipeline

Drop exported Mixamo files into this directory (`res://modes/zombies/enemies/assets/mixamo/`).
`MixamoRigAdapter.gd` detects them automatically via `ResourceLoader.exists()` (safe for exported iOS `.pck` builds), binds `BoneAttachment3D` hitboxes (`HeadHitbox`, `TorsoHitbox`, `LimbHitbox`), and drives an `AnimationTree` state machine with zero code edits.

Until files are placed here, `zombie_agent.tscn` runs on the articulated procedural placeholder rig so all gameplay states are immediately playable.

## Export Checklist

### 1. Base Character Mesh
- Pick any Mixamo zombie character (e.g., *Prisoner B Styperek*, *Warzombie F Pedroso*, or *Zombie Girl*).
- Download **T-Pose**:
  - Format: **FBX Binary (`.fbx`)** *(or convert to `.glb` in Blender — `.glb` is slightly faster to import)*
  - Skin: **With Skin**
  - Frames per Second: **30**
  - Keyframe Reduction: **None**
- Save as: `zombie_character.fbx` *(or `zombie_character.glb`)*

### 2. Animation Clips (Download with the SAME character selected)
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
`MixamoRigAdapter.gd` strips `mixamorig:` / `mixamorig_` prefixes and matches bones case-insensitively:
- **Head Hitbox:** `head`, `neck`
- **Torso Hitbox:** `spine2`, `spine1`, `upperchest`, `chest`, `spine`
- **Limb Hitbox:** `hips`, `pelvis`, `leftupleg`, `rightupleg`

## Memory Note (iPad Pro M1)
Keep character diffuse/normal textures ≤ `1024×1024` (ASTC-compressed automatically on iOS export) to keep all 24 pooled zombies well inside the unified RAM budget.
