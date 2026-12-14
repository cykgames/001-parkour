extends Node
## W5B cross-game integration helper for 001-parkour (headless, no gameplay).
## Sections (cmdline user args after "--", e.g. `-- section=count`):
##   count : LevelGen.LEVELS.size() == 17 and Game.LEVEL_COUNT == 17
##   music : every level name is present in Music.LEVEL_TRACKS (no reliance
##           on the meadow fallback) and maps to a track in Music.TRACKS
##   det   : generation determinism - every level is built twice in this
##           process (fresh LevelGen node per build) and the geometry hash
##           (node tree + transforms + mesh vertices) must be identical
## Run: godot --headless --path . res://tools/w5_count.tscn [-- section=all]
## Prints W5_COUNT_PASS/FAIL, W5_MUSIC_PASS/FAIL, W5_DET_PASS/FAIL per
## executed section, then W5_PASS or W5_FAIL count=N. Exit 0 only if every
## executed section passes.

const EXPECT_COUNT := 17

var _fails := 0


func _expect(cond: bool, what: String) -> void:
	if cond:
		print("W5_OK: ", what)
	else:
		_fails += 1
		print("W5_FAIL: ", what)


func _ready() -> void:
	var sections := "all"
	for a in OS.get_cmdline_user_args():
		var kv := a.split("=", true, 1)
		if kv.size() == 2 and kv[0] == "section":
			sections = kv[1]
	var list := sections.split(",")
	if list.has("all") or list.has("count"):
		_sec_count()
	if list.has("all") or list.has("music"):
		_sec_music()
	if list.has("all") or list.has("det"):
		_sec_det()
	if _fails == 0:
		print("W5_PASS")
		get_tree().quit(0)
	else:
		print("W5_FAIL count=", _fails)
		get_tree().quit(1)


func _sec_count() -> void:
	var f0 := _fails
	var script := load("res://LevelGen.gd")
	var n: int = script.LEVELS.size()
	_expect(n == EXPECT_COUNT, "LevelGen.LEVELS.size()==%d (got %d)" % [EXPECT_COUNT, n])
	_expect(Game.LEVEL_COUNT == EXPECT_COUNT,
		"Game.LEVEL_COUNT==%d (got %d)" % [EXPECT_COUNT, Game.LEVEL_COUNT])
	_sec_report("COUNT", f0)


func _sec_music() -> void:
	var f0 := _fails
	var music := get_node_or_null("/root/Music")
	if music == null:
		_fails += 1
		print("W5_FAIL: /root/Music autoload missing")
		_sec_report("MUSIC", f0)
		return
	var tracks: Dictionary = music.TRACKS
	var map: Dictionary = music.LEVEL_TRACKS
	var script := load("res://LevelGen.gd")
	var bad := 0
	for lv in script.LEVELS:
		var nm := String(lv["name"])
		if not map.has(nm):
			bad += 1
			print("W5_FAIL: level '%s' missing from Music.LEVEL_TRACKS" % nm)
			continue
		var t: StringName = map[nm]
		if not tracks.has(t):
			bad += 1
			print("W5_FAIL: level '%s' maps to unknown track '%s'" % [nm, String(t)])
	var total: int = script.LEVELS.size()
	_expect(bad == 0, "all %d level names map to a known track (%d bad)" % [total, bad])
	_sec_report("MUSIC", f0)


func _sec_det() -> void:
	var f0 := _fails
	var script := load("res://LevelGen.gd")
	var bad := 0
	for i in EXPECT_COUNT:
		Game.level_index = i
		var h1 := _build_sig(script)
		var h2 := _build_sig(script)
		if h1 != h2:
			bad += 1
			print("W5_FAIL: level %d geometry hash mismatch (%d vs %d)" % [i, h1, h2])
		else:
			print("W5_OK: level %d deterministic (hash %d)" % [i, h1])
	_expect(bad == 0, "all %d levels build deterministically (%d bad)" % [EXPECT_COUNT, bad])
	_sec_report("DET", f0)


func _sec_report(name: String, f0: int) -> void:
	if _fails == f0:
		print("W5_%s_PASS" % name)
	else:
		print("W5_%s_FAIL count=%d" % [name, _fails - f0])


## Build one level through a fresh LevelGen node; return a geometry hash.
## Hashed synchronously right after add_child (LevelGen builds all geometry
## in _ready). No process frames are awaited on purpose: _process advances
## LevelGen.time, which animates movers/crumble tiles, so waiting frames
## would make two identical builds differ by animation phase.
func _build_sig(script: GDScript) -> int:
	var lg := Node3D.new()
	lg.name = "W5Build"  # explicit: Godot auto-names ("@Node3D@N") would differ
	lg.set_script(script)
	add_child(lg)
	var sig := _tree_sig(lg)
	lg.free()
	return sig


## Deterministic signature of a node subtree: class names, Node3D transforms,
## and ArrayMesh vertex/index data. Same build -> same hash, in-process.
func _tree_sig(root: Node) -> int:
	var h := 0
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		# Node names are excluded on purpose: Godot's auto-name counter
		# ("@CollisionShape3D@N") is global and keeps incrementing across
		# builds, so names differ between two identical builds. Class +
		# transform + mesh data is the geometry signature.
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
			# W2 batches decor into MultiMesh; hash instance data so the
			# determinism gate covers batched geometry (same scheme as
			# tools/w2_polish_test.gd).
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
		var idx = arrays[Mesh.ARRAY_INDEX]  # Nil for unindexed surfaces
		var v_n: int = verts.size() if verts != null else 0
		var i_n: int = idx.size() if idx != null else 0
		h = hash([h, v_n, i_n])
		if verts != null:
			# Arithmetic accumulation (no per-vertex allocation): 64-bit int
			# ops wrap deterministically, identical builds -> identical hash.
			for v in verts:
				h = (h * 1000003) ^ (int(v.x * 10000.0) * 73856093)
				h = (h * 1000003) ^ (int(v.y * 10000.0) * 19349663)
				h = (h * 1000003) ^ (int(v.z * 10000.0) * 83492791)
		if idx != null:
			for ix in idx:
				h = (h * 1000003) ^ (int(ix) * 2654435761)
	return h