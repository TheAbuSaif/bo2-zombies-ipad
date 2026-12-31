# BO2-Inspired Native iPad Pro 3D FPS — Game Specification (`GAME_SPEC.md`)

> **Status:** Locked via design interview (ready for `/plan`).  
> **Scope:** Phase 1 delivers a tight, 60–120 FPS *Black Ops 2: Town* Zombies vertical slice built on a decoupled FPS core that Phase 2 (linear BO2-style Campaign) plugs into directly.

---

## 1. Platform, Engine & Build Pipeline

| Dimension | Locked Decision |
| :--- | :--- |
| **Target Hardware** | **iPad Pro M1 (8 GB Unified RAM, fanless Apple Silicon, 120 Hz ProMotion)** |
| **Engine & Language** | **Godot 4.8-stable** (pinned `4.8-stable`, native Apple Metal), standard typed **GDScript** |
| **Renderer** | **Mobile** renderer running native **Apple Metal** backend (`rendering_device/driver.ios = "metal"`) |
| **Performance & Thermal Target** | **120 FPS ProMotion** (8.33 ms frame budget) engineered for **fanless M1 sustained thermals**: **2D HUD renders at 100% native Retina resolution** (`canvas_items` stretch) while 3D renders independently via **FSR 1.0** (`scaling_3d_mode = FSR`, presets: `100%` Native, `77%` Ultra Quality [default for 120 FPS], `67%` Quality, `59%` Balanced, `50%` Performance; Bilinear fallback) + in-game **60 / 120 FPS cap toggle** |
| **iPadOS Memory Budget** | **≤ 1.5 GB active / 2.5 GB hard ceiling** (CPU RSS + Metal GPU VRAM combined under M1 Unified Memory). SideStore free-account sideloading cannot grant Apple's `com.apple.developer.kernel.increased-memory-limit` entitlement, so staying far beneath iPadOS's ~4–5 GB Jetsam kill threshold (and ~3 GB under Stage Manager pressure) is mandatory. **Enforce `ETC2/ASTC` VRAM compression** (`rendering/textures/vram_compression/import_etc2_astc = true`) on all textures |
| **Dev & Distribution** | Develop & playtest on **Windows**; compile unsigned `.ipa` builds on **GitHub Actions (`macos-latest`)** triggered manually (`workflow_dispatch`) and on git version tags; sideload via **SideStore** |
| **Version Sync Rule** | Windows editor and GitHub Actions export templates must pin the exact same Godot 4.x version |

### Phase 0 Hardware Gate (Mandatory Before Deep Buildout)
- Build and sideload a minimal unsigned `.ipa` test scene to the **iPad Pro M1** to verify:
  1. **iPadOS Magic Keyboard (`GCKeyboard`)** key press/hold/modifier events (`WASD`, `Shift`, `Ctrl`, `C`, `Space`, `Esc`).
  2. **External mouse raw capture (`Input.MOUSE_MODE_CAPTURED` / `GCMouse` / `prefersPointerLocked`)** with zero cursor drift or screen-edge lockouts. *(Contingency: Godot upstream issue `#92255` tracks native iOS `MOUSE_MODE_CAPTURED`; if the pinned Godot build still lacks native cursor lock on iPadOS, inject a lightweight native Objective-C++ `GCMouse` + `prefersPointerLocked` iOS plugin during the `macos-latest` Xcode build.)*
  3. **Metal Mobile renderer** 120 Hz ProMotion frame pacing, native-res 2D HUD + FSR 1.0 3D scaling, and baseline unified RAM/VRAM telemetry.

---

## 2. Input & Controls

- **Input Scheme:** **Keyboard & Mouse ONLY** (Apple Magic Keyboard + external mouse on iPad Pro; identical bindings on Windows).
- **Explicitly Out of Scope (Phase 1):** Touch HUD, virtual joysticks, gyro aiming, aim assist, auto-fire, and Bluetooth gamepad support.
- **Tuning Settings:** Raw 1:1 mouse delta look, separate hipfire & ADS sensitivity multipliers, ADS hold/toggle option, and FOV slider (e.g., 65°–105°).
- **Core Bindings:**
  - `W/A/S/D`: Move | `Mouse`: Look | `LMB`: Fire | `RMB`: ADS
  - `Shift`: Sprint | `C` / `Ctrl`: Crouch (tap) / Prone (hold) / **Dolphin Dive** (hold while sprinting) | `Space`: Jump
  - `R`: Reload | `F`: Interact / Buy / Rebuild Barricade | `V` or `E`: Quick-Knife | `G`: Frag Grenade (cookable)
  - `1` / `2` / `Scroll`: Swap Weapon | `Esc`: Pause / Settings

---

## 3. Movement & Gunplay Feel (Full BO2 Fidelity)

### Movement
- **Stances:** Standing, Crouching, and Prone with smooth eye-height and collision capsule transitions (blocked when ceiling clearance is insufficient).
- **Dolphin Dive:** Pressing/holding crouch while sprinting launches a forward ballistic dive arc ending in Prone; firing/reloading disabled mid-air; classic landing recovery beat.
- **BO2 Mobility Feel:**
  - Weapon-class move speed multipliers (Pistol/SMG `1.00x`, AR/Shotgun `0.95x`, LMG `0.875x`).
  - Subtle strafe/backpedal speed penalties for authentic zombie-training spacing.
  - Sprint-to-fire delay per weapon class.

### Gunplay & Melee
- **Hybrid Ballistics:**
  - **Hitscan + Cosmetic Tracers:** All conventional firearms use instant raycasts with pooled tracer streaks and **multi-zombie / barricade bullet penetration** (with per-target damage falloff).
  - **Physical Projectiles:** Used strictly for **Ray Gun** plasma bolts, **Frag Grenades** (cookable fuse + physics bounce), and Pack-a-Punched **Mustang & Sally** explosive rounds.
- **Recoil, Spread & ADS:** Procedural viewmodel kick + camera pitch/yaw recoil curves with clean recovery; dynamic hipfire crosshair expansion; weapon-specific ADS transition timing, iron-sight alignment, and ADS FOV zoom.
- **Hitboxes:** Bone-attached `HitboxComponent` zones (`Head`, `Torso`, `Limbs`) with per-weapon headshot multipliers and explosive limb thresholds for Crawler conversion.
- **Quick-Knife (Lunge vs. Slash):**
  - Moving forward/neutral with a zombie inside ~2.0 m reticle cone -> **forward melee lunge**.
  - Moving backward -> **stationary slash** (prevents accidental lunges into hordes).

---

## 4. Phase 1 Content Scope (TranZit Town Faithful Slice)

### Map Layout & Interactive World
- **Layout:** Compact TranZit Town-inspired survival arena:
  - Open central crossroads/plaza for circular zombie training.
  - **3 buyable interior rooms** (e.g., Bar/Diner, Bank/Vault, Juggernog/Power Building) gated by point-buyable doors/debris.
  - **6–8 rebuildable window barricades** (6 wooden planks each; zombies tear planks one-by-one then vault inside; player holds `F` to rebuild for `+10 pts`/plank, round-capped).
- **Molten Lava Floor Hazards:** Glowing lava cracks across the plaza/side paths dealing ticking DoT + screen heat vignette + audio sizzle (jumpable/dolphin-diveable).
- **Power Switch:** Optional switch inside an interior room; flipping Power **ON** activates Perk-a-Cola machines, Pack-a-Punch, and powered map lights.
- **Mystery Box (`950 pts`):** Active at 1 of 2–3 map locations with a vertical sky-beam beacon, animated cycling weapon roll, and **Teddy Bear** relocation mechanic.
- **Pack-a-Punch (`5,000 pts`):** Centrally positioned (guarded by lava/plaza risk); upgrades weapon damage (2×–3×), magazine/reserve ammo, applies animated glowing PaP camo shader, distinct high-tech firing SFX pitch, and upgraded weapon name.

### Weapon Roster (8 Data-Driven `WeaponData` `.tres` Weapons + Knife & Frags)

| Source | Weapon | Archetype | Pack-a-Punch Highlights |
| :--- | :--- | :--- | :--- |
| **Starter** | **M1911** | Semi-auto pistol | **Mustang & Sally** (explosive projectile upgrade) |
| **Wall-Buy (`500`)** | **M14** | Semi-auto rifle | Higher damage/mag, rapid semi-auto |
| **Wall-Buy (`500`)** | **Olympia** | Double-barrel shotgun (multi-pellet) | Faster reload + incendiary/high burst |
| **Wall-Buy (`1,000`)** | **MP5** | Full-auto SMG | High capacity & mobility |
| **Mystery Box** | **Galil** | Full-auto AR | High sustained DPS & large reserve |
| **Mystery Box** | **HAMR** | Heavy LMG (`0.875x` speed) | Massive drum mag, heavy recoil punch |
| **Mystery Box** | **Python** | Heavy revolver (shell-by-shell reload) | High headshot multiplier, fast speed-loader on PaP |
| **Mystery Box** | **Ray Gun** | Wonder Weapon (splash projectile) | **Porter's X2 Ray Gun** (doubled mag + massive splash) |
| **Equipment** | **Frag Grenade** | Cookable lethal (start 2, +2/rd, max 4) | Creates Crawlers on non-lethal splash |

### Perk-a-Colas (Core 4 — Require Power ON)
1. **Juggernog (`2,500 pts`):** Increases player health from 2-hit down (`100 HP`) to 5-hit down (`250 HP`).
2. **Quick Revive (`500 pts` solo):** Automatic solo self-revive (brief downed pistol/Mustang & Sally state), capped at **3 uses per match** before machine vanishes.
3. **Speed Cola (`3,000 pts`):** `2.0x` reload speed + faster barricade repair.
4. **Double Tap II (`2,000 pts`):** `1.33x` fire rate + fires **2 bullets per shot** for 1 ammo consumed.

---

## 5. Zombie AI, Pathfinding & Wave System

- **Hard Pool Cap:** Strict pre-allocated object pool of **24 active zombies** (classic BO2 cap) — zero runtime `instantiate()` or `queue_free()` allocations during gameplay.
- **Pathfinding & Barricade Flow:**
  - Baked `NavigationRegion3D` NavMesh + `NavigationAgent3D`.
  - **Staggered repathing:** Only 4–6 active zombies recompute NavMesh paths per frame to keep AI CPU overhead < 1 ms.
  - State machine: `Spawned -> ClaimBarricadeSlot -> TearPlank -> VaultWindow -> ChasePlayer -> Attack / Crawl / Ignited -> Dead (ReturnToPool)`.
- **Exact BO2 Round Scaling & Economy:**
  - **Health:** Round 1 = `150 HP`; Rounds 2–9 = `150 + (round - 1) * 100`; Round 10+ = `prev_hp * 1.1`.
  - **Speed Tiers:** Walkers (R1–2) -> Shamblers/Joggers (R3–4) -> Runners/Sprinters (R5+).
  - **Points:** `+10` non-lethal bullet hit | `+60` body kill | `+100` headshot kill | `+130` melee kill | `+10` plank rebuild (round-capped).
- **Special Zombie Variants:**
  - **Explosive Crawlers:** Non-lethal splash damage below limb threshold transitions zombie into crawling state (separate crouch-height collider & crawl anim) to allow end-of-round shopping/rebuilding.
  - **Lava-Ignited Zombies:** Passing through lava hazards ignites zombies (fire VFX/shader) and triggers a **death explosion** damaging nearby players/zombies.
- **Power-Up Drops** (RNG roll on kill, max 4/round, glowing spinning pickups w/ despawn flash):
  - **Max Ammo**, **Insta-Kill** (30s), **Double Points** (30s), **Nuke** (`+400 pts`, clears active zombies), **Carpenter** (rebuilds all barricades + `200 pts`), and **Fire Sale** (10-pt Box at all locations for 30s, unlocked once Box has relocated).

---

## 6. Performance, Memory & Thermal Budget (iPad Pro M1 — 8 GB RAM)

- **Fanless M1 Thermal Management (120 FPS Target):**
  - Driving native Retina (`2388×1668` on 11" / `2732×2048` on 12.9") at 100% 3D resolution × 120 Hz saturates M1 GPU fill-rate and induces passive thermal throttling during extended matches.
  - **2D / 3D Resolution Split:** `display/window/stretch/mode = "canvas_items"` keeps all 2D HUD, crosshairs, fonts, and menus at crisp 100% native Retina resolution while `Viewport.scaling_3d_mode = FSR` (FSR 1.0 + configurable `fsr_sharpness`) downscales 3D independently. Default 120 FPS preset is **77% Ultra Quality** (~41% fill-rate reduction), with **67% Quality** (~55% reduction) recommended for 30+ minute fanless sessions, plus a **60 FPS** cap toggle.
  - **Zero Heavy Post-Processing:** Disable SSR, SSAO, SDFGI, and Volumetric Fog; keep MSAA off (or optional 2× only at 60 FPS); enable pipeline caching (`pipeline_cache/enable`) and Godot 4.5+ Metal Shader Baker to prevent first-frame Metal PSO stutters.
- **iPadOS Unified RAM & VRAM Budget (≤ 1.5 GB Active / 2.5 GB Ceiling):**
  - **Mandatory VRAM Compression:** `rendering/textures/vram_compression/import_etc2_astc = true` in `project.godot` (required for iOS export; ASTC cuts Apple Silicon texture memory 4×–6×).
  - **Asset Memory Caps:** Max `1024×1024` for environment PBR maps, `2048×2048` reserved strictly for hero weapon viewmodels and baked lightmaps; zero uncompressed 4K textures in VRAM. Stream/compress ambience & music (`.ogg` Vorbis) and keep pooled combat SFX as short mono `.wav` clips.
  - **Live Telemetry:** Built-in toggleable `PerfOverlay` displaying FPS, frame time (ms), draw calls, static RAM (`OS.get_static_memory_usage()`), and Metal VRAM (`Performance.RENDER_VIDEO_MEM_USED`).
- **Lighting Architecture:**
  - **Baked `LightmapGI` + Light Probes (`ReflectionProbe`)** for all static architecture, interior bounce, and static lava glow.
  - **Real-time dynamic shadows strictly restricted** to 1 primary directional shadow (atlas capped at `2048×2048`) on moving entities; short-lived muzzle flashes/explosions use lightweight unshadowed or strictly budgeted point lights.
- **Object Pooling (Zero Combat GC):** Pre-warmed pools for all 24 zombies, bullet tracers, Ray Gun/Mustang projectiles, bullet/blood decals, muzzle/explosion particles, and 3D spatial `AudioStreamPlayer3D` emitters.
- **Geometry & Batching:** **LOD0–LOD2** on zombie skeletal meshes and complex props; shared material/atlas batching to minimize Metal TBDR draw calls.

---

## 7. Asset Pipeline (Hybrid Greybox-First)

1. **Milestones 1–2 (Playable Greybox + Real Zombie Rig):**
   - Block out the Town map in CSG/greybox meshes with real baked `LightmapGI`, lava hazard shader, and functional doors/barricades/machines.
   - Use clean blockout weapon viewmodels (exact iron-sight alignment and recoil pivots) and lightweight placeholder SFX.
   - **Wire 1 real Mixamo zombie rig early** (`Skeleton3D` + `AnimationTree` + `BoneAttachment3D` hitboxes + walk/run/crawl/tear/vault/attack/death clips) so headshot detection, crawlers, and barricade animation events are built accurately from day one.
   - Gate: Lock 60–120 FPS gameplay loop and gunplay feel on iPad Pro before moving to art swap.
2. **Milestone 3 (Art & Audio Swap Pass):**
   - Replace greybox materials with **Poly Haven / Nano Banana 3** PBR textures (ASTC-compressed).
   - Swap in final weapon `.glb` meshes/animations and polished machine/prop models.
   - Integrate **Lyria 3** round stingers, Perk jingles, atmospheric ambience, and layered gunshot/zombie/foley SFX.
   - Because visuals/audio are bound via `.tres` resources and scene slots, swapping assets requires **zero gameplay code rewrites**.

---

## 8. Architecture & Folder Structure (Phase 1 -> Phase 2 Decoupling)

### Architectural Rules
- **Strict One-Way Dependency:** `res://core/` must have **zero** imports, class references, or knowledge of `res://modes/`.
- **Component Composition:** Shared gameplay entities compose focused nodes (`HealthComponent`, `HitboxComponent`, `WeaponManager`, `StanceController`, `PoolManager`).
- **Data-Driven Resources:** All weapon stats, perk modifiers, zombie configs, and round curves live in typed `.tres` `Resource` scripts (`WeaponData`, `PerkData`, `EnemyData`, `WaveConfig`).
- **Lightweight Autoloads:** Only truly cross-cutting services live in `autoload/` (`EventBus` with typed signals, `GameSettings`, `AudioManager`).
- **Phase 2 Campaign Readiness:** `modes/campaign/` will inherit `core/player/`, `core/weapons/`, `core/combat/`, and `core/ai/BaseAgent` to add linear missions, human enemy AI, checkpoints, and objective scripting without modifying `core/`.

### Project Directory Layout
```text
res://
├── autoload/               # EventBus.gd, GameSettings.gd, AudioManager.gd
├── core/                   # 100% mode-agnostic FPS engine (shared by Phase 1 & Phase 2)
│   ├── player/             # FPSController, StanceController (Dolphin Dive), CameraRig, InputHandler
│   ├── weapons/            # WeaponManager, WeaponData (.tres), Hitscan/Projectile, Recoil, Melee
│   ├── combat/             # HealthComponent, HitboxComponent, DamageEvent, HazardZone (Lava/Fire)
│   ├── ai/                 # BaseAgent, StaggeredNavController, StateMachine
│   ├── pooling/            # ObjectPool, PoolManager (agents, tracers, projectiles, decals, VFX, audio)
│   └── ui/                 # BaseHUD, PauseMenu, SettingsMenu (FPS cap, render scale, FOV, sens)
├── modes/
│   ├── zombies/            # Phase 1: WaveDirector, Economy/Points, Barricades, Perks, Box, PaP, PowerUps, Town map
│   └── campaign/           # Phase 2: Linear mission framework, objectives, human AI, checkpoints
├── assets/
│   ├── characters/         # Mixamo zombie rig + animations + LODs
│   ├── weapons/            # Weapon .glb viewmodels & world pickups
│   ├── environment/        # Poly Haven / Nano Banana 3 PBR textures & map props
│   └── audio/              # Lyria 3 music/jingles + weapon/zombie/environment SFX
└── tools/                  # Bake presets, FPS/draw-call perf overlay, iPadOS Phase 0 smoke-test scene
```
