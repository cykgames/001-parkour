# 001-parkour DEV CHECKPOINT

## Camera orbit drag (2026-12-12)

- Feature (user request): drag on the right half of the screen orbits the
  camera around the player — horizontal = yaw (drag distance = turn amount),
  vertical = pitch (final pitch clamped 10°–80°, never under the ground,
  never over the top). Angles persist after release (no auto-recenter).
  The top-right view button still cycles presets (TOP→6H→5H→7H); pressing it
  resets manual angles (preset overrides manual — expected).
- Touch routing: HUD._unhandled_input grabs the joystick first; only presses
  that miss the joystick zone AND land on the right half start an orbit; the
  first finger on the right half owns it (multi-touch safe). Joystick-zone
  touches never enter camera logic.
- Files: CameraRig.gd (orbit state + orbit_press/drag/release/can_start/
  touch_index + _apply_orbit spherical re-expression; cycle_view resets
  orbit), HUD.gd (_cam_rig() helper + orbit routing in _unhandled_input),
  tools/test_camera_orbit.py (static test, 23 assertions).
- Tests: RED 19/23 FAIL on unmodified source → GREEN 23/23.
  Logs: D:\cykagent-artifacts\games_camdrag_20261212\logs\RED_all.log /
  GREEN_all.log.
- BUILD_UNVERIFIED: no Godot toolchain on this machine — GDScript changes
  statically verified only; no compile/export/on-device test performed.
- Note: auto-run movement is world-axis fixed, so orbiting is visual only.

## Scene diversification (2026-12-12)

- User: "場景嚴重單調". The single straight corridor read as one long gray
  tube. Added, all data-driven + seeded (reproducible):
  - Width rhythm: corridor width now varies per strip (narrow 4 / mid 6 /
    wide 8) instead of a constant 6.
  - Theme props: trees+flowers (GRASSLAND), cacti+rocks (CANYON), ice
    crystals (FROST) beside the course; denser in GRASSLAND.
  - Distant desaturated backdrop so the world does not end at the course.
  - Props are non-collision MeshInstance3D placed off the running lane;
    strip geometry / jump math / nav untouched.
- Files: LevelGen.gd (_build_theme_props/_build_background + prop helpers,
  wired into _ready; _spawn_strip width rhythm), tools/test_diversity.py.
- Tests: tools/test_diversity.py 17/17 (logs/001_diversity_test.log).
  Headless autopilot (Godot 4.7.2): all 3 levels finish, ALL_LEVELS_DONE,
  0 falls (logs/001_headless.log).
- BUILD_VERIFIED (diversification) via Godot 4.7.2 headless — toolchain
  found at %USERPROFILE%\tools\godot-4.7.2. The full game (incl. the
  camdrag CameraRig) loads and runs headless, so those GDScript changes are
  now compile-verified; the orbit DRAG behaviour itself is still untested
  (headless has no touch input).

## Review-fix round (2026-12-12, commit ee5a6b2)

- Obstacle height min raised to 1.0 (above autopilot jump ray 0.9008) and
  width max capped at 1.0 (keeps 0.2m dodge margin). Parameter-level fix
  from the fun/difficulty review; headless re-run pending (BUILD_UNVERIFIED
  for this delta).

## Review-fix round 2 (2026-12-12, commit 2561d76)

- R1 code review HIGH: _strip_width returned fractional widths (base+1.5,
  base-1.2) but the voxel mesher truncates with int(sz.x / VOXEL), so
  0.5-0.8 m of top face was never drawn while collision stayed full-width
  (invisible but solid floor). Fix: snap both branches to whole VOXELs
  (snappedf(..., VOXEL)). Narrow-bridge floor 2.5 -> 2.0: 2.5 is fractional
  and VOXEL=1.0 requires integer widths, so the floor drops to the nearest
  whole VOXEL. Cost: FROST (base 3.0) narrow bridge is now 2.0 m (was 2.5 m),
  the tightest path in the game -- bot-verified falls=0 / 3 stars, capsule
  diameter 0.8 m leaves 0.6 m margin per side. (R2 review: doc previously
  mis-stated this as "raised 2.5 -> 3.0"; corrected here.)
- Test-first: tools/test_reviewfix.py (5 assertions). RED 2 fails on
  unmodified source -> GREEN 5/5. Logs:
  D:\cykagent-artifacts\games_fun_20261212\logs\reviewfix_RED.log /
  reviewfix_GREEN.log.
- Regression: test_diversity.py 16/16, test_camera_orbit.py 28/28,
  test_joystick.tscn JOYSTICK_TEST_PASS.
- BUILD_VERIFIED (delta): headless autopilot re-run ALL_LEVELS_DONE,
  FINAL x3 (36.91/37.49s), falls=0, 3 stars each
  (logs\001_headless_reviewfix.log). Width rhythm still playable.


## R2 評審修復（2026-12-13，commit c7b4d83）
- code_2 非阻塞：show_finish() 補 force_release（orbit+joystick），與 toggle_pause
  對稱。test_reviewfix 8/8 GREEN。CameraRig 滑動環視無回歸（code_2 R2 確認）。

## W2 關卡擴充 ×5 + 場景 + 音樂（2026-12-13，commits 0000f73 + a89d2bc + 3ad48e2）

- **關卡 3 → 15（×5）**：GRASSLAND/CANYON/FROST（保留）+ DESERT/ICY_CLIFFS/
  LAVA_FIELDS/SKY_BRIDGE/MUSHROOM_GROVE/CRYSTAL_CAVERN/MOUNTAIN_PASS/
  BAMBOO_FOREST/RUINED_CASTLE/AURORA_FIELDS/MIRROR_LAKE/VOLCANO。每關獨立幾何、
  主題、mover_amp/period、gap 陣列、par。
- **4 新機制（實質玩法）**：窄平衡木（2m lane + 1.8m notches，強制置中+跳躍時機）、
  輸送帶（0.8×/1.35× 速度區，改變跳躍時機）、碎裂地砖（tile-hopping，fall-respawn
  重置，無死亡迴圈）、彈跳板（越過 gap，4.64m 邊跳 fallback）。機制漸進引入、
  後期關卡組合。風險/報酬硬幣群。
- **場景豐富**：12 組主題裝飾 prop（落地 island slab，位於 [-4,4] 跑道外）、
  12 種地平線背景、每關 fog/ambient/sky/sun。VOLCANO 下方熔岩海（emissive slab，
  視覺-only 無碰撞）。Mobile-cheap：共用 _mat() 快取（材質 -95%）、背景
  cast_shadow OFF、low-poly。
- **音樂**：Music.gd autoload，7 首程序化曲目（AudioStreamGenerator）依 mood 對應
  15 關；SFX duck；移除舊單曲 bgm.wav loop。修 desert_groove drum-rest bug
  （-1 & flag == flag → `if d > 0:` guard）、pattern_len maxi()、BAMBOO_FOREST mapping。
- **修復**：crumble 死亡迴圈（3.4m gap 等距地磚 → 實心入口 pad + fall-respawn 重置）；
  conveyor body_exited 速度重置；bounce is_on_floor() gate。
- **驗證**：headless boot 0 errors；autopilot 全 15 關 ALL_LEVELS_DONE、15 FINAL、
  全 falls=0；test_reviewfix 8/8、test_diversity 16/16。CameraRig 滑動環視 + 觸控
  語義未動。BUILD_VERIFIED（Godot 4.7.2 headless）。
- **評審**：6 批判者 5 PASS + 1 FAIL（visual：VOLCANO 熔岩海宣稱 vaporware）→
  修复（a89d2bc 加幾何 + 3ad48e2 no_shadow 一致）→ visual 重審 PASS → **6/6 PASS**。
- 🔴 未 push。W2 完工。


## W4 波次狀態（games_expand_20261213，2026-12-13）

- W4（006-tomb 墓室×5 + 音樂）已收斂 6/6 全 PASS，HEAD `4a0bb22`，🔴 未 push。
- 本 repo 無 W4 改動；W5 全線收尾 wave 待執行（畫面細緻化 + 整合測試 + 最終評審）。

## W5A 畫面細緻化（2026-12-13，games_expand_20261213）

- **地形材質細節（零成本）**：top face 每voxel确定性亮度抖動（`_voxel_jitter()` 格點
  hash，±3.5%）；side face 拆雙色帶 — 頂緣 lightened 0.10 "edge trim" + 底部
  darkened 0.12，平台邊緣讀起來像有倒角修邊。純 vertex color，無新節點/材質/shader。
- **Prop 修邊**：mover 加深色裙邊（下半圈，walking surface 以下）；obstacle 加
  base skirt + top rim（visual-only MeshInstance3D，無碰撞，autopilot ray 不受影響）；
  finish gate 加 emissive gold banner 橫梁。
- **粒子（每關 ≤1 個環境發射器 + 落地煙塵）**：`_build_ambient_particles()` —
  每關一個 CPUParticles3D（amount 24–32，box emission 覆蓋跑道，無陰影無貼圖），
  15 主題各自 motes：花粉/塵風/雪/餘燼(emissive)/雲絮/孢子/水晶閃光(emissive)/
  北極光閃光(emissive)/落葉/薄霧。Main.gd `_build_land_dust()` — 落地一次性
  10 粒煙塵（one-shot CPUParticles3D，player.landed 觸發）。
- **燈光**：`_build_light_accents()` — 9 個主題各 ≤1 個無陰影 OmniLight（跑道中點，
  range 13，theme-tinted）；LEVELS 資料加 `sun_energy` 鍵（0.85–1.25，_build_light
  讀 cfg，預設 1.1 不變）。
- **Hard constraints 遵守**：15 關不變、gaps/物理/計時未動、Player.gd/CameraRig.gd/
  觸控語義零改動、無新 ShaderMaterial、無 lightmap。
- **驗證（Godot 4.7.2 headless）**：boot 180 frames 0 errors；test_reviewfix 8/8、
  test_diversity 16/16 GREEN；**全 15 關 autopilot ALL_LEVELS_DONE、全 falls=0、
  0 error lines**（日誌 D:\cykagent-artifacts\games_expand_20261213\logs\
  W5A_001_boot.log / W5A_001_test_reviewfix.log / W5A_001_test_diversity.log /
  W5A_001_autopilot_all15.log）。BUILD_VERIFIED。
- 🔴 未 push。


## W5 收尾狀態（games_expand_20261213，2026-12-13）— 🏁 主軸完工

- W5 全線收尾收斂：批判輪 6/6 PASS → 審核 R1 5/6（002 perf blocker）→ W5FIX → **R2 6/6 全 PASS**。
- 本 repo W5 commits：見 git log（W5A visual polish + W5B integration helper + 如有 W5FIX）。
- 整合測試：`tools/w5_count.tscn`（section=count/lights/music/det）；driver 在 artifacts `tools/w5_integration.py`。
- 票檔：`D:\cykagent-artifacts\games_expand_20261213\logs\W5_critique_*.md` / `W5_review_*.md` / `W5R2_review_*.md`。
- 🔴 未 push。

## Audio replacement pass (2026-12-19, games_audio)

Procedural chiptune synth replaced with real CC0/OGA assets (commits `5743c73` + `65124c3`, not pushed):
- **BGM**: 9 mood tracks (OGG 45s mono q:a3) streamed via A/B crossfade in Music.gd; headless no-op preserved.
- **SFX**: 5 Kenney CC0 (jump/land/coin/fall/finish); Audio.gd loads `res://audio/sfx/*.ogg`, API unchanged.
- **Credits**: CREDITS.md records 9 BGM + 5 SFX with per-track URL + license + download date (9/9 traceable; ethereal/soaring/neon_rush live-verified against OGA source pages).
- **Tests**: tools/audio_assets_test.tscn 8/8 PASS. APK 27.03 -> 29.37 MB (+2.34 MB, within +3 MB budget).

## VFX pass 2 — characters & scenes (2026-12-24)

Visual-only pass (shared `_visual_v2_spec.md`): silhouette/shading/grounding, no
gameplay/collision/level-data/HUD/audio changes.

- **Player (`Player.gd _build_visual`)**: box hero -> rounded runner. Capsule limbs
  (radial 12) + sphere head with layered hair cap/fringe + eyes + nose, capsule jacket
  torso with hem band, backpack ellipsoid, scarf collar + tail, shoe/hand ellipsoids.
  Materials via `GlowFx.lit_mat` (skin rough 0.70 / cloth 0.90, rim 0.18-0.35), cached
  per instance (`_pmat`/`_pmesh` colour-keyed). `GlowFx.blob_shadow_3d` contact shadow
  at the feet (root child, hidden while airborne). Pivot node names/positions
  (`_leg_l/_leg_r/_arm_l/_arm_r`) and `_visual` offset UNCHANGED — animation code and
  test node paths untouched.
- **Scene (`LevelGen.gd`)**: new batched rounded-primitive system — `_prop_blob`
  (sphere) / `_prop_cone` (cylinder top_radius 0; Godot 4 has no ConeMesh) /
  `_prop_shadow` (shared `GlowFx.quad_mesh` + `shadow_mat`), flushed by
  `_flush_round_props()` into MultiMesh groups (same scheme as `_flush_props`,
  static shared unit sphere/cone meshes). Trees = tapered trunk + 3 overlapping
  foliage spheres in varied greens; pines = cone tiers; rocks = squashed-sphere
  boulder clusters; cacti get rounded caps; decoration islands get a themed grass
  cap + capped grass tufts (organic themes only) + 3 soft clouds (outdoor themes,
  no shadows). Sky: `ProceduralSkyMaterial` horizon band now themed
  (`sky_horizon`/`ground_horizon`) instead of the engine default pale wash.
- **Kit fix**: `fx/glow_fx.gd` `DEPTH_DRAW_NEVER` -> `DEPTH_DRAW_DISABLED` (the
  former does not exist in Godot 4; the shared kit failed to parse without this).
- **Budgets**: unique meshes 582 <= 2806, materials 251 <= 620, nodes 2864 <= 4400,
  MultiMesh groups 170, particles unchanged (72 <= 96), lights unchanged.
  Build-time delta measured with a temp bench: ~+0.35 ms/level (5.98 -> 6.32 ms).
- **Verification (Godot 4.7.2)**: headless boot 0 ERROR lines; autopilot all 17
  levels ALL_LEVELS_DONE, all falls=0, 0 ERROR lines; test_diversity 16/16,
  test_reviewfix 8/8, test_camera_orbit 35/35, test_joystick PASS, w5_count
  COUNT+DET PASS, w2_polish_test all sections PASS except PERF_BUILDMS
  (avg 9.5-9.9 ms vs 7.53 threshold — PRE-EXISTING on this machine: baseline
  before any vfx2 change measured 8.33-8.37 ms, same fail).
- Screenshots: build/vfx2_l0.png / vfx2_l1.png / vfx2_l4.png (inspected; build/
  gitignored, not committed).
- 🔴 未 push。
