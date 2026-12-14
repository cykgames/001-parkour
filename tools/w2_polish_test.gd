extends Node
## W2 polish gate for 001-parkour (headless). Test-first: must FAIL on the
## 0036369 baseline and PASS after the W2 polish implementation.
##
## Run:
##   godot --headless --path . res://tools/w2_polish_test.tscn
##
## Sections (each prints W2_OK / W2_FAIL, final line W2_PASS or W2_FAIL count=N):
##   PERF_BATCH   runtime: MultiMesh batching present; unique meshes <= 2806
##                (baseline 4676, -40%); unique materials <= 620 (baseline 822)
##   PERF_NODES   runtime: total nodes <= 4400 (baseline 6199)
##   PERF_FRAME   static: Player._ray / CameraRig._occlude cache their ray
##                queries; no .new() inside per-frame bodies
##   PERF_BUILDMS runtime: avg build time <= 7.53 ms (baseline, same script)
##   VISUAL_SHADOW static: shadow distance/opacity + glow + filmic tonemap
##   VISUAL_FX    static+runtime: Main FX pool exists; per-level particle
##                budget <= 96; no unbounded GPUParticles3D
##   VISUAL_HUD   static: HUD vignette + course progress bar
##   SCENE_OBSTACLES static+runtime: themed obstacle visual styles, >= 4 distinct
##   SCENE_PROPS  static: >= 12 new theme prop builders
##   SCENE_INTERACT static+runtime: gust zones (wind interaction) on >= 3 themes
##   DIFFICULTY   runtime guard: probe UNREACHABLE == 0 on all 17 levels
##   DETERMINISM  runtime guard: every level builds to an identical geometry hash
##
## Baseline constants come from W2_MEASURE_BASELINE.log / W2_PROBE_BASELINE.log
## (same scripts, baseline worktree wt_001_base @ 0036369).

const LEVEL_COUNT := 17
const MESH_BUDGET := 2806        # 4676 * 0.6  (-40%)
const MAT_BUDGET := 620          # 822 * 0.75
const NODE_BUDGET := 4400        # 6199 * ~0.71
const BUILDMS_BUDGET := 7.53     # baseline avg, same measuring script
const PARTICLE_BUDGET := 96      # per-level particle `amount` sum cap

## New theme prop builders (W2 scene work). >= 12 must exist.
const NEW_PROPS := [
	"_flower_patch", "_hay_bale", "_boulder_arch", "_tumbleweed", "_igloo",
	"_frozen_fountain", "_palm_oasis", "_bone_patch", "_ice_spire_cluster",
	"_lava_fountain", "_obsidian_spike", "_floating_rune", "_chain_anchor",
	"_glow_shroom_cluster", "_crystal_geode", "_flag_pole", "_cairn_stack",
	"_stone_lantern", "_bamboo_pile", "_banner_pole", "_watchtower",
	"_aurora_obelisk", "_lily_pad", "_water_spout", "_fumarole", "_lava_bomb",
	"_holo_board", "_satellite_dish", "_solar_panel", "_cargo_pod",
]

var _fails := 0
var _ms: Array = []
var _nodes := 0
var _mesh_ids := {}
var _mat_ids := {}
var _mi_nodes := 0
var _mm_nodes := 0
var _particle_max := 0
var _gpu_max := 0


func _expect(cond: bool, what: String) -> void:
	if cond:
		print("W2_OK: ", what)
	else:
		_fails += 1
		print("W2_FAIL: ", what)


func _ready() -> void:
	_sec_perf_runtime()
	_sec_perf_frame()
	_sec_visual_shadow()
	_sec_visual_fx()
	_sec_visual_hud()
	_sec_scene_obstacles()
	_sec_scene_props()
	_sec_scene_interact()
	_sec_difficulty()
	_sec_determinism()
	if _fails == 0:
		print("W2_PASS")
		get_tree().quit(0)
	else:
		print("W2_FAIL count=", _fails)
		get_tree().quit(1)


# ---------------------------------------------------------------- runtime ---

func _build(script: GDScript) -> Node3D:
	var lg := Node3D.new()
	lg.name = "W2Build"
	lg.set_script(script)
	add_child(lg)
	return lg


func _sec_perf_runtime() -> void:
	var script := load("res://LevelGen.gd")
	# Warm-up build (one-off compile costs excluded from timing).
	Game.level_index = 0
	var warm := _build(script)
	warm.free()
	for i in LEVEL_COUNT:
		Game.level_index = i
		var t0 := Time.get_ticks_usec()
		var lg := _build(script)
		_ms.append((Time.get_ticks_usec() - t0) / 1000.0)
		_count(lg)
		lg.free()
	var sum := 0.0
	var worst := 0.0
	for v in _ms:
		sum += v
		worst = maxf(worst, v)
	var avg := sum / _ms.size()
	print("W2_MEASURE BUILDMS_AVG=%.2f WORST=%.2f NODES=%d MESHES=%d MI_NODES=%d MATS=%d MULTIMESH=%d PARTICLE_MAX=%d" % [
		avg, worst, _nodes, _mesh_ids.size(), _mi_nodes, _mat_ids.size(),
		_mm_nodes, _particle_max])
	_expect(_mm_nodes >= LEVEL_COUNT,
		"PERF_BATCH MultiMesh batching on every level (%d >= %d)" % [_mm_nodes, LEVEL_COUNT])
	_expect(_mesh_ids.size() <= MESH_BUDGET,
		"PERF_BATCH unique meshes %d <= %d" % [_mesh_ids.size(), MESH_BUDGET])
	_expect(_mat_ids.size() <= MAT_BUDGET,
		"PERF_BATCH unique materials %d <= %d" % [_mat_ids.size(), MAT_BUDGET])
	_expect(_nodes <= NODE_BUDGET,
		"PERF_NODES total nodes %d <= %d" % [_nodes, NODE_BUDGET])
	_expect(avg <= BUILDMS_BUDGET,
		"PERF_BUILDMS avg %.2f ms <= %.2f ms" % [avg, BUILDMS_BUDGET])


func _count(root: Node) -> void:
	var stack: Array[Node] = [root]
	var particle_sum := 0
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		_nodes += 1
		if n is MeshInstance3D:
			_mi_nodes += 1
			var mi := n as MeshInstance3D
			if mi.mesh != null:
				_mesh_ids[mi.mesh.get_instance_id()] = true
			_count_mats(mi.material_override)
			if mi.mesh is ArrayMesh:
				var am := mi.mesh as ArrayMesh
				for s in am.get_surface_count():
					_count_mats(am.surface_get_material(s))
		elif n is MultiMeshInstance3D:
			_mm_nodes += 1
			var mm := n as MultiMeshInstance3D
			if mm.multimesh != null and mm.multimesh.mesh != null:
				_mesh_ids[mm.multimesh.mesh.get_instance_id()] = true
			_count_mats(mm.material_override)
		elif n is CPUParticles3D or n is GPUParticles3D:
			particle_sum += int(n.get("amount"))
			if n is GPUParticles3D:
				_gpu_max = maxi(_gpu_max, int(n.get("amount")))
		for c in n.get_children():
			stack.push_back(c)
	_particle_max = maxi(_particle_max, particle_sum)


func _count_mats(m: Material) -> void:
	if m != null:
		_mat_ids[m.get_instance_id()] = true


# ----------------------------------------------------------------- static ---

static func _src(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


## Body of `func name(...)` up to the next top-level line (Python-test style).
static func _func_body(src: String, name: String) -> String:
	var inside := false
	var out: PackedStringArray = []
	for ln in src.split("\n"):
		if not inside:
			if ln.begins_with("func " + name + "("):
				inside = true
			continue
		if ln.strip_edges() == "":
			out.append(ln)
			continue
		if not ln.begins_with("\t") and not ln.begins_with(" "):
			break
		out.append(ln)
	return "\n".join(out)


func _sec_perf_frame() -> void:
	var player := _src("res://Player.gd")
	var rig := _src("res://CameraRig.gd")
	var lvl := _src("res://LevelGen.gd")
	var ray_body := _func_body(player, "_ray")
	_expect(player.contains("var _ray_q := PhysicsRayQueryParameters3D.create")
			and not ray_body.contains(".create("),
		"PERF_FRAME Player._ray caches its PhysicsRayQueryParameters3D")
	var occl_body := _func_body(rig, "_occlude")
	_expect(rig.contains("var _occlude_q := PhysicsRayQueryParameters3D.create")
			and not occl_body.contains("PhysicsRayQueryParameters3D.create("),
		"PERF_FRAME CameraRig._occlude caches its PhysicsRayQueryParameters3D")
	# No per-frame allocations in the hot bodies.
	_expect(_func_body(player, "_physics_process").find(".new(") == -1,
		"PERF_FRAME Player._physics_process allocates nothing")
	_expect(_func_body(lvl, "_physics_process").find(".new(") == -1,
		"PERF_FRAME LevelGen._physics_process allocates nothing")
	_expect(_func_body(rig, "_process").find(".new(") == -1
			and _func_body(rig, "_process").find("PhysicsRayQueryParameters3D.create(") == -1,
		"PERF_FRAME CameraRig._process allocates nothing")


func _sec_visual_shadow() -> void:
	var lvl := _src("res://LevelGen.gd")
	_expect(lvl.contains("directional_shadow_max_distance"),
		"VISUAL_SHADOW sun shadow distance bounded")
	_expect(lvl.contains("shadow_opacity"),
		"VISUAL_SHADOW shadow opacity tuned")
	_expect(lvl.contains("glow_enabled"),
		"VISUAL_SHADOW environment glow enabled for neon themes")
	_expect(lvl.contains("TONE_MAPPER_FILMIC"),
		"VISUAL_SHADOW filmic tonemapper")


func _sec_visual_fx() -> void:
	var main := _src("res://Main.gd")
	_expect(main.contains("func _build_fx_pool(") and main.contains("var _fx_pool"),
		"VISUAL_FX Main has a pooled FX burst system")
	_expect(_particle_max <= PARTICLE_BUDGET,
		"VISUAL_FX per-level particle budget %d <= %d" % [_particle_max, PARTICLE_BUDGET])
	_expect(_gpu_max <= 64,
		"VISUAL_FX no unbounded GPUParticles3D (max %d <= 64)" % _gpu_max)


func _sec_visual_hud() -> void:
	var hud := _src("res://HUD.gd")
	_expect(hud.contains("_vignette") and hud.contains("GradientTexture2D"),
		"VISUAL_HUD radial vignette layer")
	_expect(hud.contains("_progress"),
		"VISUAL_HUD course progress bar")
	# W2 review HIGH-1 gate: actually PARSE the game scripts, not just string-
	# match them. A parse error (e.g. Control-scope constant used in a
	# CanvasLayer script) makes load() return a non-null script whose
	# can_instantiate() is false -- the old static checks sailed past that.
	for path in ["res://HUD.gd", "res://LevelGen.gd", "res://Player.gd",
			"res://Main.gd", "res://CameraRig.gd", "res://Joystick.gd",
			"res://Music.gd", "res://Game.gd"]:
		var sc: Script = load(path)
		_expect(sc != null and sc.can_instantiate(),
			"SCRIPT_PARSE %s parses (can_instantiate)" % path.get_file())


func _sec_scene_obstacles() -> void:
	var lvl := _src("res://LevelGen.gd")
	_expect(lvl.contains("func _obstacle_visual("),
		"SCENE_OBSTACLES themed obstacle visual builder exists")
	var script := load("res://LevelGen.gd")
	var styles := {}
	for lv in script.LEVELS:
		var s := String(lv.get("obstacle_style", ""))
		if s != "":
			styles[s] = true
	_expect(styles.size() >= 4,
		"SCENE_OBSTACLES >= 4 distinct obstacle styles across themes (got %d)" % styles.size())


func _sec_scene_props() -> void:
	var lvl := _src("res://LevelGen.gd")
	var found := 0
	for p in NEW_PROPS:
		if lvl.contains("func " + p + "("):
			found += 1
	_expect(found >= 12,
		"SCENE_PROPS >= 12 new theme prop builders (got %d/%d)" % [found, NEW_PROPS.size()])


func _sec_scene_interact() -> void:
	var lvl := _src("res://LevelGen.gd")
	_expect(lvl.contains("func _build_gusts("),
		"SCENE_INTERACT gust zone builder exists")
	var script := load("res://LevelGen.gd")
	var gust_levels := 0
	var first_gust := -1
	for i in LEVEL_COUNT:
		var g: Array = script.LEVELS[i].get("gusts", [])
		if not g.is_empty():
			gust_levels += 1
			if first_gust < 0:
				first_gust = i
	_expect(gust_levels >= 3,
		"SCENE_INTERACT >= 3 themes have gusts (got %d)" % gust_levels)
	if first_gust >= 0:
		Game.level_index = first_gust
		var lg := _build(script)
		var zones := 0
		var stack: Array[Node] = [lg]
		while not stack.is_empty():
			var n: Node = stack.pop_back()
			if n.name.begins_with("GustZone"):
				zones += 1
			for c in n.get_children():
				stack.push_back(c)
		lg.free()
		_expect(zones >= 1,
			"SCENE_INTERACT gust level %d spawns GustZone areas (got %d)" % [first_gust, zones])
	else:
		_fails += 1
		print("W2_FAIL: SCENE_INTERACT no gust level found")


# --------------------------------------------------------------- guards -----

func _sec_difficulty() -> void:
	var probe := load("res://tools/difficulty_probe.gd")
	var budget: Dictionary = probe.parse_budget()
	var script := load("res://LevelGen.gd")
	var total := 0
	for i in LEVEL_COUNT:
		Game.level_index = i
		var lg := _build(script)
		var res: Dictionary = probe.check_level(lg, budget)
		total += int(res["unreachable"])
		lg.free()
	_expect(total == 0,
		"DIFFICULTY probe UNREACHABLE == 0 on all levels (got %d)" % total)


func _sec_determinism() -> void:
	var script := load("res://LevelGen.gd")
	var bad := 0
	for i in LEVEL_COUNT:
		Game.level_index = i
		var h1 := _build_sig(script)
		var h2 := _build_sig(script)
		if h1 != h2:
			bad += 1
	_expect(bad == 0,
		"DETERMINISM all levels build identically twice (%d bad)" % bad)


func _build_sig(script: GDScript) -> int:
	var lg := _build(script)
	var sig := _tree_sig(lg)
	lg.free()
	return sig


## Deterministic subtree signature (same scheme as tools/w5_count.gd).
func _tree_sig(root: Node) -> int:
	var h := 0
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		h = hash([h, n.get_class()])
		if n is Node3D:
			var t: Transform3D = (n as Node3D).global_transform
			var b := t.basis
			h = hash([h,
				snappedf(t.origin.x, 0.0001), snappedf(t.origin.y, 0.0001),
				snappedf(t.origin.z, 0.0001),
				snappedf(b.x.x, 0.0001), snappedf(b.x.y, 0.0001), snappedf(b.x.z, 0.0001),
				snappedf(b.y.x, 0.0001), snappedf(b.y.y, 0.0001), snappedf(b.y.z, 0.0001),
				snappedf(b.z.x, 0.0001), snappedf(b.z.y, 0.0001), snappedf(b.z.z, 0.0001)])
		if n is MeshInstance3D:
			h = hash([h, _mesh_sig((n as MeshInstance3D).mesh)])
		if n is MultiMeshInstance3D:
			# W2 batches decor into MultiMesh; the old signature only hashed
			# MeshInstance3D meshes, so batched geometry was invisible to the
			# determinism gate. Hash instance_count + every instance transform
			# and color so batching regressions are caught.
			var mm: MultiMesh = (n as MultiMeshInstance3D).multimesh
			if mm != null:
				h = hash([h, mm.instance_count])
				for k in mm.instance_count:
					var it := mm.get_instance_transform(k)
					var ib := it.basis
					h = hash([h,
						snappedf(it.origin.x, 0.0001), snappedf(it.origin.y, 0.0001), snappedf(it.origin.z, 0.0001),
						snappedf(ib.x.x, 0.0001), snappedf(ib.x.y, 0.0001), snappedf(ib.x.z, 0.0001),
						snappedf(ib.y.x, 0.0001), snappedf(ib.y.y, 0.0001), snappedf(ib.y.z, 0.0001),
						snappedf(ib.z.x, 0.0001), snappedf(ib.z.y, 0.0001), snappedf(ib.z.z, 0.0001)])
					var ic := mm.get_instance_color(k)
					h = hash([h, snappedf(ic.r, 0.001), snappedf(ic.g, 0.001), snappedf(ic.b, 0.001), snappedf(ic.a, 0.001)])
		for c in n.get_children():
			stack.push_back(c)
	return h


func _mesh_sig(mesh: Mesh) -> int:
	if mesh == null:
		return 0
	var am := mesh as ArrayMesh
	if am == null:
		return hash([mesh.get_class()])
	var h := 0
	for i in am.get_surface_count():
		var arrays := am.surface_get_arrays(i)
		var verts = arrays[Mesh.ARRAY_VERTEX]
		var idx = arrays[Mesh.ARRAY_INDEX]
		var v_n: int = verts.size() if verts != null else 0
		var i_n: int = idx.size() if idx != null else 0
		h = hash([h, v_n, i_n])
		if verts != null:
			for v in verts:
				h = (h * 1000003) ^ (int(v.x * 10000.0) * 73856093)
				h = (h * 1000003) ^ (int(v.y * 10000.0) * 19349663)
				h = (h * 1000003) ^ (int(v.z * 10000.0) * 83492791)
		if idx != null:
			for ix in idx:
				h = (h * 1000003) ^ (int(ix) * 2654435761)
	return h