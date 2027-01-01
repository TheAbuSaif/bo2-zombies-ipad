# Drop-In Guide: Realistic 3D First-Person Hands & Combat Knife

Both systems include built-in sculpted 3D tactical placeholders that work immediately, and auto-detect high-detail `.glb` / `.fbx` replacements via `ResourceLoader.exists()` (safe for exported iOS `.pck` builds).

## Exact Drop-In File Paths

| Asset | Exact Path | Auto-Loaded By |
| :--- | :--- | :--- |
| **First-Person Arms / Hands** | `res://core/weapons/hands/assets/fps_hands.glb` *(or `.fbx`)* | [`FPSHandsRig.gd`](FPSHandsRig.gd) |
| **Combat Knife (+ Hand)** | `res://core/weapons/viewmodels/assets/combat_knife.glb` *(or `.fbx`)* | [`KnifeViewmodel.gd`](KnifeViewmodel.gd) |

## Orientation, Scale & Budget (iPad Pro M1)
- **Coordinate convention:** Forward = `-Z`, Up = `+Y`, Right = `+X` (standard Godot 3D).
- **Scale:** Real-world meters (forearm ~`0.28 m`, combat knife total length ~`0.30–0.36 m`).
- **Textures:** `≤ 1024×1024` PBR (Albedo, Normal, Roughness). ASTC VRAM compression applies automatically on iOS export.
- **Triangles:** Aim for `≤ 8,000–12,000` tris per arms rig and `≤ 4,000` tris for the knife to keep locked `120 FPS` ProMotion headroom.
- **Pack-a-Punch safety:** Any mesh whose name contains `hands`, `arm`, `sleeve`, `glove`, or `knife` is automatically excluded from the glowing Pack-a-Punch camo overlay in [`WeaponViewmodel.gd`](WeaponViewmodel.gd).

## Where to Find Great Free / AAA Models
1. **Sketchfab (`sketchfab.com`, filter: Downloadable + glTF):**
   - Search `"fps arms"`, `"first person hands tactical"`, `"military gloved hands rigged"`.
   - Search `"combat knife"`, `"bowie knife game ready"`, `"m9 bayonet pbr"`.
   - Download as **glTF Binary (`.glb`)** with `1K` textures for instant Godot 4.8 drop-in.
2. **Fab / Quixel Megascans (`fab.com`):** High-fidelity tactical glove arms and steel blades (export `.glb` via Blender).
3. **GameBanana (`gamebanana.com`, Call of Duty: Black Ops 2 mods):** Search custom BO2 viewarms / Bowie Knife / combat knife packs (note: convert any `.obj`/`.smd` to `.glb` in Blender and orient `-Z` forward).
4. **Mixamo Upper-Body Trick:** You can download any tactical soldier character from Mixamo, delete the lower body/head/torso in Blender leaving forearms + hands, export as `fps_hands.glb`, and drop it directly into `core/weapons/hands/assets/`.
