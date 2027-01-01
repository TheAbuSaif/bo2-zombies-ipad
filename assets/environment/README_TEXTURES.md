# Environment PBR & Signage Drop-In Pipeline (`res://assets/environment/textures/`)

Overwrite any texture below **1:1 with the exact same filename** to upgrade the Town visuals with zero scene or code edits.
All textures are ASTC-compressed automatically on iOS export (`textures/vram_compression/import_etc2_astc = true`) and capped at `≤ 1024×1024` for the iPad Pro M1 unified memory budget.

Use [`tools/process_env_textures.py`](../../../tools/process_env_textures.py) (pure Python + Pillow 13) to flatten illumination, enforce seamless edges without ghosting, derive OpenGL tangent-space `_normal.png` + physics-tuned `_roughness.png` maps, extract clean RGBA cutouts/decals, and chroma-key signage plates.

| Surface / Asset | Files | Size | Source |
| :--- | :--- | :---: | :--- |
| Plaza & Street Asphalt | `asphalt_cracked_{albedo,normal,roughness}.png` | `1024×1024` | Nano Banana 3 |
| Diner / Bar Walls | `brick_charred_{albedo,normal,roughness}.png` | `1024×1024` | Nano Banana 3 |
| Bank / Vault Stone & Plaster | `stone_bank_{albedo,normal,roughness}.png` | `1024×1024` | Nano Banana 3 |
| Power Room Industrial Concrete | `industrial_concrete_{albedo,normal,roughness}.png` | `1024×1024` | Nano Banana 3 |
| Planks, Doors, Mystery Box | `wood_planks_{albedo,normal,roughness}.png` | `1024×1024` | Nano Banana 3 |
| Wrecks, Conduits, Machines | `rusted_metal_{albedo,normal,roughness}.png` | `1024×1024` | Nano Banana 3 |
| Curbs, Stairs, Monument | `concrete_weathered_{albedo,normal,roughness}.png` | `512×512` | Procedural |
| Interior Floors | `interior_tile_{albedo,normal,roughness}.png` | `512×512` | Procedural |
| Chain-Link Fence (RGBA cutout) | `chain_link_fence.png` | `512×512` | Nano Banana 3 |
| Scorch Mark Decal (RGBA) | `decal_scorch.png` | `512×512` | Nano Banana 3 |
| Dried Blood Decal (RGBA) | `decal_blood.png` | `512×512` | Nano Banana 3 |
| Juggernog Header (RGBA) | `perk_juggernog.png` | `1024×512` | Nano Banana 3 |
| Speed Cola Header (RGBA) | `perk_speed_cola.png` | `1024×512` | Nano Banana 3 |
| Double Tap II Header (RGBA) | `perk_double_tap.png` | `1024×512` | Nano Banana 3 |
| Pack-a-Punch Marquee (RGBA) | `sign_pack_a_punch.png` | `1024×512` | Nano Banana 3 |
| Quick Revive Header (RGBA) | `perk_quick_revive.png` | `1024×512` | Composite stand-in* |
| Diner Neon Sign (RGBA) | `sign_diner_neon.png` | `1024×512` | Composite stand-in* |
| Curb Fire Sprite (RGBA) | `fire_tongue.png` | `256×256` | Procedural |
| Ash / Ember Particle (RGBA) | `ember_particle.png` | `64×64` | Procedural |

\* `perk_quick_revive.png` and `sign_diner_neon.png` are weathered composites built from our Nano Banana 3 `rusted_metal`, `stone_bank`, and `decal_scorch` textures because `gemini-nano-banana-3` hit its 5-hour quota after generating the first 13 assets. Overwrite either file 1:1 once the quota resets to swap cleanly.
