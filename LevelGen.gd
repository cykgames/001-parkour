extends Node3D
## Procedural voxel course, 17 themed levels. Forward = -Z.
## Static terrain: one StaticBody3D + chunked ArrayMesh (vertex colors).
## Moving platforms: AnimatableBody3D (sync_to_physics). Coins: Area3D.
## Physics-relevant geometry keeps MVP jump range (4.64m) valid: static gaps <= 4.0m.
##
## W2 mechanics (real gameplay, autopilot-safe by construction):
##  - Balance beams: 2 m lane strips with internal notches (1.8 m) -> jump + centering.
##  - Conveyor belts: speed-up (1.35x) / slow-down (0.8x) trigger volumes that change
##    approach speed and jump range; slow belts only precede gaps <= 2.5 m.
##  - Crumbling tiles: 2.0 m tiles on a 4.64 m period (= jump range) over the void;
##    shake -> drop -> respawn. The period matches the jump arc so the runner must
##    keep hopping tile-to-tile (real rhythm agency), tiles collapse behind.
##  - Bounce pads: flush Area3D 1.5 m before a strip edge; launch over the following
##    static gap with a coin arc; a missed pad still leaves the normal 4.64 m edge-jump.
##
## Scene enrichment: every decor prop stands on a small floating "island" slab so the
## side scenery is grounded (not hovering over the void); per-level horizon backdrops,
## fog / ambient / sky / sun. Materials are cached per colour (shared, mobile-cheap);
## far backdrop props cast no shadows. Deterministic (seeded RNG per level).

const GlowFx = preload("res://fx/glow_fx.gd")

const VOXEL := 1.0
const CHUNK := 16.0
const TOP_Y := 0.0
const THICK := 1.0
const MOVER_GAP := 6.5
const MOVER_SIZE := 3.0

# --- W2 mechanic constants ---
const BEAM_WIDTH := 2.0          # balance-beam lane width (forces precise centering)
const BEAM_NOTCH_GAP := 1.8      # internal notch gap on a beam (<= 4.0 static-gap rule)
const CRUMBLE_TILE := 2.0        # crumbling tile length (z)
const CRUMBLE_GAP := 3.4         # gap between tiles; the autopilot's fixed 4.64 m
                                 # jump (taken 0.25 m before an edge) lands ~1 m
                                 # past the next tile's near edge = mid-tile, never
                                 # on the far edge (stable landing, no edge slip)
const CRUMBLE_SHAKE := 0.5       # shake time before a tile drops (> tile run-through
                                 # time so the entry pad / first hop always clears)
const CRUMBLE_FALL := 0.6        # drop time
const CRUMBLE_RESPAWN := 2.5     # time before a dropped tile returns
const CONVEYOR_FAST := 1.35
const CONVEYOR_SLOW := 0.8
const CONVEYOR_OVERHANG := 2.0   # belt volume extends this far past the strip edge
const BOUNCE_POWER := 13.0       # airtime 2*13/22 = 1.18 s -> 7.1 m forward at SPEED 6
const BOUNCE_PAD_H := 0.6        # pad trigger volume height (short: mid-air pass skips it)

const LEVELS := [
	{
		"name": "GRASSLAND", "width": 4.0, "strip_len": 30.0,
		"obstacle_style": "hedge",
		"gaps": [2.0, 2.5, 3.0, 3.2, 3.5, 3.5], "movers": [], "obstacles": 2, "par": 50.0,
		"grass": Color(0.35, 0.75, 0.25), "dirt": Color(0.45, 0.30, 0.15),
		"stone": Color(0.55, 0.55, 0.58), "mover_col": Color(0.7, 0.5, 0.2),
		"sky_top": Color(0.30, 0.55, 0.95), "sky_horizon": Color(0.65, 0.78, 0.92),
		"sun": Color(1.0, 0.96, 0.85), "sun_rot": Vector3(-50, -30, 0),
		"decor": "grass", "horizon": "hills", "fog": 0.006, "ambient": 0.6,
	},
	{
		"name": "CANYON", "width": 4.0, "strip_len": 30.0,
		"obstacle_style": "rock",
		"gaps": [2.5, 3.0, 3.5, 3.8, 4.0, 4.0], "movers": [2, 4], "obstacles": 4, "par": 58.0,
		"grass": Color(0.85, 0.62, 0.32), "dirt": Color(0.60, 0.38, 0.18),
		"stone": Color(0.70, 0.45, 0.28), "mover_col": Color(0.45, 0.30, 0.55),
		"sky_top": Color(0.85, 0.45, 0.25), "sky_horizon": Color(0.95, 0.72, 0.45),
		"sun": Color(1.0, 0.80, 0.55), "sun_rot": Vector3(-35, -45, 0),
		"decor": "canyon", "horizon": "mesas", "fog": 0.005, "ambient": 0.6, "sun_energy": 1.15,
		"mover_amp": 2.0, "mover_period": 3.5,
	},
	{
		"name": "FROST", "width": 3.0, "strip_len": 28.0,
		"obstacle_style": "ice_block",
		"gaps": [3.0, 3.5, 3.8, 4.0, 4.0, 4.0], "movers": [1, 3, 5], "obstacles": 0, "par": 62.0,
		"grass": Color(0.78, 0.88, 0.98), "dirt": Color(0.45, 0.55, 0.70),
		"stone": Color(0.60, 0.70, 0.82), "mover_col": Color(0.30, 0.65, 0.80),
		"sky_top": Color(0.10, 0.14, 0.30), "sky_horizon": Color(0.35, 0.45, 0.65),
		"sun": Color(0.75, 0.85, 1.0), "sun_rot": Vector3(-60, 20, 0),
		"decor": "frost", "horizon": "iceblocks", "fog": 0.008, "ambient": 0.5, "sun_energy": 0.95,
		"mover_amp": 2.2, "mover_period": 3.2,
	},
	{
		"name": "DESERT", "width": 5.0, "strip_len": 30.0,
		"obstacle_style": "crate",
		"gaps": [2.0, 2.5, 3.0, 3.0, 3.5, 3.5], "movers": [], "obstacles": 3, "par": 55.0,
		"grass": Color(0.85, 0.72, 0.45), "dirt": Color(0.70, 0.55, 0.30),
		"stone": Color(0.80, 0.65, 0.40), "mover_col": Color(0.85, 0.55, 0.25),
		"sky_top": Color(0.45, 0.65, 0.90), "sky_horizon": Color(0.95, 0.85, 0.60),
		"sun": Color(1.0, 0.95, 0.75), "sun_rot": Vector3(-45, -60, 0),
		"decor": "desert", "horizon": "dunes", "fog": 0.004, "ambient": 0.7, "sun_energy": 1.2,
		# Conveyor teaching level: a slow belt (resistance) before a 2.5 m gap and a
		# speed-up belt before a 3.0 m gap. Both change jump timing, neither is impossible.
		"conveyors": [[1, 0.8], [3, 1.35]],
	},
	{
		"name": "ICY_CLIFFS", "width": 3.0, "strip_len": 28.0,
		"obstacle_style": "ice_block",
		"gaps": [3.0, 3.5, 3.5, 4.0, 4.0], "movers": [2], "obstacles": 1, "par": 55.0,
		"grass": Color(0.85, 0.92, 1.0), "dirt": Color(0.50, 0.60, 0.75),
		"stone": Color(0.65, 0.75, 0.88), "mover_col": Color(0.35, 0.70, 0.85),
		"sky_top": Color(0.25, 0.35, 0.55), "sky_horizon": Color(0.55, 0.68, 0.85),
		"sun": Color(0.85, 0.92, 1.0), "sun_rot": Vector3(-55, 30, 0),
		"decor": "icy", "horizon": "peaks", "fog": 0.007, "ambient": 0.55, "sun_energy": 1.0,
		"mover_amp": 1.8, "mover_period": 3.8,
		# Beam teaching level: a SHORT 14 m training beam (one notch) instead of a
		# full-length ribbon, softening the 6 m pad -> 2 m lane transition.
		"beams": [0], "beam_len": 14.0,
	},
	{
		"name": "LAVA_FIELDS", "width": 4.0, "strip_len": 30.0,
		"obstacle_style": "lava_rock",
		"gaps": [2.5, 3.0, 3.5, 3.5, 4.0], "movers": [3], "obstacles": 3, "par": 58.0,
		"grass": Color(0.30, 0.22, 0.20), "dirt": Color(0.22, 0.14, 0.12),
		"stone": Color(0.35, 0.25, 0.22), "mover_col": Color(0.90, 0.35, 0.10),
		"sky_top": Color(0.20, 0.10, 0.10), "sky_horizon": Color(0.55, 0.25, 0.15),
		"sun": Color(1.0, 0.55, 0.30), "sun_rot": Vector3(-40, -20, 0),
		"decor": "lava", "horizon": "caldera", "fog": 0.009, "ambient": 0.75, "sun_energy": 1.25,
		"mover_amp": 2.4, "mover_period": 3.0,
		"crumbles": [1],
	},
	{
		"name": "SKY_BRIDGE", "width": 3.0, "strip_len": 28.0,
		"obstacle_style": "pillar",
		"gusts": [1.15],
		"gaps": [3.0, 3.5, 3.5, 3.8, 4.0, 4.0], "movers": [1, 4], "obstacles": 0, "par": 65.0,
		"grass": Color(0.75, 0.82, 0.90), "dirt": Color(0.55, 0.60, 0.68),
		"stone": Color(0.70, 0.75, 0.82), "mover_col": Color(0.40, 0.60, 0.90),
		"sky_top": Color(0.40, 0.60, 0.92), "sky_horizon": Color(0.80, 0.88, 0.96),
		"sun": Color(1.0, 0.98, 0.90), "sun_rot": Vector3(-50, -40, 0),
		"decor": "sky", "horizon": "islands", "fog": 0.010, "ambient": 0.65, "sun_energy": 1.15,
		"mover_amp": 2.0, "mover_period": 4.0,
		"beams": [0, 3], "bounces": [5],
	},
	{
		"name": "MUSHROOM_GROVE", "width": 5.0, "strip_len": 30.0,
		"obstacle_style": "rock",
		"gaps": [2.0, 2.5, 2.5, 3.0, 3.0, 3.5], "movers": [], "obstacles": 4, "par": 52.0,
		"grass": Color(0.30, 0.55, 0.30), "dirt": Color(0.40, 0.28, 0.18),
		"stone": Color(0.50, 0.45, 0.40), "mover_col": Color(0.75, 0.40, 0.65),
		"sky_top": Color(0.35, 0.50, 0.40), "sky_horizon": Color(0.60, 0.72, 0.55),
		"sun": Color(0.95, 0.90, 0.70), "sun_rot": Vector3(-45, 50, 0),
		"decor": "mushroom", "horizon": "grove", "fog": 0.008, "ambient": 0.6, "sun_energy": 1.0,
		"bounces": [1, 4],
	},
	{
		"name": "CRYSTAL_CAVERN", "width": 3.0, "strip_len": 28.0,
		"obstacle_style": "crystal",
		"gaps": [3.0, 3.5, 4.0, 4.0], "movers": [2], "obstacles": 2, "par": 45.0,
		"grass": Color(0.45, 0.40, 0.60), "dirt": Color(0.30, 0.26, 0.42),
		"stone": Color(0.50, 0.45, 0.65), "mover_col": Color(0.55, 0.80, 0.90),
		"sky_top": Color(0.12, 0.10, 0.22), "sky_horizon": Color(0.30, 0.25, 0.45),
		"sun": Color(0.70, 0.65, 0.95), "sun_rot": Vector3(-60, -10, 0),
		"decor": "crystal", "horizon": "crystals", "fog": 0.011, "ambient": 0.45, "sun_energy": 0.9,
		"mover_amp": 1.6, "mover_period": 3.5,
		"conveyors": [[0, 1.35]], "crumbles": [3],
	},
	{
		"name": "MOUNTAIN_PASS", "width": 4.0, "strip_len": 30.0,
		"obstacle_style": "pillar",
		"gusts": [1.15],
		"gaps": [2.5, 3.0, 3.5, 3.5, 4.0, 4.0], "movers": [1, 4], "obstacles": 3, "par": 60.0,
		"grass": Color(0.55, 0.62, 0.55), "dirt": Color(0.42, 0.38, 0.32),
		"stone": Color(0.58, 0.58, 0.62), "mover_col": Color(0.45, 0.55, 0.70),
		"sky_top": Color(0.35, 0.50, 0.75), "sky_horizon": Color(0.70, 0.78, 0.88),
		"sun": Color(1.0, 0.95, 0.85), "sun_rot": Vector3(-50, -55, 0),
		"decor": "mountain", "horizon": "range", "fog": 0.009, "ambient": 0.6, "sun_energy": 1.05,
		"mover_amp": 2.5, "mover_period": 3.2,
		"beams": [2, 5], "bounces": [0],
	},
	{
		"name": "BAMBOO_FOREST", "width": 4.0, "strip_len": 30.0,
		"obstacle_style": "crate",
		"gaps": [2.5, 3.0, 3.2, 3.5, 3.8], "movers": [2], "obstacles": 5, "par": 58.0,
		"grass": Color(0.40, 0.65, 0.30), "dirt": Color(0.45, 0.35, 0.22),
		"stone": Color(0.55, 0.55, 0.50), "mover_col": Color(0.30, 0.60, 0.45),
		"sky_top": Color(0.40, 0.62, 0.55), "sky_horizon": Color(0.72, 0.82, 0.68),
		"sun": Color(0.98, 0.95, 0.80), "sun_rot": Vector3(-45, 40, 0),
		"decor": "bamboo", "horizon": "forest", "fog": 0.008, "ambient": 0.6, "sun_energy": 1.05,
		"mover_amp": 2.0, "mover_period": 3.6,
		"conveyors": [[1, 1.35]], "crumbles": [4],
	},
	{
		"name": "RUINED_CASTLE", "width": 4.0, "strip_len": 30.0,
		"obstacle_style": "pillar",
		"gaps": [3.2, 3.5, 3.8, 4.0, 4.0], "movers": [2], "obstacles": 4, "par": 60.0,
		"grass": Color(0.50, 0.52, 0.48), "dirt": Color(0.42, 0.40, 0.36),
		"stone": Color(0.55, 0.53, 0.50), "mover_col": Color(0.60, 0.50, 0.40),
		"sky_top": Color(0.30, 0.32, 0.40), "sky_horizon": Color(0.58, 0.55, 0.52),
		"sun": Color(0.90, 0.85, 0.75), "sun_rot": Vector3(-48, -35, 0),
		"decor": "ruins", "horizon": "ruins", "fog": 0.007, "ambient": 0.55, "sun_energy": 0.95,
		"mover_amp": 2.2, "mover_period": 3.4,
		"beams": [1], "crumbles": [3],
	},
	{
		"name": "AURORA_FIELDS", "width": 5.0, "strip_len": 30.0,
		"obstacle_style": "crystal",
		"gusts": [1.15],
		"gaps": [2.0, 2.5, 3.0, 3.5, 3.5, 4.0], "movers": [1, 3], "obstacles": 2, "par": 58.0,
		"grass": Color(0.55, 0.70, 0.75), "dirt": Color(0.35, 0.45, 0.55),
		"stone": Color(0.50, 0.58, 0.68), "mover_col": Color(0.40, 0.75, 0.70),
		"sky_top": Color(0.08, 0.12, 0.25), "sky_horizon": Color(0.20, 0.45, 0.50),
		"sun": Color(0.65, 0.85, 0.90), "sun_rot": Vector3(-62, 15, 0),
		"decor": "aurora", "horizon": "aurora", "fog": 0.006, "ambient": 0.4, "sun_energy": 0.85,
		"mover_amp": 1.8, "mover_period": 4.2,
		"bounces": [2], "conveyors": [[4, 1.35]],
	},
	{
		"name": "MIRROR_LAKE", "width": 3.0, "strip_len": 28.0,
		"obstacle_style": "ice_block",
		"gusts": [1.15],
		"gaps": [3.0, 3.5, 3.8, 4.0, 4.0], "movers": [1, 4], "obstacles": 1, "par": 64.0,
		"grass": Color(0.45, 0.60, 0.68), "dirt": Color(0.35, 0.45, 0.52),
		"stone": Color(0.55, 0.62, 0.70), "mover_col": Color(0.35, 0.65, 0.75),
		"sky_top": Color(0.30, 0.45, 0.62), "sky_horizon": Color(0.68, 0.78, 0.85),
		"sun": Color(0.92, 0.95, 1.0), "sun_rot": Vector3(-52, -25, 0),
		"decor": "mirror", "horizon": "mirror", "fog": 0.005, "ambient": 0.65, "sun_energy": 1.0,
		"mover_amp": 2.4, "mover_period": 3.0,
		"beams": [0, 2],
	},
	{
		"name": "VOLCANO", "width": 4.0, "strip_len": 30.0,
		"obstacle_style": "lava_rock",
		"gaps": [3.0, 3.5, 3.8, 4.0], "movers": [2], "obstacles": 4, "par": 55.0,
		# Cool basalt + sulphur-ash sky: deliberately separated from the warm
		# LAVA_FIELDS palette (hue, not just brightness) so the pair is not a
		# colour-swap duplicate. Horizon = ash dunes + a distant cone + a lava
		# sea BELOW the course (structural difference from LAVA_FIELDS' base pools).
		"grass": Color(0.28, 0.27, 0.29), "dirt": Color(0.22, 0.21, 0.23),
		"stone": Color(0.32, 0.31, 0.34), "mover_col": Color(0.95, 0.55, 0.15),
		"sky_top": Color(0.30, 0.26, 0.18), "sky_horizon": Color(0.45, 0.40, 0.30),
		"sun": Color(1.0, 0.90, 0.60), "sun_rot": Vector3(-42, -15, 0),
		"decor": "volcano", "horizon": "ash", "fog": 0.011, "ambient": 0.5, "sun_energy": 1.15,
		"mover_amp": 2.0, "mover_period": 3.8,
		"crumbles": [1], "bounces": [3],
	},
	{
		"name": "CYBER_ROOFTOPS", "width": 4.0, "strip_len": 30.0,
		"obstacle_style": "barrel",
		"gaps": [2.0, 2.5, 3.0, 3.2, 3.5, 3.5], "movers": [], "obstacles": 2, "par": 52.0,
		# Cyberpunk neon rooftops: dark asphalt decks under a near-black sky,
		# cyan/magenta neon accents. Horizon = neon city towers RISING FROM
		# BELOW the course (grounded, not floating). Easy: GRASSLAND-class gaps.
		"grass": Color(0.16, 0.17, 0.22), "dirt": Color(0.12, 0.12, 0.16),
		"stone": Color(0.20, 0.21, 0.27), "mover_col": Color(0.9, 0.2, 0.7),
		"sky_top": Color(0.02, 0.02, 0.05), "sky_horizon": Color(0.10, 0.06, 0.16),
		"sun": Color(0.55, 0.65, 0.95), "sun_rot": Vector3(-55, -20, 0),
		"decor": "cyber", "horizon": "cyber", "fog": 0.010, "ambient": 0.35, "sun_energy": 0.7,
	},
	{
		"name": "SPACE_STATION", "width": 4.0, "strip_len": 30.0,
		"obstacle_style": "barrel",
		"gaps": [2.0, 2.5, 3.0, 3.2, 3.5, 3.5], "movers": [], "obstacles": 3, "par": 55.0,
		# Space-station exterior: dark hull decks, near-black sky, cyan/teal
		# accents, low ambient. Horizon = CONNECTED station modules + starfield;
		# only the distant asteroids float. Easy: GRASSLAND-class gaps.
		"grass": Color(0.30, 0.34, 0.38), "dirt": Color(0.20, 0.23, 0.27),
		"stone": Color(0.36, 0.40, 0.46), "mover_col": Color(0.2, 0.8, 0.8),
		"sky_top": Color(0.01, 0.01, 0.03), "sky_horizon": Color(0.04, 0.08, 0.12),
		"sun": Color(0.80, 0.90, 1.0), "sun_rot": Vector3(-60, 30, 0),
		"decor": "space", "horizon": "space", "fog": 0.004, "ambient": 0.25, "sun_energy": 0.9,
	},
]

var cfg: Dictionary
var spawn_point := Vector3(0, 2, 8)
var goal_z := 0.0
var checkpoints: Array[Vector3] = []
var movers: Array = []
var coin_total := 0
var time := 0.0

var _strips: Array = []
var _gapinfo: Array = []
var _obstacle_positions: Array = []
var _terrain_body: StaticBody3D
var _col_grass: Color
var _col_dirt: Color
var _crumbles: Array = []
var _mat_cache: Dictionary = {}
## W2 perf: prop / background / obstacle / conveyor / bounce boxes are collected
## as lightweight specs and flushed into a handful of MultiMeshInstance3D groups
## (one shared unit BoxMesh + one material per emission/roughness/shadow group)
## instead of one MeshInstance3D + BoxMesh each. Across the 17 levels this cuts
## unique meshes ~4676 -> <1000 and nodes ~6199 -> <3500 (see w2_polish_test).
var _prop_specs: Array = []
## VFX pass 2: batched rounded primitives (sphere foliage / rocks / clouds,
## cone pine tiers / grass tufts) + batched contact-shadow quads. Same
## MultiMesh batching scheme as _prop_specs: one shared unit mesh + one
## material per (roughness bucket, shadow) group, per-instance colour.
var _blob_specs: Array = []
var _cone_specs: Array = []
var _shadow_specs: Array = []
var _unit_box: BoxMesh
## VFX pass 2: unit sphere/cone meshes are STATIC (shared across every level
## build in the process) -- one generation cost total, and the unique-mesh
## counter sees a single entry instead of one per level.
static var _unit_sphere: SphereMesh = null
static var _unit_cone: CylinderMesh = null
var _terrain_mat: StandardMaterial3D
var _coin_mesh: CylinderMesh

signal finished(final_time: float)
signal coin_taken(pos: Vector3)


func _ready() -> void:
	cfg = LEVELS[clampi(Game.level_index, 0, LEVELS.size() - 1)]
	_col_grass = cfg["grass"]
	_col_dirt = cfg["dirt"]
	var boxes := _build_layout()
	_build_collision(boxes)
	_build_chunk_meshes(boxes)
	_build_obstacles()
	_build_movers()
	_build_crumble()
	_build_conveyors()
	_build_bounce_pads()
	_build_gusts()
	_build_coins()
	_build_finish_gate()
	_build_decorations()
	_build_background()
	_build_light()
	_build_ambient_particles()
	_build_light_accents()
	# W2 perf: batch every collected prop spec into MultiMesh groups (must run
	# after all _prop_box callers above).
	_flush_props()
	# VFX pass 2: batch rounded primitives + contact shadows (same rule).
	_flush_round_props()


func _box(x: float, zmin: float, w: float, length: float, gold: bool) -> Dictionary:
	return {"min": Vector3(x, TOP_Y - THICK, zmin), "size": Vector3(w, THICK, length), "gold": gold}


func _build_layout() -> Array:
	var boxes: Array = []
	var w: float = cfg["width"]
	var sl: float = cfg["strip_len"]
	var gaps: Array = cfg["gaps"]
	var mover_idx: Array = cfg["movers"]
	var beam_idx: Array = cfg.get("beams", [])
	var crumble_idx: Array = cfg.get("crumbles", [])
	var beam_len: float = float(cfg.get("beam_len", sl + 6.0))
	var z := 10.0
	# Start pad 6x6
	boxes.append(_box(-3.0, z - 6.0, 6.0, 6.0, false))
	checkpoints.append(Vector3(0, TOP_Y + 1.5, z - 3.0))
	_strips.append({"z0": z, "z1": z - 6.0, "w": 6.0, "start": true})
	z -= 6.0
	for i in range(gaps.size() + 1):
		var length := sl
		var bw := w
		var gold := false
		var is_beam := beam_idx.has(i)
		var is_crumble := crumble_idx.has(i)
		if i == gaps.size():
			length = 10.0
			bw = 6.0
			gold = true
		elif is_beam:
			# Balance beam: a fixed 2 m lane, longer than a normal strip, with
			# internal notches carved out below. Width is a whole VOXEL (2.0).
			length = beam_len
			bw = BEAM_WIDTH
		else:
			# Width rhythm so the run is not one uniform corridor: a narrow
			# bridge (challenge) and a wide plaza (breather) alternate. Width
			# never touches the z-gap, so the 4.64 m jump range stays valid.
			bw = _strip_width(i, w)
		var z_end := z - length
		if is_beam:
			# Beam = several segments separated by notch gaps (see _beam_segments).
			# seg = [seg_len, seg_zmin]; _box takes (x, zmin, w, length).
			for seg in _beam_segments(z, z_end):
				boxes.append(_box(-bw / 2.0, seg[1], bw, seg[0], false))
		elif is_crumble:
			# Crumble strip: a solid 4 m entry, then a tile field (built in
			# _build_crumble). Only the entry is static terrain here.
			boxes.append(_box(-bw / 2.0, z - 4.0, bw, 4.0, false))
		else:
			boxes.append(_box(-bw / 2.0, z_end, bw, length, gold))
		checkpoints.append(Vector3(0, TOP_Y + 1.5, z - 2.0))
		_strips.append({"z0": z, "z1": z_end, "w": bw, "idx": i, "finish": gold,
				"beam": is_beam, "crumble": is_crumble})
		z = z_end
		if i < gaps.size():
			var is_mover: bool = mover_idx.has(i)
			var g: float = MOVER_GAP if is_mover else float(gaps[i])
			_gapinfo.append({"z_edge": z, "gap": g, "mover": is_mover, "i": i})
			z -= g
	goal_z = z + 5.0
	return boxes


## Split a beam strip [z_near .. z_far] into segments separated by notch gaps.
## Returns a list of [seg_len, seg_zmin] (zmin = far edge). Notch count scales with
## length so a short training beam gets one notch and a full ribbon gets two.
func _beam_segments(z_near: float, z_far: float) -> Array:
	var total := z_near - z_far
	var n_notch := maxi(1, int((total - 4.0) / 12.0))
	var seg_len := (total - n_notch * BEAM_NOTCH_GAP) / float(n_notch + 1)
	var out: Array = []
	var z := z_near
	for k in range(n_notch + 1):
		var z_end := z - seg_len
		out.append([seg_len, z_end])
		z = z_end - BEAM_NOTCH_GAP
	return out


## Width rhythm: narrow bridges and wide plazas alternate with the base width.
## Purely a footprint change -- the z-gap is untouched, so jump range holds.
## Widths are snapped to whole VOXELs: the mesher truncates with
## int(sz.x / VOXEL), so a fractional width would leave the top face short
## while collision stays full-width (invisible but solid floor).
func _strip_width(i: int, base: float) -> float:
	if i % 4 == 3:
		return snappedf(base + 1.5, VOXEL)          # wide plaza (breather)
	if i % 3 == 1:
		return maxf(2.0, snappedf(base - 1.2, VOXEL))  # narrow bridge (challenge)
	return base


## Shared material cache: one StandardMaterial3D per (colour, roughness, emission)
## so decor/backdrop boxes do not each allocate a material (mobile draw-call hygiene).
func _mat(col: Color, rough := 0.9, emis := Color(0, 0, 0), emis_on := false) -> StandardMaterial3D:
	var key := "%s_%.2f_%s_%s" % [col, rough, emis, emis_on]
	if _mat_cache.has(key):
		return _mat_cache[key]
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	if emis_on:
		m.emission_enabled = true
		m.emission = emis
	else:
		# VFX: mottled albedo + bump on movers / crumble tiles / misc boxes so
		# they read as textured surfaces, not flat cards. Boxes carry UV0, so
		# pre-setting albedo maps the texture per face; world-triplanar is
		# reserved for the UV-less terrain mesh (uv1_triplanar costs build
		# time per material). Emissive materials are skipped (bloom handles
		# those). No rim: it washes the flat voxel colours out.
		m.albedo_texture = GlowFx.detail_texture()
		GlowFx.decorate(m, 0.5, 0.0, 0.25)
	_mat_cache[key] = m
	return m


func _prop_box(x: float, y: float, z: float, size: Vector3, col: Color, rough := 0.9,
		emis := Color(0, 0, 0), emis_on := false, no_shadow := false) -> void:
	# W2 perf: collect as a spec; _flush_props() batches all specs into a few
	# MultiMeshInstance3D groups at the end of _ready (no per-box node/mesh/mat).
	_prop_specs.append({"p": Vector3(x, y, z), "s": size, "c": col,
			"r": rough, "e": emis, "eo": emis_on, "ns": no_shadow})


## W2 perf: flush collected prop specs into MultiMeshInstance3D groups. Each
## group shares ONE unit BoxMesh + ONE material, keyed by (emissive, roughness
## bucket, shadow); per-instance colour + transform carry the variation. One
## draw call per group instead of one per box. Deterministic: specs are
## collected in seeded-RNG order and groups iterate in first-use order.
func _flush_props() -> void:
	if _prop_specs.is_empty():
		return
	if _unit_box == null:
		_unit_box = BoxMesh.new()
		_unit_box.size = Vector3(1, 1, 1)
	var groups := {}
	for spec in _prop_specs:
		var rb := snappedf(float(spec["r"]), 0.25)
		var key := "%s_%s_%.2f_%s" % [spec["eo"], spec["e"], rb, spec["ns"]]
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(spec)
	var gi := 0
	for key in groups:
		var specs: Array = groups[key]
		var first: Dictionary = specs[0]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.instance_count = specs.size()
		mm.mesh = _unit_box
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "PropsBatch_%d" % gi
		var mat := StandardMaterial3D.new()
		mat.vertex_color_use_as_albedo = true
		mat.roughness = snappedf(float(first["r"]), 0.25)
		if bool(first["eo"]):
			mat.emission_enabled = true
			mat.emission = first["e"]
		else:
			# VFX: mottled albedo + bump on the batched prop groups (boxes carry
			# UV0; one decorate per group material -- material count unchanged).
			mat.albedo_texture = GlowFx.detail_texture()
			GlowFx.decorate(mat, 0.5, 0.0, 0.25)
		mmi.material_override = mat
		if bool(first["ns"]):
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for i in specs.size():
			var s: Dictionary = specs[i]
			mm.set_instance_transform(i, Transform3D(Basis.from_scale(s["s"]), s["p"]))
			mm.set_instance_color(i, s["c"])
		mmi.multimesh = mm
		add_child(mmi)
		gi += 1
	_prop_specs.clear()


## VFX pass 2: collect a rounded (sphere) primitive spec -- foliage blobs,
## boulders, clouds, shoe/hand ellipsoids. Batched like _prop_box.
func _prop_blob(x: float, y: float, z: float, size: Vector3, col: Color,
		rough := 0.92, no_shadow := false, rot := 0.0) -> void:
	_blob_specs.append({"p": Vector3(x, y, z), "s": size, "c": col,
			"r": rough, "ns": no_shadow, "rot": rot})


## VFX pass 2: collect a cone spec -- pine tiers, grass tufts, spires.
func _prop_cone(x: float, y: float, z: float, size: Vector3, col: Color,
		rough := 0.92, no_shadow := false) -> void:
	_cone_specs.append({"p": Vector3(x, y, z), "s": size, "c": col,
			"r": rough, "ns": no_shadow})


## VFX pass 2: soft contact-shadow quad under a prop (grounding cue). All
## shadows share ONE MultiMesh + the cached GlowFx shadow material.
func _prop_shadow(x: float, z: float, size: float) -> void:
	_shadow_specs.append({"p": Vector3(x, TOP_Y + 0.02, z), "s": size})


## Flush sphere / cone / shadow specs into MultiMesh groups (same scheme as
## _flush_props: one shared unit mesh + one material per group).
func _flush_round_props() -> void:
	if _unit_sphere == null:
		_unit_sphere = SphereMesh.new()
		_unit_sphere.radius = 0.5
		_unit_sphere.height = 1.0
		_unit_sphere.radial_segments = 10
		_unit_sphere.rings = 6
	if _unit_cone == null:
		# Godot 4 has no ConeMesh primitive: a cylinder with top_radius 0 IS
		# a cone (same shared-unit-mesh batching as the sphere group).
		_unit_cone = CylinderMesh.new()
		_unit_cone.top_radius = 0.0
		_unit_cone.bottom_radius = 0.5
		_unit_cone.height = 1.0
		_unit_cone.radial_segments = 8
	var gi := 100
	for group in [["blob", _blob_specs, _unit_sphere], ["cone", _cone_specs, _unit_cone]]:
		var specs: Array = group[1]
		if specs.is_empty():
			continue
		var unit: Mesh = group[2]
		var groups := {}
		for spec in specs:
			var rb := snappedf(float(spec["r"]), 0.25)
			var key := "%.2f_%s" % [rb, spec["ns"]]
			if not groups.has(key):
				groups[key] = []
			(groups[key] as Array).append(spec)
		for key in groups:
			var gspecs: Array = groups[key]
			var first: Dictionary = gspecs[0]
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.use_colors = true
			mm.instance_count = gspecs.size()
			mm.mesh = unit
			var mmi := MultiMeshInstance3D.new()
			mmi.name = "PropsRound_%d" % gi
			gi += 1
			var mat := StandardMaterial3D.new()
			mat.vertex_color_use_as_albedo = true
			mat.roughness = snappedf(float(first["r"]), 0.25)
			# Same mottled albedo + bump as the box prop groups (one material
			# per group; UV0 on spheres/cones maps the grain per face).
			mat.albedo_texture = GlowFx.detail_texture()
			GlowFx.decorate(mat, 0.5, 0.0, 0.25)
			mmi.material_override = mat
			if bool(first["ns"]):
				mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			for i in gspecs.size():
				var s: Dictionary = gspecs[i]
				var basis := Basis.from_scale(s["s"])
				if s.has("rot") and float(s["rot"]) != 0.0:
					basis = basis.rotated(Vector3.UP, float(s["rot"]))
				mm.set_instance_transform(i, Transform3D(basis, s["p"]))
				mm.set_instance_color(i, s["c"])
			mmi.multimesh = mm
			add_child(mmi)
		specs.clear()
	# Contact shadows: one horizontal MultiMesh, shared shadow material.
	if not _shadow_specs.is_empty():
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true   # keeps every MultiMesh in the scene colour-aware (tests hash instance colours)
		mm.instance_count = _shadow_specs.size()
		mm.mesh = GlowFx.quad_mesh()
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "PropsShadow"
		mmi.material_override = GlowFx.shadow_mat(0.38)
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var flat := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))
		for i in _shadow_specs.size():
			var sp: Dictionary = _shadow_specs[i]
			var sz: float = sp["s"]
			mm.set_instance_transform(i, Transform3D(flat.scaled(Vector3(sz, sz, 1.0)), sp["p"]))
			mm.set_instance_color(i, Color.WHITE)
		mmi.multimesh = mm
		add_child(mmi)
		_shadow_specs.clear()


## Theme props flanking the course. Purely visual: MeshInstance3D only, no
## collision. Props are placed at |x| in [4.6, 7.6]; a few wide canopies can reach
## into [-4, 4] but never onto the course (|x| <= 2.5), so they cannot block the
## runner or the autopilot. Every prop stands on a small floating island slab so the
## side scenery is grounded rather than hovering over the void.
## Seeded RNG = reproducible layout (testable, no per-run flicker).
func _build_decorations() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + Game.level_index
	var z_top: float = 8.0
	if _strips.size() > 0:
		z_top = float(_strips[0]["z0"])
	var theme: String = cfg.get("decor", cfg["name"])
	var stone: Color = cfg["stone"]
	var z := z_top - 6.0
	var tuft_themes := ["grass", "mountain", "bamboo", "mushroom", "frost", "icy", "desert", "mirror", "aurora", "ruins"]
	while z > goal_z - 4.0:
		for side in [-1.0, 1.0]:
			if rng.randf() < 0.78:
				var px: float = float(side) * rng.randf_range(4.6, 7.6)
				var pz := z + rng.randf_range(-2.0, 2.0)
				# Grounding island under the prop (visual only, no collision).
				var iw := rng.randf_range(2.4, 3.2)
				var id := rng.randf_range(2.4, 3.2)
				_prop_box(px, TOP_Y - 0.35, pz, Vector3(iw, 0.7, id), stone.darkened(0.32), 0.98)
				# VFX pass 2: themed ground cap on the island (grass-top vs
				# earthy-side read; colour comes from the level palette).
				_prop_box(px, TOP_Y + 0.03, pz, Vector3(iw * 0.96, 0.14, id * 0.96), cfg["grass"], 0.95)
				# VFX pass 2: grass tufts (shared cone mesh; organic themes
				# only, capped 2 per island).
				if tuft_themes.has(theme) and rng.randf() < 0.7:
					for k in 2:
						_prop_cone(px + rng.randf_range(-iw * 0.35, iw * 0.35), TOP_Y + 0.22,
								pz + rng.randf_range(-id * 0.35, id * 0.35),
								Vector3(0.14, 0.34, 0.14), cfg["grass"].lightened(0.10), 0.95)
				_spawn_prop(theme, px, pz, rng)
		z -= rng.randf_range(5.0, 9.0)
	# VFX pass 2: a few soft clouds for outdoor themes (batched spheres,
	# no shadows; fog softens them into the sky gradient).
	var cloud_themes := ["grass", "sky", "mountain", "frost", "icy", "desert", "mushroom", "bamboo"]
	if cloud_themes.has(theme):
		for k in 3:
			var cx := rng.randf_range(-18.0, 18.0)
			var cz := rng.randf_range(goal_z - 10.0, z_top)
			var cy := rng.randf_range(9.0, 14.0)
			var cw := rng.randf_range(2.5, 4.5)
			_prop_blob(cx, cy, cz, Vector3(cw, cw * 0.45, cw * 0.7), Color(1, 1, 1), 1.0, true)
			_prop_blob(cx + cw * 0.4, cy - 0.2, cz + 0.3, Vector3(cw * 0.6, cw * 0.3, cw * 0.5),
					Color(0.96, 0.97, 1.0), 1.0, true)


func _spawn_prop(theme: String, x: float, z: float, rng: RandomNumberGenerator) -> void:
	match theme:
		"grass":
			var r := rng.randf()
			if r < 0.4:
				_tree(x, z, rng)
			elif r < 0.7:
				_flower_patch(x, z, rng)
			else:
				_hay_bale(x, z, rng)
		"canyon":
			var r := rng.randf()
			if r < 0.35:
				_cactus(x, z, rng)
			elif r < 0.65:
				_rock(x, z, rng, cfg["stone"])
			elif r < 0.85:
				_boulder_arch(x, z, rng)
			else:
				_tumbleweed(x, z, rng)
		"frost":
			var r := rng.randf()
			if r < 0.4:
				_ice_crystal(x, z, rng)
			elif r < 0.7:
				_igloo(x, z, rng)
			else:
				_frozen_fountain(x, z, rng)
		"desert":
			var r := rng.randf()
			if r < 0.3:
				_dune(x, z, rng)
			elif r < 0.55:
				_cactus(x, z, rng)
			elif r < 0.75:
				_rock(x, z, rng, cfg["stone"])
			elif r < 0.9:
				_palm_oasis(x, z, rng)
			else:
				_bone_patch(x, z, rng)
		"icy":
			var r := rng.randf()
			if r < 0.4:
				_ice_spire(x, z, rng)
			elif r < 0.7:
				_pine(x, z, rng)
			else:
				_ice_spire_cluster(x, z, rng)
		"lava":
			var r := rng.randf()
			if r < 0.35:
				_spike(x, z, rng, Color(0.15, 0.10, 0.10))
			elif r < 0.65:
				_glow_rock(x, z, rng, Color(0.9, 0.35, 0.1))
			elif r < 0.85:
				_lava_fountain(x, z, rng)
			else:
				_obsidian_spike(x, z, rng)
		"sky":
			var r := rng.randf()
			if r < 0.3:
				_cloud_puff(x, z, rng)
			elif r < 0.55:
				_ruin_arch(x, z, rng)
			elif r < 0.75:
				_lantern(x, z, rng)
			elif r < 0.9:
				_floating_rune(x, z, rng)
			else:
				_chain_anchor(x, z, rng)
		"mushroom":
			var r := rng.randf()
			if r < 0.45:
				_mushroom(x, z, rng)
			elif r < 0.75:
				_fern(x, z, rng)
			else:
				_glow_shroom_cluster(x, z, rng)
		"crystal":
			if rng.randf() < 0.6:
				_crystal_cluster(x, z, rng)
			else:
				_crystal_geode(x, z, rng)
		"mountain":
			var r := rng.randf()
			if r < 0.4:
				_pine(x, z, rng)
			elif r < 0.7:
				_cairn(x, z, rng)
			elif r < 0.85:
				_flag_pole(x, z, rng)
			else:
				_cairn_stack(x, z, rng)
		"bamboo":
			var r := rng.randf()
			if r < 0.5:
				_bamboo(x, z, rng)
			elif r < 0.75:
				_rock(x, z, rng, cfg["stone"])
			else:
				_bamboo_pile(x, z, rng)
		"ruins":
			var r := rng.randf()
			if r < 0.35:
				_broken_pillar(x, z, rng)
			elif r < 0.65:
				_rubble(x, z, rng)
			elif r < 0.8:
				_stone_lantern(x, z, rng)
			elif r < 0.9:
				_banner_pole(x, z, rng)
			else:
				_watchtower(x, z, rng)
		"aurora":
			var r := rng.randf()
			if r < 0.4:
				_light_pillar(x, z, rng)
			elif r < 0.75:
				_snow_mound(x, z, rng)
			else:
				_aurora_obelisk(x, z, rng)
		"mirror":
			var r := rng.randf()
			if r < 0.35:
				_reed(x, z, rng)
			elif r < 0.65:
				_mirror_pillar(x, z, rng)
			elif r < 0.85:
				_lily_pad(x, z, rng)
			else:
				_water_spout(x, z, rng)
		"volcano":
			var r := rng.randf()
			if r < 0.3:
				_ash_dune(x, z, rng)
			elif r < 0.55:
				_obsidian_shard(x, z, rng)
			elif r < 0.75:
				_ember_rock(x, z, rng)
			elif r < 0.9:
				_fumarole(x, z, rng)
			else:
				_lava_bomb(x, z, rng)
		"cyber":
			var r := rng.randf()
			if r < 0.25:
				_neon_sign(x, z, rng)
			elif r < 0.45:
				_antenna(x, z, rng)
			elif r < 0.65:
				_ac_unit(x, z, rng)
			elif r < 0.85:
				_glow_vent(x, z, rng)
			else:
				_holo_board(x, z, rng)
		"space":
			var r := rng.randf()
			if r < 0.25:
				_console_panel(x, z, rng)
			elif r < 0.45:
				_pipe_run(x, z, rng)
			elif r < 0.65:
				_docking_clamp(x, z, rng)
			elif r < 0.8:
				_warning_stripes(x, z, rng)
			elif r < 0.88:
				_satellite_dish(x, z, rng)
			elif r < 0.95:
				_solar_panel(x, z, rng)
			else:
				_cargo_pod(x, z, rng)
		_:
			_rock(x, z, rng, cfg["stone"])


# --- prop builders (low-poly boxes, base sits on TOP_Y = island top) ---

func _tree(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# VFX pass 2: tapered trunk + 3 overlapping foliage spheres in varied
	# greens (layered canopy reads dimensional; boxes read as flat cubes).
	var h := rng.randf_range(2.2, 3.6)
	var trunk: Color = cfg["dirt"].darkened(0.10)
	_prop_box(x, TOP_Y + h * 0.28, z, Vector3(0.44, h * 0.56, 0.44), trunk, 0.95)
	_prop_box(x, TOP_Y + h * 0.78, z, Vector3(0.30, h * 0.48, 0.30), trunk.lightened(0.06), 0.95)
	var g: Color = cfg["grass"]
	_prop_blob(x, TOP_Y + h + 0.45, z, Vector3(2.0, 1.55, 2.0), g.darkened(0.14), 0.92)
	_prop_blob(x + rng.randf_range(-0.35, 0.35), TOP_Y + h + 1.15, z + rng.randf_range(-0.35, 0.35),
			Vector3(1.5, 1.25, 1.5), g, 0.92, false, rng.randf_range(0.0, TAU))
	_prop_blob(x + rng.randf_range(-0.2, 0.2), TOP_Y + h + 1.80, z + rng.randf_range(-0.2, 0.2),
			Vector3(0.95, 0.85, 0.95), g.lightened(0.14), 0.92)
	_prop_shadow(x, z, 2.8)


func _cactus(x: float, z: float, rng: RandomNumberGenerator) -> void:
	var h := rng.randf_range(1.6, 2.6)
	var g := Color(0.30, 0.55, 0.30)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(0.5, h, 0.5), g)
	_prop_box(x + 0.5, TOP_Y + h * 0.6, z, Vector3(0.6, 0.35, 0.35), g)
	_prop_box(x + 0.75, TOP_Y + h * 0.6 + 0.4, z, Vector3(0.35, 0.8, 0.35), g)
	# VFX pass 2: rounded caps so the arms/trunk do not end in flat cubes.
	_prop_blob(x, TOP_Y + h + 0.05, z, Vector3(0.5, 0.3, 0.5), g.lightened(0.08), 0.9)
	_prop_blob(x + 0.75, TOP_Y + h * 0.6 + 0.82, z, Vector3(0.35, 0.22, 0.35), g.lightened(0.08), 0.9)
	_prop_shadow(x, z, 1.4)


func _rock(x: float, z: float, rng: RandomNumberGenerator, col: Color) -> void:
	# VFX pass 2: rounded boulder cluster (squashed spheres, random yaw)
	# instead of a single box.
	var s := rng.randf_range(0.8, 1.8)
	var c := col.darkened(rng.randf_range(0.0, 0.15))
	_prop_blob(x, TOP_Y + s * 0.26, z, Vector3(s, s * 0.55, s * 0.85), c, 0.98, false, rng.randf_range(0.0, TAU))
	if rng.randf() < 0.65:
		var s2 := s * rng.randf_range(0.35, 0.55)
		_prop_blob(x + rng.randf_range(-0.6, 0.6), TOP_Y + s2 * 0.22, z + rng.randf_range(-0.6, 0.6),
				Vector3(s2, s2 * 0.6, s2 * 0.9), c.lightened(0.06), 0.98, false, rng.randf_range(0.0, TAU))
	_prop_shadow(x, z, s * 1.6)


func _ice_crystal(x: float, z: float, rng: RandomNumberGenerator) -> void:
	var h := rng.randf_range(1.4, 2.8)
	var c := Color(0.55, 0.80, 0.95)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(0.5, h, 0.5), c, 0.3)
	_prop_box(x + 0.4, TOP_Y + h * 0.35, z + 0.3, Vector3(0.35, h * 0.6, 0.35), c, 0.3)


func _ice_spire(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Tall thin frozen spire (distinct from FROST's stubby ice crystals).
	var h := rng.randf_range(2.6, 4.2)
	var c := Color(0.62, 0.85, 1.0)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(0.34, h, 0.34), c, 0.25)
	_prop_box(x, TOP_Y + h + 0.2, z, Vector3(0.18, 0.5, 0.18), c, 0.2)


func _pine(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# VFX pass 2: cone tiers instead of stacked boxes (classic conifer read).
	var h := rng.randf_range(2.4, 3.8)
	_prop_box(x, TOP_Y + h * 0.3, z, Vector3(0.3, h * 0.6, 0.3), Color(0.35, 0.25, 0.16), 0.95)
	var g := Color(0.18, 0.42, 0.28)
	for k in 3:
		var s := 1.6 - k * 0.42
		_prop_cone(x, TOP_Y + h * 0.55 + k * 0.62, z, Vector3(s, 0.95, s), g.darkened(k * 0.05), 0.92)
	_prop_shadow(x, z, 2.0)


func _dune(x: float, z: float, rng: RandomNumberGenerator) -> void:
	var w := rng.randf_range(2.0, 3.0)
	var h := rng.randf_range(0.6, 1.1)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(w, h, w * 0.8), cfg["grass"], 0.98)


func _spike(x: float, z: float, rng: RandomNumberGenerator, col: Color) -> void:
	var h := rng.randf_range(1.2, 2.4)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(0.4, h, 0.4), col, 0.7)
	_prop_box(x, TOP_Y + h + 0.15, z, Vector3(0.2, 0.4, 0.2), col, 0.7)


func _glow_rock(x: float, z: float, rng: RandomNumberGenerator, col: Color) -> void:
	var s := rng.randf_range(0.7, 1.3)
	_prop_box(x, TOP_Y + s * 0.4, z, Vector3(s, s * 0.8, s), col.darkened(0.4), 0.8, col, true)


func _cloud_puff(x: float, z: float, rng: RandomNumberGenerator) -> void:
	var c := Color(0.95, 0.97, 1.0)
	var y := TOP_Y + rng.randf_range(1.5, 3.5)
	_prop_box(x, y, z, Vector3(2.2, 0.7, 1.4), c, 1.0)
	_prop_box(x + 0.6, y + 0.4, z, Vector3(1.2, 0.6, 1.0), c, 1.0)


func _ruin_arch(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Floating-ruin anchor for SKY_BRIDGE: two pillars + a lintel.
	var h := rng.randf_range(2.4, 3.4)
	var c: Color = cfg["stone"].darkened(0.1)
	_prop_box(x - 0.9, TOP_Y + h / 2.0, z, Vector3(0.4, h, 0.4), c, 0.9)
	_prop_box(x + 0.9, TOP_Y + h / 2.0, z, Vector3(0.4, h, 0.4), c, 0.9)
	_prop_box(x, TOP_Y + h + 0.2, z, Vector3(2.2, 0.4, 0.5), c, 0.9)


func _lantern(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Tethered lantern: a post + an emissive cube (sky-bridge anchor prop).
	var h := rng.randf_range(1.8, 2.6)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(0.16, h, 0.16), Color(0.3, 0.28, 0.26), 0.9)
	_prop_box(x, TOP_Y + h + 0.2, z, Vector3(0.4, 0.4, 0.4), Color(1.0, 0.85, 0.4), 0.5,
			Color(0.9, 0.6, 0.15), true)


func _mushroom(x: float, z: float, rng: RandomNumberGenerator) -> void:
	var h := rng.randf_range(1.4, 2.6)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(0.4, h, 0.4), Color(0.9, 0.88, 0.8), 0.9)
	var cw := rng.randf_range(1.6, 2.2)
	_prop_box(x, TOP_Y + h + 0.2, z, Vector3(cw, 0.5, cw), Color(0.8, 0.3, 0.35), 0.8,
			Color(0.4, 0.1, 0.12), true)


func _fern(x: float, z: float, rng: RandomNumberGenerator) -> void:
	var g := Color(0.25, 0.5, 0.28)
	for k in 3:
		var a := float(k) * 2.1
		_prop_box(x + cos(a) * 0.3, TOP_Y + 0.4, z + sin(a) * 0.3, Vector3(0.5, 0.12, 0.18), g)


func _crystal_cluster(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Glowing crystal stack (distinct shape from ice: stacked octahedron-ish boxes).
	var c := Color(0.55, 0.85, 0.95)
	var e := Color(0.2, 0.5, 0.6)
	var h := rng.randf_range(1.6, 2.8)
	_prop_box(x, TOP_Y + h * 0.3, z, Vector3(0.7, h * 0.6, 0.7), c, 0.3, e, true)
	_prop_box(x + 0.3, TOP_Y + h * 0.55, z + 0.2, Vector3(0.45, h * 0.5, 0.45), c, 0.3, e, true)
	_prop_box(x - 0.25, TOP_Y + h * 0.4, z - 0.2, Vector3(0.35, h * 0.4, 0.35), c, 0.3, e, true)


func _cairn(x: float, z: float, rng: RandomNumberGenerator) -> void:
	var col: Color = cfg["stone"]
	var y := TOP_Y
	for k in 3:
		var s := 0.9 - k * 0.22
		_prop_box(x, y + s * 0.3, z, Vector3(s, s * 0.6, s), col.darkened(0.1 * k), 0.95)
		y += s * 0.6


func _bamboo(x: float, z: float, rng: RandomNumberGenerator) -> void:
	var h := rng.randf_range(2.8, 4.4)
	var g := Color(0.45, 0.68, 0.30)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(0.18, h, 0.18), g, 0.8)
	_prop_box(x, TOP_Y + h * 0.5, z, Vector3(0.24, 0.1, 0.24), g.darkened(0.2), 0.8)
	_prop_box(x, TOP_Y + h * 0.8, z, Vector3(0.24, 0.1, 0.24), g.darkened(0.2), 0.8)


func _broken_pillar(x: float, z: float, rng: RandomNumberGenerator) -> void:
	var h := rng.randf_range(1.6, 3.0)
	var c: Color = cfg["stone"]
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(0.5, h, 0.5), c, 0.92)
	_prop_box(x + 0.1, TOP_Y + h + 0.15, z, Vector3(0.6, 0.3, 0.6), c.darkened(0.1), 0.92)


func _rubble(x: float, z: float, rng: RandomNumberGenerator) -> void:
	var c: Color = cfg["stone"].darkened(0.15)
	for k in 4:
		var s := rng.randf_range(0.3, 0.7)
		_prop_box(x + rng.randf_range(-0.6, 0.6), TOP_Y + s * 0.3, z + rng.randf_range(-0.6, 0.6),
				Vector3(s, s * 0.6, s), c, 0.95)


func _light_pillar(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Emissive aurora light pillar (AURORA_FIELDS anchor prop).
	var h := rng.randf_range(3.0, 5.0)
	var c := Color(0.3, 0.9, 0.7)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(0.3, h, 0.3), c, 0.4, Color(0.15, 0.6, 0.45), true)


func _snow_mound(x: float, z: float, rng: RandomNumberGenerator) -> void:
	var w := rng.randf_range(1.2, 2.0)
	_prop_box(x, TOP_Y + w * 0.25, z, Vector3(w, w * 0.5, w), Color(0.88, 0.93, 0.98), 0.95)


func _reed(x: float, z: float, rng: RandomNumberGenerator) -> void:
	var g := Color(0.4, 0.55, 0.35)
	for k in 3:
		var h := rng.randf_range(1.0, 1.8)
		_prop_box(x + (k - 1) * 0.2, TOP_Y + h / 2.0, z, Vector3(0.08, h, 0.08), g, 0.85)


func _mirror_pillar(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Reflective pillar (MIRROR_LAKE): low metallic box.
	var h := rng.randf_range(1.6, 2.8)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(0.4, h, 0.4), Color(0.7, 0.8, 0.88), 0.15)


func _ash_dune(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# VOLCANO: grey ash dune (cool, distinct from LAVA_FIELDS' warm glow rocks).
	var w := rng.randf_range(2.0, 3.0)
	var h := rng.randf_range(0.5, 1.0)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(w, h, w * 0.85), Color(0.42, 0.40, 0.38), 0.98)


func _obsidian_shard(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# VOLCANO: dark glossy obsidian shard with a faint ember edge.
	var h := rng.randf_range(1.4, 2.6)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(0.3, h, 0.3), Color(0.10, 0.09, 0.12), 0.25)
	_prop_box(x, TOP_Y + h + 0.1, z, Vector3(0.14, 0.3, 0.14), Color(0.9, 0.4, 0.1), 0.5,
			Color(0.6, 0.2, 0.05), true)


func _ember_rock(x: float, z: float, rng: RandomNumberGenerator) -> void:
	var s := rng.randf_range(0.6, 1.1)
	_prop_box(x, TOP_Y + s * 0.4, z, Vector3(s, s * 0.8, s), Color(0.25, 0.22, 0.22), 0.9,
			Color(0.7, 0.25, 0.05), true)


# --- CYBER_ROOFTOPS decor props (neon signs / antenna / AC units / vents) ---

func _neon_sign(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Rooftop neon sign: dark post + frame with an emissive tube face.
	var neon := Color(0.1, 0.9, 1.0) if rng.randf() < 0.5 else Color(1.0, 0.2, 0.8)
	var h := rng.randf_range(1.4, 2.2)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(0.12, h, 0.12), Color(0.1, 0.1, 0.13), 0.8)
	_prop_box(x, TOP_Y + h + 0.35, z, Vector3(1.1, 0.7, 0.12), Color(0.06, 0.06, 0.09), 0.7)
	_prop_box(x, TOP_Y + h + 0.35, z - 0.08, Vector3(0.85, 0.45, 0.06), neon, 0.5, neon, true)


func _antenna(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Rooftop antenna mast with crossbar and an emissive red tip light.
	var h := rng.randf_range(2.2, 3.4)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(0.1, h, 0.1), Color(0.25, 0.26, 0.3), 0.6)
	_prop_box(x, TOP_Y + h * 0.7, z, Vector3(0.7, 0.08, 0.08), Color(0.25, 0.26, 0.3), 0.6)
	_prop_box(x, TOP_Y + h + 0.1, z, Vector3(0.16, 0.16, 0.16), Color(1.0, 0.25, 0.25), 0.5,
			Color(0.9, 0.15, 0.15), true)


func _ac_unit(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Rooftop AC / compressor box with a dark fan grille face.
	var w := rng.randf_range(0.8, 1.2)
	_prop_box(x, TOP_Y + w * 0.4, z, Vector3(w, w * 0.8, w), Color(0.35, 0.37, 0.42), 0.7)
	_prop_box(x, TOP_Y + w * 0.45, z - w / 2.0 - 0.03, Vector3(w * 0.7, w * 0.5, 0.06),
			Color(0.15, 0.16, 0.19), 0.6)


func _glow_vent(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Glowing roof vent: dark hood over an emissive cyan slot.
	_prop_box(x, TOP_Y + 0.35, z, Vector3(0.9, 0.7, 0.9), Color(0.18, 0.19, 0.23), 0.7)
	_prop_box(x, TOP_Y + 0.75, z, Vector3(0.7, 0.12, 0.7), Color(0.1, 0.85, 0.9), 0.5,
			Color(0.08, 0.65, 0.72), true)


# --- SPACE_STATION decor props (consoles / pipes / clamps / warning stripes) ---

func _console_panel(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Station console: dark pedestal with an emissive teal readout strip.
	_prop_box(x, TOP_Y + 0.45, z, Vector3(0.9, 0.9, 0.5), Color(0.2, 0.23, 0.27), 0.6)
	_prop_box(x, TOP_Y + 0.95, z - 0.1, Vector3(0.7, 0.1, 0.4), Color(0.1, 0.75, 0.8), 0.5,
			Color(0.08, 0.55, 0.6), true)


func _pipe_run(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Pipe run: a support post carrying two stacked horizontal pipes.
	var h := rng.randf_range(0.8, 1.3)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(0.16, h, 0.16), Color(0.3, 0.33, 0.38), 0.5)
	_prop_box(x, TOP_Y + h, z, Vector3(1.6, 0.22, 0.22), Color(0.4, 0.44, 0.5), 0.4)
	_prop_box(x, TOP_Y + h - 0.35, z + 0.3, Vector3(1.6, 0.18, 0.18), Color(0.33, 0.36, 0.42), 0.4)


func _docking_clamp(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Docking clamp: base plate + two opposing jaws + emissive guide light.
	_prop_box(x, TOP_Y + 0.15, z, Vector3(1.0, 0.3, 1.0), Color(0.24, 0.27, 0.32), 0.6)
	_prop_box(x - 0.35, TOP_Y + 0.6, z, Vector3(0.2, 0.6, 0.5), Color(0.35, 0.38, 0.44), 0.5)
	_prop_box(x + 0.35, TOP_Y + 0.6, z, Vector3(0.2, 0.6, 0.5), Color(0.35, 0.38, 0.44), 0.5)
	_prop_box(x, TOP_Y + 0.32, z, Vector3(0.3, 0.08, 0.3), Color(0.1, 0.8, 0.85), 0.5,
			Color(0.08, 0.6, 0.65), true)


func _warning_stripes(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Warning stripes: low kerb with alternating emissive amber / dark segments.
	for k in 3:
		var amber := k % 2 == 0
		var col := Color(0.9, 0.7, 0.1) if amber else Color(0.12, 0.12, 0.14)
		var emis := Color(0.6, 0.45, 0.05) if amber else Color(0, 0, 0)
		_prop_box(x + (k - 1) * 0.45, TOP_Y + 0.2, z, Vector3(0.4, 0.4, 0.5), col, 0.7,
				emis, amber)


# --- W2 new theme props (30 builders, all wired into _spawn_prop) ------------
# Each builder adds a recognisable new silhouette per theme (not a recolor):
# all boxes go through _prop_box, so they batch into the MultiMesh groups and
# cost zero extra nodes. Bases sit on TOP_Y; footprints stay <= ~2 m so props
# at |x| in [4.6, 7.6] never reach the course (|x| <= 2.5).

func _flower_patch(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Grass mound with coloured flower heads (grassland ground cover).
	_prop_box(x, TOP_Y + 0.15, z, Vector3(1.6, 0.3, 1.6), Color(0.25, 0.5, 0.22), 0.95)
	var cols := [Color(0.95, 0.75, 0.2), Color(0.9, 0.35, 0.4),
			Color(0.75, 0.5, 0.9), Color(0.95, 0.95, 0.9)]
	for k in 4:
		var fx := x + rng.randf_range(-0.6, 0.6)
		var fz := z + rng.randf_range(-0.6, 0.6)
		_prop_box(fx, TOP_Y + 0.42, fz, Vector3(0.16, 0.16, 0.16), cols[k], 0.6,
				cols[k].darkened(0.4), true)


func _hay_bale(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Golden hay bale with binding bands (grassland farm accent).
	var h := rng.randf_range(0.7, 0.9)
	var g := Color(0.85, 0.7, 0.3)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(1.2, h, 0.9), g, 0.98)
	_prop_box(x, TOP_Y + h * 0.3, z, Vector3(1.24, 0.08, 0.94), Color(0.5, 0.35, 0.15), 0.9)
	_prop_box(x, TOP_Y + h * 0.7, z, Vector3(1.24, 0.08, 0.94), Color(0.5, 0.35, 0.15), 0.9)


func _boulder_arch(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Stone arch: two boulder legs + a lintel slab (canyon landmark).
	var c: Color = cfg["stone"].darkened(0.1)
	var h := rng.randf_range(1.8, 2.4)
	_prop_box(x - 0.9, TOP_Y + h / 2.0, z, Vector3(0.7, h, 0.7), c, 0.95)
	_prop_box(x + 0.9, TOP_Y + h / 2.0, z, Vector3(0.7, h, 0.7), c.darkened(0.08), 0.95)
	_prop_box(x, TOP_Y + h + 0.25, z, Vector3(2.6, 0.5, 0.8), c.lightened(0.06), 0.95)


func _tumbleweed(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Dry tumbleweed: a small tangle of crossed twigs (canyon floor).
	var c := Color(0.6, 0.48, 0.28)
	_prop_box(x, TOP_Y + 0.3, z, Vector3(0.55, 0.55, 0.55), c, 0.98)
	_prop_box(x, TOP_Y + 0.3, z, Vector3(0.7, 0.12, 0.12), c.darkened(0.15), 0.98)
	_prop_box(x, TOP_Y + 0.3, z, Vector3(0.12, 0.12, 0.7), c.darkened(0.15), 0.98)


func _igloo(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Snow igloo: block dome with a side entrance tunnel (frost camp).
	var c := Color(0.88, 0.93, 0.98)
	_prop_box(x, TOP_Y + 0.5, z, Vector3(1.8, 1.0, 1.8), c, 0.85)
	_prop_box(x, TOP_Y + 1.15, z, Vector3(1.3, 0.4, 1.3), c.lightened(0.05), 0.85)
	_prop_box(x + 1.0, TOP_Y + 0.35, z, Vector3(0.8, 0.7, 0.8), c.darkened(0.06), 0.85)


func _frozen_fountain(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Frozen fountain: stone basin with a halted ice jet (frost plaza).
	var s: Color = cfg["stone"].darkened(0.15)
	_prop_box(x, TOP_Y + 0.25, z, Vector3(1.6, 0.5, 1.6), s, 0.9)
	var ic := Color(0.6, 0.82, 0.95)
	_prop_box(x, TOP_Y + 0.9, z, Vector3(0.35, 0.9, 0.35), ic, 0.2)
	_prop_box(x, TOP_Y + 1.45, z, Vector3(0.55, 0.25, 0.55), ic.lightened(0.15), 0.15)


func _palm_oasis(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Palm oasis: small water pool + palm with four fronds (desert landmark).
	_prop_box(x, TOP_Y + 0.06, z, Vector3(1.8, 0.12, 1.8), Color(0.25, 0.5, 0.65), 0.3)
	var h := rng.randf_range(1.8, 2.4)
	_prop_box(x + 0.5, TOP_Y + h / 2.0, z, Vector3(0.28, h, 0.28), Color(0.5, 0.36, 0.2), 0.95)
	var g := Color(0.25, 0.55, 0.3)
	for k in 4:
		var a := TAU * k / 4.0
		_prop_box(x + 0.5 + cos(a) * 0.5, TOP_Y + h + 0.1, z + sin(a) * 0.5,
				Vector3(0.9, 0.12, 0.3), g, 0.9)


func _bone_patch(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Bleached bone patch: ribs + half-buried skull (desert remains).
	var b := Color(0.88, 0.85, 0.75)
	for k in 3:
		_prop_box(x + (k - 1) * 0.35, TOP_Y + 0.35, z, Vector3(0.12, 0.7, 0.12), b, 0.8)
	_prop_box(x, TOP_Y + 0.72, z, Vector3(0.9, 0.12, 0.12), b.darkened(0.08), 0.8)
	_prop_box(x + 0.7, TOP_Y + 0.18, z + 0.3, Vector3(0.4, 0.35, 0.45), b, 0.8)


func _ice_spire_cluster(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Cluster of three frozen spires of different heights (icy cliffs).
	var c := Color(0.62, 0.85, 1.0)
	for k in 3:
		var h := rng.randf_range(1.2, 3.0)
		_prop_box(x + (k - 1) * 0.5, TOP_Y + h / 2.0, z + rng.randf_range(-0.3, 0.3),
				Vector3(0.3, h, 0.3), c, 0.25)


func _lava_fountain(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Lava fountain: dark vent cone with a glowing lava column (lava fields).
	_prop_box(x, TOP_Y + 0.3, z, Vector3(1.2, 0.6, 1.2), Color(0.2, 0.16, 0.15), 0.95)
	_prop_box(x, TOP_Y + 1.1, z, Vector3(0.4, 1.2, 0.4), Color(1.0, 0.45, 0.1), 0.5,
			Color(0.95, 0.3, 0.05), true)
	_prop_box(x, TOP_Y + 1.8, z, Vector3(0.22, 0.35, 0.22), Color(1.0, 0.7, 0.2), 0.4,
			Color(1.0, 0.5, 0.1), true)


func _obsidian_spike(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Single glossy obsidian spike with a side shard (volcanic glass).
	var h := rng.randf_range(1.6, 2.6)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(0.4, h, 0.4), Color(0.12, 0.10, 0.14), 0.15)
	_prop_box(x + 0.3, TOP_Y + h * 0.3, z + 0.2, Vector3(0.25, h * 0.5, 0.25),
			Color(0.16, 0.13, 0.18), 0.15)


func _floating_rune(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Floating rune slab with a glow seam (sky-bridge waymarker).
	_prop_box(x, TOP_Y + 1.6, z, Vector3(0.9, 1.2, 0.18), Color(0.55, 0.65, 0.85), 0.6)
	_prop_box(x, TOP_Y + 1.6, z, Vector3(0.5, 0.5, 0.22), Color(0.4, 0.8, 1.0), 0.4,
			Color(0.3, 0.7, 1.0), true)


func _chain_anchor(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Anchor block with a hanging chain (sky-bridge mooring).
	var s: Color = cfg["stone"].darkened(0.2)
	_prop_box(x, TOP_Y + 0.4, z, Vector3(0.8, 0.8, 0.8), s, 0.9)
	var m := Color(0.35, 0.35, 0.4)
	for k in 4:
		_prop_box(x, TOP_Y + 1.0 + k * 0.45, z, Vector3(0.14, 0.3, 0.14), m, 0.5)


func _glow_shroom_cluster(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Cluster of glowing mushrooms (grove night light).
	var stem := Color(0.8, 0.78, 0.7)
	var cap := Color(0.4, 0.9, 0.6)
	for k in 3:
		var h := rng.randf_range(0.5, 1.1)
		var ox := rng.randf_range(-0.6, 0.6)
		var oz := rng.randf_range(-0.6, 0.6)
		_prop_box(x + ox, TOP_Y + h / 2.0, z + oz, Vector3(0.16, h, 0.16), stem, 0.9)
		_prop_box(x + ox, TOP_Y + h + 0.1, z + oz, Vector3(0.5, 0.22, 0.5), cap, 0.5,
				Color(0.2, 0.7, 0.4), true)


func _crystal_geode(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Cracked geode: rocky shell with a glowing crystal interior (cavern).
	var shell: Color = cfg["stone"].darkened(0.25)
	_prop_box(x, TOP_Y + 0.4, z, Vector3(1.3, 0.8, 1.0), shell, 0.95)
	_prop_box(x - 0.5, TOP_Y + 0.7, z, Vector3(0.4, 1.0, 0.9), shell.darkened(0.1), 0.95)
	_prop_box(x + 0.5, TOP_Y + 0.7, z, Vector3(0.4, 1.0, 0.9), shell.darkened(0.1), 0.95)
	_prop_box(x, TOP_Y + 0.55, z, Vector3(0.5, 0.5, 0.5), Color(0.5, 0.8, 1.0), 0.25,
			Color(0.25, 0.55, 0.85), true)


func _flag_pole(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Summit flag pole with a red pennant (mountain waypoint).
	_prop_box(x, TOP_Y + 1.4, z, Vector3(0.12, 2.8, 0.12), Color(0.5, 0.42, 0.32), 0.9)
	_prop_box(x + 0.4, TOP_Y + 2.5, z, Vector3(0.7, 0.45, 0.06), Color(0.85, 0.25, 0.2), 0.8)


func _cairn_stack(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Balanced cairn stack of five stones (mountain trail marker).
	var c: Color = cfg["stone"]
	var y := TOP_Y
	for k in 5:
		var s := 0.7 - k * 0.11
		_prop_box(x + rng.randf_range(-0.06, 0.06), y + s * 0.3, z,
				Vector3(s, s * 0.6, s * 0.9), c.darkened(0.05 * k), 0.98)
		y += s * 0.6


func _bamboo_pile(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Leaning pile of harvested bamboo poles (forest camp supply).
	var g := Color(0.45, 0.62, 0.30)
	var h := rng.randf_range(1.4, 2.0)
	for k in 4:
		var ox := (k - 1.5) * 0.22
		var ph := h - k * 0.12
		_prop_box(x + ox, TOP_Y + ph / 2.0, z + rng.randf_range(-0.15, 0.15),
				Vector3(0.16, ph, 0.16), g.darkened(0.06 * k), 0.9)
	_prop_box(x, TOP_Y + h * 0.5, z, Vector3(1.0, 0.1, 0.5), Color(0.55, 0.45, 0.25), 0.9)


func _stone_lantern(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Stone lantern: base, post, glowing window, cap (ruined castle path light).
	var s: Color = cfg["stone"].darkened(0.18)
	_prop_box(x, TOP_Y + 0.2, z, Vector3(0.6, 0.4, 0.6), s, 0.95)
	_prop_box(x, TOP_Y + 0.7, z, Vector3(0.25, 0.6, 0.25), s, 0.95)
	_prop_box(x, TOP_Y + 1.15, z, Vector3(0.45, 0.35, 0.45), Color(0.95, 0.8, 0.4), 0.5,
			Color(0.9, 0.65, 0.2), true)
	_prop_box(x, TOP_Y + 1.45, z, Vector3(0.65, 0.18, 0.65), s.darkened(0.1), 0.95)


func _banner_pole(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Banner pole with a hanging cloth (ruins heraldry).
	_prop_box(x, TOP_Y + 1.5, z, Vector3(0.12, 3.0, 0.12), Color(0.4, 0.34, 0.26), 0.9)
	_prop_box(x, TOP_Y + 2.9, z, Vector3(0.9, 0.1, 0.1), Color(0.4, 0.34, 0.26), 0.9)
	_prop_box(x, TOP_Y + 2.0, z, Vector3(0.7, 1.6, 0.05), Color(0.55, 0.15, 0.2), 0.85)


func _watchtower(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Wooden watchtower: four legs, platform, cabin, roof (ruins lookout).
	var w := Color(0.42, 0.32, 0.2)
	for k in 4:
		var ox := -0.55 if k % 2 == 0 else 0.55
		var oz := -0.55 if k < 2 else 0.55
		_prop_box(x + ox, TOP_Y + 1.3, z + oz, Vector3(0.18, 2.6, 0.18), w, 0.95)
	_prop_box(x, TOP_Y + 2.7, z, Vector3(1.5, 0.2, 1.5), w.darkened(0.08), 0.95)
	_prop_box(x, TOP_Y + 3.3, z, Vector3(1.1, 1.0, 1.1), w.darkened(0.15), 0.95)
	_prop_box(x, TOP_Y + 3.95, z, Vector3(1.4, 0.3, 1.4), Color(0.5, 0.2, 0.15), 0.9)


func _aurora_obelisk(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Aurora obelisk: dark monolith with a teal glow seam (aurora landmark).
	var h := rng.randf_range(2.4, 3.4)
	_prop_box(x, TOP_Y + h / 2.0, z, Vector3(0.6, h, 0.6), Color(0.16, 0.2, 0.28), 0.7)
	_prop_box(x, TOP_Y + h * 0.55, z, Vector3(0.66, h * 0.5, 0.14), Color(0.3, 0.9, 0.8), 0.4,
			Color(0.2, 0.8, 0.7), true)
	_prop_box(x, TOP_Y + h + 0.15, z, Vector3(0.35, 0.35, 0.35), Color(0.3, 0.9, 0.8), 0.3,
			Color(0.25, 0.85, 0.75), true)


func _lily_pad(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Lily pads: flat green discs with a flower (mirror lake shallows).
	var g := Color(0.3, 0.6, 0.35)
	for k in 3:
		var s := rng.randf_range(0.5, 0.9)
		_prop_box(x + rng.randf_range(-0.7, 0.7), TOP_Y + 0.05, z + rng.randf_range(-0.7, 0.7),
				Vector3(s, 0.1, s), g, 0.8)
	_prop_box(x, TOP_Y + 0.18, z, Vector3(0.2, 0.16, 0.2), Color(0.95, 0.75, 0.85), 0.6)


func _water_spout(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Water spout: stone ring with a rising water column (mirror lake geyser).
	var s: Color = cfg["stone"].darkened(0.2)
	_prop_box(x, TOP_Y + 0.2, z, Vector3(1.0, 0.4, 1.0), s, 0.9)
	var w := Color(0.55, 0.75, 0.9)
	_prop_box(x, TOP_Y + 1.0, z, Vector3(0.25, 1.3, 0.25), w, 0.3)
	_prop_box(x, TOP_Y + 1.8, z, Vector3(0.45, 0.3, 0.45), w.lightened(0.2), 0.2)


func _fumarole(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Fumarole: cracked vent cone with pale steam puffs (volcano).
	_prop_box(x, TOP_Y + 0.25, z, Vector3(1.1, 0.5, 1.1), Color(0.25, 0.2, 0.18), 0.95)
	var st := Color(0.8, 0.8, 0.82)
	_prop_box(x, TOP_Y + 0.8, z, Vector3(0.3, 0.6, 0.3), st, 0.9)
	_prop_box(x + 0.15, TOP_Y + 1.3, z - 0.1, Vector3(0.45, 0.4, 0.45), st.lightened(0.08), 0.9)


func _lava_bomb(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Lava bomb: rounded dark rock with a glowing crack (volcanic ejecta).
	_prop_box(x, TOP_Y + 0.35, z, Vector3(0.8, 0.7, 0.8), Color(0.18, 0.14, 0.13), 0.9)
	_prop_box(x, TOP_Y + 0.35, z, Vector3(0.84, 0.12, 0.3), Color(1.0, 0.4, 0.08), 0.5,
			Color(0.9, 0.28, 0.04), true)


func _holo_board(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Holo board: emissive billboard on two posts (cyber advertising).
	var m := Color(0.2, 0.2, 0.24)
	_prop_box(x - 0.6, TOP_Y + 0.6, z, Vector3(0.12, 1.2, 0.12), m, 0.6)
	_prop_box(x + 0.6, TOP_Y + 0.6, z, Vector3(0.12, 1.2, 0.12), m, 0.6)
	_prop_box(x, TOP_Y + 1.6, z, Vector3(1.6, 0.9, 0.1), Color(0.1, 0.6, 0.9), 0.4,
			Color(0.1, 0.7, 1.0), true)
	_prop_box(x, TOP_Y + 1.6, z, Vector3(1.2, 0.12, 0.14), Color(0.9, 0.3, 0.8), 0.4,
			Color(0.9, 0.25, 0.8), true)


func _satellite_dish(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Satellite dish: mast + dish panel + feed (space station comms).
	var m := Color(0.5, 0.52, 0.58)
	_prop_box(x, TOP_Y + 0.8, z, Vector3(0.2, 1.6, 0.2), m, 0.6)
	_prop_box(x, TOP_Y + 1.8, z, Vector3(1.1, 0.15, 1.1), Color(0.75, 0.78, 0.85), 0.4)
	_prop_box(x, TOP_Y + 2.0, z, Vector3(0.15, 0.5, 0.15), m, 0.5)


func _solar_panel(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Solar panel: tilted dark-blue photovoltaic slab on a frame (station power).
	var m := Color(0.4, 0.42, 0.48)
	_prop_box(x, TOP_Y + 0.4, z, Vector3(0.15, 0.8, 0.15), m, 0.6)
	_prop_box(x, TOP_Y + 0.95, z, Vector3(1.5, 0.1, 1.0), Color(0.12, 0.18, 0.4), 0.25,
			Color(0.05, 0.1, 0.3), true)


func _cargo_pod(x: float, z: float, rng: RandomNumberGenerator) -> void:
	# Cargo pod: two stacked containers with corner posts (station storage).
	var cols := [Color(0.7, 0.4, 0.15), Color(0.2, 0.45, 0.6)]
	for k in 2:
		_prop_box(x + (k - 0.5) * 0.3, TOP_Y + 0.4 + k * 0.8, z, Vector3(1.4, 0.75, 0.8),
				cols[k], 0.8)
	_prop_box(x - 0.7, TOP_Y + 0.8, z, Vector3(0.1, 1.6, 0.1), Color(0.3, 0.3, 0.34), 0.7)
	_prop_box(x + 0.7, TOP_Y + 0.8, z, Vector3(0.1, 1.6, 0.1), Color(0.3, 0.3, 0.34), 0.7)


## Distant scenery: big desaturated shapes on the horizon so the world does not
## visibly end at the play lane. No collision, well outside [-8, 8]. Backdrop
## props cast no shadows (mobile draw-call hygiene). Per-level horizon style.
func _build_background() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 500 + Game.level_index
	var z_top: float = 8.0
	if _strips.size() > 0:
		z_top = float(_strips[0]["z0"])
	var style: String = cfg.get("horizon", "blocks")
	var stone: Color = cfg["stone"]
	var z := z_top
	while z > goal_z - 20.0:
		_spawn_bg(style, rng, stone, z)
		z -= rng.randf_range(12.0, 20.0)


func _spawn_bg(style: String, rng: RandomNumberGenerator, stone: Color, z: float) -> void:
	var base := Color(stone.r * 0.5, stone.g * 0.5, stone.b * 0.58)
	for side in [-1.0, 1.0]:
		var dist := rng.randf_range(15.0, 32.0)
		var sx := float(side) * dist
		var jz := z + rng.randf_range(-6.0, 6.0)
		match style:
			"hills":
				var h := rng.randf_range(4.0, 9.0)
				var w := rng.randf_range(7.0, 14.0)
				_prop_box(sx, TOP_Y + h / 2.0 - 2.5, jz, Vector3(w, h, w),
						cfg["grass"].darkened(0.25), 1.0, Color(0, 0, 0), false, true)
			"mesas":
				var h := rng.randf_range(5.0, 11.0)
				var w := rng.randf_range(6.0, 12.0)
				_prop_box(sx, TOP_Y + h / 2.0 - 2.5, jz, Vector3(w, h, w), base, 1.0,
						Color(0, 0, 0), false, true)
				_prop_box(sx, TOP_Y + h - 2.0, jz, Vector3(w * 0.7, 1.0, w * 0.7),
						base.lightened(0.1), 1.0, Color(0, 0, 0), false, true)
			"iceblocks":
				var h := rng.randf_range(3.0, 8.0)
				var w := rng.randf_range(5.0, 10.0)
				_prop_box(sx, TOP_Y + h / 2.0 - 2.5, jz, Vector3(w, h, w),
						Color(0.6, 0.72, 0.85), 0.6, Color(0, 0, 0), false, true)
			"dunes":
				var h := rng.randf_range(3.0, 6.0)
				var w := rng.randf_range(8.0, 15.0)
				_prop_box(sx, TOP_Y + h / 2.0 - 2.5, jz, Vector3(w, h, w * 0.8),
						cfg["grass"].darkened(0.1), 1.0, Color(0, 0, 0), false, true)
			"peaks":
				var h := rng.randf_range(7.0, 14.0)
				var w := rng.randf_range(6.0, 11.0)
				_prop_box(sx, TOP_Y + h / 2.0 - 2.5, jz, Vector3(w, h, w), base, 1.0,
						Color(0, 0, 0), false, true)
				_prop_box(sx, TOP_Y + h - 2.0, jz, Vector3(w * 0.45, 2.0, w * 0.45),
						Color(0.92, 0.95, 1.0), 0.9, Color(0, 0, 0), false, true)
			"caldera":
				# LAVA_FIELDS: dark rock mass + an emissive lava pool at its base.
				var h := rng.randf_range(5.0, 10.0)
				var w := rng.randf_range(6.0, 12.0)
				_prop_box(sx, TOP_Y + h / 2.0 - 2.5, jz, Vector3(w, h, w),
						stone.darkened(0.4), 1.0, Color(0, 0, 0), false, true)
				_prop_box(sx, TOP_Y - 0.5, jz, Vector3(w * 0.8, 0.3, w * 0.8),
						Color(1.0, 0.35, 0.08), 0.6, Color(0.8, 0.28, 0.06), true, true)
			"islands":
				# SKY_BRIDGE: floating island chunks at varied heights.
				var h := rng.randf_range(2.0, 5.0)
				var w := rng.randf_range(5.0, 10.0)
				var fy := TOP_Y + rng.randf_range(1.0, 6.0)
				_prop_box(sx, fy, jz, Vector3(w, h, w), base, 1.0, Color(0, 0, 0), false, true)
				_prop_box(sx, fy - h / 2.0 - 0.4, jz, Vector3(w * 0.6, 0.8, w * 0.6),
						stone.darkened(0.3), 1.0, Color(0, 0, 0), false, true)
			"grove":
				# MUSHROOM_GROVE: giant mushroom silhouettes.
				var h := rng.randf_range(5.0, 10.0)
				_prop_box(sx, TOP_Y + h / 2.0 - 2.5, jz, Vector3(1.2, h, 1.2),
						Color(0.85, 0.82, 0.75), 1.0, Color(0, 0, 0), false, true)
				_prop_box(sx, TOP_Y + h - 2.0, jz, Vector3(4.0, 1.2, 4.0),
						Color(0.7, 0.3, 0.35), 0.9, Color(0.3, 0.08, 0.1), true, true)
			"crystals":
				# CRYSTAL_CAVERN: glowing crystal spires.
				var h := rng.randf_range(4.0, 9.0)
				_prop_box(sx, TOP_Y + h / 2.0 - 2.5, jz, Vector3(1.4, h, 1.4),
						Color(0.5, 0.45, 0.7), 0.4, Color(0.25, 0.2, 0.45), true, true)
			"range":
				var h := rng.randf_range(6.0, 13.0)
				var w := rng.randf_range(7.0, 13.0)
				_prop_box(sx, TOP_Y + h / 2.0 - 2.5, jz, Vector3(w, h, w), base, 1.0,
						Color(0, 0, 0), false, true)
			"forest":
				# BAMBOO_FOREST: tall thin trunks.
				var h := rng.randf_range(8.0, 15.0)
				_prop_box(sx, TOP_Y + h / 2.0 - 2.5, jz, Vector3(0.8, h, 0.8),
						Color(0.35, 0.5, 0.3), 1.0, Color(0, 0, 0), false, true)
			"ruins":
				# RUINED_CASTLE: broken tower stumps.
				var h := rng.randf_range(4.0, 9.0)
				var w := rng.randf_range(3.0, 6.0)
				_prop_box(sx, TOP_Y + h / 2.0 - 2.5, jz, Vector3(w, h, w), base, 1.0,
						Color(0, 0, 0), false, true)
			"aurora":
				# AURORA_FIELDS: emissive vertical bands.
				var h := rng.randf_range(8.0, 16.0)
				_prop_box(sx, TOP_Y + h / 2.0 - 2.0, jz, Vector3(1.6, h, 1.6),
						Color(0.2, 0.7, 0.55), 0.5, Color(0.12, 0.5, 0.4), true, true)
			"mirror":
				# MIRROR_LAKE: a flat reflective plane + a few pillars.
				_prop_box(sx, TOP_Y - 1.5, jz, Vector3(16.0, 0.2, 12.0),
						Color(0.55, 0.68, 0.78), 0.1, Color(0, 0, 0), false, true)
				var h := rng.randf_range(3.0, 6.0)
				_prop_box(sx, TOP_Y + h / 2.0 - 1.4, jz, Vector3(1.0, h, 1.0),
						Color(0.7, 0.8, 0.88), 0.15, Color(0, 0, 0), false, true)
			"ash":
				# VOLCANO: grey ash dunes + a distant cone with an emissive crater,
				# plus a lava sea BELOW the course (structural separation from
				# LAVA_FIELDS' base-level pools).
				var h := rng.randf_range(3.0, 7.0)
				var w := rng.randf_range(8.0, 14.0)
				_prop_box(sx, TOP_Y + h / 2.0 - 2.5, jz, Vector3(w, h, w * 0.85),
						Color(0.38, 0.36, 0.34), 1.0, Color(0, 0, 0), false, true)
				if side < 0.0:
					# Lava sea BELOW the course: one wide emissive slab per z-segment
					# (gated to side<0 so it tiles once per segment), centred on x=0 and
					# ~12u under the running surface. Visual only (_prop_box adds no
					# collision) so it never affects the autopilot or jump geometry.
					_prop_box(0.0, TOP_Y - 12.0, jz, Vector3(72.0, 1.5, 30.0),
							Color(0.82, 0.26, 0.04), 0.6, Color(0.8, 0.2, 0.02), true, true)
					_prop_box(sx * 1.3, TOP_Y + 4.0, jz - 8.0, Vector3(10.0, 9.0, 10.0),
							Color(0.30, 0.28, 0.27), 1.0, Color(0, 0, 0), false, true)
					_prop_box(sx * 1.3, TOP_Y + 8.5, jz - 8.0, Vector3(3.0, 1.0, 3.0),
							Color(1.0, 0.45, 0.1), 0.6, Color(0.85, 0.3, 0.05), true, true)
			"cyber":
				# CYBER_ROOFTOPS: neon city towers RISING FROM BELOW the course.
				# Tall dark boxes rooted deep under the rooftops (grounded, not
				# floating), each with emissive neon strip accents (cyan/magenta)
				# and a rooftop beacon -- a neon cityscape below/around the run.
				var h := rng.randf_range(14.0, 26.0)
				var w := rng.randf_range(4.0, 8.0)
				var neon := Color(0.1, 0.9, 1.0) if rng.randf() < 0.5 else Color(1.0, 0.2, 0.8)
				_prop_box(sx, TOP_Y + h / 2.0 - 14.0, jz, Vector3(w, h, w),
						Color(0.05, 0.05, 0.09), 0.9, Color(0, 0, 0), false, true)
				# Vertical neon strips on two faces (emissive, no shadow).
				_prop_box(sx + w / 2.0 + 0.06, TOP_Y + h / 2.0 - 14.0, jz,
						Vector3(0.12, h * 0.8, 0.3), neon, 0.5, neon, true, true)
				_prop_box(sx, TOP_Y + h / 2.0 - 14.0, jz + w / 2.0 + 0.06,
						Vector3(0.3, h * 0.8, 0.12), neon, 0.5, neon, true, true)
				# Rooftop beacon at the tower top.
				_prop_box(sx, TOP_Y + h - 14.0 + 0.3, jz, Vector3(0.4, 0.6, 0.4),
						neon, 0.5, neon, true, true)
			"space":
				# SPACE_STATION: connected station modules at side distances --
				# a grounded hull spine with attached module boxes and a docking
				# arm (the station itself never floats). Emissive panel lines,
				# a starfield above, and floating asteroids BEYOND the station
				# (only the asteroids float).
				var w := rng.randf_range(6.0, 10.0)
				var hull := Color(0.13, 0.15, 0.19)
				_prop_box(sx, TOP_Y - 3.0, jz, Vector3(w, 5.0, w * 1.6), hull, 0.7,
						Color(0, 0, 0), false, true)
				# Emissive panel line wrapping the hull.
				_prop_box(sx, TOP_Y - 1.6, jz, Vector3(w + 0.1, 0.15, w * 1.6 + 0.1),
						Color(0.1, 0.8, 0.85), 0.5, Color(0.08, 0.6, 0.65), true, true)
				# Attached module + docking arm bridging module to hull.
				var mw := w * 0.55
				var mjz := jz + rng.randf_range(-4.0, 4.0)
				_prop_box(sx * 0.72, TOP_Y - 2.2, mjz, Vector3(mw, mw, mw),
						hull.lightened(0.06), 0.7, Color(0, 0, 0), false, true)
				_prop_box(sx * 0.86, TOP_Y - 2.2, mjz, Vector3(absf(sx) * 0.32, 0.5, 0.5),
						hull.lightened(0.1), 0.7, Color(0, 0, 0), false, true)
				# Starfield: small emissive dots scattered above/beyond.
				for k in 5:
					_prop_box(sx + rng.randf_range(-10.0, 10.0),
							TOP_Y + rng.randf_range(6.0, 18.0),
							jz + rng.randf_range(-10.0, 10.0),
							Vector3(0.15, 0.15, 0.15), Color(0.9, 0.95, 1.0), 0.5,
							Color(0.8, 0.85, 1.0), true, true)
				# Floating asteroids BEYOND the station (only these float).
				if rng.randf() < 0.5:
					var aw := rng.randf_range(1.0, 2.5)
					_prop_box(sx * 1.6, TOP_Y + rng.randf_range(2.0, 8.0),
							jz + rng.randf_range(-8.0, 8.0), Vector3(aw, aw * 0.8, aw),
							Color(0.25, 0.24, 0.26), 1.0, Color(0, 0, 0), false, true)
			_:
				var h := rng.randf_range(4.0, 13.0)
				var w := rng.randf_range(6.0, 15.0)
				_prop_box(sx, TOP_Y + h / 2.0 - 2.5, jz, Vector3(w, h, w), base, 1.0,
						Color(0, 0, 0), false, true)


func _build_collision(boxes: Array) -> void:
	_terrain_body = StaticBody3D.new()
	_terrain_body.name = "TerrainBody"
	add_child(_terrain_body)
	for b in boxes:
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = b["size"]
		col.shape = shape
		col.position = b["min"] + b["size"] / 2.0
		_terrain_body.add_child(col)


func _build_chunk_meshes(boxes: Array) -> void:
	var chunk_quads := {}
	for b in boxes:
		var mn: Vector3 = b["min"]
		var sz: Vector3 = b["size"]
		var gold: bool = b["gold"]
		var nx := int(sz.x / VOXEL)
		var nz := int(sz.z / VOXEL)
		for ix in range(nx):
			for iz in range(nz):
				var x0 := mn.x + ix * VOXEL
				var z0 := mn.z + iz * VOXEL
				var key := _chunk_key(x0, z0)
				if not chunk_quads.has(key):
					chunk_quads[key] = []
				(chunk_quads[key] as Array).append({"x0": x0, "z0": z0, "gold": gold})
		var key0 := _chunk_key(mn.x, mn.z)
		if not chunk_quads.has(key0):
			chunk_quads[key0] = []
		(chunk_quads[key0] as Array).append({"side": true, "box_min": mn, "box_size": sz, "gold": gold})
	for key in chunk_quads:
		_build_single_mesh(key, chunk_quads[key])


func _chunk_key(x: float, z: float) -> Vector2i:
	return Vector2i(int(floor(x / CHUNK)), int(floor(z / CHUNK)))


func _build_single_mesh(key: Vector2i, quads: Array) -> void:
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	for q in quads:
		if q.has("side"):
			_emit_sides(verts, normals, colors, uvs, q["box_min"], q["box_size"], q["gold"])
		else:
			_emit_top(verts, normals, colors, uvs, q["x0"], q["z0"], q["gold"])
	if verts.is_empty():
		return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	# W2 perf: share ONE terrain material across every chunk mesh of the level
	# (was a fresh StandardMaterial3D per chunk -> hundreds of unique materials).
	if _terrain_mat == null:
		_terrain_mat = StandardMaterial3D.new()
		_terrain_mat.vertex_color_use_as_albedo = true
		_terrain_mat.roughness = 0.9
		# VFX: world-space mottling + bump. The mesher now emits planar world
		# UVs, so the texture maps without uv1_triplanar (which costs ~1 ms of
		# build time per material). No rim on the floor.
		_terrain_mat.albedo_texture = GlowFx.detail_texture()
		GlowFx.decorate(_terrain_mat, 0.35, 0.0, 0.45)
	mesh.surface_set_material(0, _terrain_mat)
	var mi := MeshInstance3D.new()
	mi.name = "Chunk_%d_%d" % [key.x, key.y]
	mi.mesh = mesh
	add_child(mi)


## Deterministic per-voxel brightness jitter (hash of grid coords) so large flat
## surfaces read as subtly textured without extra nodes, textures or shaders
## (mobile-cheap: pure vertex colour, zero runtime cost).
func _voxel_jitter(x: int, z: int) -> float:
	var h := (x * 73856093) ^ (z * 19349663)
	return (float(h % 97) / 97.0 - 0.5) * 0.07


func _emit_top(verts: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, uvs: PackedVector2Array, x0: float, z0: float, gold: bool) -> void:
	var y := TOP_Y
	var c := Color(1.0, 0.8, 0.2) if gold else _col_grass
	c = c.lightened(_voxel_jitter(int(x0), int(z0)))
	var a := Vector3(x0, y, z0)
	var b := Vector3(x0 + VOXEL, y, z0)
	var cc := Vector3(x0 + VOXEL, y, z0 + VOXEL)
	var d := Vector3(x0, y, z0 + VOXEL)
	var n := Vector3.UP
	verts.append_array([a, b, cc, a, cc, d])
	# VFX: world-XZ UVs so the mottle texture tiles 1 m per repeat without
	# uv1_triplanar (triplanar costs ~1 ms of build time per material).
	uvs.append_array([Vector2(x0, z0), Vector2(x0 + VOXEL, z0), Vector2(x0 + VOXEL, z0 + VOXEL),
			Vector2(x0, z0), Vector2(x0 + VOXEL, z0 + VOXEL), Vector2(x0, z0 + VOXEL)])
	for i in range(6):
		normals.append(n)
		colors.append(c)


func _emit_sides(verts: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, uvs: PackedVector2Array, mn: Vector3, sz: Vector3, gold: bool) -> void:
	var c := Color(1.0, 0.8, 0.2) if gold else _col_dirt
	c = c.lightened(_voxel_jitter(int(mn.x), int(mn.z)))
	var y0 := mn.y
	var y1 := TOP_Y
	var x0 := mn.x
	var x1 := mn.x + sz.x
	var z0 := mn.z
	var z1 := mn.z + sz.z
	# Two-tone side bands: a lighter "edge trim" strip along the top rim and a
	# darker base, so platform edges read as bevelled trim instead of flat walls.
	var ym := y0 + (y1 - y0) * 0.7
	var c_trim := c.lightened(0.10)
	var c_base := c.darkened(0.12)
	_quads(verts, normals, colors, uvs, [Vector3(x0, y0, z1), Vector3(x0, y0, z0), Vector3(x0, ym, z0), Vector3(x0, ym, z1)], Vector3.LEFT, c_base)
	_quads(verts, normals, colors, uvs, [Vector3(x0, ym, z1), Vector3(x0, ym, z0), Vector3(x0, y1, z0), Vector3(x0, y1, z1)], Vector3.LEFT, c_trim)
	_quads(verts, normals, colors, uvs, [Vector3(x1, y0, z0), Vector3(x1, y0, z1), Vector3(x1, ym, z1), Vector3(x1, ym, z0)], Vector3.RIGHT, c_base)
	_quads(verts, normals, colors, uvs, [Vector3(x1, ym, z0), Vector3(x1, ym, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0)], Vector3.RIGHT, c_trim)
	_quads(verts, normals, colors, uvs, [Vector3(x1, y0, z1), Vector3(x0, y0, z1), Vector3(x0, ym, z1), Vector3(x1, ym, z1)], Vector3.BACK, c_base)
	_quads(verts, normals, colors, uvs, [Vector3(x1, ym, z1), Vector3(x0, ym, z1), Vector3(x0, y1, z1), Vector3(x1, y1, z1)], Vector3.BACK, c_trim)
	_quads(verts, normals, colors, uvs, [Vector3(x0, y0, z0), Vector3(x1, y0, z0), Vector3(x1, ym, z0), Vector3(x0, ym, z0)], Vector3.FORWARD, c_base)
	_quads(verts, normals, colors, uvs, [Vector3(x0, ym, z0), Vector3(x1, ym, z0), Vector3(x1, y1, z0), Vector3(x0, y1, z0)], Vector3.FORWARD, c_trim)


func _quads(verts: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray, uvs: PackedVector2Array, corners: Array, n: Vector3, c: Color) -> void:
	verts.append_array([corners[0], corners[1], corners[2], corners[0], corners[2], corners[3]])
	# VFX: planar UVs from the face normal (X faces -> z/y, Z faces -> x/y,
	# Y faces -> x/z) so the mottle texture tiles in world metres.
	for p in [corners[0], corners[1], corners[2], corners[0], corners[2], corners[3]]:
		var pv: Vector3 = p
		if absf(n.x) > 0.5:
			uvs.append(Vector2(pv.z, pv.y))
		elif absf(n.z) > 0.5:
			uvs.append(Vector2(pv.x, pv.y))
		else:
			uvs.append(Vector2(pv.x, pv.z))
	for i in range(6):
		normals.append(n)
		colors.append(c)


func _build_obstacles() -> void:
	var count: int = cfg["obstacles"]
	if count <= 0:
		return
	var eligible: Array = []
	for s in _strips:
		if s.get("start", false) or s.get("finish", false):
			continue
		# Mechanic strips (beam / crumble / conveyor / bounce) are kept clear of
		# obstacles: a beam is too narrow to dodge on, and a crumbling/conveyor
		# floor plus a dodge is an unfair combination. Width >= 4.0 keeps the
		# autopilot's +/-1.1 m avoidance lane on the floor.
		if s.get("beam", false) or s.get("crumble", false):
			continue
		if float(s["w"]) >= 4.0:
			eligible.append(s)
	var n := mini(count, eligible.size())
	var rng := RandomNumberGenerator.new()
	rng.seed = 700 + Game.level_index
	# W2 scene: per-theme obstacle look (>= 4 distinct styles across LEVELS).
	var style := String(cfg.get("obstacle_style", "crate"))
	for k in range(n):
		var s: Dictionary = eligible[k]
		var oz := (float(s["z0"]) + float(s["z1"])) / 2.0
		# Size + tint variety so obstacles are not identical grey cubes. Kept
		# at x=0 so the autopilot's forward ray always sees and dodges them.
		# oh min 1.0 > autopilot ray height 0.9008 (obstacle always visible to bot);
		# ow max 1.0 keeps avoidance-lane margin >= 0.2 m (lane 1.1 - radius 0.4 - ow/2).
		var oh := rng.randf_range(1.0, 1.5)
		var ow := rng.randf_range(0.9, 1.0)
		var pos := Vector3(0, TOP_Y + oh / 2.0, oz)
		_obstacle_positions.append(pos)
		var col := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(ow, oh, ow)
		col.shape = sh
		col.position = pos
		_terrain_body.add_child(col)
		# W2 scene: themed visual (batched via _prop_box) replaces the old
		# per-obstacle body/skirt/rim MeshInstance3D trio. The collision box
		# above is what the autopilot ray sees, so decor never affects it.
		_obstacle_visual(style, pos, ow, oh, oz, cfg["stone"], rng)


## W2 scene: themed obstacle LOOK, keyed by cfg "obstacle_style". The collision
## box (ow x oh x ow) is built by the caller and is all the autopilot ray sees;
## this only adds silhouette/material variety so the 17 themes get distinct
## obstacles (layered hedge, angular rock, translucent ice, glowing lava seam,
## stone pillar, crystal shard, banded crate, drum barrel) -- not a recolor.
## Every accent stays within (or a hair over) the collision footprint.
func _obstacle_visual(style: String, pos: Vector3, ow: float, oh: float, oz: float,
		stone: Color, rng: RandomNumberGenerator) -> void:
	var base := stone.darkened(rng.randf_range(0.0, 0.2))
	match style:
		"hedge":
			base = Color(0.30, 0.55, 0.22)
			_prop_box(0, TOP_Y + oh * 0.5, oz, Vector3(ow, oh, ow), base, 0.95)
			_prop_box(0, TOP_Y + oh * 0.82, oz, Vector3(ow * 1.06, oh * 0.34, ow * 1.06), base.lightened(0.16), 0.9)
			_prop_box(0, TOP_Y + oh * 0.34, oz, Vector3(ow * 1.05, oh * 0.26, ow * 1.05), base.darkened(0.16), 0.95)
		"rock":
			base = Color(0.50, 0.44, 0.38)
			_prop_box(0, TOP_Y + oh * 0.5, oz, Vector3(ow, oh, ow), base, 0.95)
			_prop_box(ow * 0.28, TOP_Y + oh * 0.72, oz - ow * 0.2, Vector3(ow * 0.5, oh * 0.5, ow * 0.5), base.darkened(0.12), 0.95)
			_prop_box(-ow * 0.24, TOP_Y + oh * 0.34, oz + ow * 0.24, Vector3(ow * 0.46, oh * 0.42, ow * 0.46), base.lightened(0.10), 0.95)
		"ice_block":
			base = Color(0.62, 0.82, 0.95)
			_prop_box(0, TOP_Y + oh * 0.5, oz, Vector3(ow, oh, ow), base, 0.12)
			_prop_box(0, TOP_Y + oh * 0.5, oz, Vector3(ow * 0.62, oh * 0.72, ow * 0.62), base.lightened(0.28), 0.08)
		"lava_rock":
			base = Color(0.22, 0.18, 0.17)
			_prop_box(0, TOP_Y + oh * 0.5, oz, Vector3(ow, oh, ow), base, 0.95)
			_prop_box(0, TOP_Y + oh * 0.5, oz, Vector3(ow * 1.03, oh * 0.16, ow * 1.03),
					Color(1.0, 0.45, 0.10), 0.6, Color(0.9, 0.30, 0.05), true)
			_prop_box(0, TOP_Y + oh * 0.18, oz, Vector3(ow * 1.02, oh * 0.10, ow * 1.02),
					Color(0.9, 0.35, 0.08), 0.6, Color(0.8, 0.25, 0.04), true)
		"pillar":
			base = Color(0.58, 0.56, 0.52)
			_prop_box(0, TOP_Y + oh * 0.5, oz, Vector3(ow * 0.78, oh, ow * 0.78), base, 0.9)
			_prop_box(0, TOP_Y + oh * 0.06, oz, Vector3(ow * 1.1, oh * 0.12, ow * 1.1), base.darkened(0.18), 0.9)
			_prop_box(0, TOP_Y + oh * 0.94, oz, Vector3(ow * 1.1, oh * 0.12, ow * 1.1), base.darkened(0.18), 0.9)
		"crystal":
			base = Color(0.45, 0.75, 0.95)
			_prop_box(0, TOP_Y + oh * 0.5, oz, Vector3(ow * 0.8, oh, ow * 0.8), base, 0.25,
					Color(0.20, 0.45, 0.60), true)
			_prop_box(ow * 0.26, TOP_Y + oh * 0.34, oz + ow * 0.2, Vector3(ow * 0.4, oh * 0.5, ow * 0.4),
					base.lightened(0.15), 0.25, Color(0.20, 0.45, 0.60), true)
		"barrel":
			base = Color(0.46, 0.46, 0.52)
			_prop_box(0, TOP_Y + oh * 0.5, oz, Vector3(ow * 0.9, oh, ow * 0.9), base, 0.5)
			_prop_box(0, TOP_Y + oh * 0.28, oz, Vector3(ow * 0.98, oh * 0.10, ow * 0.98), base.darkened(0.25), 0.5)
			_prop_box(0, TOP_Y + oh * 0.72, oz, Vector3(ow * 0.98, oh * 0.10, ow * 0.98), base.darkened(0.25), 0.5)
		_:
			# "crate" / default: banded wooden crate over the theme stone tint.
			base = Color(0.55, 0.40, 0.22)
			_prop_box(0, TOP_Y + oh * 0.5, oz, Vector3(ow, oh, ow), base, 0.9)
			_prop_box(0, TOP_Y + oh * 0.5, oz, Vector3(ow * 1.04, oh * 0.14, ow * 1.04), base.darkened(0.30), 0.9)
			_prop_box(0, TOP_Y + oh * 0.11, oz, Vector3(ow + 0.07, oh * 0.22, ow + 0.07), base.darkened(0.25), 0.95)
			_prop_box(0, TOP_Y + oh - 0.06, oz, Vector3(ow + 0.07, 0.12, ow + 0.07), base.lightened(0.18), 0.9)


func _build_movers() -> void:
	var amp := float(cfg.get("mover_amp", 2.0))
	var period := float(cfg.get("mover_period", 3.5))
	for g in _gapinfo:
		if not g["mover"]:
			continue
		var ze: float = g["z_edge"]
		var body := AnimatableBody3D.new()
		body.name = "Mover_%d" % int(g["i"])
		body.sync_to_physics = true
		body.position = Vector3(0, TOP_Y - THICK / 2.0, ze - 4.0)
		var col := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(MOVER_SIZE, THICK, MOVER_SIZE)
		col.shape = sh
		body.add_child(col)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(MOVER_SIZE, THICK, MOVER_SIZE)
		mi.mesh = bm
		mi.material_override = _mat(cfg["mover_col"], 0.7)
		body.add_child(mi)
		# Two-tone trim: a darker skirt band around the lower half (visual only,
		# below the walking surface; no collision, no gameplay impact).
		var skirt := MeshInstance3D.new()
		var sm := BoxMesh.new()
		sm.size = Vector3(MOVER_SIZE + 0.08, THICK * 0.45, MOVER_SIZE + 0.08)
		skirt.mesh = sm
		skirt.position = Vector3(0, -THICK * 0.22, 0)
		skirt.material_override = _mat(cfg["mover_col"].darkened(0.35), 0.85)
		body.add_child(skirt)
		add_child(body)
		movers.append({"body": body, "amp": amp, "period": period, "phase": float(g["i"]) * 1.3, "z": ze - 4.0})
		# A coin riding on the platform.
		_spawn_coin(body, Vector3(0, THICK / 2.0 + 1.0, 0))


## Crumbling tile fields. Each crumble strip keeps a solid 4 m entry (built in
## _build_layout); the rest of the strip becomes a field of equal tiles on 3.4 m
## gaps, so the runner must hop tile-to-tile and the tiles collapse behind. A
## tile shakes when the player stands on it, drops, then respawns after
## CRUMBLE_RESPAWN. A fall also resets every tile to solid (see _on_player_fell)
## so a retry never falls through tiles still mid-respawn (no death loop).
func _build_crumble() -> void:
	var crumble_idx: Array = cfg.get("crumbles", [])
	if crumble_idx.is_empty():
		return
	for s in _strips:
		var i: int = s.get("idx", -1)
		if not crumble_idx.has(i):
			continue
		var bw: float = s["w"]
		var z_entry_far: float = float(s["z0"]) - 4.0
		var z_end: float = s["z1"]
		var field_len := z_entry_far - z_end
		if field_len < 4.0:
			continue
		# Fit a whole number of equal tiles + gaps exactly across the field so
		# the last tile ends flush at the strip exit. The 3.4 m gap puts the
		# autopilot's fixed 4.64 m jump (taken 0.25 m before an edge) down ~1 m
		# past the next tile's near edge = mid-tile; tile length absorbs the
		# remainder and is kept >= 1.5 m so the landing is never over the edge.
		var n := maxi(2, int(round((field_len + CRUMBLE_GAP) / (CRUMBLE_TILE + CRUMBLE_GAP))))
		while n > 2 and (field_len - float(n - 1) * CRUMBLE_GAP) / float(n) < 1.5:
			n -= 1
		var tile_len := (field_len - float(n - 1) * CRUMBLE_GAP) / float(n)
		var z := z_entry_far
		for k in range(n):
			if k == 0:
				# The runner enters the FIRST tile by running (not jumping), so
				# it runs the whole tile before the hop-off point; a crumbling
				# first tile could drop under them. Make it a solid pad -- the
				# crumbling field starts at tile 1, which is reached by a jump.
				_add_solid_pad(bw, z, tile_len)
			else:
				_make_crumble_tile(bw, z, tile_len, k)
			z -= tile_len + CRUMBLE_GAP
	# Reset every tile to solid when the player falls/respawns so a retry never
	# falls through tiles still mid-respawn (prevents a fall-respawn death loop).
	var player := get_parent().get_node_or_null("Player")
	if player != null and not player.fell.is_connected(_on_player_fell):
		player.fell.connect(_on_player_fell)


func _on_player_fell() -> void:
	# Player respawned: restore every crumble tile to solid immediately so the
	# retry runs on intact floor instead of tiles still shaking/dropping.
	for c in _crumbles:
		c["state"] = 0
		c["t"] = 0.0
		c["body"].position = Vector3(c["base_x"], c["base_y"], c["base_z"])
		c["body"].rotation.z = 0.0
		c["col"].disabled = false
		c["mesh"].visible = true


## A solid, non-crumbling pad (the first tile of a crumble field, which the
## runner enters by running). Same footprint/material as a crumble tile so the
## field reads as one surface, but it never shakes or drops.
func _add_solid_pad(bw: float, z_near: float, tl: float) -> void:
	var body := StaticBody3D.new()
	body.position = Vector3(0, TOP_Y - THICK / 2.0, z_near - tl / 2.0)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(bw, THICK, tl)
	col.shape = sh
	body.add_child(col)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(bw, THICK, tl)
	mi.mesh = bm
	mi.material_override = _mat(_col_dirt, 0.95)
	body.add_child(mi)
	add_child(body)


func _make_crumble_tile(bw: float, z_near: float, tl: float, k: int) -> void:
	var body := AnimatableBody3D.new()
	body.name = "Crumble_%d" % k
	body.sync_to_physics = true
	var base_y := TOP_Y - THICK / 2.0
	body.position = Vector3(0, base_y, z_near - tl / 2.0)
	var col := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(bw, THICK, tl)
	col.shape = sh
	body.add_child(col)
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(bw, THICK, tl)
	mi.mesh = bm
	mi.material_override = _mat(_col_dirt.darkened(0.1), 0.95)
	body.add_child(mi)
	add_child(body)
	_crumbles.append({
		"body": body, "col": col, "mesh": mi,
		"base_x": 0.0, "base_y": base_y, "base_z": z_near - tl / 2.0,
		"z0": z_near, "z1": z_near - tl, "x0": -bw / 2.0, "x1": bw / 2.0,
		"state": 0, "t": 0.0,
	})


func _update_crumble(delta: float) -> void:
	if _crumbles.is_empty():
		return
	var player := get_tree().get_first_node_in_group("player")
	var pp: Vector3 = player.position if player != null else Vector3(0, -100, 0)
	for c in _crumbles:
		var st: int = c["state"]
		match st:
			0:
				if player != null and _player_on_tile(pp, c):
					c["state"] = 1
					c["t"] = 0.0
			1:
				c["t"] += delta
				c["body"].position.x = c["base_x"] + sin(c["t"] * 55.0) * 0.05
				if c["t"] >= CRUMBLE_SHAKE:
					c["state"] = 2
					c["t"] = 0.0
					c["body"].position.x = c["base_x"]
			2:
				c["t"] += delta
				c["body"].position.y -= (2.0 + 16.0 * c["t"]) * delta
				c["body"].rotation.z += delta * 0.7
				if c["t"] >= CRUMBLE_FALL:
					c["state"] = 3
					c["t"] = 0.0
					c["body"].position.y = c["base_y"] - 20.0
					c["col"].disabled = true
					c["mesh"].visible = false
			3:
				c["t"] += delta
				if c["t"] >= CRUMBLE_RESPAWN:
					c["state"] = 0
					c["t"] = 0.0
					c["body"].position = Vector3(c["base_x"], c["base_y"], c["base_z"])
					c["body"].rotation.z = 0.0
					c["col"].disabled = false
					c["mesh"].visible = true


func _player_on_tile(pp: Vector3, c: Dictionary) -> bool:
	# Player origin y ~0.7 when grounded on a tile (top at TOP_Y=0).
	if pp.y < TOP_Y + 0.3 or pp.y > TOP_Y + 1.2:
		return false
	return pp.x >= c["x0"] - 0.2 and pp.x <= c["x1"] + 0.2 \
			and pp.z >= c["z1"] - 0.3 and pp.z <= c["z0"] + 0.3


## Conveyor belts: a trigger volume over the strip that extends CONVEYOR_OVERHANG
## past the far edge, so the runner is still at belt speed at take-off (the jump
## range changes). body_exited resets the multiplier; a fall also resets it
## (Player.respawn). Slow belts are only placed before gaps <= 2.5 m (level data)
## so the shorter 0.8x range can never make a gap impossible.
func _build_conveyors() -> void:
	var conv: Array = cfg.get("conveyors", [])
	if conv.is_empty():
		return
	for s in _strips:
		var i: int = s.get("idx", -1)
		for entry in conv:
			if int(entry[0]) != i:
				continue
			var mult := float(entry[1])
			var bw: float = s["w"]
			var z0: float = s["z0"]
			var z_end: float = s["z1"]
			var length := z0 - z_end + CONVEYOR_OVERHANG
			var cz := z0 - length / 2.0
			var area := Area3D.new()
			area.name = "Conveyor_%d" % i
			area.position = Vector3(0, TOP_Y + 0.5, cz)
			var col := CollisionShape3D.new()
			var sh := BoxShape3D.new()
			sh.size = Vector3(bw, 1.0, length)
			col.shape = sh
			area.add_child(col)
			area.body_entered.connect(_on_conveyor_entered.bind(mult))
			area.body_exited.connect(_on_conveyor_exited)
			add_child(area)
			# Visual: a thin belt slab + chevrons pointing the run direction.
			var fast := mult > 1.0
			var belt_col := Color(0.9, 0.6, 0.1) if fast else Color(0.2, 0.5, 0.9)
			_prop_box(0, TOP_Y + 0.03, cz, Vector3(bw * 0.92, 0.06, length), belt_col, 0.6,
					belt_col.darkened(0.3), true)
			for k in 3:
				var czz := z0 - 3.0 - k * 4.0
				if czz < z_end - CONVEYOR_OVERHANG:
					break
				_prop_box(0, TOP_Y + 0.08, czz, Vector3(bw * 0.5, 0.05, 0.5),
						belt_col.lightened(0.3), 0.5, belt_col, true)


func _on_conveyor_entered(body: Node3D, mult: float) -> void:
	if body.is_in_group("player") and body.has_method("set_speed_mult"):
		body.set_speed_mult(mult)


func _on_conveyor_exited(body: Node3D) -> void:
	if body.is_in_group("player") and body.has_method("set_speed_mult"):
		body.set_speed_mult(1.0)


## Gust zones (W2 scene interaction): tailwind trigger volumes on plain strips.
## cfg "gusts" is a list of speed multipliers (1.15 = probe GUST_MULT); the zone
## spans the whole strip plus CONVEYOR_OVERHANG past the far edge, so the runner
## is already at gust speed at take-off and every jump from the strip is LONGER
## than the 4.64 m baseline -- a gust can never make a gap unreachable, and the
## reaction window is the full strip length (>> 0.5 s). Mechanic strips (start /
## finish / beam / crumble / conveyor / bounce) are skipped so the wind never
## stacks with another speed mechanic. Visual: thin emissive wind streaks
## batched through _prop_box (no extra nodes, no shadow cost).
func _build_gusts() -> void:
	var gusts: Array = cfg.get("gusts", [])
	if gusts.is_empty():
		return
	var conv_idx: Array = []
	for entry in cfg.get("conveyors", []):
		conv_idx.append(int(entry[0]))
	var bounce_idx: Array = cfg.get("bounces", [])
	var ki := 0
	for s in _strips:
		var i: int = s.get("idx", -1)
		if s.get("start", false) or s.get("finish", false):
			continue
		if s.get("beam", false) or s.get("crumble", false):
			continue
		if conv_idx.has(i) or bounce_idx.has(i):
			continue
		var mult := float(gusts[ki % gusts.size()])
		ki += 1
		var bw: float = s["w"]
		var z0: float = s["z0"]
		var z_end: float = s["z1"]
		var length := z0 - z_end + CONVEYOR_OVERHANG
		var cz := z0 - length / 2.0
		var area := Area3D.new()
		area.name = "GustZone_%d" % i
		area.position = Vector3(0, TOP_Y + 0.5, cz)
		var col := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(bw, 1.0, length)
		col.shape = sh
		area.add_child(col)
		area.body_entered.connect(_on_gust_entered.bind(mult))
		area.body_exited.connect(_on_gust_exited)
		add_child(area)
		# Wind streaks: thin emissive slabs at two heights, deterministic offsets.
		var streak := Color(0.78, 0.90, 1.0)
		for k in 5:
			var sz := z0 - 1.5 - k * (length - 2.0) / 5.0
			var sx := (float((k * 53) % 7) / 7.0 - 0.5) * bw * 0.8
			_prop_box(sx, TOP_Y + 0.7 + float(k % 2) * 0.6, sz,
					Vector3(0.05, 0.05, 1.4), streak, 0.4, streak, true)
		# W2 critique fix (F2): moving wind particles so the gust mechanic has
		# visible feedback at chase-cam distance (static slabs alone were too
		# subtle). Budget: 12/zone x 4 zones = 48 + 24 ambient = 72 <= 96 cap.
		var wind := CPUParticles3D.new()
		wind.name = "GustWind_%d" % i
		wind.amount = 12
		wind.lifetime = 1.2
		wind.preprocess = 0.6
		wind.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		# Local offset from the GustZone area (already at TOP_Y+0.5, cz);
		# review HIGH-2 fix: world coords here double-offset the emitter.
		wind.position = Vector3(0, 0.1, 0)
		wind.emission_box_extents = Vector3(bw * 0.45, 0.5, length * 0.45)
		wind.direction = Vector3(0, 0, -1)
		wind.spread = 12.0
		wind.gravity = Vector3(0, 0, 0)
		wind.initial_velocity_min = 6.0
		wind.initial_velocity_max = 9.0
		# VFX: soft additive wind wisps instead of hard boxes (scale ~2x the
		# old box sizes; amount unchanged).
		wind.scale_amount_min = 0.08
		wind.scale_amount_max = 0.18
		wind.color = Color(0.78, 0.90, 1.0, 0.55)
		wind.mesh = GlowFx.quad_mesh()
		wind.material_override = GlowFx.particle3d_mat(Color(0.78, 0.90, 1.0))
		area.add_child(wind)


func _on_gust_entered(body: Node3D, mult: float) -> void:
	if body.is_in_group("player") and body.has_method("set_speed_mult"):
		body.set_speed_mult(mult)


func _on_gust_exited(body: Node3D) -> void:
	if body.is_in_group("player") and body.has_method("set_speed_mult"):
		body.set_speed_mult(1.0)


## Bounce pads: a flush (short) Area3D 1.5 m before the strip's far edge. The pad
## has no collision; entering it while grounded launches the player over the
## following static gap with a coin arc. A missed pad (passed mid-air) still leaves
## the normal 4.64 m edge-jump as a fallback, so a bounce is never required.
func _build_bounce_pads() -> void:
	var bounce_idx: Array = cfg.get("bounces", [])
	if bounce_idx.is_empty():
		return
	for s in _strips:
		var i: int = s.get("idx", -1)
		if not bounce_idx.has(i):
			continue
		var bw: float = s["w"]
		var z_end: float = s["z1"]
		var z_pad := z_end + 1.5
		var area := Area3D.new()
		area.name = "BouncePad_%d" % i
		area.position = Vector3(0, TOP_Y + BOUNCE_PAD_H / 2.0, z_pad)
		var col := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = Vector3(minf(bw, 1.6), BOUNCE_PAD_H, 1.2)
		col.shape = sh
		area.add_child(col)
		area.body_entered.connect(_on_bounce_entered)
		add_child(area)
		# Visual pad + a chevron arrow.
		_prop_box(0, TOP_Y + 0.05, z_pad, Vector3(minf(bw, 1.6), 0.1, 1.2),
				Color(0.9, 0.75, 0.2), 0.5, Color(0.6, 0.45, 0.05), true)
		_prop_box(0, TOP_Y + 0.12, z_pad, Vector3(0.5, 0.06, 0.5),
				Color(1.0, 0.9, 0.4), 0.4, Color(0.8, 0.6, 0.1), true)
		# Coin arc along the launch parabola (airtime 1.18 s, 7.1 m forward).
		for d in [2.0, 3.55, 5.0, 6.5]:
			var t: float = d / 6.0
			var ay: float = TOP_Y + BOUNCE_POWER * t - 11.0 * t * t
			_spawn_coin(self, Vector3(0, ay, z_pad - d))


func _on_bounce_entered(body: Node3D) -> void:
	if body.is_in_group("player") and body.is_on_floor() and body.has_method("bounce"):
		body.bounce(BOUNCE_POWER)


func _obstacle_near(z: float) -> bool:
	for p in _obstacle_positions:
		if absf(p.z - z) < 2.5:
			return true
	return false


func _build_coins() -> void:
	for s in _strips:
		if s.get("start", false):
			continue
		var z0: float = s["z0"]
		var z1: float = s["z1"]
		var zz := z0 - 4.0
		while zz > z1 + 2.0:
			var cx := 0.0
			if _obstacle_near(zz):
				cx = 1.2
			_spawn_coin(self, Vector3(cx, TOP_Y + 1.0, zz))
			zz -= 7.0
		# Risk/reward cluster: on wide strips only, a short line of coins pushed to
		# the strip edge (x ~ +/-1.6) rewards a greedy detour off the centre line.
		# The autopilot holds the centre and skips them, keeping the coin ratio
		# >= 0.8 (3 stars) while a human can choose the risk.
		if float(s["w"]) >= 5.0 and not s.get("beam", false) and not s.get("crumble", false):
			var mid := (z0 + z1) / 2.0
			for k in 3:
				_spawn_coin(self, Vector3(1.6, TOP_Y + 1.0, mid - 2.5 + k * 2.5))


func _spawn_coin(parent: Node3D, lpos: Vector3) -> void:
	var coin := Area3D.new()
	coin.set_script(load("res://Coin.gd"))
	coin.position = lpos
	var col := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.55
	col.shape = sh
	coin.add_child(col)
	var mi := MeshInstance3D.new()
	# W2 perf: share ONE coin mesh across every coin of the level (was a fresh
	# CylinderMesh per coin -> hundreds of unique meshes). Each coin keeps its
	# own MeshInstance3D transform (spin), only the mesh resource is shared.
	if _coin_mesh == null:
		_coin_mesh = CylinderMesh.new()
		_coin_mesh.top_radius = 0.35
		_coin_mesh.bottom_radius = 0.35
		_coin_mesh.height = 0.08
		_coin_mesh.radial_segments = 16
	mi.mesh = _coin_mesh
	mi.rotation_degrees = Vector3(90, 0, 0)
	mi.material_override = _mat(Color(1.0, 0.82, 0.2), 0.3, Color(0.55, 0.42, 0.05), true)
	coin.add_child(mi)
	coin.collected.connect(_on_coin_collected)
	parent.add_child(coin)
	coin_total += 1


func _on_coin_collected(pos: Vector3) -> void:
	coin_taken.emit(pos)


func _build_finish_gate() -> void:
	var area := Area3D.new()
	area.name = "GoalArea"
	area.position = Vector3(0, TOP_Y + 1.5, goal_z)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(6, 3, 1)
	col.shape = shape
	area.add_child(col)
	area.body_entered.connect(_on_goal_entered)
	add_child(area)
	for px in [-3.0, 3.0]:
		var pillar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.6, 4.0, 0.6)
		pillar.mesh = bm
		pillar.material_override = _mat(Color(1.0, 0.8, 0.2), 0.5, Color(0.4, 0.3, 0.05), true)
		pillar.position = Vector3(px, TOP_Y + 2.0, goal_z)
		add_child(pillar)
		# VFX: soft additive halo on each goal pillar top (hero emitter; the
		# post-pass bloom picks these up). Shared quad mesh + material.
		add_child(GlowFx.halo3d(Vector3(px, TOP_Y + 4.1, goal_z),
				Color(1.0, 0.85, 0.35, 0.8), 1.7))
	# Banner strip between the pillars (visual accent, emissive gold).
	_prop_box(0, TOP_Y + 3.7, goal_z, Vector3(6.6, 0.35, 0.25), Color(1.0, 0.8, 0.2), 0.5,
			Color(0.5, 0.38, 0.05), true)


func _build_light() -> void:
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = cfg["sun_rot"]
	sun.light_color = cfg["sun"]
	sun.light_energy = float(cfg.get("sun_energy", 1.1))
	sun.shadow_enabled = true
	# W2 visual: bound the sun shadow map to the play area (mobile-cheap: a
	# tighter max distance keeps the shadow map crisp where it matters) and
	# soften shadows so they read as ambient occlusion rather than hard black.
	sun.directional_shadow_max_distance = 60.0
	sun.shadow_opacity = 0.55
	add_child(sun)
	var env := WorldEnvironment.new()
	env.name = "Env"
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = cfg["sky_top"]
	# VFX pass 2: themed horizon band (the engine default horizon read as a
	# flat pale wash under the fog).
	sky_mat.sky_horizon_color = cfg["sky_horizon"]
	sky_mat.ground_horizon_color = cfg["sky_horizon"]
	sky_mat.ground_bottom_color = cfg["sky_horizon"].darkened(0.55)
	sky_mat.sun_angle_max = 30.0
	sky.sky_material = sky_mat
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = float(cfg.get("ambient", 0.6))
	e.fog_enabled = true
	e.fog_light_color = cfg["sky_horizon"]
	e.fog_density = float(cfg.get("fog", 0.006))
	# W2 visual: filmic tonemapper (richer highlight rolloff than the default
	# linear) + a modest glow so emissive accents (neon, lava, crystals, lanterns)
	# bloom. Glow is cheap on mobile and needs no extra geometry.
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.glow_enabled = true
	e.glow_intensity = 0.55
	e.glow_strength = 1.0
	e.glow_bloom = 0.05
	env.environment = e
	add_child(env)


## Per-theme ambient particle accent: ONE low-count CPUParticles3D per level
## (amount <= 32, no shadows, no textures, box emission over the course).
## Purely visual: no collision, no gameplay impact. Themes map to motes that
## drift / fall / rise (pollen, snow, embers, spores, mist, ...).
func _build_ambient_particles() -> void:
	var theme: String = cfg.get("decor", "")
	var z_top: float = 8.0
	if _strips.size() > 0:
		z_top = float(_strips[0]["z0"])
	var mid_z := (z_top + goal_z) / 2.0
	var half_len := (z_top - goal_z) / 2.0 + 4.0
	var p := CPUParticles3D.new()
	p.name = "AmbientMotes"
	p.amount = 24
	p.lifetime = 4.0
	p.preprocess = 2.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.position = Vector3(0, 2.0, mid_z)
	p.emission_box_extents = Vector3(7.0, 2.2, half_len)
	# VFX: soft round motes instead of hard cubes (sprite rim is transparent,
	# so scales are ~2x the old box sizes; particle `amount` unchanged).
	p.scale_amount_min = 0.11
	p.scale_amount_max = 0.24
	var col := Color(1, 1, 1)
	var emis := Color(0, 0, 0)
	match theme:
		"grass":
			col = Color(0.85, 0.92, 0.55)  # pollen motes
			p.gravity = Vector3(0, 0.04, 0)
			p.direction = Vector3(0, 1, 0)
			p.spread = 70.0
			p.initial_velocity_min = 0.08
			p.initial_velocity_max = 0.25
		"canyon", "desert", "ruins":
			col = Color(0.82, 0.72, 0.55)  # wind-blown dust
			p.gravity = Vector3(0, -0.03, 0)
			p.direction = Vector3(0.5, 0.05, 0)
			p.spread = 45.0
			p.initial_velocity_min = 0.15
			p.initial_velocity_max = 0.4
		"frost", "icy", "mountain":
			col = Color(0.92, 0.96, 1.0)  # falling snow
			p.amount = 32
			p.gravity = Vector3(0, -0.55, 0)
			p.direction = Vector3(0, -1, 0)
			p.spread = 22.0
			p.initial_velocity_min = 0.25
			p.initial_velocity_max = 0.55
		"lava", "volcano":
			col = Color(1.0, 0.5, 0.12)  # rising embers (emissive)
			emis = Color(0.85, 0.3, 0.05)
			p.gravity = Vector3(0, 0.45, 0)
			p.direction = Vector3(0, 1, 0)
			p.spread = 28.0
			p.initial_velocity_min = 0.35
			p.initial_velocity_max = 0.8
		"sky":
			col = Color(0.95, 0.97, 1.0)  # cloud wisps
			p.gravity = Vector3(0, 0.02, 0)
			p.direction = Vector3(0.4, 0.1, 0)
			p.spread = 50.0
			p.initial_velocity_min = 0.1
			p.initial_velocity_max = 0.3
			p.scale_amount_min = 0.20
			p.scale_amount_max = 0.40
		"mushroom":
			col = Color(0.95, 0.6, 0.7)  # drifting spores
			p.gravity = Vector3(0, 0.06, 0)
			p.direction = Vector3(0, 1, 0)
			p.spread = 65.0
			p.initial_velocity_min = 0.08
			p.initial_velocity_max = 0.22
		"crystal":
			col = Color(0.55, 0.85, 1.0)  # crystal sparkles (emissive)
			emis = Color(0.2, 0.45, 0.6)
			p.gravity = Vector3(0, 0.1, 0)
			p.direction = Vector3(0, 1, 0)
			p.spread = 55.0
			p.initial_velocity_min = 0.12
			p.initial_velocity_max = 0.35
		"aurora":
			col = Color(0.5, 0.95, 0.85)  # aurora sparkles (emissive)
			emis = Color(0.15, 0.5, 0.42)
			p.gravity = Vector3(0, 0.12, 0)
			p.direction = Vector3(0, 1, 0)
			p.spread = 55.0
			p.initial_velocity_min = 0.12
			p.initial_velocity_max = 0.35
		"bamboo":
			col = Color(0.55, 0.75, 0.35)  # falling leaves
			p.gravity = Vector3(0, -0.35, 0)
			p.direction = Vector3(0.3, -1, 0)
			p.spread = 30.0
			p.initial_velocity_min = 0.2
			p.initial_velocity_max = 0.45
		"mirror":
			col = Color(0.75, 0.87, 0.95)  # low mist
			p.gravity = Vector3(0, -0.02, 0)
			p.direction = Vector3(0.5, 0, 0.1)
			p.spread = 40.0
			p.initial_velocity_min = 0.1
			p.initial_velocity_max = 0.3
			p.scale_amount_min = 0.16
			p.scale_amount_max = 0.32
		"cyber":
			col = Color(0.4, 0.9, 1.0)  # neon-lit drizzle sparkle (emissive)
			emis = Color(0.1, 0.4, 0.5)
			p.gravity = Vector3(0, -0.4, 0)
			p.direction = Vector3(0, -1, 0)
			p.spread = 15.0
			p.initial_velocity_min = 0.2
			p.initial_velocity_max = 0.45
		"space":
			col = Color(0.7, 0.9, 1.0)  # slow station dust motes (near-weightless)
			p.gravity = Vector3(0, 0.01, 0)
			p.direction = Vector3(0.2, 0.05, 0)
			p.spread = 60.0
			p.initial_velocity_min = 0.03
			p.initial_velocity_max = 0.12
		_:
			return
	# VFX: soft round glow/dust sprites instead of hard unit cubes. Emissive
	# themes get additive glow motes; the rest get alpha-blended soft dust.
	# Shared mesh + cached material; particle `amount` unchanged.
	p.mesh = GlowFx.quad_mesh()
	if emis != Color(0, 0, 0):
		p.material_override = GlowFx.particle3d_mat(col)
	else:
		p.material_override = GlowFx.dust3d_mat(col)
	# Keep the culling box in sync with the (large) emission volume.
	p.visibility_aabb = AABB(Vector3(-8, -4, -half_len - 2.0),
			Vector3(16, 10, 2.0 * half_len + 4.0))
	add_child(p)


## Per-theme light accent: at most ONE shadow-free OmniLight near the course
## centre, tinted to the theme (mobile-cheap: no shadows, modest range/energy).
func _build_light_accents() -> void:
	var z_top: float = 8.0
	if _strips.size() > 0:
		z_top = float(_strips[0]["z0"])
	var mid_z := (z_top + goal_z) / 2.0
	var theme: String = cfg.get("decor", "")
	var accent := Color(0, 0, 0)
	var energy := 0.0
	var y := 2.0
	match theme:
		"lava":
			accent = Color(1.0, 0.45, 0.15); energy = 1.4; y = 1.6
		"volcano":
			accent = Color(1.0, 0.5, 0.2); energy = 1.0; y = 1.6
		"crystal":
			accent = Color(0.45, 0.8, 1.0); energy = 1.0; y = 2.0
		"aurora":
			accent = Color(0.3, 0.95, 0.7); energy = 0.9; y = 2.4
		"sky":
			accent = Color(1.0, 0.85, 0.55); energy = 0.7; y = 2.0
		"mushroom":
			accent = Color(0.95, 0.55, 0.6); energy = 0.7; y = 1.6
		"frost":
			accent = Color(0.6, 0.8, 1.0); energy = 0.55; y = 2.0
		"icy":
			accent = Color(0.65, 0.85, 1.0); energy = 0.5; y = 2.0
		"mirror":
			accent = Color(0.7, 0.85, 1.0); energy = 0.5; y = 1.6
		"cyber":
			accent = Color(0.6, 0.25, 0.9); energy = 0.8; y = 2.2
		"space":
			accent = Color(0.2, 0.8, 0.85); energy = 0.6; y = 2.0
		_:
			return
	var l := OmniLight3D.new()
	l.name = "ThemeAccent"
	l.position = Vector3(0, y, mid_z)
	l.light_color = accent
	l.light_energy = energy
	l.omni_range = 13.0
	l.shadow_enabled = false
	add_child(l)


func _physics_process(delta: float) -> void:
	time += delta
	for m in movers:
		m["body"].position.x = m["amp"] * sin(TAU * time / m["period"] + m["phase"])
	_update_crumble(delta)


func _on_goal_entered(body: Node3D) -> void:
	if body.is_in_group("player"):
		finished.emit(_race_time())


func _race_time() -> float:
	var hud := get_node_or_null("../HUD")
	if hud != null and hud.has_method("get_time"):
		return hud.get_time()
	return 0.0


func mover_ahead(pos: Vector3) -> Variant:
	for m in movers:
		var mz: float = m["z"]
		if mz < pos.z and pos.z - mz < 9.0:
			return m
	return null


## Nearest checkpoint at/behind the player (last one reached). Forward = -Z,
## so "behind" means c.z >= pos.z; pick the smallest such z (most advanced).
func checkpoint_behind(pos: Vector3) -> Vector3:
	var best: Vector3 = spawn_point
	var best_z := 1e20
	for c in checkpoints:
		if c.z >= pos.z and c.z < best_z:
			best_z = c.z
			best = c
	return best


func nearest_checkpoint(pos: Vector3) -> Vector3:
	var best: Vector3 = spawn_point
	var best_z := -1e20
	for c in checkpoints:
		if c.z > pos.z + 1.0:
			continue
		if c.z > best_z:
			best_z = c.z
			best = c
	return best